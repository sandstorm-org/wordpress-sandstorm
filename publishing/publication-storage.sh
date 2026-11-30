# Called before serving requests at startup, or while holding the publication lock.
previous_publication=/var/publication-previous
recover_publication() {
    if [[ -d $previous_publication ]]; then
        if [[ -d /var/www ]]; then
            # The new snapshot was installed before the previous process stopped.
            rm -rf "$previous_publication"
        else
            mv -T --no-copy "$previous_publication" /var/www
        fi
    fi
}
