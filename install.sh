#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_PACKAGES=1

for arg in "$@"; do
    case "$arg" in
        --no-packages) INSTALL_PACKAGES=0 ;;
        -h|--help)
            echo "Usage: ./install.sh [--no-packages]"
            echo "  --no-packages   Skip pacman package installation and only link files."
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

echo
echo "Setup complete."
