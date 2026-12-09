#!/usr/bin/env bash
set -euo pipefail
skip="${MISE_DISABLE_TOOLS:-}"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --configs-only|--dry-run|--check|doctor) exit 0 ;;
    --skip) skip="$skip,${2:?Missing --skip value}"; shift ;;
    --skip=*) skip="$skip,${1#--skip=}" ;;
  esac
  shift
done
case ",$skip," in *,ax,*) exit 0 ;; esac
repo="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$repo"

release="$(curl -q -fLsS --head --proto '=https' --proto-redir '=https' \
  --connect-timeout 10 --max-time 60 --output /dev/null --write-out '%{url_effective}' \
  https://github.com/agentswitch-org/ax/releases/latest)"
if [[ ! "$release" =~ ^https://github\.com/agentswitch-org/ax/releases/tag/v([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
  echo 'AX latest stable release could not be resolved from GitHub' >&2
  exit 1
fi
version="${BASH_REMATCH[1]}"
go_bin="$(mise which go)"
export PATH="${go_bin%/*}:$PATH"
MISE_LOCKED=0 MISE_LOCKFILE=0 mise install --yes "ax@$version"
selected="$(mise current ax)"
if [ "$selected" != "$version" ]; then
  echo "AX v$version installed, but mise selects $selected; check local AX overrides or lockfile pins" >&2
  exit 1
fi
