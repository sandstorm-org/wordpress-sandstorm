<?php
// Called before the HTTP listener opens, with a private staging database.
if (PHP_SAPI !== 'cli' || !getenv('WORDPRESS_STAGING_DB')) {
    exit(1);
}
define('WP_INSTALLING', true);
define('WP_USE_THEMES', false);
$_SERVER['HTTP_HOST'] = '127.0.0.1:10000';
$_SERVER['REQUEST_URI'] = '/';
require '/opt/app/build/wordpress/wp-load.php';
require_once ABSPATH . 'wp-admin/includes/upgrade.php';
global $wp_db_version, $wpdb;
if ($argv[1] === 'recover-theme') {
    update_option('sandstorm_legacy_theme', ['stylesheet' => get_option('stylesheet'), 'template' => get_option('template')]);
    switch_theme($argv[2]);
    exit;
}
if ($argv[1] === 'new') {
    add_filter('pre_wp_mail', '__return_true');
    wp_install('WordPress', 'site-bootstrap', 'wordpress@example.invalid', true, '', wp_generate_password(64));
    update_option('default_pingback_flag', 0);
    $wp_rewrite->set_permalink_structure('/%year%/%monthnum%/%postname%/');
    // Taxonomies are registered on a normal request after WP_INSTALLING ends.
    delete_option('rewrite_rules');
} else {
    if (!get_option('db_version') || !is_blog_installed()) {
        throw new RuntimeException('Existing WordPress database is incomplete');
    }
    if ($argv[1] === 'legacy') {
        // Preserve the original list for recovery. Legacy PHP plugins may fail at load time.
        update_option('sandstorm_legacy_active_plugins', get_option('active_plugins', []));
        update_option('active_plugins', []);
    }
    wp_upgrade();
}
if ((int) get_option('db_version') !== $wp_db_version || !$wpdb->get_var("SELECT COUNT(*) FROM $wpdb->users")) {
    throw new RuntimeException('WordPress initialization did not finish');
}
// Some WordPress error handlers terminate PHP with exit status zero.
if (file_put_contents(dirname(DB_PATH) . '/initialized', 'ok') === false) {
    throw new RuntimeException('Cannot mark the staged database ready');
}
