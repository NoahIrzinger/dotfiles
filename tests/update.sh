#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
source_dir="$stage/source"
machine="$stage/home"
checkout="$machine/.dotfiles"
state="$machine/.local/state/dotfiles"
mkdir -p "$source_dir/npm" "$source_dir/curl" "$source_dir/tools" "$source_dir/bash" "$source_dir/zsh" "$machine"
printf '0.1.6\n' > "$machine/release"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
git init -q -b master "$source_dir"
git -C "$source_dir" config user.name Fixture
git -C "$source_dir" config user.email fixture@example.invalid
cp "$repo"/tools/{local-config,update}.sh "$source_dir/tools/"
cp "$repo/link.sh" "$source_dir/"
cp "$repo/bash/.stow-local-ignore" "$source_dir/bash/"
cp "$repo/zsh/.stow-local-ignore" "$source_dir/zsh/"
cp "$repo/npm/.stow-local-ignore" "$source_dir/npm/"
cp "$repo/curl/.stow-local-ignore" "$source_dir/curl/"
mkdir -p "$source_dir/pi/.pi/agent/themes"
cp "$repo"/pi/.pi/agent/themes/dotfiles-*.json "$source_dir/pi/.pi/agent/themes/"
cp "$repo/pi/.stow-local-ignore" "$source_dir/pi/"
mkdir -p "$source_dir/shell/.config/shell"
printf 'fixture=true\n' > "$source_dir/shell/.config/shell/common.sh"
cp "$repo/shell/.stow-local-ignore" "$source_dir/shell/"
printf 'registry=https://registry.npmjs.org/\n' > "$source_dir/npm/.npmrc"
printf 'silent\n' > "$source_dir/curl/.curlrc"
printf 'shell bash zsh npm curl pi\n' > "$source_dir/packages"
for file in bash/.bashrc bash/.profile zsh/.zshrc; do
  printf 'shared=yes\n' > "$source_dir/$file"
done
cat > "$source_dir/tools/update-ax.sh" <<'AX'
#!/usr/bin/env bash
set -eu
[ ! -e "$HOME/fail-ax" ]
cp "$HOME/release" "$HOME/ax-version"
AX
cat > "$source_dir/install.sh" <<'INSTALL'
#!/usr/bin/env bash
set -eu
[ "$MISE_DISABLE_TOOLS" = "gradle,android-sdk" ]
if [ "${1:-}" = --check ]; then
  [ "$PWD" = "$HOME" ] && [ -e "$HOME/installed" ]
  exit
fi
echo install >> "$HOME/runs"
[ ! -e "$HOME/fail-install" ]
bash "$(dirname "$0")/tools/update-ax.sh"
bash "$(dirname "$0")/link.sh"
touch "$HOME/installed"
INSTALL
commit() { git -C "$source_dir" add .; git -C "$source_dir" commit -qm "$1"; }
update() { env HOME="$machine" XDG_STATE_HOME="$machine/.local/state" XDG_CONFIG_HOME="$machine/.config" MISE_DISABLE_TOOLS=gradle,android-sdk bash "$checkout/tools/update.sh" "$@"; }
commit initial
git clone -q "$source_dir" "$checkout"
ln -s .dotfiles/shell/.config "$machine/.config"
mkdir "$machine/.config/fixture-private"
printf 'fixture-setting\n' > "$machine/.config/fixture-private/setting"
ln -s .dotfiles/pi/.pi "$machine/.pi"
mkdir -p "$machine/.pi/agent/sessions"
printf 'fixture-session\n' > "$machine/.pi/agent/sessions/fixture"
printf 'fixture-auth\n' > "$machine/.pi/agent/auth.json"
printf 'fixture-theme\n' > "$machine/.pi/agent/themes/custom.json"
ln -s .dotfiles/npm/.npmrc "$machine/.npmrc"
printf 'local-fixture=yes\n' >> "$machine/.npmrc"
printf 'custom-curl\n' > "$machine/.curlrc"
ln -s .dotfiles/zsh/.zshrc "$machine/.zshrc"
printf 'machine=yes\n' >> "$machine/.zshrc"
printf 'local_bash=yes\n' > "$machine/.bashrc"
update
test "$(cat "$machine/ax-version")" = 0.1.6
printf '0.1.7\n' > "$machine/release"
update --check-remote
test "$(cat "$machine/ax-version")" = 0.1.6
(
  exec 8>"$state/update.lock"
  perl -MFcntl=:flock -e 'flock(STDIN, LOCK_EX) or die $!' <&8
  if update --check-remote 8>&-; then exit 1; fi
  mkfifo "$stage/waiting"
  (exec 8>&-; update) > "$stage/repeat" 2> "$stage/waiting" &
  updating=$!
  exec 7<"$stage/waiting"
  IFS= read -r -t 10 message <&7
  [ "$message" = 'Waiting for the current dotfiles check or update...' ]
  exec 8>&-
  wait "$updating"
  grep -q '^Already applied ' "$stage/repeat"
)
test "$(cat "$machine/ax-version")" = 0.1.7
touch "$machine/fail-ax"
if update > "$stage/ax-failure" 2>&1; then exit 1; fi
if grep -q '^Already applied ' "$stage/ax-failure"; then exit 1; fi
rm "$machine/fail-ax"
first="$(git -C "$checkout" rev-parse HEAD)"
[ "$(head -1 "$state/applied")" = "$first" ]
[ ! -L "$machine/.zshrc" ]
[ ! -L "$machine/.bashrc" ]
env HOME="$machine" bash -ec '. "$HOME/.zshrc"; [ "$shared:$machine" = yes:yes ]; . "$HOME/.bashrc"; [ "$local_bash" = yes ]'
[ -z "$(git -C "$checkout" status --porcelain)" ]
[ ! -L "$machine/.config" ] && [ ! -L "$machine/.config/fixture-private" ]
grep -qx 'fixture-setting' "$machine/.config/fixture-private/setting"
[ ! -e "$checkout/shell/.config/fixture-private" ]
for dir in .pi .pi/agent .pi/agent/themes .pi/agent/sessions; do [ ! -L "$machine/$dir" ]; done
for path in .pi/agent/sessions/fixture .pi/agent/auth.json .pi/agent/themes/custom.json; do
  [ ! -e "$checkout/pi/$path" ]
  [ ! -L "$machine/$path" ]
  grep -q '^fixture-' "$machine/$path"
