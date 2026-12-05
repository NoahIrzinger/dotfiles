#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd -P)"
mode="${1:-install}"
case "$mode" in install|remove|migrate) ;; *) exit 2 ;; esac
umask 077
stage="$(mktemp -d "$HOME/.dotfiles-shell.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
shopt -s nullglob dotglob
for source in "$repo"/*/.config "$repo/pi/.pi" "$repo/pi/.pi/agent" "$repo/pi/.pi/agent/themes"; do
  package_path="${source#"$repo/"}"
  rel="${package_path#*/}"
  target="$HOME/$rel"
  [ -d "$source" ] && [ -d "$target" ] || continue
  [ "$(cd "$source" && pwd -P)" = "$source" ] || continue
  parent="$(cd "$(dirname "$target")" && pwd -P)"
  relative="$(perl -MFile::Spec -e 'print File::Spec->abs2rel(@ARGV)' "$source" "$parent/${target##*/}")"
  if [ -L "$target" ]; then
    [ "$target" -ef "$source" ] || continue
    mkdir "$stage/children"
    for item in "$source"/*; do
      ln -s "$relative/${item##*/}" "$stage/children/${item##*/}"
    done
    mv "$target" "$stage/old-link"
    if ! mv "$stage/children" "$target"; then
      mv "$stage/old-link" "$target"
      exit 1
    fi
    rm "$stage/old-link"
  fi
  for item in "$source"/*; do
    entry="$target/${item##*/}"
    [ -L "$entry" ] || continue
    link="$(readlink "$entry")"
    [ "$link" = "$relative/${item##*/}" ] || [ "$link" = "$item" ] || continue
    owned="$(git -C "$repo" --literal-pathspecs ls-files -- "${item#"$repo/"}")"
    [ -z "$owned" ] || continue
    rm "$entry"
    if ! mv "$item" "$entry"; then
      ln -s "$link" "$entry"
      exit 1
    fi
  done
done
if [ "$mode" = install ]; then mkdir -p "$HOME/.config"; fi
for source in npm/.npmrc curl/.curlrc; do
  target="$HOME/${source##*/}"
  [ "$mode" != remove ] || continue
  if [ -L "$target" ] && [ "$target" -ef "$repo/$source" ]; then
    git -C "$repo" diff --cached --quiet HEAD -- "$source" || { echo "Preserve staged changes in $source first" >&2; exit 1; }
    cp "$target" "$stage/entry"
    chmod 600 "$stage/entry"
    cmp -s "$target" "$stage/entry"
    mv -f "$stage/entry" "$target"
    if ! git -C "$repo" diff --quiet -- "$source"; then
      cmp -s "$target" "$repo/$source"
      git -C "$repo" restore --worktree -- "$source"
    fi
  elif [ "$mode" = install ] && [ ! -e "$target" ] && [ ! -L "$target" ]; then
    install -m 600 "$repo/$source" "$stage/entry"
    mv "$stage/entry" "$target"
  fi
done
for source in bash/.bashrc bash/.profile zsh/.zshrc; do
  target="$HOME/${source##*/}"
  quoted="$(printf '%s' "$repo/$source" | sed "s/'/'\\\\''/g")"
  line="[ ! -r '$quoted' ] || . '$quoted'"
  if [ "$mode" = remove ]; then
    if [ -f "$target" ] && [ ! -L "$target" ] && grep -Fqx "$line" "$target"; then
      DOTFILES_ENTRY="$line" awk '$0 != ENVIRON["DOTFILES_ENTRY"]' "$target" > "$stage/entry"
      if [ -s "$stage/entry" ]; then mv "$stage/entry" "$target"; else rm "$target"; fi
    fi
    continue
  fi
  if [ "$mode" = migrate ] && [ ! -L "$target" ]; then continue; fi
  if [ -L "$target" ]; then
    if ! [ "$target" -ef "$repo/$source" ]; then
      printf 'Unmanaged shell link: %s\n' "$target" >&2; exit 1
    fi
    git -C "$repo" show "HEAD:$source" > "$stage/base"
    if ! git -C "$repo" diff --cached --quiet HEAD -- "$source"; then
      printf 'Preserve staged changes in %s before migration\n' "$source" >&2; exit 1
    fi
    bytes="$(wc -c < "$stage/base")"
    cp "$target" "$stage/original"
    head -c "$((bytes))" "$stage/original" > "$stage/prefix"
    if ! cmp -s "$stage/base" "$stage/prefix"; then
      printf 'Move edits in %s to a regular %s before migration\n' "$source" "$target" >&2; exit 1
    fi
    printf '%s\n' "$line" > "$stage/entry"
    tail -c "+$((bytes + 1))" "$stage/original" >> "$stage/entry"
    cmp "$stage/original" "$target" >/dev/null
    mv -f "$stage/entry" "$target"
    if ! cmp -s "$stage/base" "$repo/$source"; then
      cmp "$stage/original" "$repo/$source" >/dev/null
      git -C "$repo" restore --worktree -- "$source"
    fi
  elif [ -f "$target" ]; then
    if ! grep -Fqx "$line" "$target"; then
      cp -p "$target" "$stage/entry"
      printf '\n%s\n' "$line" >> "$stage/entry"
      mv "$stage/entry" "$target"
    fi
  elif [ -e "$target" ]; then
    printf 'Expected a regular shell file: %s\n' "$target" >&2; exit 1
  else
    printf '%s\n' "$line" > "$stage/entry"
    mv "$stage/entry" "$target"
  fi
done
