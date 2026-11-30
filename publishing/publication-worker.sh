#!/bin/bash
set -eu
queue=/var/wordpress/publish-pending
active=/var/wordpress/publish-active
while sleep 2; do
    if [[ -f $queue ]]; then
        # A newer request also covers any interrupted or failed rebuild.
        mv -T "$queue" "$active"
    fi
    [[ -f $active ]] || continue
    if /opt/app/publishing/publish.sh "$(cat "$active")" --queued; then
        rm -f "$active"
    else
        echo 'Automatic public site rebuild failed. The request will be retried.' >&2
        sleep 60
    fi
done
