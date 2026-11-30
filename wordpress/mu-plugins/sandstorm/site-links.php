<?php

function sandstorm_enqueue_grain_path() {
    if (!empty($_SERVER['HTTP_X_SANDSTORM_SESSION_ID'])) {
        wp_enqueue_script('sandstorm-grain-path', '/grain-path.js', [], '2');
    }
}
add_action('wp_enqueue_scripts', 'sandstorm_enqueue_grain_path');
add_action('admin_enqueue_scripts', 'sandstorm_enqueue_grain_path');

add_action('admin_enqueue_scripts', function () {
    if (current_user_can('manage_options')) {
        wp_enqueue_script('sandstorm-powerbox', '/powerbox.js', [], false, true);
    }
});

function sandstorm_publication_info() {
    static $info;
    if ($info !== null) {
        return $info;
    }
    $info = [];
    $session = $_SERVER['HTTP_X_SANDSTORM_SESSION_ID'] ?? '';
    if ($session !== '') {
        exec('/opt/app/.sandstorm/utils/get-public-id --json ' . escapeshellarg($session), $lines, $status);
        $result = json_decode(implode("\n", $lines), true);
        if ($status === 0 && isset($result['autoUrl'], $result['isDemoUser'], $result['publicId'])
            && in_array(wp_parse_url($result['autoUrl'], PHP_URL_SCHEME), ['https', 'http'], true)) {
            $info = $result;
        }
    }
    return $info;
}

function sandstorm_public_origin() {
    return get_option('sandstorm_custom_public_url') ?: (sandstorm_publication_info()['autoUrl'] ?? null);
}

function sandstorm_published_post_url($post) {
    static $paths;
    if (!$post || empty($_SERVER['HTTP_X_SANDSTORM_SESSION_ID'])) {
        return null;
    }
    if ($paths === null) {
        $index = '/var/www/.sandstorm-posts.json';
        $paths = is_file($index) ? (json_decode(file_get_contents($index), true) ?: []) : [];
    }
    $path = $paths[$post->ID] ?? null;
    $base = $path ? sandstorm_public_origin() : null;
    return $base ? rtrim($base, '/') . $path : null;
}

// Keep routing inside the grain live. Advertise the published canonical URL
// to the editor and REST clients, while keeping editable permalink templates.
function sandstorm_editor_permalink($url, $post, $sample = false, $custom_sample = false) {
    if ($sample || $custom_sample || !(is_admin() || wp_is_rest_endpoint())) {
        return $url;
    }
    return sandstorm_published_post_url(get_post($post)) ?? $url;
}
foreach (['post_link', 'page_link', 'post_type_link'] as $hook) {
    add_filter($hook, 'sandstorm_editor_permalink', 10, 4);
}
add_filter('get_canonical_url', function ($url, $post) {
    return sandstorm_published_post_url($post) ?? $url;
}, 10, 2);

add_filter('preview_post_link', function ($url, $post) {
    $public = sandstorm_published_post_url($post);
    if (!$public || wp_parse_url($url, PHP_URL_HOST) !== wp_parse_url($public, PHP_URL_HOST)) {
        return $url;
    }
    // Address the post by ID inside the grain even if its slug has changed.
    wp_parse_str(wp_parse_url($url, PHP_URL_QUERY) ?? '', $args);
    $query = $post->post_type === 'page' ? ['page_id' => $post->ID] : ['p' => $post->ID, 'post_type' => $post->post_type];
    return add_query_arg($query + $args, home_url('/'));
}, 10, 2);

function sandstorm_post_view($post) {
    $public = sandstorm_published_post_url($post);
    $preview = get_preview_post_link($post);
    $type = get_post_type_object($post->post_type);
    return [
        'url' => $public ?? $preview,
        'label' => $public ? sprintf(__('View published %s', 'sandstorm-integration'), strtolower($type->labels->singular_name)) : __('Preview'),
        'preview' => $preview,
        'published' => (bool) $public,
        'rebuild' => current_user_can('publish_pages') ? admin_url('index.php#sandstorm-publish') : null,
    ];
}

add_action('rest_api_init', function () {
    register_rest_field(array_values(get_post_types(['show_in_rest' => true, 'public' => true])), 'sandstorm_view', [
        'get_callback' => static fn($item) => sandstorm_post_view(get_post($item['id'])),
        'schema' => ['type' => 'object', 'context' => ['edit'], 'readonly' => true],
    ]);
});

