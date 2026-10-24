#!/usr/bin/env bash
# Builds the server for the machine and puts the new binary in place.
# Usage: server/deploy.sh
set -euo pipefail

# No machine of our own yet, and no default on purpose: a wrong default would deploy
# this server over someone else's.
host=${FAIRYTALES_HOST:?set FAIRYTALES_HOST, e.g. root@198.51.100.7}
key=${FAIRYTALES_SSH_KEY:-$HOME/.ssh/fairytales_server}
cd "$(dirname "$0")"

echo "building for linux/amd64…"
GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o ./fairytalesd.linux ./cmd/fairytalesd

echo "copying to $host…"
scp -q -i "$key" ./fairytalesd.linux "$host:/tmp/fairytalesd.new"
rm -f ./fairytalesd.linux

ssh -i "$key" "$host" '
set -e
install -m 755 /tmp/fairytalesd.new /usr/local/bin/fairytalesd
rm -f /tmp/fairytalesd.new
systemctl restart fairytales
sleep 1
systemctl is-active fairytales
'
if [ -n "${FAIRYTALES_API_URL:-}" ]; then
  echo "checking $FAIRYTALES_API_URL/health…"
  curl -fsS -m 20 "$FAIRYTALES_API_URL/health"
  echo
fi
