<?php
// Match complete URL bases, including the escaped spelling used in embedded JSON.
function sandstorm_replace_url_base($text, $from, $to) {
    foreach ([false, true] as $escaped) {
        $source = $escaped ? str_replace('/', '\\/', $from) : $from;
        $target = $escaped ? str_replace('/', '\\/', $to) : $to;
        $slash = $escaped ? '\\/' : '/';
        $pattern = '~(?<![\w./:%@-])' . preg_quote($source, '~')
            . '(?=' . preg_quote($slash, '~') . '|[?#\s"\'<>)]|$)~i';
        $text = preg_replace_callback($pattern, static fn() => $target, $text);
    }
    return $text;
}
