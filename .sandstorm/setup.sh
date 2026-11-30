#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends nginx-light php8.4-fpm php8.4-cli php8.4-sqlite3 php8.4-curl php8.4-gd php8.4-intl php8.4-mbstring php8.4-xml php8.4-zip sqlite3 patch wget unzip golang-go gcc libc6-dev
systemctl disable --now nginx php8.4-fpm
# spk dev atomically updates its trace as the sandstorm group. Keep it on guest storage.
install -d -m 2775 -o "$(stat -c %u /opt/app)" -g sandstorm /opt/wordpress-sandstorm-build
