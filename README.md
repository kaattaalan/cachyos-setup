# cachyos-setup

Personal CachyOS/Arch Linux setup scripts, utilities, and package list for bootstrapping a fresh install in one go.

## Layout

```text
cachyos-setup/
├── install.sh                       # One-command bootstrap (packages + symlinks)
├── packages/
│   └── pacman.txt                   # Packages installed via pacman --needed
└── bitlk-vhd/
    ├── bitlk-vhd.sh                 # -> ~/.local/bin/bitlk-vhd.sh
    └── bitlocker-vhd.desktop        # -> ~/.local/share/kio/servicemenus/bitlocker-vhd.desktop
```

## Quick start (fresh install)

```bash
git clone https://github.com/kaattaalan/cachyos-setup.git ~/Projects/cachyos-setup
cd ~/Projects/cachyos-setup
./install.sh
```

To link files without installing packages:

```bash
./install.sh --no-packages
```

Existing non-symlink files at target paths are backed up to `<file>.bak.<timestamp>` before linking.

## Included tools

### `bitlk-vhd` (Dolphin right-click BitLocker VHD/VHDX mounter)
- Right-click a `.vhd` or `.vhdx` in Dolphin → **BitLocker VHD → Mount (Read-Write)** or **Unmount**.
- Uses native KDE dialogs (`kdialog` password prompt + `pkexec` Polkit prompt), piping the key straight to `cryptsetup --key-file=-` over stdin (never written to disk or passed in argv).
- Attaches via `qemu-nbd --cache=writethrough` inside a transient `systemd-run` unit ordered after the backing drive's mount unit, so clean shutdowns/reboots unmount, close BitLocker, and disconnect NBD in order before the backing drive unmounts.
- Note: No script protects against sudden power loss or unplugging the drive while mounted—always click **Unmount** first.

## Pushing updates

```bash
git add -A
git commit -m "Describe change"
git push
```
