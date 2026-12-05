#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
grep -qi microsoft /proc/version
[ "$(id -u)" != 0 ]
[ ! -e "$HOME/.dotfiles" ] || { echo 'This test needs a fresh disposable home' >&2; exit 1; }
old=29f2bf02dba814bc5bb7f7a33ebf3ab80eb50a5f
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
git init -q --bare --initial-branch=master "$stage/origin"
git -C "$stage/origin" fetch -q "$repo" "$old:refs/heads/master"
git clone -q "$stage/origin" "$HOME/.dotfiles"
cd "$HOME"
for file in .bashrc .profile .bash_logout; do
  if [ -e "$file" ]; then mv "$file" "$stage/skel$file"; fi
done
for package in shell bash zsh npm curl; do stow -d "$HOME/.dotfiles" -t "$HOME" "$package"; done
mkdir -p .config/fixture-private
printf 'preserved\n' > .config/fixture-private/setting
printf '\nexport DOTFILES_FIXTURE=preserved\n' >> .bashrc
printf '\nfund=false\n' >> .npmrc
printf '\n--show-error\n' >> .curlrc
mkdir -p .pi/agent
printf '{"theme":"dotfiles-light","packages":[]}\n' > .pi/agent/settings.json
version="$(awk -F'"' '/^k9s +.*version =/ {print $2}' "$repo/mise.toml")"
test -n "$version"
prefix="$HOME/.local/share/mise/installs/k9s/$version"
mkdir -p "$prefix"
cp /usr/bin/true "$prefix/k9s"
printf 'export MISE_DISABLE_TOOLS=gradle,java,android-sdk\n' > .shell.local
if [ -e /etc/wsl.conf ]; then cp /etc/wsl.conf "$stage/wsl.conf"; fi
bash --noprofile -ic '
  set -e
  for ((i=0; i<100; i++)); do
    [ -s "$_DOTS_STATE/update-status" ] && break
    sleep 0.1
  done
  test "$(cat "$_DOTS_STATE/update-status")" = 0
  git -C "$1" fetch -q "$2" HEAD:refs/heads/master
  dotfiles-update
' bash "$stage/origin" "$repo"
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"
for file in .bashrc .zshrc .profile .npmrc .curlrc; do test ! -L "$file"; done
test ! -L .config
test ! -L .config/fixture-private
grep -qx preserved .config/fixture-private/setting
test ! -e .dotfiles/shell/.config/fixture-private
for dir in go mise environment.d certs; do test ! -e ".dotfiles/shell/.config/$dir"; done
grep -qx 'fund=false' .npmrc
grep -qx -- '--show-error' .curlrc
jq -e '.theme == "dotfiles-light" and .packages == []' .pi/agent/settings.json
bash --noprofile -ic 'set -e; test "$DOTFILES_FIXTURE" = preserved; powershell.exe -NoProfile -NonInteractive -Command "exit 0"; PI_OFFLINE=1 pi --version; dotfiles-update'
bash --noprofile -ic 'dotfiles-update' > "$stage/repeat.log"
grep '^Already applied ' "$stage/repeat.log"
test -z "$(git -C .dotfiles status --porcelain)"
test -x .local/bin/win32yank.exe
if [ -f "$stage/wsl.conf" ]; then cmp "$stage/wsl.conf" /etc/wsl.conf; else test ! -e /etc/wsl.conf; fi
