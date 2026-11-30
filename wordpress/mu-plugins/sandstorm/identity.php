<?php

function sandstorm_role() {
    $permissions = array_map('trim', explode(',', $_SERVER['HTTP_X_SANDSTORM_PERMISSIONS'] ?? ''));
    foreach (['admin' => 'administrator', 'editor' => 'editor', 'author' => 'author',
              'contributor' => 'contributor', 'subscriber' => 'subscriber'] as $permission => $role) {
        if (in_array($permission, $permissions, true)) {
            return $role;
        }
    }
    return '';
}

function sandstorm_login_name() {
    $id = $_SERVER['HTTP_X_SANDSTORM_USER_ID'] ?? '';
    if (preg_match('/^[0-9a-f]{32}$/iD', $id)) {
        return $id; // Also the login used by the 4.x package.
    }
    $tab = $_SERVER['HTTP_X_SANDSTORM_TAB_ID'] ?? '';
    return $id === '' && $tab !== '' ? 'guest-' . substr(hash('sha256', $tab), 0, 32) : '';
}

add_filter('determine_current_user', function () {
    static $creating = false;
    $login = sandstorm_login_name();
    if ($creating || !$login || !sandstorm_role() || wp_installing()) {
        return 0;
    }
    $user = get_user_by('login', $login);
    if ($user) {
        $picture = esc_url_raw($_SERVER['HTTP_X_SANDSTORM_USER_PICTURE'] ?? '');
        if ($picture && get_user_meta($user->ID, 'sandstorm_user_picture', true) !== $picture) {
            update_user_meta($user->ID, 'sandstorm_user_picture', $picture);
        }
        return $user->ID;
    }
    $creating = true;
    try {
        $name = sanitize_text_field(rawurldecode($_SERVER['HTTP_X_SANDSTORM_USERNAME'] ?? 'Guest'));
        $id = wp_insert_user(['user_login' => $login, 'user_pass' => wp_generate_password(64),
            'display_name' => $name, 'nickname' => $name, 'role' => '']);
        if (is_wp_error($id)) {
            $user = get_user_by('login', $login);
            return $user ? $user->ID : 0;
        }
        return $id;
    } finally {
        $creating = false;
    }
}, PHP_INT_MAX);

add_action('set_current_user', function () {
    $user = $GLOBALS['current_user'];
    if ($user->ID && $user->user_login === sandstorm_login_name()) {
        // One user can have two open sharing links with different permissions.
        $role = sandstorm_role();
        $user->caps = $role ? [$role => true] : [];
        $user->get_role_caps();
    }
});
function auth_redirect() {
    if (!is_user_logged_in()) {
        wp_die(esc_html__('This page requires a Sandstorm sharing permission.', 'sandstorm-integration'), '', ['response' => 403]);
    }
}

// Sandstorm owns the session, including sign-out.
add_action('admin_bar_menu', function ($bar) {
    $bar->remove_node('logout');
}, PHP_INT_MAX);
add_filter('loginout', '__return_empty_string');
add_filter('render_block_core/loginout', '__return_empty_string');
add_filter('register_block_type_args', function ($args, $name) {
    if ($name === 'core/loginout') {
        $args['supports']['inserter'] = false;
    }
    return $args;
}, 10, 2);
add_action('enqueue_block_editor_assets', function () {
    wp_add_inline_script('wp-hooks', "wp.hooks.addFilter('editor.BlockEdit', 'sandstorm/loginout',
        function (BlockEdit) {
            return function (props) {
                return props.name === 'core/loginout' ? null : wp.element.createElement(BlockEdit, props);
            };
        });");
});
// Use core REST nonce checks for the block editor even though identity comes from the bridge.
add_filter('rest_authentication_errors', function ($result) {
    $GLOBALS['wp_rest_auth_cookie'] = true;
    return $result;
}, 99);
add_filter('wp_is_application_passwords_available', '__return_false');
add_filter('show_password_fields', '__return_false');
add_filter('allow_password_reset', '__return_false');
add_filter('editable_roles', '__return_empty_array');
add_filter('map_meta_cap', function ($caps, $cap) {
    if (in_array($cap, ['update_core', 'create_users', 'delete_users', 'promote_users'], true)) {
        return ['do_not_allow'];
    }
    return $caps;
}, 10, 2);

add_filter('get_avatar_url', function ($url, $person) {
    if ($person instanceof WP_Comment) {
        $person = $person->user_id;
    }
    $id = $person instanceof WP_User ? $person->ID : (is_numeric($person) ? (int) $person : 0);
    return ($id ? get_user_meta($id, 'sandstorm_user_picture', true) : '') ?: $url;
}, 10, 2);
