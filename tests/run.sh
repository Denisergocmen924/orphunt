#!/usr/bin/env bash
# orphunt tests. Run as a normal user:  bash tests/run.sh
# Uses a throwaway GPG key and a fake "server" folder. Your real files are not touched.

set -uo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT

PASS=0; FAIL=0
check() { # check "name" <expected exit code> <actual exit code>
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); echo "  ok    $1"
  else FAIL=$((FAIL + 1)); echo "  FAIL  $1 (want exit $2, got $3)"; fi
}
installed_version() { sed -n 's/^VERSION="\(.*\)"$/\1/p' "$INST"; }

if [ "$EUID" -eq 0 ]; then echo "Run the tests as a normal user, not root."; exit 1; fi

echo "Setup"
export GNUPGHOME="$W/gnupg"; mkdir -m 700 "$GNUPGHOME"
gpg --batch --quiet --passphrase '' --quick-gen-key "orphunt test <test@example.com>" ed25519 sign never 2>/dev/null

# A "repo" with REPO set, signed as version 1.0.0
mkdir "$W/repo"; cp "$ROOT/orphunt" "$ROOT/install.sh" "$ROOT/release.sh" "$W/repo/"
sed -i 's|^REPO=.*|REPO="test/orphunt"|; s|^VERSION=.*|VERSION="1.0.0"|' "$W/repo/orphunt"
(cd "$W/repo" && ./release.sh >/dev/null) || { echo "release.sh failed"; exit 1; }

# Install into a fake home
export HOME="$W/home"; mkdir -p "$HOME"
(cd "$W/repo" && ./install.sh >/dev/null) || { echo "install.sh failed"; exit 1; }
INST="$HOME/.local/bin/orphunt"
KEYRING="$HOME/.local/share/orphunt/trusted.gpg"

# make_release <version> <folder>: a signed release in a "server" folder
make_release() {
  rm -rf "$2"; mkdir -p "$2"; cp "$W/repo/orphunt" "$W/repo/release.sh" "$W/repo/orphunt-key.asc" "$2/"
  sed -i "s|^VERSION=.*|VERSION=\"$1\"|" "$2/orphunt"
  (cd "$2" && rm -f SHA256SUMS && ./release.sh >/dev/null)
}

# lib <server folder> <bash code>: load orphunt as a library, fake the download, run code
lib() {
  SRV="$1" INST="$INST" KR="$KEYRING" ST="$HOME/.local/state/orphunt" bash -c '
    export ORPHUNT_LIB=1
    source "$INST"
    KEYRING="$KR"; STATE_DIR="$ST"
    fetch() { cp -- "$SRV/${1##*/}" "$2" 2>/dev/null; }
    '"$2" >/dev/null 2>&1
}

echo "Update"
make_release 1.0.1 "$W/srv"
lib "$W/srv" 'do_update manual'; check "good signed update is installed" 0 $?
check "version is now 1.0.1" 1.0.1 "$(installed_version)"

lib "$W/srv" 'do_update manual'; check "same version: nothing to do" 1 $?

lib "$W/srv" 'do_rollback'; check "rollback works" 0 $?
check "version is back to 1.0.0" 1.0.0 "$(installed_version)"
lib "$W/srv" 'do_update auto'; check "auto update skips the version we rolled back from" 1 $?
# shellcheck disable=SC2016
lib "$W/srv" 'rm -f "$STATE_DIR/hold"; do_update manual'; check "manual update still works after rollback" 0 $?
lib "$W/srv" 'do_rollback' # back to 1.0.0 for the next tests

echo "Attacks"
make_release 1.0.2 "$W/bad1"
echo '# evil' >>"$W/bad1/orphunt"
lib "$W/bad1" 'do_update manual'; check "changed file after signing is refused (hash)" 2 $?
check "version did not change" 1.0.0 "$(installed_version)"

make_release 1.0.2 "$W/bad2"
echo '# evil' >>"$W/bad2/orphunt"
sed -i "s/^[0-9a-f]\{64\}  orphunt/$(sha256sum "$W/bad2/orphunt" | cut -d' ' -f1)  orphunt/" "$W/bad2/SHA256SUMS"
lib "$W/bad2" 'do_update manual'; check "changed list without a new signature is refused" 2 $?

make_release 1.0.2 "$W/bad3"
OTHER="$W/other-gnupg"; mkdir -m 700 "$OTHER"
GNUPGHOME="$OTHER" gpg --batch --quiet --passphrase '' --quick-gen-key "evil <evil@example.com>" ed25519 sign never 2>/dev/null
GNUPGHOME="$OTHER" gpg --batch --yes --armor --detach-sign -o "$W/bad3/SHA256SUMS.asc" "$W/bad3/SHA256SUMS" 2>/dev/null
lib "$W/bad3" 'do_update manual'; check "list signed by another key is refused" 2 $?

make_release 0.9.0 "$W/old"
lib "$W/old" 'do_update manual'; check "older version (downgrade) is refused" 1 $?

mkdir -p "$W/empty"
lib "$W/empty" 'do_update manual'; check "offline: clean error, nothing changes" 2 $?
check "version still 1.0.0 after all attacks" 1.0.0 "$(installed_version)"

lib "$W/srv" 'REPO="CHANGE_ME/orphunt"; update_ready'; check "no update when REPO is not set" 1 $?

echo "Install"
cp -r "$W/repo" "$W/repo-bad"; echo '# evil' >>"$W/repo-bad/orphunt"
(cd "$W/repo-bad" && ./install.sh >/dev/null 2>&1); check "install.sh refuses a changed orphunt" 1 $?

echo "Filter"
F="$W/filter"; mkdir -p "$F/__pycache__"
touch "$F/owned-target" "$F/real-file" "$F/__pycache__/x.pyc"
ln -s "$F/owned-target" "$F/pkg-link"
ln -s /dev/null "$F/mask"
ln -s "$F/missing" "$F/dangling"
printf '%s\n' "$F/owned-target" | LC_ALL=C sort >"$F/owned.txt"
printf '%s\n' "$F/real-file" "$F/__pycache__/x.pyc" "$F/pkg-link" "$F/mask" "$F/dangling" \
  | LC_ALL=C sort >"$F/untracked.txt"
got="$(ORPHUNT_LIB=1 bash -c 'source "$1"; filter_untracked "$2" "$3"' _ "$INST" "$F/untracked.txt" "$F/owned.txt" | tr '\n' ' ')"
want="$(printf '%s\n' "$F/dangling" "$F/real-file" | LC_ALL=C sort | tr '\n' ' ')"
check "filter keeps real files, hides caches, package links and masks" "$want" "$got"

echo "Scan"
"$INST" --no-update >/dev/null 2>&1; check "full scan finishes" 0 $?
[ -s "$HOME/orphunt-report.txt" ]; check "report file is written" 0 $?
"$INST" --version >/dev/null; check "--version" 0 $?
"$INST" --bad-option >/dev/null 2>&1; check "unknown option gives exit 2" 2 $?

echo ""
echo "Passed: $PASS   Failed: $FAIL"
[ "$FAIL" -eq 0 ]
