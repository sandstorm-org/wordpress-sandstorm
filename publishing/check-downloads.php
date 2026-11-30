<?php
// wget exit 8 covers both absent linked files and fatal HTTP server errors.
$previous = '';
$missing = [];
foreach (file($argv[1], FILE_IGNORE_NEW_LINES) as $line) {
    if (preg_match('/ ERROR (\d{3}):/', $line, $match)) {
        if (!in_array($match[1], ['404', '410'], true) || !str_starts_with($previous, 'http://127.0.0.1:10000/')) {
            throw new RuntimeException(trim("$previous $line"));
        }
        $missing[] = rtrim($previous, ':');
    }
    $previous = $line;
}
if (!$missing) {
    throw new RuntimeException('Could not account for the failed downloads. See the grain log.');
}
echo count($missing) . " linked resource(s) missing, including " . $missing[0] . "\n";
