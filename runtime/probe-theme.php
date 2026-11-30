<?php
// Perform a normal front-page bootstrap and render against the private migration copy.
if (PHP_SAPI !== 'cli' || !getenv('WORDPRESS_STAGING_DB')) {
    exit(1);
}
define('DISABLE_WP_CRON', true);
define('WP_USE_THEMES', true);
$_SERVER['HTTP_HOST'] = '127.0.0.1:10000';
$_SERVER['REQUEST_URI'] = '/';
$_SERVER['REQUEST_METHOD'] = 'GET';
ob_start();
require '/opt/app/build/wordpress/wp-load.php';
if (wp_get_theme()->errors()) {
    throw new RuntimeException('Active theme is missing or incomplete.');
}
wp();
require ABSPATH . WPINC . '/template-loader.php';
if (http_response_code() >= 400 || !trim(ob_get_clean())) {
    throw new RuntimeException('Active theme did not render a homepage.');
}
file_put_contents(dirname(DB_PATH) . '/theme-ready', 'ok');