done
[ "$machine/.pi/agent/themes/dotfiles-dark.json" -ef "$checkout/pi/.pi/agent/themes/dotfiles-dark.json" ]
[ ! -L "$machine/.npmrc" ]
grep -qx 'local-fixture=yes' "$machine/.npmrc"
[ "$(cat "$machine/.curlrc")" = custom-curl ]
printf 'vendor=yes\n' >> "$machine/.profile"
echo incoming > "$source_dir/collision"
commit next
echo local > "$checkout/collision"
if update > "$stage/conflict" 2>&1; then exit 1; fi
grep -q collision "$stage/conflict"
[ "$(cat "$checkout/collision")" = local ]
[ "$(git -C "$checkout" rev-parse HEAD)" = "$first" ]
mv "$checkout/collision" "$machine/saved"
touch "$machine/fail-install"
if update; then exit 1; fi
[ "$(head -1 "$state/applied")" = "$first" ]
grep -q ' install$' "$state/pending"
rm "$machine/fail-install"
update
update
[ ! -e "$state/pending" ]
[ "$(wc -l < "$machine/runs")" -eq 3 ]
grep -q '^vendor=yes$' "$machine/.profile"
mkdir -p "$machine/.config/dotfiles"
ssh-keygen -q -t ed25519 -N '' -C fixture -f "$stage/signer"
printf 'release %s\n' "$(cat "$stage/signer.pub")" > "$machine/.config/dotfiles/release-signers"
git -C "$checkout" config dotfiles.channel signed
echo change > "$source_dir/next"
commit release
git -C "$source_dir" tag dotfiles-v1.0.0
before="$(git -C "$checkout" rev-parse HEAD)"
if update; then exit 1; fi
[ "$(git -C "$checkout" rev-parse HEAD)" = "$before" ]
git -C "$source_dir" -c gpg.format=ssh -c user.signingkey="$stage/signer" tag -sm release dotfiles-v1.0.1
update
[ "$(head -1 "$state/applied")" = "$(git -C "$source_dir" rev-parse HEAD)" ]
ssh-keygen -q -t ed25519 -N '' -C other -f "$stage/other"
echo unsigned > "$source_dir/other"
commit other
git -C "$source_dir" -c gpg.format=ssh -c user.signingkey="$stage/other" tag -sm other dotfiles-v1.0.2
if update; then exit 1; fi
[ "$(git -C "$checkout" rev-parse HEAD)" = "$(git -C "$source_dir" rev-parse 'dotfiles-v1.0.1^{}')" ]
echo 'PASS: shell migration, preserved edits, retry, idempotence and signed releases'
