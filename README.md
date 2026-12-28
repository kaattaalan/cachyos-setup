# cachyos-setup

Personal CachyOS/Arch Linux setup scripts, configs, and package list for bootstrapping a fresh install in one go.

## Layout

```text
cachyos-setup/
├── install.sh                       # One-command bootstrap (packages, symlinks, KDE & /etc tweaks)
├── packages/
│   └── pacman.txt                   # Packages installed via pacman --needed
├── bitlk-vhd/
│   ├── bitlk-vhd.sh                 # -> ~/.local/bin/bitlk-vhd.sh (symlink)
│   └── bitlocker-vhd.desktop        # -> ~/.local/share/kio/servicemenus/bitlocker-vhd.desktop (symlink)
├── fish/
│   └── config.fish                  # -> ~/.config/fish/config.fish (symlink)
├── gemini/
│   └── GEMINI.md                    # -> ~/.gemini/config/GEMINI.md (symlink)
└── system/
    ├── modprobe.d/
    │   └── amdgpu.conf              # -> /etc/modprobe.d/amdgpu.conf (root-owned copy)
    └── modules-load.d/
        └── xpad.conf                # -> /etc/modules-load.d/xpad.conf (root-owned copy)
```

## Quick start (fresh install)

```bash
git clone https://github.com/kaattaalan/cachyos-setup.git ~/Projects/cachyos-setup
cd ~/Projects/cachyos-setup
./install.sh
```

Useful flags:
- `./install.sh --no-packages` — skip `pacman -S --needed`
- `./install.sh --no-system` — skip root/system steps (`/etc` files and `plasmalogin`)

Existing non-symlink files at symlink targets are backed up to `<file>.bak.<timestamp>` before linking.

## Included tweaks & tools

### `bitlk-vhd` (Dolphin right-click BitLocker VHD/VHDX mounter)
- Right-click a `.vhd` or `.vhdx` in Dolphin → **BitLocker VHD → Mount (Read-Write)** or **Unmount**.
- Uses native KDE dialogs (`kdialog` password prompt + `pkexec` Polkit prompt), piping the key straight to `cryptsetup --key-file=-` over stdin (never written to disk or passed in argv).
- Attaches via `qemu-nbd --cache=writethrough` inside a transient `systemd-run` unit ordered after the backing drive's mount unit, so clean shutdowns/reboots unmount, close BitLocker, and disconnect NBD in order before the backing drive unmounts.
- Note: No script protects against sudden power loss or unplugging the drive while mounted—always click **Unmount** first.

### Fish greeting disabled
- Symlinks `fish/config.fish` to `~/.config/fish/config.fish`, sourcing CachyOS defaults and overriding `fish_greeting` to suppress the startup splash/fastfetch.

### KDE NumLock on login
- Sets `Keyboard/NumLock=0` (on) in `~/.config/kcminputrc` via `kwriteconfig6` (instead of symlinking the whole file, which holds hardware-specific input settings).
- If `/var/lib/plasmalogin` exists, also sets `Keyboard/NumLock=0` for the Plasma Login greeter.

### `xpad` kernel module
- Copies `system/modules-load.d/xpad.conf` to `/etc/modules-load.d/xpad.conf` (root-owned copy, not a symlink) and loads `xpad`.

### `amdgpu` modprobe option
- Copies `system/modprobe.d/amdgpu.conf` (`options amdgpu cwsr_enable=0`) to `/etc/modprobe.d/amdgpu.conf` (root-owned copy). Takes effect after reboot (or initramfs rebuild if `amdgpu` is loaded early).

### Antigravity global rule
- Symlinks `gemini/GEMINI.md` to `~/.gemini/config/GEMINI.md` so future agent sessions remember this repo and its conventions.

## Pushing updates

```bash
git add -A
git commit -m "Describe change"
git push
```
