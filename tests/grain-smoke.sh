#!/bin/bash
# Run inside the Debian build VM. Optional second argument is a legacy grain's /var directory.
set -euo pipefail
if [[ $EUID != 0 || $# -lt 1 || $# -gt 3 || ( $# -eq 3 && $3 != --broken-legacy-theme ) ]]; then
    echo "Usage: sudo $0 package.spk [legacy-var-directory [--broken-legacy-theme]]" >&2
    exit 2
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
spk unpack "$1" "$work/root"
if [[ $# -ge 2 ]]; then
    test -s "$2/wordpress/wp-content/database/.ht.sqlite"
    cp -a "$2/." "$work/root/var/"
fi
if [[ ${3:-} == --broken-legacy-theme ]]; then
    var=$work/root/var
    theme=$var/wordpress/wp-content/themes/incompatible-fixture
    mkdir -p "$theme" "$var/www"
    echo '/* Theme Name: Incompatible fixture */' > "$theme/style.css"
    echo '<?php throw new Error("Incompatible legacy theme");' > "$theme/functions.php"
    echo '<?php echo "Legacy homepage";' > "$theme/index.php"
    sqlite3 "$var/wordpress/wp-content/database/.ht.sqlite" "UPDATE wp_options SET option_value='incompatible-fixture' WHERE option_name IN ('stylesheet','template')"
    cat > "$var/www/index.html" <<'PLACEHOLDER'
<html><body>
<p>This WordPress site has been set up successfully, but no content has
been published. Go click the "Rebuild Public Site" button! </p>
</body></html>
PLACEHOLDER
fi
chown -R 1000:1000 "$work/root/var"
chmod 1777 "$work/root/tmp"
# All mounts, listeners and background children disappear when this namespace exits.
unshare --mount --net --pid --fork --kill-child bash -eu -o pipefail -s "$work" <<'SMOKE'
work=$1
root=$work/root
trap 'rc=$?; if ((rc)); then tail -n 24 "$work/grain.log" >&2; cat "$root/var/wordpress/publication-status" >&2 2>/dev/null || true; fi' EXIT
mount --make-rprivate /
mount --bind /dev "$root/dev"
ip link set lo up
legacy=$root/var/wordpress/wp-content/database/.ht.sqlite
if [[ -e $legacy ]]; then
    original=$(sha256sum "$legacy")
fi
# WordPress can briefly hold the database lock while these test queries run.
sqlite=(sqlite3 -cmd '.timeout 5000')
run=(chroot --userspec=1000:1000 "$root")
HTTP_PROXY=http://127.0.0.1:4010 NO_PROXY= "${run[@]}" /bin/bash /opt/app/.sandstorm/launcher.sh > "$work/grain.log" 2>&1 &
pid=$!
origin=http://127.0.0.1:10000
for ((i=0; i<300; i++)); do
    if ! kill -0 "$pid"; then cat "$work/grain.log"; exit 1; fi
    [[ -f "$root/var/wordpress/package-version" ]] && curl -fs "$origin/" -o "$work/home" && break
    sleep 0.1
done
test -s "$work/home"
asset=/wp-includes/js/dist/editor.min.js
curl -fsS -H 'Accept-Encoding: gzip' "$origin$asset" | cmp - "$root/opt/app/build/wordpress$asset"
grep -E 'nginx asset .* /wp-includes/js/dist/editor\.min\.js status=200 body_bytes=[1-9][0-9]* encoding=- request_seconds=[0-9]+\.[0-9]{3}$' "$work/grain.log"
test ! -e "$root/opt/app/build/wordpress/default-content/plugins/akismet"
if [[ ! -e $legacy ]]; then
    test ! -e "$root/var/wordpress/wp-content/plugins/akismet"
fi
if [[ -e $legacy ]]; then
    [[ $(sha256sum "$legacy") == "$original" ]]
    missing=$("${sqlite[@]}" "$root/var/wordpress/site.sqlite" "ATTACH '$legacy' AS old;
        SELECT count(*) FROM (SELECT ID, post_author, post_content FROM old.wp_posts
        EXCEPT SELECT ID, post_author, post_content FROM main.wp_posts);")
    [[ $missing == 0 ]]
fi
if [[ -f $root/var/wordpress/wp-content/themes/incompatible-fixture/functions.php ]]; then
    grep -Fq 'Legacy theme failed its homepage check' "$work/grain.log"
    [[ $("${sqlite[@]}" "$root/var/wordpress/site.sqlite" "SELECT option_value FROM wp_options WHERE option_name='stylesheet'") == sandstorm-recovery-* ]]
    [[ $("${sqlite[@]}" "$root/var/wordpress/site.sqlite" "SELECT option_value FROM wp_options WHERE option_name='sandstorm_legacy_theme'") == *incompatible-fixture* ]]
    test ! -e "$root/var/www/.sandstorm-published"
fi
identity=(-H 'X-Sandstorm-User-Id: 1234567890abcdef1234567890abcdef' -H 'X-Sandstorm-Username: Test')
# Observe requests that the production filters would pass to the proxy, without using the network.
cat > "$root/opt/app/wordpress/mu-plugins/observe-directory.php" <<'PHP'
<?php
if (isset($_GET['test_locale'])) {
    add_filter('pre_determine_locale', static fn() => $_GET['test_locale']);
}
add_filter('pre_http_request', function ($response, $args, $url) {
    if ($response !== false || wp_parse_url($url, PHP_URL_HOST) !== 'api.wordpress.org') {
        return $response;
    }
    $path = wp_parse_url($url, PHP_URL_PATH);
    file_put_contents('/tmp/directory-requests', $path . PHP_EOL, FILE_APPEND);
    $body = ['info' => ['page' => 1, 'pages' => 0, 'results' => 0], 'plugins' => [], 'themes' => [], 'translations' => [], 'no_update' => []];
    if (str_contains($url, 'action=plugin_information')) {
        $body = ['name' => 'Smoke Plugin', 'slug' => 'smoke-plugin', 'version' => '1.0',
            'download_link' => 'https://downloads.wordpress.org/plugin/smoke-plugin.1.0.zip'];
    }
    return ['response' => ['code' => 200, 'message' => 'OK'], 'body' => wp_json_encode($body), 'headers' => []];
}, PHP_INT_MAX, 3);
PHP
admin=("${identity[@]}" -H 'X-Sandstorm-Permissions: admin')
for locale in de_DE fr_FR fi; do
    case "$locale" in
        de_DE) button='Öffentliche Website aktualisieren' ;;
        fr_FR) button='Actualiser le site public' ;;
        fi) button='Rakenna julkinen sivusto' ;;
    esac
    curl -fsS "${admin[@]}" "$origin/wp-admin/index.php?test_locale=$locale" > "$work/locale-dashboard"
    grep -Fq "value=\"$button\"" "$work/locale-dashboard"
done
for screen in index plugins themes profile options-general update-core post-new plugin-install theme-install; do
    curl -fsS "${admin[@]}" "$origin/wp-admin/$screen.php" > "$work/$screen"
done
grep -Fq '/load-scripts.php?' "$work/post-new"
grep -Fq '/load-styles.php?' "$work/post-new"
for type in plugin theme; do
    grep -q "Browse WordPress.org ${type}s" "$work/$type-install"
    grep -Fq "name=\"${type}zip\"" "$work/$type-install"
done
requests="$root/tmp/directory-requests"
test ! -s "$requests"
curl -fsS "${admin[@]}" "$origin/wp-admin/plugin-install.php?tab=search&s=calendar" -o /dev/null
grep -Fxq '/plugins/info/1.2/' "$requests"
curl -fsS "${admin[@]}" -d 'action=query-themes&request%5Bsearch%5D=calendar' "$origin/wp-admin/admin-ajax.php" -o /dev/null
grep -Fxq '/themes/info/1.2/' "$requests"
# Exercise WordPress's AJAX installer, TLS and the packaged Powerbox proxy.
# Stand in for the Sandstorm bridge after a download-origin grant.
"${sqlite[@]}" "$root/var/powerboxproxy.sqlite" "INSERT INTO powerbox_proxy_tokens VALUES ('https://downloads.wordpress.org','fixture-grant')"
python3 - "$work/bridge-ready" <<'GATEWAY' &
import sys
from pathlib import Path
from http.server import BaseHTTPRequestHandler, HTTPServer
from io import BytesIO
from zipfile import ZipFile
data = BytesIO()
with ZipFile(data, 'w') as package:
    package.writestr('smoke-plugin/smoke-plugin.php', '<?php\n/* Plugin Name: Smoke Plugin\nVersion: 1.0\n*/')
class Bridge(BaseHTTPRequestHandler):
    def do_GET(self):
        if (self.path != 'http://downloads.wordpress.org/plugin/smoke-plugin.1.0.zip'
                or self.headers.get('Authorization') != 'Bearer fixture-grant'):
            self.send_error(403)
            return
        self.send_response(200)
        self.send_header('Content-Length', str(len(data.getvalue())))
        self.end_headers()
        self.wfile.write(data.getvalue())
with HTTPServer(('127.0.0.1', 4010), Bridge) as server:
    Path(sys.argv[1]).touch()
    server.handle_request()
GATEWAY
bridge_pid=$!
while [[ ! -e $work/bridge-ready ]]; do
    kill -0 "$bridge_pid" || exit 1
    sleep 0.05
done
updates_nonce=$(python3 -c 'import re,sys; print(re.search(r"\"ajax_nonce\"\s*:\s*\"([^\"]+)\"",open(sys.argv[1]).read())[1])' "$work/plugins")
curl -fsS "${admin[@]}" -d action=install-plugin -d slug=smoke-plugin -d "_ajax_nonce=$updates_nonce" \
    "$origin/wp-admin/admin-ajax.php" > "$work/install-result"
python3 -c 'import json,sys; res=json.load(open(sys.argv[1])); assert res["success"], res' "$work/install-result"
test -s "$root/var/wordpress/wp-content/plugins/smoke-plugin/smoke-plugin.php"
curl -fsS "${admin[@]}" "$origin/wp-admin/update-core.php?force-check=1" -o /dev/null
grep -Fxq '/themes/update-check/1.1/' "$requests"
curl -fsS "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' "$origin/wp-admin/post-new.php" > "$work/editor"
nonce=$(python3 - "$work/editor" <<'PY'
import re
import sys
from pathlib import Path
editor = Path(sys.argv[1]).read_text()
assert 'wp-block-editor' in editor
print(re.search(r'createNonceMiddleware\(\s*"([^"]+)"', editor)[1])
PY
)
endpoint="$origin/?rest_route=/wp/v2/posts"
request=("${identity[@]}" -H "X-Sandstorm-App-WP-Nonce: $nonce")
# Save links and media through an editor origin different from the publisher's.
# Larger than nginx's client-body buffer, with enough pixels for a WP thumbnail.
python3 - "$work/image.png" <<'IMAGE'
import random, struct, sys, zlib
from pathlib import Path
def chunk(kind, data):
    return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
rng = random.Random(1)
rows = b''.join(b'\0' + rng.randbytes(640 * 3) for _ in range(480))
Path(sys.argv[1]).write_bytes(b'\x89PNG\r\n\x1a\n'
    + chunk(b'IHDR', struct.pack('>IIBBBBB', 640, 480, 8, 2, 0, 0, 0))
    + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))
IMAGE
media_endpoint="$origin/wp-json/wp/v2/media?_embed=wp%3Afeaturedmedia&_locale=user"
if [[ -z $("${sqlite[@]}" "$root/var/wordpress/site.sqlite" "SELECT option_value FROM wp_options WHERE option_name='permalink_structure'") ]]; then
    media_endpoint="$origin/?rest_route=/wp/v2/media&_embed=wp%3Afeaturedmedia&_locale=user"
fi
for transfer in length chunked; do
    headers=()
    if [[ $transfer == chunked ]]; then headers=(-H 'Transfer-Encoding: chunked'); fi
    code=$(curl -sS -o "$work/media" -w '%{http_code}' "${request[@]}" "${headers[@]}" -H 'X-Sandstorm-Permissions: admin' \
        -F "file=@$work/image.png;filename=snapshot-$transfer.png;type=image/png" "$media_endpoint")
    if [[ $code != 201 ]]; then
        echo "Media upload using $transfer returned HTTP $code" >&2
        cat "$work/media" "$work/grain.log" >&2
        exit 1
    fi
    media_path=$(python3 - "$work/media" <<'MEDIA'
import json, sys
from urllib.parse import urlsplit
media = json.load(open(sys.argv[1]))
assert media['mime_type'] == 'image/png' and 'thumbnail' in media['media_details']['sizes']
print(urlsplit(media['source_url']).path)
MEDIA
)
    curl -fsS "$origin$media_path" -o "$work/downloaded.png"
    cmp "$work/image.png" "$work/downloaded.png"
done
target_id=$("${sqlite[@]}" "$root/var/wordpress/site.sqlite" "SELECT ID FROM wp_posts WHERE post_type='post' AND post_status='publish' ORDER BY ID LIMIT 1;")
python3 - "$target_id" "$media_path" > "$work/post-input" <<'POST'
import json, sys
base = 'https://previous-editor.example.test'
html = f'''<!-- wp:loginout /--><p><a href="{base}/?p={sys.argv[1]}#read">Earlier post</a>
<a href="https://previous-editor.example.test.external.invalid/">External page</a>
<img src="{base}{sys.argv[2]}" alt="Upload"></p>'''
print(json.dumps(dict(title='Sandstorm package test', content=html, status='publish')))
POST
curl -fsS "${request[@]}" -H 'X-Sandstorm-Base-Path: https://previous-editor.example.test' \
    -H 'X-Sandstorm-Permissions: admin' -H 'Content-Type: application/json' \
    --data-binary "@$work/post-input" "$endpoint" > "$work/post"
python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))["status"] == "publish"' "$work/post"
denied=$(curl -sS -o /dev/null -w '%{http_code}' "${request[@]}" -H 'X-Sandstorm-Permissions: subscriber' \
    -d title=Denied "$endpoint")
