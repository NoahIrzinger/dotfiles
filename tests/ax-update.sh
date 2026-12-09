#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
export AX_TEST_STAGE="$stage"
mkdir "$stage/bin"
cat > "$stage/bin/curl" <<'CURL'
#!/usr/bin/env bash
set -euo pipefail
[ "${!#}" = https://github.com/agentswitch-org/ax/releases/latest ]
printf 'lookup\n' >> "$AX_TEST_STAGE/lookups"
[ ! -e "$AX_TEST_STAGE/offline" ] || exit 6
cat "$AX_TEST_STAGE/release"
CURL
cat > "$stage/bin/mise" <<'MISE'
#!/usr/bin/env bash
set -euo pipefail
if [ "$*" = 'which go' ]; then
  printf '/fixture/go/bin/go\n'
  exit 0
fi
if [ "$*" = 'current ax' ]; then
  if [ -e "$AX_TEST_STAGE/pinned" ]; then
    cat "$AX_TEST_STAGE/pinned"
  else
    sed 's/^ax@//' "$AX_TEST_STAGE/installed"
  fi
  exit 0
fi
[ "$1" = install ] && [ "$2" = --yes ] && [ "$#" = 3 ]
[ "$MISE_LOCKED" = 0 ] && [ "$MISE_LOCKFILE" = 0 ]
[ "${PATH%%:*}" = /fixture/go/bin ]
[ ! -e "$AX_TEST_STAGE/fail-install" ] || exit 1
printf '%s\n' "$3" > "$AX_TEST_STAGE/installed"
MISE
chmod +x "$stage/bin/curl" "$stage/bin/mise"
export PATH="$stage/bin:$PATH"
export MISE_DISABLE_TOOLS=gradle,java
printf 'https://github.com/agentswitch-org/ax/releases/tag/v0.1.6' > "$stage/release"
bash "$repo/tools/update-ax.sh"
test "$(cat "$stage/installed")" = ax@0.1.6
printf 'https://github.com/agentswitch-org/ax/releases/tag/v0.1.7' > "$stage/release"
bash "$repo/tools/update-ax.sh"
test "$(cat "$stage/installed")" = ax@0.1.7
printf '0.1.6\n' > "$stage/pinned"
if bash "$repo/tools/update-ax.sh"; then exit 1; fi
rm "$stage/pinned"
count="$(wc -l < "$stage/lookups")"
for arg in --check --dry-run --configs-only doctor --skip=ax; do bash "$repo/tools/update-ax.sh" "$arg"; done
bash "$repo/tools/update-ax.sh" --skip gradle,ax
MISE_DISABLE_TOOLS=ax bash "$repo/tools/update-ax.sh"
test "$(wc -l < "$stage/lookups")" = "$count"
for release in \
  https://github.com/agentswitch-org/ax/releases/tag/v0.1.8-rc.1 \
  https://example.invalid/blocked \
  https://github.com/agentswitch-org/ax/releases/latest \
  '<html>Blocked</html>'; do
  printf '%s' "$release" > "$stage/release"
  if bash "$repo/tools/update-ax.sh"; then exit 1; fi
  test "$(cat "$stage/installed")" = ax@0.1.7
done
touch "$stage/offline"
if bash "$repo/tools/update-ax.sh"; then exit 1; fi
rm "$stage/offline"
printf 'https://github.com/agentswitch-org/ax/releases/tag/v0.1.8' > "$stage/release"
touch "$stage/fail-install"
if bash "$repo/tools/update-ax.sh"; then exit 1; fi
test "$(cat "$stage/installed")" = ax@0.1.7
if grep -q '^\[\[tools.ax\]\]' "$repo/mise.lock"; then
  echo 'AX must not be pinned in mise.lock' >&2
  exit 1
fi
grep -q '^ax = { version = "latest", install_env = { GOTOOLCHAIN = "local" } }$' "$repo/mise.toml"
echo 'PASS: AX tracks stable GitHub releases through Go; skips and failures preserve the installed version'
