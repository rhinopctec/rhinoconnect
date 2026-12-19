#!/bin/bash
# Installs or updates the server from a clone of this repository.  Safe to run again: keeps .env and all data.
#   DOMAIN=name.local bash deploy/install.sh     first run
#   bash deploy/install.sh                       later runs
# Downloads the image if this machine is logged in to ghcr.io, and otherwise builds it here.
# --build always builds.  --local uses an image that is already on this machine.
set -euo pipefail
cd "$(dirname "$0")"

say() { printf '\n==> %s\n' "$*"; }
stage="checking Docker"
report() {
  code=$?
  [ "$code" = 0 ] && return
  say "FAILED while $stage (exit code $code). Details:"
  docker compose ps -a 2>&1 || true
  docker compose logs --no-color --tail 25 caddy server db 2>&1 || true
}
trap report EXIT

docker info >/dev/null
docker compose version

if [ ! -f .env ]; then
  stage="writing .env"
  [ -n "${DOMAIN:-}" ] || { echo "Set the address first, for example:  DOMAIN=myserver.local bash deploy/install.sh"; exit 1; }
  password=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
  (umask 077; printf 'DOMAIN=%s\nPOSTGRES_PASSWORD=%s\nBACKUP_KEEP_DAYS=14\n' "$DOMAIN" "$password" > .env)
fi
unset DOMAIN
address=$(sed -n 's/^DOMAIN=//p' .env)
VERSION=$(TZ=UTC git show -s --date=format-local:%Y.%-m.%-d.%-H%M --format=%cd 2>/dev/null || echo 1.0.0.0)
export VERSION

build() {
  stage="building the image"
  say "Building from source. This can take 15 minutes or more and needs about 15 GB of free disk space."
  df -h .
  docker compose build server
}
case "${1:-}" in
  --build) build ;;
  --local) ;;
  "") say "Downloading the image"
      docker compose pull server || build ;;
  *) echo "Unknown option: $1"; exit 1 ;;
esac

stage="starting the containers"
say "Starting"
mkdir -p backups
docker compose up -d --no-build --wait --wait-timeout 300

case "$address" in
  *.local|localhost)
    stage="exporting the certificate"
    for _ in $(seq 30); do
      docker compose cp caddy:/data/caddy/pki/authorities/local/root.crt root.crt >/dev/null 2>&1 && break
      sleep 2
    done
    [ -s root.crt ]
    say "Certificate for your computers (safe to share), also saved as $PWD/root.crt"
    cat root.crt ;;
esac
docker compose ps
say "Running at https://$address"
echo "If this is a new server, register there now: the first account becomes the administrator."