[[ $denied == 403 ]]
# Supply the bridge session's public-ID response in the standalone chroot.
helper="$root/opt/app/.sandstorm/utils/get-public-id"
mv "$helper" "$helper.real"
cat > "$helper" <<'HELPER'
#!/bin/sh
[ "$1" = --json ] && [ "$2" = smoke-session ] || exit 1
echo '{"autoUrl":"https://published.example.test","publicId":"test","isDemoUser":false}'
HELPER
chmod +x "$helper"
identity+=(-H 'X-Sandstorm-Session-Id: smoke-session')
curl -fsS "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' "$origin/wp-admin/post-new.php" > "$work/editor"
grep -Fq 'window.sandstormPublicSiteUrl = "https:\/\/published.example.test"' "$work/editor"
curl -fsS "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' "$origin/wp-admin/index.php" > "$work/dashboard"
landing=$(curl -fsSL "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' -o "$work/landing" -w '%{url_effective}' "$origin/")
[[ $landing == "$origin/wp-admin/" ]]
grep -Fq 'id="dashboard-widgets"' "$work/landing"
curl -fsS "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' "$origin/?s=WordPress" > "$work/front"
for page in front dashboard editor; do
    grep -q '/grain-path.js' "$work/$page"
done
curl -fsS "$origin/grain-path.js" | grep -q 'setPath'
curl -fsS "$origin/_sandstorm/route/L3dwLWFkbWluLw" | grep -q '/grain-path.js?v=2'
post_id=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' "$work/post")
curl -fsSL "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' "$origin/?p=$post_id" > "$work/single"
curl -fsS "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' "$origin/wp-admin/profile.php" > "$work/profile"
if grep -Eiq 'name="pass1"|id="generate-reset-link"|you can change your password' "$work/profile"; then
    echo 'Found local password controls in the profile' >&2
    exit 1
fi
if grep -Eiq 'action=logout|id="wp-admin-bar-logout"|Log Out Everywhere|wp-block-loginout' "$work"/{dashboard,front,single,profile}; then
    echo 'Found a WordPress session control in the grain' >&2
    exit 1
fi
publish_nonce=$(python3 - "$work/dashboard" "$work/front" <<'PYTHON'
import re
import sys
from pathlib import Path
dashboard = Path(sys.argv[1]).read_text()
from html.parser import HTMLParser
class Widgets(HTMLParser):
    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == 'div' and 'meta-box-sortables' in attrs.get('class', '').split():
            self.column = attrs['id']
        if tag == 'div' and 'postbox' in attrs.get('class', '').split():
            self.box = attrs['id']
            self.columns.setdefault(self.column, []).append(self.box)
        if tag == 'input' and attrs.get('name') == 'action' and attrs.get('value') in ('generate_static', 'sandstorm_save_domain'):
            self.forms[attrs['value']] = self.box
widgets = Widgets()
widgets.columns, widgets.forms = {}, {}
widgets.feed(dashboard)
assert all('dashboard_site_health' not in boxes for boxes in widgets.columns.values())
assert widgets.columns['side-sortables'][:2] == ['sandstorm-publish', 'sandstorm-domain']
assert widgets.forms == {'generate_static': 'sandstorm-publish', 'sandstorm_save_domain': 'sandstorm-domain'}
assert 'value="Regenerate public site"' in dashboard
class Links(HTMLParser):
    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == 'li':
            self.node = attrs.get('id')
        elif tag == 'a' and getattr(self, 'node', None) in ('wp-admin-bar-view-site', 'wp-admin-bar-site-name'):
            if self.node == 'wp-admin-bar-site-name' and self.front:
                assert attrs['href'].rstrip('/').endswith('/wp-admin')
            else:
                assert attrs['href'] == 'https://published.example.test' and attrs['target'] == '_blank'
            self.check_title = self.node == 'wp-admin-bar-view-site'
            self.found.add(self.node)
            self.node = None
    def handle_data(self, data):
        if getattr(self, 'check_title', False):
            assert data == 'View public site'
            self.check_title = False
links = Links()
for links.front, html in [(False, dashboard), (True, Path(sys.argv[2]).read_text())]:
    links.found = set()
    links.feed(html)
    assert len(links.found) == 2
form = dashboard.split('value="generate_static"', 1)[1].split('</form>', 1)[0]
print(re.search(r'name="_wpnonce" value="([^"]+)"', form)[1])
PYTHON
)
post_api="$origin/?rest_route=/wp/v2/posts/$post_id"
read_editor_post() {
    curl -fsS "${identity[@]}" -H "X-Sandstorm-App-WP-Nonce: $nonce" -H 'X-Sandstorm-Permissions: admin' "$post_api&context=edit"
}
read_editor_post > "$work/before-export"
python3 - "$work/before-export" <<'PYVIEW'
import json, sys
post = json.load(open(sys.argv[1]))
view = post['sandstorm_view']
assert view['label'] == 'Preview' and not view['published'] and view['url'] == view['preview']
assert 'published.example.test' not in post['link']
PYVIEW
if [[ -f $root/var/wordpress/wp-content/themes/incompatible-fixture/functions.php ]]; then
    curl -fsS "${identity[@]}" -H "X-Sandstorm-App-WP-Nonce: $nonce" -H 'X-Sandstorm-Permissions: admin' \
        --data-urlencode 'title=Sandstorm package test' "$post_api" -o /dev/null
    test ! -e "$root/var/wordpress/publish-pending"
    test ! -e "$root/var/wordpress/publish-active"
    grep -Fq 'Go click the "Rebuild Public Site" button!' "$root/var/www/index.html"
fi
# Reproduce the filesystem behavior reported on Yertle in the unpacked test package.
mv "$root/usr/bin/mv" "$root/usr/bin/mv-original"
cat > "$root/usr/bin/mv" <<'MV'
#!/bin/sh
for arg do
    if [ "$arg" = --exchange ]; then
        echo 'Directory exchange: Operation not supported' >&2
        exit 1
    fi
done
if [ -e /tmp/fail-promotion ]; then
    case "$3:$4" in
        /var/publication.*:/var/www)
            echo 'Simulated promotion failure' >&2
            exit 1
            ;;
    esac
