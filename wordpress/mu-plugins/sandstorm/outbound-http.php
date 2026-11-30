<?php

// Keep routine admin, REST and cron traffic away from the WordPress.org proxy.
function sandstorm_requested_update_check() {
    return is_admin() && ($GLOBALS['pagenow'] ?? '') === 'update-core.php'
        && ($_GET['force-check'] ?? '') === '1';
}

function sandstorm_directory_request_allowed($path) {
    if (!is_admin() || wp_doing_cron()) {
        return false;
    }
    $page = $GLOBALS['pagenow'] ?? '';
    $action = $_REQUEST['action'] ?? '';
    foreach (['plugin', 'theme'] as $type) {
        if (str_starts_with($path, "/{$type}s/info/") && current_user_can("install_{$type}s")) {
            return $page === "$type-install.php"
                || ($page === 'update.php' && $action === "install-$type")
                || (wp_doing_ajax() && in_array($action, ["install-$type", $type === 'plugin' ? 'search-install-plugins' : 'query-themes'], true));
        }
        if (str_starts_with($path, "/{$type}s/update-check/") && current_user_can("update_{$type}s")) {
            return sandstorm_requested_update_check()
                || (wp_doing_ajax() && $action === "update-$type")
                || ($page === 'update.php' && in_array($action, ["upgrade-$type",
                    $type === 'plugin' ? 'update-selected' : 'update-selected-themes'], true));
        }
    }
    return false;
}

add_filter('pre_http_request', function ($response, $args, $url) {
    if ($response === false && wp_parse_url($url, PHP_URL_HOST) === 'api.wordpress.org'
        && !sandstorm_directory_request_allowed(wp_parse_url($url, PHP_URL_PATH) ?? '/')) {
        return new WP_Error('sandstorm_offline', __('Automatic WordPress.org requests are disabled in this grain.', 'sandstorm-integration'));
    }
    return $response;
}, 10, 3);

// The native installer opens its remote catalog immediately, even for ZIP uploads.
function sandstorm_installer_landing() {
    $plugin = current_filter() === 'load-plugin-install.php';
    $catalog = $plugin ? 'plugin-install.php?tab=featured' : 'theme-install.php?browse=popular';
    $parameters = $plugin ? ['tab', 's'] : ['browse', 'search', 'theme'];
    foreach ($parameters as $parameter) {
        if (!empty($_GET[$parameter]) && $_GET[$parameter] !== 'upload') {
            return;
        }
    }
    $type = $plugin ? 'plugins' : 'themes';
    if (!current_user_can("install_$type")) {
        return; // Core handles the permission error.
    }
    $browse = $plugin ? __('Browse WordPress.org plugins', 'sandstorm-integration')
        : __('Browse WordPress.org themes', 'sandstorm-integration');
    global $title, $parent_file;
    $title = $plugin ? __('Add Plugins') : __('Add Themes');
    $parent_file = $plugin ? 'plugins.php' : 'themes.php';
    require ABSPATH . 'wp-admin/admin-header.php';
    echo '<div class="wrap show-upload-view"><h1>' . esc_html($title) . '</h1><p><a class="button" href="' .
        esc_url(self_admin_url($catalog)) . '">' . esc_html($browse) . '</a></p>';
    if (current_user_can("upload_$type")) {
        if ($plugin) {
            require_once ABSPATH . 'wp-admin/includes/plugin-install.php';
            install_plugins_upload();
        } else {
            require_once ABSPATH . 'wp-admin/includes/theme-install.php';
            install_themes_upload();
        }
    }
    echo '</div>';
    require ABSPATH . 'wp-admin/admin-footer.php';
    exit;
}
add_action('load-plugin-install.php', 'sandstorm_installer_landing');
add_action('load-theme-install.php', 'sandstorm_installer_landing');
add_filter('pre_site_transient_available_translations', '__return_empty_array');

add_filter('http_request_args', function ($args, $url) {
    if (str_starts_with($url, 'https://')) {
        $args['sslcertificates'] = '/var/certificates/ca-bundle.crt';
    }
    return $args;
}, 10, 2);

add_filter('should_load_remote_block_patterns', '__return_false');
add_action('plugins_loaded', function () {
    // A background request cannot ask a user for an outbound Powerbox grant.
    remove_action('init', 'wp_schedule_update_checks');
    foreach (['_maybe_update_core', '_maybe_update_plugins', '_maybe_update_themes'] as $check) {
        remove_action('admin_init', $check);
    }
    foreach (['wp_version_check', 'wp_update_plugins', 'wp_update_themes'] as $check) {
        remove_action($check, $check);
    }
    foreach (['plugins' => 'wp_update_plugins', 'themes' => 'wp_update_themes'] as $screen => $check) {
        remove_action("load-$screen.php", $check);
        add_action('load-update.php', function () use ($screen, $check) {
            if (!sandstorm_directory_request_allowed("/$screen/update-check/")) {
                remove_action('load-update.php', $check);
            }
        }, 1);
        if (!sandstorm_requested_update_check()) {
            remove_action('load-update-core.php', $check);
        }
    }
    remove_action('wp_head', 'print_emoji_detection_script', 7);
    remove_action('admin_print_scripts', 'print_emoji_detection_script');
});
