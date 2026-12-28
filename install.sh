#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_PACKAGES=1
INSTALL_SYSTEM=1

for arg in "$@"; do
    case "$arg" in
        --no-packages) INSTALL_PACKAGES=0 ;;
        --no-system) INSTALL_SYSTEM=0 ;;
        -h|--help)
            echo "Usage: ./install.sh [--no-packages] [--no-system]"
            echo "  --no-packages   Skip pacman package installation."
            echo "  --no-system     Skip root/system steps (/etc files)."
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

link_file() {
    local src="$1"
    local dst="$2"
    local dst_dir
    dst_dir="$(dirname -- "$dst")"
    mkdir -p "$dst_dir"

    if [[ -L "$dst" ]]; then
        local current
        current="$(readlink -f -- "$dst" || true)"
        if [[ "$current" == "$(readlink -f -- "$src")" ]]; then
            echo "Already linked: $dst"
            return 0
        fi
    fi

    if [[ -e "$dst" || -L "$dst" ]]; then
        local backup="${dst}.bak.$(date +%Y%m%d%H%M%S)"
        echo "Backing up existing $dst -> $backup"
        mv -- "$dst" "$backup"
    fi

    ln -s -- "$src" "$dst"
    echo "Linked: $dst -> $src"
}

install_system_file() {
    local src="$1"
    local dst="$2"
    if [[ -f "$dst" ]] && cmp -s -- "$src" "$dst"; then
        echo "Already up to date: $dst"
        return 0
    fi
    sudo install -Dm644 -- "$src" "$dst"
    echo "Installed: $dst"
}

if [[ "$INSTALL_PACKAGES" -eq 1 && -f "$REPO_DIR/packages/pacman.txt" ]]; then
    mapfile -t pkgs < <(grep -vE '^\s*(#|$)' "$REPO_DIR/packages/pacman.txt")
    if [[ "${#pkgs[@]}" -gt 0 ]]; then
        echo "Installing packages: ${pkgs[*]}"
        sudo pacman -S --needed "${pkgs[@]}"
    fi
fi

# BitLocker VHD Dolphin service menu
chmod +x "$REPO_DIR/bitlk-vhd/bitlk-vhd.sh" "$REPO_DIR/bitlk-vhd/bitlocker-vhd.desktop"
link_file "$REPO_DIR/bitlk-vhd/bitlk-vhd.sh" "$HOME/.local/bin/bitlk-vhd.sh"
link_file "$REPO_DIR/bitlk-vhd/bitlocker-vhd.desktop" "$HOME/.local/share/kio/servicemenus/bitlocker-vhd.desktop"

# Fish shell config (disables greeting/fastfetch splash)
link_file "$REPO_DIR/fish/config.fish" "$HOME/.config/fish/config.fish"

# Antigravity global rule (reminds future sessions to track tweaks in this repo)
link_file "$REPO_DIR/gemini/GEMINI.md" "$HOME/.gemini/config/GEMINI.md"

# KDE NumLock on login (sets only Keyboard/NumLock so device-specific input settings stay untouched)
if command -v kwriteconfig6 >/dev/null 2>&1; then
    kwriteconfig6 --file kcminputrc --group Keyboard --key NumLock 0
    echo "Set KDE Keyboard NumLock=0 in ~/.config/kcminputrc"
fi

# System-level configs (copied root-owned, never symlinked into $HOME)
if [[ "$INSTALL_SYSTEM" -eq 1 ]]; then
    install_system_file "$REPO_DIR/system/modules-load.d/xpad.conf" "/etc/modules-load.d/xpad.conf"
    sudo modprobe xpad 2>/dev/null || true
    install_system_file "$REPO_DIR/system/modprobe.d/amdgpu.conf" "/etc/modprobe.d/amdgpu.conf"
    # Enable NumLock on the Plasma Login greeter screen too, if plasmalogin is installed
    if [[ -d /var/lib/plasmalogin ]]; then
        sudo install -d -o plasmalogin -g plasmalogin -m 750 /var/lib/plasmalogin/.config
        sudo -u plasmalogin kwriteconfig6 --file /var/lib/plasmalogin/.config/kcminputrc --group Keyboard --key NumLock 0 2>/dev/null || true
        echo "Set NumLock=0 for plasmalogin greeter"
    fi
fi

echo
echo "Setup complete."