fi
exec /usr/bin/mv-original "$@"
MV
chmod +x "$root/usr/bin/mv"
code=$(curl -sS -o "$work/result" -D "$work/headers" -w '%{http_code}' "${identity[@]}" \
    -H 'X-Sandstorm-Permissions: admin' -d action=generate_static -d "_wpnonce=$publish_nonce" "$origin/wp-admin/admin-post.php")
if [[ $code != 302 ]]; then
    cat "$work/result" "$work/grain.log" >&2
    exit 1
fi
grep -q 'Sandstorm package test' "$root/var/www/index.html"
grep -qi '^Location: .*sandstorm-rebuilt=1' "$work/headers"
cmp "$work/image.png" "$root/var/www$media_path"
python3 - "$root/var/www" <<'CHECK'
import sys
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlparse
site = Path(sys.argv[1])
public = 'https://published.example.test'
feed = ET.parse(site / 'feed/index.html')
assert feed.findtext('channel/link').rstrip('/') == public
post = next(item for item in feed.findall('channel/item') if item.findtext('title') == 'Sandstorm package test')
url = post.findtext('link')
assert url.startswith(public + '/')
html = (site / urlparse(url).path.strip('/') / 'index.html').read_text()
class Links(HTMLParser):
    def handle_starttag(self, tag, attrs):
        if tag == 'a':
            self.urls.append(dict(attrs).get('href', ''))
