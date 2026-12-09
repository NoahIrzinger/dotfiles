#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$repo"
state="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
channel="$(git config --local --default master --get dotfiles.channel)"
check_only=0
if [ "${1:-}" = --check-remote ]; then check_only=1; shift; fi
case "$channel" in master|signed) ;; *) echo "Unknown dotfiles.channel: $channel" >&2; exit 1 ;; esac

mkdir -p "$state"
exec 9>"$state/update.lock"
perl -MFcntl=:flock -e '
  exit 0 if flock(STDIN, LOCK_EX | LOCK_NB);
  exit 1 if $ARGV[0];
  print STDERR "Waiting for the current dotfiles check or update...\n";
  flock(STDIN, LOCK_EX) or die "Cannot lock the updater: $!\n";
' "$check_only" <&9
record() {
  local temp
  temp="$(mktemp "$state/.$1.XXXXXXXX")"
  printf '%s\n' "$2" > "$temp"
  mv -f "$temp" "$state/$1"
}

if [ "$channel" = signed ]; then
  signers="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/release-signers"
  [ -s "$signers" ] || { echo "Missing trusted release-signers file: $signers" >&2; exit 1; }
  releases="$(git ls-remote --refs --tags --sort=-version:refname origin 'refs/tags/dotfiles-v*')"
  release="$(awk '$2 ~ /^refs\/tags\/dotfiles-v[0-9]+\.[0-9]+\.[0-9]+$/ {print; exit}' <<< "$releases")"
  [ -n "$release" ] || { echo 'No signed release candidate on origin' >&2; exit 1; }
  read -r object ref <<< "$release"
  git fetch -q --no-tags origin "+$ref:refs/dotfiles/candidate"
  [ "$(git rev-parse refs/dotfiles/candidate)" = "$object" ] || { echo 'Release changed during fetch' >&2; exit 1; }
  [ "$(git cat-file -t "$object")" = tag ] || { echo "Release must be an annotated signed tag" >&2; exit 1; }
  name="$(git cat-file tag "$object" | awk '/^$/{exit} /^tag /{print substr($0,5)}')"
  [ "refs/tags/$name" = "$ref" ] || { echo 'Signed tag name does not match advertised release' >&2; exit 1; }
  git -c gpg.openpgp.program=false -c gpg.x509.program=false -c gpg.ssh.program=ssh-keygen \
    -c gpg.ssh.allowedSignersFile="$signers" verify-tag "$object"
  target="$(git rev-parse "$object^{commit}")"
else
  git fetch -q --no-tags origin refs/heads/master:refs/remotes/origin/master
  target="$(git rev-parse refs/remotes/origin/master)"
fi
head="$(git rev-parse HEAD)"
behind="$(git rev-list --count "$head..$target")"
record update-status "$behind"
if [ "$check_only" = 1 ]; then exit 0; fi

if [ "$channel" = master ] && [ "$(git symbolic-ref --short -q HEAD)" != master ]; then
  echo 'Switch to master before applying updates' >&2; exit 1
fi
if [ "$channel" = master ] && [ "$head" != "$target" ] && git merge-base --is-ancestor "$target" "$head"; then
  echo "Local master is ahead of origin/master; applying ${head:0:12}"
  target="$head"
fi
if ! git merge-base --is-ancestor "$head" "$target"; then
  echo 'The checkout cannot fast-forward to the update. Local history was preserved.' >&2; exit 1
fi
for arg in "$@"; do
  case "$arg" in --dry-run|--check|doctor) exec bash "$repo/install.sh" "$@" 9>&- ;; esac
done
if git cat-file -e HEAD:tools/local-config.sh && git diff --quiet HEAD -- tools/local-config.sh; then
  bash "$repo/tools/local-config.sh" migrate
fi
changes="$(git status --porcelain --untracked-files=all)"
if [ "$channel" = signed ] && [ -n "$changes" ]; then
  printf 'Local changes in %s:\n%s\n' "$repo" "$changes" >&2; exit 1
fi
previous="$(cat "$state/applied" 2>/dev/null || :)"
selection="$(printf '%q ' "skip=${MISE_DISABLE_TOOLS:-}" "$@")"
if [ -z "$changes" ] && [ "$head" = "$target" ] && [ "$previous" = "$target
$selection" ] && [ ! -e "$state/pending" ]; then
  bash "$repo/tools/update-ax.sh" "$@" 9>&-
  if (cd "$HOME" && bash "$repo/install.sh" --check "$@" 9>&-); then
    echo "Already applied ${target:0:12}"; exit 0
  fi
fi
record pending "$target checkout"
if [ "$head" != "$target" ]; then
  git -c merge.autostash=false merge --ff-only --no-overwrite-ignore "$target"
fi
record pending "$target install"
bash "$repo/install.sh" "$@" 9>&-
for arg in "$@"; do
  if [ "$arg" = --configs-only ]; then
    echo 'Configuration linked. Run dotfiles-update to finish the full update.'
    exit 0
  fi
done
record pending "$target verification"
(cd "$HOME" && bash "$repo/install.sh" --check "$@" 9>&-)
changes="$(git status --porcelain --untracked-files=all)"
if [ "$(git rev-parse HEAD)" != "$target" ] || { [ "$channel" = signed ] && [ -n "$changes" ]; }; then
  echo 'Checkout changed during installation; revision was not marked applied' >&2; exit 1
fi
if [ -n "$changes" ]; then selection="$selection (local edits)"; fi
record applied "$target
$selection"
rm -f "$state/pending"
record update-status 0
touch "$state/update-check"
printf 'Applied %s\n' "${target:0:12}"
