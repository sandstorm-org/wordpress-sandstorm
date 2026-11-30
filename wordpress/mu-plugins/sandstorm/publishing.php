<?php

// A grain can have different editor addresses over its lifetime. Remember only
// addresses provided by the bridge on writes, never infer them from pasted links.
function sandstorm_remember_editor_address() {
    $base = rtrim($_SERVER['HTTP_X_SANDSTORM_BASE_PATH'] ?? '', '/');
    if ($base !== '' && in_array(wp_parse_url($base, PHP_URL_SCHEME), ['http', 'https'], true)) {
        add_option('sandstorm_editor_url_' . hash('sha256', $base), $base, '', false);
    }
}
add_action('wp_after_insert_post', 'sandstorm_remember_editor_address');

// Only an existing public snapshot opts a site into automatic refreshes.
function sandstorm_public_snapshot_directory() {
    foreach (['/var/www', '/var/publication-previous'] as $directory) {
        if (is_file($directory . '/.sandstorm-published')) {
            return $directory;
        }
    }
    return null;
}
function sandstorm_has_public_snapshot() {
    return sandstorm_public_snapshot_directory() !== null;
}
function sandstorm_queue_post_refresh($post) {
    $site_editor_types = ['wp_template', 'wp_template_part', 'wp_navigation', 'wp_block'];
    if (!wp_is_post_revision($post) && (is_post_type_viewable($post->post_type) || in_array($post->post_type, $site_editor_types, true))) {
        sandstorm_queue_refresh();
    }
}
function sandstorm_queue_refresh() {
    if (SANDSTORM_EXPORTING || getenv('WORDPRESS_STAGING_DB') || !sandstorm_has_public_snapshot()) {
        return;
    }
    // A restored grain can have a different public address. Prefer the current
    // bridge session and remember it for changes made by background jobs.
    $saved = get_option('sandstorm_publication_url');
    $public = sandstorm_publication_info()['autoUrl'] ?? $saved;
    if (!$public) {
        error_log('Could not queue public site rebuild: Sandstorm public address unavailable.');
        return;
    }
    if ($public !== $saved) {
        update_option('sandstorm_publication_url', $public, false);
    }
    $dir = '/var/wordpress';
    $tmp = tempnam($dir, 'publish-request-');
    if (!$tmp || file_put_contents($tmp, $public) === false || !rename($tmp, "$dir/publish-pending")) {
        if ($tmp) {
            unlink($tmp);
        }
        error_log('Could not queue public site rebuild.');
    }
}
add_action('switch_theme', 'sandstorm_queue_refresh');
add_action('customize_save_after', 'sandstorm_queue_refresh');
// Core also creates a global styles record on read. Only a committed editor save needs a rebuild.
add_action('rest_after_insert_wp_global_styles', 'sandstorm_queue_refresh');
add_action('wp_after_insert_post', function ($id, $post, $update, $before) {
    if (($post->post_status === 'publish' || ($before && $before->post_status === 'publish'))
        && !(defined('DOING_AUTOSAVE') && DOING_AUTOSAVE)) {
        sandstorm_queue_post_refresh($post);
    }
}, 20, 4);
add_action('deleted_post', function ($id, $post) {
    if ($post->post_status === 'publish') {
        sandstorm_queue_post_refresh($post);
    }
}, 10, 2);


if (SANDSTORM_EXPORTING) {
    // Plain permalinks have no distinct static filenames. Use WordPress's own
    // pretty routing for the crawler without changing the grain's settings.
    if (!get_option('permalink_structure')) {
        add_filter('pre_option_permalink_structure', static fn() => '/%post_id%/');
        add_filter('pre_option_rewrite_rules', static function () {
            global $wp_rewrite;
            // WordPress uses $matches[n] references for its internal PHP router.
            $wp_rewrite->matches = 'matches';
            return $wp_rewrite->rewrite_rules();
        });
    }
    add_action('template_redirect', function () {
        global $wpdb;
        require_once '/opt/app/publishing/snapshot-urls.php';
        $sources = $wpdb->get_col($wpdb->prepare(
            "SELECT option_value FROM $wpdb->options WHERE option_name LIKE %s OR option_name IN ('home','siteurl')",
            $wpdb->esc_like('sandstorm_editor_url_') . '%'
        ));
        $post_id = (is_singular() || is_home()) && !is_feed() && !is_embed() && !is_trackback()
            && !get_query_var('page') && !get_query_var('cpage') ? get_queried_object_id() : 0;
        ob_start(static function ($text) use ($sources, $post_id) {
            if ($post_id && http_response_code() === 200) {
                $text = "<!--sandstorm-post:$post_id-->" . $text;
            }
            foreach (array_unique($sources) as $base) {
                $base = rtrim($base, '/');
                if ($base && $base !== WP_HOME) {
                    $text = sandstorm_replace_url_base($text, $base, WP_HOME);
                }
            }
            // Saved links may use WordPress's query form even on a pretty site.
            $pattern = '~(\bhref\s*=\s*["\'])(?:' . preg_quote(WP_HOME, '~') . ')?/?\?(?:p|page_id|attachment_id)=(\d+)(?=[#\'"])~i';
            return preg_replace_callback($pattern, static function ($match) {
                $post = get_post((int) $match[2]);
                return $post && is_post_publicly_viewable($post)
                    ? $match[1] . esc_url(get_permalink($post)) : $match[0];
            }, $text);
        });
    }, 0);
}

// The public snapshot serves static files and cannot receive comment submissions.
if (PHP_SAPI !== 'cli' && empty($_SERVER['HTTP_X_SANDSTORM_SESSION_ID'])) {
    add_filter('comments_open', '__return_false');
    add_filter('pings_open', '__return_false');
}