links = Links()
links.urls = []
links.feed(html)
assert 'https://previous-editor.example.test.external.invalid/' in links.urls
assert 'https://previous-editor.example.test/' not in html
target = next(url for url in links.urls if url.endswith('#read'))
assert target.startswith('/') and '?' not in target, target
assert (site / urlparse(target).path.strip('/') / 'index.html').is_file(), target
CHECK
if grep -q '/grain-path.js' "$root/var/www/index.html" || [[ -e $root/var/www/grain-path.js ]]; then
    echo 'Grain navigation script was included in the public snapshot' >&2
    exit 1
fi
# Existing installations can recover the same URLs from WordPress body classes.
cp -a "$root/var/www" "$root/tmp/pre-index-snapshot"
rm "$root/tmp/pre-index-snapshot/.sandstorm-posts.json" "$root/tmp/pre-index-snapshot/.sandstorm-published"
"${run[@]}" php8.4 /opt/app/publishing/snapshot-posts.php /tmp/pre-index-snapshot --migrate
test -f "$root/tmp/pre-index-snapshot/.sandstorm-published"
python3 - "$post_id" "$root/var/www/.sandstorm-posts.json" "$root/tmp/pre-index-snapshot/.sandstorm-posts.json" <<'PYINDEX'
import json, sys
current, recovered = [json.load(open(path)) for path in sys.argv[2:]]
assert current[sys.argv[1]] == recovered[sys.argv[1]]
PYINDEX
# Autosaving a revision of a public post must not queue its draft content.
curl -fsS "${identity[@]}" -H "X-Sandstorm-App-WP-Nonce: $nonce" -H 'X-Sandstorm-Permissions: admin' \
    --data-urlencode 'title=Uncommitted autosave' "$post_api/autosaves" > "$work/autosave"
