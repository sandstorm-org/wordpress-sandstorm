#!/bin/bash
set -euo pipefail
exec 9>/var/wordpress/publish.lock
if [[ ${2:-} == --queued ]]; then
    flock 9
    [[ -f /var/www/.sandstorm-published || -f /var/publication-previous/.sandstorm-published ]] || exit 0
elif ! flock -n 9; then
    echo 'A public site rebuild is already running.' >&2
    exit 1
fi
stage=$(mktemp -d /var/publication.XXXXXX)
work=$(mktemp -d /tmp/publication.XXXXXX)
status=/var/wordpress/publication-status
finish() {
    code=$?
    if ((code)); then
        { echo "Public site regeneration failed. The previous snapshot is still in use, if one exists."
          if [[ -s $work/detail ]]; then cat "$work/detail"; fi; } > "$status.tmp"
        mv -T "$status.tmp" "$status"
    fi
    rm -rf "$stage" "$work"
}
trap finish EXIT
origin=http://127.0.0.1:10000
echo 'Starting public site rebuild.'
php8.4 /opt/app/publishing/export-manifest.php "$work/seeds" "$work/expected" 2>"$work/detail" || { cat "$work/detail" >&2; exit 1; }
[[ -s $work/seeds && -s $work/expected ]]
result=0
LC_ALL=C wget --header="X-WordPress-Snapshot: 1" --no-verbose --no-proxy --mirror --page-requisites --adjust-extension --trust-server-names \
    --accept-regex='^http://127[.]0[.]0[.]1:10000/' --no-host-directories --directory-prefix="$stage" --execute robots=off \
    --reject-regex='/wp-admin|/wp-login|/wp-json|/xmlrpc|[?](rest_route|replytocom|p|s)=' --input-file="$work/seeds" 2>"$work/downloads" || result=$?
cat "$work/downloads" >&2
if ((result == 8)); then
    php8.4 /opt/app/publishing/check-downloads.php "$work/downloads" >"$work/warnings" 2>"$work/detail" || { cat "$work/detail" >&2; exit 1; }
elif ((result)); then
    echo "Download failed (wget exit $result). See the grain log." > "$work/detail"
    exit 1
fi
if [[ ! -s $stage/index.html ]]; then
    echo 'The site homepage could not be exported.' >&2
    exit 1
fi
# Resolve the current selection under the publication lock, including for older queued requests.
custom_url=$(sqlite3 -readonly /var/wordpress/site.sqlite "SELECT option_value FROM wp_options WHERE option_name='sandstorm_custom_public_url'")
php8.4 /opt/app/publishing/static-files.php "$stage" "$origin" "${custom_url:-${1:?Missing public address}}" "$work/expected" 2>"$work/detail" || { cat "$work/detail" >&2; exit 1; }
: > "$stage/.sandstorm-published"
# Prefer an atomic exchange. Some grain filesystems only support ordinary renames.
source /opt/app/publishing/publication-storage.sh
recover_publication
if ! mv -T --exchange --no-copy "$stage" /var/www; then
    echo 'Using two directory renames to replace the public snapshot.'
    mv -T --no-copy /var/www "$previous_publication"
    if ! mv -T --no-copy "$stage" /var/www; then
        recover_publication
        echo 'Could not install the new public snapshot.' >&2
        exit 1
    fi
    rm -rf "$previous_publication"
fi
if [[ -s $work/warnings ]]; then
    { echo "Public site regenerated with warnings."; cat "$work/warnings"; } > "$status.tmp"
    mv -T "$status.tmp" "$status"
else
    rm -f "$status"
fi
echo 'Public site rebuild complete.'
