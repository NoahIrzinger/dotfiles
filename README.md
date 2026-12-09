# dotfiles

Linux / WSL / macOS. Configs via [stow](https://www.gnu.org/software/stow/), tools via [mise](https://mise.jdx.dev) (`mise.toml`).

## Quick start

```sh
git clone https://github.com/NoahIrzinger/dotfiles ~/.dotfiles
bash ~/.dotfiles/tools/update.sh
```

```sh
./install.sh                    # tools + link configs
./install.sh --skip gradle,java # skip tools
./install.sh --configs-only     # link configs only
./install.sh --wsl-tweaks       # opt-in WSL system tweaks (sudo)
./install.sh --dry-run          # show, change nothing
./install.sh --verbose          # set -x
./link.sh                       # re-link configs
./uninstall.sh                  # unlink, restore last backup
```

## Tools

- `mise.toml` and `mise.lock` define the toolset; re-run `./install.sh` to converge. Refresh the lock after pin changes with `mise lock <changed-tool> --platform linux-x64,linux-arm64,macos-arm64,macos-x64`. Add `--global` when this checkout is also the symlinked global config.
- drop one: comment it in `mise.toml`, re-run. skip locally: `--skip`, or `MISE_DISABLE_TOOLS=` in `~/.shell.local`.

## Updates

Run `dotfiles-update` from Bash or Zsh. It fetches the target, fast-forwards the checkout and verifies the installation from your home directory. Git reports conflicting paths and preserves local work. A retry finishes a partially applied revision. A repeated update verifies the installed tools before skipping installation. The last verified revision and any pending step live under `~/.local/state/dotfiles` (or `$XDG_STATE_HOME/dotfiles`). `./install.sh` still applies the current checkout directly.

AX follows the latest stable [GitHub release](https://github.com/agentswitch-org/ax/releases/latest). Every full `dotfiles-update` checks that release, including when the dotfiles revision is unchanged. `./install.sh` also refreshes AX. Installation still uses mise's Go backend and the existing Go security checks. AX uses `latest` in `mise.toml` and is excluded from the shared lockfile; other tools remain locked. Shell startup uses the installed version. `--skip ax`, `--configs-only` and check/dry-run modes do not refresh AX. A failed lookup or install fails the update.

Personal installations follow `origin/master`. On a maintainer checkout, a local `master` ahead of the remote is reported and applied. Divergent history requires a manual merge. Renovate manages detected pins. The weekly CI pin review checks Delve, gopls, goimports, goimports-reviser, Temurin 21 and the Android command-line tools through mise. Review reported versions and refresh the lockfile when accepting a change.

### Optional signed releases

Use this path once a maintainer has published a signed `dotfiles-vX.Y.Z` release. Obtain the release public key and confirm its SHA256 fingerprint independently. Put a single OpenSSH allowed-signers entry in `~/.config/dotfiles/release-signers` (under `$XDG_CONFIG_HOME` when set). Its format is `release ssh-ed25519 PUBLIC_KEY_DATA`. Keep that file outside the checkout.

For a fresh machine, use Git from outside the new directory to verify the selected tag before checking out or executing any project files. Set `tag` to the announced release.

```sh
git clone --no-checkout https://github.com/NoahIrzinger/dotfiles ~/.dotfiles
tag=dotfiles-vX.Y.Z
signers="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/release-signers"
git -C ~/.dotfiles -c gpg.openpgp.program=false -c gpg.x509.program=false \
  -c gpg.ssh.allowedSignersFile="$signers" verify-tag "refs/tags/$tag" &&
  test "$(git -C ~/.dotfiles for-each-ref --format='%(tag)' "refs/tags/$tag")" = "$tag" &&
  git -C ~/.dotfiles switch --detach "refs/tags/$tag" &&
  git -C ~/.dotfiles config --local dotfiles.channel signed &&
  bash ~/.dotfiles/tools/update.sh
```

Subsequent updates use the same `dotfiles-update` command. It verifies the highest numbered release against the local signers file, checks its signed name, and requires a fast-forward. The signed channel requires a clean checkout. A missing key or failed signature stops the update.

## Configs

- each top-level dir is a stow package mirroring `$HOME` (`nvim/.config/nvim/` -> `~/.config/nvim/`).
- packages listed in `packages`.
- Bash, Zsh and login startup files are regular files in your home directory. Each sources the shared configuration. Updates preserve additions made by other installers. Existing stowed files with in-place edits require a manual merge if the edits cannot be separated safely.
- npm and curl settings are machine-owned. Migration copies an old Stow link's contents to a private file. Fresh installs seed the repository defaults only when the home file is absent.
- On older installs where Stow linked the whole `~/.config` or `~/.pi` directory, the updater moves machine-owned entries back into the home directory. Pi shares its two bundled theme files.
- machine-local: `cp shell.local.example ~/.shell.local` (sourced by `common.sh`, gitignored).
- Pi installs through the mise npm backend. Pi manages the pinned vim and subagents extensions through its native package manager. The installer migrates the two stock package entries and preserves custom settings.

## WSL

- `win32yank` installed automatically (pinned + checksum-verified).
- `wsl/wsl-optimize.sh` is opt-in (`--wsl-tweaks`): systemd on, drop Windows PATH, automount metadata, remove snap, disable ufw/AppArmor; leaves `unattended-upgrades` on.
- `wsl --shutdown` after, for `wsl.conf` to apply.
- patch the distro yourself: `sudo apt update && sudo apt full-upgrade`.
- icons/pills need a Nerd Font ([releases](https://github.com/ryanoasis/nerd-fonts/releases), the bar targets 0xProto Nerd Font). on WSL the glyphs render with the *Windows* font: install the `.ttf` on Windows (right-click -> Install for all users), then set your terminal font face to `0xProto Nerd Font`. nothing inside WSL affects it.

## Custom CA certs

- behind an inspecting proxy: drop CA PEMs in `~/.config/certs/extra-roots/`, run `ca-rebuild`.
- builds offline from the OS public roots plus your PEMs; no Python/pip download is needed. On Ubuntu/WSL the base is `/etc/ssl/certs/ca-certificates.crt` (from `ca-certificates`); on macOS it is `/etc/ssl/cert.pem`.
- shell startup refreshes the bundle when OS roots or extra PEM contents change. Validation failure preserves the last valid file but disables generated environment overrides. Removing all extra PEMs retires the generated bundle and its overrides.
- Node receives only the extra PEMs through `NODE_EXTRA_CA_CERTS`; its built-in public trust store stays authoritative. Other clients receive the refreshed combined bundle.
- rerun `./install.sh` after removing Linux system roots: it reconciles only `dotfiles-extra-<sha256>.crt` and legacy `extra-root-<number>.crt` files, leaving other administrators' roots untouched. `ca-rebuild` refreshes the user bundle; it cannot remove sudo-owned OS roots.

## Security

- downloads pinned + checksum-verified (mise, Android platform-tools, win32yank, TPM); tool versions in `mise.toml`.
- Helm 4 uses the checksum-locked upstream release.
- Source-built Go clients and editor tools use mise's native Go backend with Go `1.27.4`. `tools/check-go.sh` verifies embedded runtimes and dependency security floors. Where upstream dependencies remain vulnerable, the custom `tools/patch-go.sh` rebuilds the pinned module with exact overrides from `tools/go-overrides.txt`, verified through Go's checksum database. The K9s build substitutes the [sbomify archive-reader fix](https://github.com/sbomify/ar/commit/4e0f3d6ee7e13b3a9d540f26dd28cbafd0527fbf) for the unpatched upstream reader (GO-2026-6905).
- kubectl uses the custom `tools/install-kubectl.sh` because Kubernetes requires its staging workspace. Its source commit and archive checksum are pinned there; the build refreshes vendored `x/net`, `x/text`, and OpenTelemetry to fixed versions. Source builds add compilation time. Retire these workarounds when upstream binaries and dependencies pass the same checks.
- secrets in `~/.shell.local` (gitignored).