function sandstorm_view_anchor($view) {
    return '<a href="' . esc_url($view['url']) . '"' .
        ($view['published'] ? ' target="_blank" rel="noopener noreferrer"' : '') . '>' . esc_html($view['label']) . '</a>';
}
function sandstorm_post_row_actions($actions, $post) {
    if (isset($actions['view'])) {
        $view = sandstorm_post_view($post);
        $actions['view'] = sandstorm_view_anchor($view);
        if ($view['published']) {
            $actions['preview'] = '<a href="' . esc_url($view['preview']) . '">' . esc_html__('Preview') . '</a>';
        }
    }
    return $actions;
}

add_action('admin_bar_menu', function ($bar) {
    $post = $GLOBALS['post'] ?? null;
    $screen = is_admin() ? get_current_screen() : null;
    if (!$post || !$screen || !in_array($screen->base, ['post', 'edit-comments'], true)) {
        return;
    }
    foreach (['view', 'preview'] as $id) {
        if ($bar->get_node($id)) {
            $view = sandstorm_post_view($post);
            $bar->add_node(['id' => $id, 'title' => $view['label'], 'href' => $view['url'],
                'meta' => $view['published'] ? ['target' => '_blank', 'rel' => 'noopener noreferrer'] : []]);
        }
    }
}, 100);

add_filter('post_updated_messages', function ($messages) {
    $post = $GLOBALS['post'] ?? null;
    if (!$post || !in_array($post->post_type, ['post', 'page'], true)) {
        return $messages;
    }
    $label = $post->post_type === 'page' ? __('View page') : __('View post');
    $old = '<a href="' . esc_url(get_permalink($post)) . '">' . $label . '</a>';
    $messages[$post->post_type] = str_replace($old, sandstorm_view_anchor(sandstorm_post_view($post)), $messages[$post->post_type]);
    return $messages;
});

add_filter('post_row_actions', 'sandstorm_post_row_actions', 10, 2);
add_filter('page_row_actions', 'sandstorm_post_row_actions', 10, 2);

function sandstorm_public_site_url() {
    return sandstorm_public_origin() ?? admin_url('admin-post.php?action=sandstorm_visit_site');
}

add_action('admin_post_sandstorm_visit_site', function () {
    $url = sandstorm_public_origin();
    if (!$url) {
        wp_die(esc_html__('Sandstorm could not provide the public site address. Reopen the grain and try again.', 'sandstorm-integration'),
            esc_html__('Public site unavailable', 'sandstorm-integration'), ['response' => 503]);
    }
    wp_redirect($url);
    exit;
});

add_action('admin_bar_menu', function ($bar) {
    if (!$bar->get_node('site-name')) {
        return;
    }
    $link = ['href' => sandstorm_public_site_url(),
        'meta' => ['target' => '_blank', 'rel' => 'noopener noreferrer']];
    $bar->add_node(['id' => 'view-site', 'parent' => 'site-name',
        'title' => __('View public site', 'sandstorm-integration')] + $link);
    if (is_admin()) {
        $bar->add_node(['id' => 'site-name'] + $link);
    }
}, 100);

add_action('admin_enqueue_scripts', function () {
    // Both block editor bundles depend on wp-hooks.
    wp_localize_script('wp-hooks', 'sandstormEditorLabels', [
        'regenerate' => __('Regenerate public site', 'sandstorm-integration'),
        'saved' => __('is saved in WordPress.', 'sandstorm-integration'),
    ]);
    wp_add_inline_script('wp-hooks', 'window.sandstormPublicSiteUrl = ' .
        wp_json_encode(sandstorm_public_site_url(), JSON_HEX_TAG) . ';', 'before');
});

add_filter('wp_admin_notice_markup', function ($markup) {
    $screen = function_exists('get_current_screen') ? get_current_screen() : null;
    if (!$screen || !in_array($screen->id, ['themes', 'appearance_page_custom-header', 'appearance_page_custom-background'], true)) {
        return $markup;
    }
    $tags = new WP_HTML_Tag_Processor($markup);
    while ($tags->next_tag('a')) {
        if ($tags->get_attribute('href') === home_url('/')) {
            $tags->set_attribute('href', sandstorm_public_site_url());
            $tags->set_attribute('target', '_blank');
            $tags->set_attribute('rel', 'noopener noreferrer');
        }
    }
    return $tags->get_updated_html();
});