test ! -e "$root/var/wordpress/publish-pending"
test ! -e "$root/var/wordpress/publish-active"
previous=$(sha256sum "$root/var/www/index.html")
read_editor_post > "$work/after-export"
python3 - "$work/after-export" <<'PYVIEW'
import json, sys
post = json.load(open(sys.argv[1]))
view = post['sandstorm_view']
assert view['label'] == 'View published post' and view['published'], view
assert post['link'] == view['url'] and post['link'].startswith('https://published.example.test/')
assert view['preview'].startswith('http://127.0.0.1:10000/') and 'preview=true' in view['preview']
PYVIEW
touch "$root/tmp/fail-promotion"
code=$(curl -sS -o "$work/result" -w '%{http_code}' "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' \
    -d action=generate_static -d "_wpnonce=$publish_nonce" "$origin/wp-admin/admin-post.php")
[[ $code == 500 ]]
grep -q 'Simulated promotion failure' "$work/result"
[[ $(sha256sum "$root/var/www/index.html") == "$previous" ]]
read_editor_post > "$work/after-failure"
python3 - "$work/after-export" "$work/after-failure" <<'PYINDEX'
import json, sys
before, after = [json.load(open(path)) for path in sys.argv[1:]]
assert before['link'] == after['link']
PYINDEX
test ! -e "$root/var/publication-previous"
rm "$root/tmp/fail-promotion"
exec 9>"$root/var/wordpress/publish.lock"
flock 9
code=$(curl -sS -o "$work/result" -w '%{http_code}' "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' \
    -d action=generate_static -d "_wpnonce=$publish_nonce" "$origin/wp-admin/admin-post.php")
[[ $code == 500 ]]
grep -q 'already running' "$work/result"
[[ $(sha256sum "$root/var/www/index.html") == "$previous" ]]
grep -q 'ready to handle connections' "$work/grain.log"
grep -q 'Directory exchange: Operation not supported' "$work/grain.log"
grep -q 'Public site rebuild complete' "$work/grain.log"
grep -q 'already running' "$work/grain.log"
curl -fsS "${identity[@]}" -H "X-Sandstorm-App-WP-Nonce: $nonce" -H 'X-Sandstorm-Permissions: admin' \
    -d slug=renamed-after-export --data-urlencode "title=Automatically refreshed post" "$post_api" > "$work/renamed"
python3 - "$work/after-export" "$work/renamed" <<'PYVIEW'
import json, sys
old, new = [json.load(open(path)) for path in sys.argv[1:]]
assert new['slug'] == 'renamed-after-export' and new['link'] == old['link']
PYVIEW
preview=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["sandstorm_view"]["preview"])' "$work/after-export")
curl -fsSL "${admin[@]}" "$preview" -o "$work/private-preview"
grep -q "postid-$post_id" "$work/private-preview"
[[ -s $root/var/wordpress/publish-pending || -s $root/var/wordpress/publish-active ]]
flock -u 9
# The editor returned while publication was locked. The worker must publish the
# committed content and feed without a manual rebuild request.
for ((i=0; i<300; i++)); do
    if grep -Fq 'Automatically refreshed post' "$root/var/www/feed/index.html" 2>/dev/null && [[ ! -e $root/var/wordpress/publish-active ]]; then
        break
    fi
    sleep 0.1
done
grep -Fq 'Automatically refreshed post' "$root/var/www/feed/index.html"
grep -Fq 'Automatically refreshed post' "$root/var/www/index.html"
read_editor_post > "$work/automatically-published"
python3 - "$work/automatically-published" "$root/var/www" <<'PYREFRESH'
import json, sys
from pathlib import Path
from urllib.parse import urlparse
post = json.load(open(sys.argv[1]))
url = urlparse(post['link'])
assert url.hostname == 'published.example.test'
assert 'Automatically refreshed post' in (Path(sys.argv[2]) / url.path.strip('/') / 'index.html').read_text()
PYREFRESH
# Exercise export-only routing even when no legacy fixture is supplied.
"${sqlite[@]}" "$root/var/wordpress/site.sqlite" "UPDATE wp_options SET option_value='' WHERE option_name='permalink_structure';"
curl -fsS "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' -d action=generate_static -d "_wpnonce=$publish_nonce" "$origin/wp-admin/admin-post.php" -o /dev/null
grep -Fq "postid-$post_id" "$root/var/www/$post_id/index.html"
read_editor_post | python3 -c 'import json,sys; p=json.load(sys.stdin); assert p["link"] == "https://published.example.test/%s/" % p["id"]'
grep -Fq "https://published.example.test/$post_id/" "$root/var/www/feed/index.html"
[[ -z $("${sqlite[@]}" "$root/var/wordpress/site.sqlite" "SELECT option_value FROM wp_options WHERE option_name='permalink_structure'") ]]
# Save through the dashboard form and exercise both public origins.
domain_nonce=$(sed -n 's/.*name="sandstorm_domain_nonce" value="\([^"]*\)".*/\1/p' "$work/dashboard")
test -n "$domain_nonce"
save_domain() {
    curl -sS -o "$work/domain-result" -w '%{http_code}' "${identity[@]}" -H "X-Sandstorm-Permissions: $1" \
        -d action=sandstorm_save_domain -d "sandstorm_domain_nonce=$domain_nonce" \
        -d "domain_mode=$2" --data-urlencode "domain_name=$3" "$origin/wp-admin/admin-post.php"
}
check_domain() {
    local host=$1
    curl -fsS "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' "$origin/wp-admin/index.php" > "$work/domain-dashboard"
    grep -Fq "href=\"https://$host\"" "$work/domain-dashboard"
    curl -fsS "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' -D "$work/domain-redirect" -o /dev/null \
        "$origin/wp-admin/admin-post.php?action=sandstorm_visit_site"
    grep -Fiq "Location: https://$host" "$work/domain-redirect"
    read_editor_post | python3 -c 'import sys,json; p=json.load(sys.stdin); assert p["link"] == p["sandstorm_view"]["url"] == "https://%s/%s/" % (sys.argv[1], p["id"]); assert "127.0.0.1" in p["sandstorm_view"]["preview"]' "$host"
    for ((i=0; i<150; i++)); do
        if grep -Fq "https://$host/$post_id/" "$root/var/www/feed/index.html"; then return; fi
        sleep 0.1
    done
    return 1
}
[[ $(save_domain editor custom blog.example.test) == 403 ]]
[[ $(save_domain admin custom https://blog.example.test/path) == 400 ]]
[[ $(save_domain admin custom Blog.Example.Test.) == 302 ]]
check_domain blog.example.test
grep -Fq 'sandstorm-www.<span data-domain>blog.example.test</span>' "$work/domain-dashboard"
grep -Fq '<code>published.example.test</code>' "$work/domain-dashboard"
grep -Fq '<code>test</code>' "$work/domain-dashboard"
[[ $(save_domain admin default '') == 302 ]]
check_domain published.example.test
curl -fsS "${request[@]}" -H 'X-Sandstorm-Permissions: admin' -d status=publish \
    --data-urlencode 'title=New post triggers generation' "$endpoint" > "$work/new-post"
wait_for_snapshot_text() {
    for ((i=0; i<200; i++)); do
        if [[ -f $root/var/www/$1 ]] && grep -Fq "$2" "$root/var/www/$1" && [[ ! -e $root/var/wordpress/publish-active && ! -e $root/var/wordpress/publish-pending ]]; then
            return
        fi
        sleep 0.1
    done
    echo "Snapshot missing $2 in $1" >&2
    return 1
}
wait_for_snapshot_text feed/index.html 'New post triggers generation'
# Use the normal theme activation link from the themes dashboard.
curl -fsS "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' "$origin/wp-admin/themes.php" > "$work/themes"
activate=$(python3 - "$work/themes" <<'PYTHEME'
import html, json, re, sys
page = open(sys.argv[1]).read()
urls = [html.unescape(json.loads(s)) for s in re.findall(r'"activate":(".*?")', page)]
print(next(url for url in urls if 'stylesheet=twentytwentyfour&' in url))
PYTHEME
)
curl -fsS "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' "$activate" -o /dev/null
wait_for_snapshot_text index.html 'wp-theme-twentytwentyfour'
curl -fsS "${request[@]}" -H 'X-Sandstorm-Permissions: admin' \
    "$origin/?rest_route=/wp/v2/themes&status=active&context=edit" > "$work/active-theme"
styles_url=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[0]["_links"]["wp:user-global-styles"][0]["href"])' "$work/active-theme")
curl -fsS "${request[@]}" -H 'X-Sandstorm-Permissions: admin' -H 'Content-Type: application/json' \
    -d '{"styles":{"color":{"background":"#123abc"}}}' "$styles_url" -o /dev/null
wait_for_snapshot_text index.html '#123abc'
curl -fsS "${request[@]}" -H 'X-Sandstorm-Permissions: admin' -H 'Content-Type: application/json' \
    -d '{"slug":"front-page","content":"<!-- wp:paragraph --><p>Saved theme template</p><!-- /wp:paragraph -->"}' \
    "$origin/?rest_route=/wp/v2/templates" -o /dev/null
wait_for_snapshot_text index.html 'Saved theme template'
flock 9
"${run[@]}" php8.4 -r 'require "/opt/app/build/wordpress/wp-load.php"; $id = wp_insert_post(["post_type" => "wp_template", "post_status" => "draft", "post_title" => "Private template draft"]); exit($id ? 0 : 1);'
test ! -e "$root/var/wordpress/publish-pending"
test ! -e "$root/var/wordpress/publish-active"
flock -u 9
# A page shared only by its URL must publish even when the homepage has no link to it.
pages="$origin/?rest_route=/wp/v2/pages"
curl -fsS "${request[@]}" -H 'X-Sandstorm-Permissions: admin' -d status=publish \
    --data-urlencode 'title=Unlisted public page' "$pages" > "$work/unlisted"
page_id=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' "$work/unlisted")
page_file="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["slug"])' "$work/unlisted")/index.html"
wait_for_snapshot_text "$page_file" 'Unlisted public page'
# A missing image is a warning. A different page can still be withdrawn.
curl -fsS "${request[@]}" -H 'X-Sandstorm-Permissions: admin' \
    --data-urlencode 'content=<p>Post with missing photo<img src="/wp-content/uploads/missing-photo.jpg" alt=""></p>' "$post_api" -o /dev/null
wait_for_snapshot_text "$post_id/index.html" 'Post with missing photo'
grep -Fq 'missing-photo.jpg' "$root/var/wordpress/publication-status"
curl -fsS "${request[@]}" -H 'X-Sandstorm-Permissions: admin' -d status=private "$pages/$page_id" -o /dev/null
wait_for_snapshot_text "$post_id/index.html" 'Post with missing photo'
test ! -e "$root/var/www/$page_file"
# Fail a required page even with a nominally successful but incomplete theme response.
generated=$(date -u -r "$root/var/www/index.html" '+%Y-%m-%dT%H:%M:%S+00:00')
cat > "$root/opt/app/wordpress/mu-plugins/render-error.php" <<PHP
<?php
add_action('template_redirect', function () {
    if (SANDSTORM_EXPORTING && is_single($post_id)) { echo 'Incomplete page'; exit; }
}, -1);
PHP
code=$(curl -sS -o "$work/result" -w '%{http_code}' "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' \
    -d action=generate_static -d "_wpnonce=$publish_nonce" "$origin/wp-admin/admin-post.php")
[[ $code == 500 ]]
grep -Fq "Published post $post_id did not render" "$work/result"
grep -Fq 'Post with missing photo' "$root/var/www/$post_id/index.html"
curl -fsS "${identity[@]}" -H 'X-Sandstorm-Permissions: admin' "$origin/wp-admin/" > "$work/failure-dashboard"
grep -Fq "Published post $post_id did not render" "$work/failure-dashboard"
grep -Fq "Last generated: <time datetime=\"$generated\"" "$work/failure-dashboard"
echo 'Package startup, block editor, permissions and static publication passed.'
SMOKE
