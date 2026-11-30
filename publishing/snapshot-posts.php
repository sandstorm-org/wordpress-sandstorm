<?php
// The index contains only paths that were actually written to this snapshot.
function sandstorm_snapshot_path($root, $file) {
    $relative = substr($file, strlen($root) + 1);
    $path = '/' . implode('/', array_map('rawurlencode', explode('/', $relative)));
    return preg_replace('~/index\.html$~', '/', $path);
}

function sandstorm_write_post_index($root, $paths) {
    $tmp = tempnam($root, '.post-index-');
    if (!$tmp || file_put_contents($tmp, json_encode((object) $paths, JSON_THROW_ON_ERROR)) === false
        || !rename($tmp, "$root/.sandstorm-posts.json")) {
        throw new RuntimeException('Cannot save the published post index');
    }
}

// Older exports have WordPress's standard singular body classes but no index.
if (PHP_SAPI === 'cli' && realpath($_SERVER['SCRIPT_FILENAME']) === __FILE__) {
    $root = $argv[1];
    $migrate = ($argv[2] ?? null) === '--migrate';
    if ($migrate) {
        $home = file_get_contents("$root/index.html", false, null, 0, 1024);
        if ($home === false) {
            throw new RuntimeException('Could not inspect the legacy public homepage.');
        }
        // The released startup scripts used this text with several different button names.
        if (preg_match('~^<html><body>\s*<p>This WordPress site has been set up successfully, but no content has\s+been published\. Go click the "[^"]+" button!\s*</p>\s*</body></html>\s*$~D', $home)) {
            exit;
        }
    }
    $paths = [];
    foreach (new RecursiveIteratorIterator(new RecursiveDirectoryIterator($root, FilesystemIterator::SKIP_DOTS)) as $file) {
        if ($file->getExtension() !== 'html') {
            continue;
        }
        $html = file_get_contents($file->getPathname());
        if (!preg_match('~<body\b[^>]*\sclass=["\']([^"\']*)~i', $html, $body)
            || !preg_match('/(?:^|\s)(?:postid-|page-id-)(\d+)(?:\s|$)/', $body[1], $id)) {
            continue;
        }
        $path = sandstorm_snapshot_path($root, $file->getPathname());
        if (!isset($paths[$id[1]]) || strlen($path) < strlen($paths[$id[1]])) {
            $paths[$id[1]] = $path;
        }
    }
    if (!is_file("$root/.sandstorm-posts.json")) {
        sandstorm_write_post_index($root, $paths);
    }
    if ($migrate && !touch("$root/.sandstorm-published")) {
        throw new RuntimeException('Could not record that the legacy site was published.');
    }
}
