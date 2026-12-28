# CachyOS Setup Repo Convention

Personal CachyOS/Arch Linux setup repo: `~/Projects/cachyos-setup`
Remote: `https://github.com/kaattaalan/cachyos-setup.git`

## When to ask
Whenever you create or apply a reusable system, desktop, shell, or usability tweak for the user (scripts, Dolphin service menus, dotfiles, packages, `/etc/modules-load.d/` or `/etc/modprobe.d/` configs, KDE settings), **ask whether to save it to `~/Projects/cachyos-setup`** (and commit/push once confirmed).

## Repo conventions
- Keep `install.sh` idempotent and safe (back up existing non-symlink files to `*.bak.<timestamp>` before linking).
- Symlink user-level scripts/configs into `$HOME` (e.g., `~/.local/bin/`, `~/.local/share/kio/servicemenus/`, `~/.config/fish/config.fish`, `~/.gemini/config/GEMINI.md`).
- Install system-level files under `/etc/` as **root-owned copies** (`sudo install -Dm644`), never symlinked into `$HOME`.
- Use `kwriteconfig6` for individual KDE keys instead of symlinking hardware-specific files like `kcminputrc`.
- Add required Arch packages to `packages/pacman.txt`.
- Never commit secrets, passwords, recovery keys, or private WireGuard/Warp configs.
- Prefer portable paths (`$HOME`, `realpath`) rather than hardcoding a username.
