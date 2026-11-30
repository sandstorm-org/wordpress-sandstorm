#!/bin/bash
set -euo pipefail
umask 077
cd /opt/app
root=/var/wordpress
content=$root/wp-content
db=$root/site.sqlite
source publishing/publication-storage.sh
recover_publication
mkdir -p "$content"/{themes,plugins,uploads,languages,upgrade,upgrade-temp-backup} /var/www /var/lib/nginx /var/lib/php/sessions /var/log/nginx /var/run /var/certificates
if [[ ! -f $root/secret ]]; then
    head -c 64 /dev/urandom > "$root/secret.tmp"
    mv "$root/secret.tmp" "$root/secret"
fi

# Bump only when existing databases need another migration.
migration_version=21
if [[ ! -f $db || $(cat "$root/package-version" 2>/dev/null || true) != "$migration_version" ]]; then
    source_db=$db
    mode=upgrade
    if [[ ! -f $db ]]; then
        source_db=$content/database/.ht.sqlite
        mode=legacy
        if [[ ! -e $source_db ]]; then
            if [[ -d $content/database || -e $root/package-version ]]; then
                echo 'Site database missing from existing grain' >&2
                exit 1
            fi
            mode=new
        fi
    fi
    stage=$(mktemp -d "$root/.upgrade.XXXXXX")
    trap 'rm -rf "$stage"' EXIT
    # Stage each bundled item so interrupted copies can be retried.
    for item in build/wordpress/default-content/{plugins,themes}/*; do
        relative=${item#*/default-content/}
        if [[ ! -e "$content/$relative" && ! -L "$content/$relative" ]]; then
            cp -R "$item" "$stage/seed"
            mv "$stage/seed" "$content/$relative"
        fi
    done
    if [[ $mode != new ]]; then
        sqlite3 -readonly "$source_db" ".backup '$stage/site.sqlite'"
    fi
    WORDPRESS_STAGING_DB="$stage/site.sqlite" php8.4 runtime/initialize.php "$mode"
    test -f "$stage/initialized"
    if [[ $mode == legacy ]]; then
        probe_theme() {
            WORDPRESS_STAGING_DB="$stage/site.sqlite" php8.4 runtime/probe-theme.php >/dev/null && [[ -f $stage/theme-ready ]]
        }
        if ! probe_theme; then
            echo 'Legacy theme failed its homepage check. Activating a clean bundled recovery theme.' >&2
            recovery=$(mktemp -d "$content/themes/sandstorm-recovery-XXXXXX")
            cp -R build/wordpress/default-content/themes/twentytwentyfive/. "$recovery/"
            WORDPRESS_STAGING_DB="$stage/site.sqlite" php8.4 runtime/initialize.php recover-theme "${recovery##*/}"
            probe_theme
        fi
    fi
    [[ $(sqlite3 "$stage/site.sqlite" 'PRAGMA journal_mode=DELETE; PRAGMA integrity_check') == $'delete\nok' ]]
    if [[ -f $db ]]; then
        sqlite3 "$db" 'PRAGMA wal_checkpoint(TRUNCATE); PRAGMA journal_mode=DELETE;'
    fi
    mv "$stage/site.sqlite" "$db"
    rm -rf "$stage"
    trap - EXIT
    if [[ -s /var/www/index.html && ! -f /var/www/.sandstorm-published ]]; then
        php8.4 publishing/snapshot-posts.php /var/www --migrate
    fi
    echo "$migration_version" > "$root/package-version"
fi

export DB_TYPE=sqlite3 DB_URI=/var/powerboxproxy.sqlite CA_CERT_PATH=/var/certificates/ca-bundle.crt
export POWERBOX_PROXY_PORT=4000 POWERBOX_WEBSOCKET_PORT=3000
rm -f "$CA_CERT_PATH"
build/powerbox-http-proxy &
proxy=$!
for ((i=0; i<200; i++)); do
    [[ -s $CA_CERT_PATH ]] && break
    kill -0 "$proxy"
    sleep 0.1
done
test -s "$CA_CERT_PATH"
rm -f /var/run/wordpress-fpm.sock
# Keep FPM on the supervisor's stderr even when it is not a terminal.
/usr/sbin/php-fpm8.4 -F -O -y /opt/app/runtime/php-fpm.conf &
fpm=$!
for ((i=0; i<200; i++)); do
    [[ -S /var/run/wordpress-fpm.sock ]] && break
    kill -0 "$fpm"
    sleep 0.1
done
test -S /var/run/wordpress-fpm.sock
LD_PRELOAD=/opt/app/build/nginx-file-writes.so /usr/sbin/nginx -c /opt/app/runtime/nginx.conf -g 'daemon off;' &
/bin/bash publishing/publication-worker.sh &
wait -n
exit 1
