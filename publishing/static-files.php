<?php
// Strip query cache keys from fetched assets. Rewrite text only, never uploaded binary data.
require_once __DIR__ . '/snapshot-urls.php';
require_once __DIR__ . '/snapshot-posts.php';
$posts = [];
[$script, $root, $origin, $public] = $argv;
$public = rtrim($public, '/');

function copy_responsive_images($html, $root) {
    if (stripos($html, 'srcset') === false) {
        return;
    }
    $document = Dom\HTMLDocument::createFromString($html, LIBXML_NOERROR, 'UTF-8');
    $uploads = '/var/wordpress/wp-content/uploads/';
    foreach ($document->querySelectorAll('[srcset]') as $element) {
        foreach (explode(',', $element->getAttribute('srcset')) as $candidate) {
            $url = preg_split('/\s+/', trim($candidate), 2)[0];
            if (!str_starts_with($url, '/wp-content/uploads/')) {
                continue;
            }
            $path = rawurldecode(parse_url($url, PHP_URL_PATH));
            if (in_array('..', explode('/', $path), true) || str_contains($path, "\0")) {
                continue;
            }
            $source = realpath('/var/wordpress' . $path);
            if (!in_array(strtolower(pathinfo($path, PATHINFO_EXTENSION)), ['jpg', 'jpeg', 'png', 'webp', 'gif', 'avif'], true)) {
                continue;
            }
            if (!$source || !str_starts_with($source, $uploads) || !is_file($source)) {
                continue;
            }
            $dest = $root . $path;
            if (!file_exists($dest)) {
                if (!is_dir(dirname($dest)) && !mkdir(dirname($dest), 0755, true)) {
                    throw new RuntimeException('Cannot prepare ' . dirname($dest));
                }
                if (!copy($source, $dest)) {
                    throw new RuntimeException('Cannot publish ' . $path);
                }
            }
        }
    }
}

foreach (new RecursiveIteratorIterator(new RecursiveDirectoryIterator($root, FilesystemIterator::SKIP_DOTS)) as $file) {
    $path = $file->getPathname();
    $clean = explode('?', $path, 2)[0];
    if ($clean !== $path) {
        if (file_exists($clean)) {
            unlink($path);
            continue;
        }
        if (!rename($path, $clean)) {
            throw new RuntimeException('Cannot normalize ' . $path);
        }
    }
    if (in_array(strtolower(pathinfo($clean, PATHINFO_EXTENSION)), ['html', 'css', 'js', 'xml', 'json'], true)) {
        $text = file_get_contents($clean);
        // wget stores directory feeds as index.html. Identify RSS and Atom by content.
        $feed = preg_match('~^\s*(?:<\?xml[^>]*>\s*)?<(?:rss|feed|rdf:RDF)\b~i', $text);
        $text = sandstorm_replace_url_base($text, $origin, $feed ? $public : '');
        if (str_ends_with($clean, '.html')) {
            if (preg_match('/^<!--sandstorm-post:(\d+)-->/', $text, $match)) {
                $posts[$match[1]] = sandstorm_snapshot_path($root, $clean);
                $text = substr($text, strlen($match[0]));
            }
            copy_responsive_images($text, $root);
        }
        if (file_put_contents($clean, $text) === false) {
            throw new RuntimeException('Cannot write ' . $clean);
        }
    }
}
foreach (json_decode(file_get_contents($argv[4]), true, 512, JSON_THROW_ON_ERROR) as $id => $url) {
    if (!isset($posts[$id])) {
        throw new RuntimeException("Published post $id did not render at $url");
    }
}
sandstorm_write_post_index($root, $posts);
