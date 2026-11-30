<?php
// Use the same permalink filters as the HTTP crawler, even for Plain permalinks.
define('DISABLE_WP_CRON', true);
$_SERVER['HTTP_X_WORDPRESS_SNAPSHOT'] = '1';
$_SERVER['HTTP_HOST'] = '127.0.0.1:10000';
$_SERVER['REQUEST_URI'] = '/';
require '/opt/app/build/wordpress/wp-load.php';

$origin = rtrim(home_url(), '/');
$urls = [$origin . '/'];
$posts = [];
$types = array_filter(get_post_types([], 'objects'), 'is_post_type_viewable');
$statuses = get_post_stati(['public' => true]);
foreach (get_posts(['post_type' => array_keys($types), 'post_status' => array_values($statuses),
    'numberposts' => -1, 'fields' => 'ids', 'orderby' => 'ID', 'order' => 'ASC']) as $id) {
    $url = get_permalink($id);
    if (!is_string($url) || !str_starts_with($url, $origin . '/') || preg_match('/[\x00-\x20#?]/', $url)) {
        throw new RuntimeException("Post $id has no exportable local permalink.");
    }
    $urls[] = $url;
    $posts[$id] = $url;
}
if (file_put_contents($argv[1], implode("\n", array_unique($urls)) . "\n") === false
    || file_put_contents($argv[2], json_encode((object) $posts, JSON_THROW_ON_ERROR)) === false) {
    throw new RuntimeException('Could not save publication manifest.');
}
