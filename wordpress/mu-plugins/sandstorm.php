<?php
/**
 * Plugin Name: Sandstorm Integration
 * Description: Grain identity, sharing permissions, HTTP capabilities and static publishing.
 */

require_once __DIR__ . '/sandstorm/identity.php';
require_once __DIR__ . '/sandstorm/outbound-http.php';
require_once __DIR__ . '/sandstorm/site-links.php';
require_once __DIR__ . '/sandstorm/dashboard.php';
require_once __DIR__ . '/sandstorm/publishing.php';

add_action('plugins_loaded', function () {
    load_muplugin_textdomain('sandstorm-integration', 'languages');
});
