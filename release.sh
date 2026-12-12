#!/usr/bin/env bash
# For the maintainer: sign a new release.
#
# It makes:
#   SHA256SUMS      the version and the hash of orphunt
#   SHA256SUMS.asc  your GPG signature of SHA256SUMS
#   orphunt-key.asc your public key (only the first time)
#
# Then you commit and push. Installed copies will update within a day.

set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

die() { echo "Error: $*" >&2; exit 1; }

REPO="$(sed -n 's/^REPO="\(.*\)"$/\1/p' orphunt)"
VERSION="$(sed -n 's/^VERSION="\(.*\)"$/\1/p' orphunt)"

[[ "$REPO" == CHANGE_ME/* ]] && die "Set REPO in the orphunt file to your GitHub user/repo first."
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]] || die "VERSION in orphunt is not a number like 1.0.0"
bash -n orphunt || die "orphunt has a syntax error."

# Do not release the same version twice: old installs would never see it.
if [ -f SHA256SUMS ]; then
  old="$(sed -n 's/^# orphunt version \(.*\)$/\1/p' SHA256SUMS)"
  old_hash="$(awk 'length($1)==64 && $2=="orphunt" {print $1}' SHA256SUMS)"
  new_hash="$(sha256sum orphunt | awk '{print $1}')"
  if [ "$old" = "$VERSION" ] && [ "$old_hash" != "$new_hash" ]; then
    die "orphunt changed but VERSION is still $VERSION. Make VERSION higher first."
  fi
fi

KEY="${ORPHUNT_SIGNING_KEY:-}"
if [ -z "$KEY" ]; then
  KEY="$(gpg --list-secret-keys --with-colons 2>/dev/null | awk -F: '$1=="fpr" {print $10; exit}')"
fi
if [ -z "$KEY" ]; then
  echo "You have no GPG key. Make one (one time only):"
  echo "  gpg --quick-gen-key \"Your Name <you@example.com>\" ed25519 sign 3y"
  exit 1
fi

if [ -f orphunt-key.asc ]; then
  # The key in the repo must be the key we sign with, or updates will fail.
  repo_fpr="$(gpg --show-keys --with-colons orphunt-key.asc 2>/dev/null | awk -F: '$1=="fpr" {print $10; exit}')"
  [ "$repo_fpr" = "$KEY" ] || [ "${repo_fpr: -16}" = "${KEY: -16}" ] \
    || die "orphunt-key.asc is a different key than $KEY. Users trust the old key."
else
  gpg --armor --export "$KEY" >orphunt-key.asc
  echo "✓ Public key saved to orphunt-key.asc (commit this file)."
fi

{ echo "# orphunt version $VERSION"; sha256sum orphunt; } >SHA256SUMS
gpg --batch --yes --local-user "$KEY" --armor --detach-sign -o SHA256SUMS.asc SHA256SUMS

# Check our own work the same way users will.
tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
gpg --dearmor <orphunt-key.asc >"$tmp"
gpgv --keyring "$tmp" SHA256SUMS.asc SHA256SUMS >/dev/null 2>&1 || die "Signature check failed."

echo "✓ Release $VERSION is signed."
echo "Next:"
echo "  git add orphunt SHA256SUMS SHA256SUMS.asc orphunt-key.asc"
echo "  git commit -m \"orphunt $VERSION\" && git push"
