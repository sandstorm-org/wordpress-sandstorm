#!/bin/bash
set -euo pipefail
cd /opt/app
# Lima maps the project owner's primary group on the shared mount. spktool starts
# builds with sandstorm as the effective group, which virtiofs cannot map.
primary_group=$(id -gn "$(id -un)")
if [[ $(id -gn) != "$primary_group" ]]; then
    exec sg "$primary_group" -c /opt/app/.sandstorm/build.sh
fi
mkdir -p build .sandstorm/caches
exec 9>.sandstorm/caches/build.lock
flock 9
fetch() {
    local url=$1 name=$2 hash=$3 target=.sandstorm/caches/$2
    if [[ ! -f $target ]]; then
        curl -fsSL --retry 3 "$url" -o "$target.part"
        echo "$hash  $target.part" | sha256sum -c
        mv "$target.part" "$target"
    else
        echo "$hash  $target" | sha256sum -c
    fi
}
fetch https://wordpress.org/wordpress-7.1.5.tar.gz wordpress-7.1.5.tar.gz 053857d980eaee8702c617c685948becb9be2523ba0dcbc98e4dbb2300367c79
fetch https://downloads.wordpress.org/plugin/sqlite-database-integration.3.1.0.zip sqlite-3.1.0.zip e260e3ada78676f1c0f4e09eb9ebcb9ecce4d4b85f0c6e5a70fb9a93f5b9847f
fetch https://codeload.github.com/sandstorm-org/powerbox-http-proxy/tar.gz/3ee79df4599016d4f4f4904f5a508780d1ab6498 powerbox-http-proxy.tar.gz 7c58389f0781adcd1a618b29d02b032595e0a0bd2c473052438a4010046c67fe

stage=$(mktemp -d build/wordpress.XXXXXX)
trap 'rm -rf "$stage"' EXIT
tar xzf .sandstorm/caches/wordpress-7.1.5.tar.gz -C "$stage" --strip-components=1
patch -d "$stage" -p1 < .sandstorm/patches/sandstorm-session-ui.patch
patch -d "$stage" -p1 < .sandstorm/patches/package-downloads.patch
python3 .sandstorm/patches/bridge-headers.py "$stage"
python3 .sandstorm/patches/public-site-links.py "$stage"
unzip -q .sandstorm/caches/sqlite-3.1.0.zip -d "$stage"
# The public snapshot cannot accept comments for Akismet to moderate.
rm -rf "$stage/wp-content/plugins/akismet"
mv "$stage/wp-content" "$stage/default-content"
mkdir "$stage/wp-content"
for dir in plugins themes uploads languages upgrade upgrade-temp-backup; do
    ln -s "/var/wordpress/wp-content/$dir" "$stage/wp-content/$dir"
done
ln -s /opt/app/wordpress/mu-plugins "$stage/wp-content/mu-plugins"
ln -s /opt/app/wordpress/wp-config.php "$stage/wp-config.php"
ln -s /opt/app/wordpress/db.php "$stage/wp-content/db.php"
mkdir -p build/proxy-source
tar xzf .sandstorm/caches/powerbox-http-proxy.tar.gz -C build/proxy-source --strip-components=1
(cd build/proxy-source && go build -trimpath -o ../powerbox-http-proxy .)
gcc -O2 -Wall -Wextra -Werror -fPIC -shared .sandstorm/nginx-file-writes.c -o build/nginx-file-writes.so
cp runtime/browser/powerbox.js runtime/browser/grain-path.js runtime/browser/grain-route.html "$stage/"
rm -rf build/wordpress
mv "$stage" build/wordpress
python3 .sandstorm/runtime-files.py
