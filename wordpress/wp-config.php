<?php
$base = $_SERVER['HTTP_X_SANDSTORM_BASE_PATH'] ?? 'http://127.0.0.1:10000';
define('WP_HOME', $base);
define('WP_SITEURL', $base);
if (str_starts_with($base, 'https://')) {
    $_SERVER['HTTPS'] = 'on';
}
define('SANDSTORM_EXPORTING', empty($_SERVER['HTTP_X_SANDSTORM_BASE_PATH'])
    && empty($_SERVER['HTTP_X_SANDSTORM_SESSION_ID']) && ($_SERVER['HTTP_X_WORDPRESS_SNAPSHOT'] ?? '') === '1');
define('WP_CONTENT_URL', (SANDSTORM_EXPORTING ? $base : '') . '/wp-content');
define('DB_NAME', 'wordpress');
define('DB_CHARSET', 'utf8mb4');
define('DB_COLLATE', '');
define('DB_PATH', getenv('WORDPRESS_STAGING_DB') ?: '/var/wordpress/site.sqlite');
$table_prefix = 'wp_';

$secret = file_get_contents('/var/wordpress/secret');
if ($secret === false || strlen($secret) !== 64) {
    throw new RuntimeException('Missing grain secret');
}
foreach (['AUTH', 'SECURE_AUTH', 'LOGGED_IN', 'NONCE'] as $purpose) {
    foreach (['KEY', 'SALT'] as $kind) {
        $name = $purpose . '_' . $kind;
        define($name, hash_hmac('sha256', $name, $secret));
    }
}

define('FS_METHOD', 'direct');
define('DISALLOW_FILE_EDIT', true);
define('AUTOMATIC_UPDATER_DISABLED', true);
define('WP_AUTO_UPDATE_CORE', false);
define('WP_PROXY_HOST', '127.0.0.1');
define('WP_PROXY_PORT', '4000');
define('WP_PROXY_BYPASS_HOSTS', 'localhost,127.0.0.1');
define('WP_ENVIRONMENT_TYPE', 'production');
require_once ABSPATH . 'wp-settings.php';
