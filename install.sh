#!/usr/bin/env bash
# Install orphunt for the current user (no sudo needed).
#
#   ./install.sh              install or reinstall
#   ./install.sh --uninstall  remove orphunt, its key and its state

set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

BIN_DIR="$HOME/.local/bin"
KEY_DIR="$HOME/.local/share/orphunt"
STATE_DIR="$HOME/.local/state/orphunt"

if [ "$EUID" -eq 0 ]; then
  echo "Please run install.sh as your normal user, without sudo."
  exit 1
fi

if [ "${1:-}" = "--uninstall" ]; then
  rm -f "$BIN_DIR/orphunt"
  rm -rf "$KEY_DIR" "$STATE_DIR"
  echo "orphunt is removed. (Your old report ~/orphunt-report.txt is still there.)"
  exit 0
fi

for t in bash dpkg-query sha256sum; do
  command -v "$t" >/dev/null || { echo "Missing: $t"; exit 1; }
done
bash -n orphunt

KEY_TMP=""
cleanup() { [ -n "$KEY_TMP" ] && rm -f "$KEY_TMP"; return 0; }
trap cleanup EXIT

# Check the files in this folder against the signed list before we install.
if [ -f SHA256SUMS ] && [ -f SHA256SUMS.asc ] && [ -f orphunt-key.asc ]; then
  for t in gpg gpgv; do
    command -v "$t" >/dev/null || { echo "Missing: $t"; exit 1; }
  done
  KEY_TMP="$(mktemp)"
  gpg --dearmor <orphunt-key.asc >"$KEY_TMP"

  if ! gpgv --keyring "$KEY_TMP" SHA256SUMS.asc SHA256SUMS >/dev/null 2>&1; then
    echo "BAD SIGNATURE on SHA256SUMS. Not installing."
    exit 1
  fi
  want="$(awk 'length($1)==64 && $2=="orphunt" {print $1}' SHA256SUMS)"
  got="$(sha256sum orphunt | awk '{print $1}')"
  if [ "$want" != "$got" ]; then
    echo "HASH MISMATCH: orphunt is not the signed file. Not installing."
    exit 1
  fi
  echo "✓ Signature and hash are good."
else
  echo "! No signed release files found. orphunt will work, but self-update stays off."
fi

mkdir -p "$BIN_DIR" "$KEY_DIR"
install -m 755 orphunt "$BIN_DIR/orphunt"
if [ -n "$KEY_TMP" ]; then
  install -m 644 "$KEY_TMP" "$KEY_DIR/trusted.gpg"
  echo "✓ Trusted update key saved. Its fingerprint:"
  gpg --show-keys --with-fingerprint orphunt-key.asc 2>/dev/null | sed -n '2p' | sed 's/^ */    /'
fi

echo "✓ Installed: $BIN_DIR/orphunt  (version $(sed -n 's/^VERSION="\(.*\)"$/\1/p' orphunt))"

case ":$PATH:" in
  *":$BIN_DIR:"*) echo "Run it:  orphunt" ;;
  *) echo "Note: $BIN_DIR is not in your PATH yet. Log out and in again, or run:  $BIN_DIR/orphunt" ;;
esac
