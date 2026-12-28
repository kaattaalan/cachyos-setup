#!/usr/bin/env bash
set -euo pipefail

ACTION="${1:-}"
VHD_INPUT="${2:-}"
SELF="$(realpath -- "${BASH_SOURCE[0]}")"

notify_ok() {
    local title="$1"
    local body="$2"
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -i drive-harddisk-encrypted "$title" "$body" 2>/dev/null || true
    fi
}

show_error() {
    local msg="$1"
    if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] && command -v kdialog >/dev/null 2>&1; then
        kdialog --title "BitLocker VHD" --error "$msg" 2>/dev/null || true
    else
        echo "Error: $msg" >&2
    fi
}

if [[ -z "$ACTION" || -z "$VHD_INPUT" ]]; then
    show_error "Usage: $0 <mount|unmount> <path-to-vhd>"
    exit 1
fi

if [[ ! -f "$VHD_INPUT" ]]; then
    show_error "File not found: $VHD_INPUT"
    exit 1
fi

VHD="$(realpath -- "$VHD_INPUT")"
ID="$(printf '%s' "$VHD" | sha256sum | cut -c1-12)"
SAFE_BASE="$(basename -- "$VHD" | tr -cd 'A-Za-z0-9._-' | cut -c1-32)"
[[ -z "$SAFE_BASE" ]] && SAFE_BASE="vhd"

UNIT="bitlk-vhd-${ID}.service"
MAPPER="bitlk_${ID}"
MNT="/mnt/bitlk/${SAFE_BASE}-${ID}"
STATE_DIR="/run/bitlk-vhd"
STATE="${STATE_DIR}/${ID}.state"

read_state_field() {
    local key="$1"
    [[ -f "$STATE" ]] || return 1
    awk -F= -v k="$key" '$1 == k { print substr($0, length(k) + 2); exit }' "$STATE"
}

unit_exists() {
    local unit="$1"
    systemctl is-active --quiet "$unit" 2>/dev/null \
        || systemctl list-units --full --all --plain --no-legend "$unit" 2>/dev/null | grep -q "^${unit} "
}

root_cleanup_partial() {
    local nbd="$1"
    local mapper="$2"
    local mnt="$3"
    local unit="$4"
    if mountpoint -q "$mnt" 2>/dev/null; then
        umount "$mnt" 2>/dev/null || true
    fi
    if [[ -e "/dev/mapper/$mapper" ]]; then
        cryptsetup close "$mapper" 2>/dev/null || true
    fi
    if unit_exists "$unit"; then
        systemctl stop "$unit" 2>/dev/null || true
    elif [[ -n "$nbd" ]]; then
        qemu-nbd --disconnect "$nbd" 2>/dev/null || true
    fi
    rmdir "$mnt" 2>/dev/null || true
    rm -f "$STATE" 2>/dev/null || true
}

find_free_nbd() {
    local i dev size
    for i in $(seq 0 15); do
        dev="/dev/nbd${i}"
        [[ -b "$dev" ]] || continue
        if [[ -f "/sys/block/nbd${i}/pid" ]]; then
            continue
        fi
        size="$(cat "/sys/block/nbd${i}/size" 2>/dev/null || echo 1)"
        if [[ "$size" == "0" ]]; then
            echo "$dev"
            return 0
        fi
    done
    return 1
}

root_mount() {
    # Runs as root via pkexec. Reads BitLocker password/recovery key from stdin
    # and passes it straight to cryptsetup --key-file=- (never touches disk or argv).
    # All commands before cryptsetup redirect stdin from /dev/null so stdin is preserved.
    command -v qemu-nbd >/dev/null 2>&1 || { echo "qemu-nbd not found. Install it: sudo pacman -S qemu-img" >&2; exit 1; }
    command -v cryptsetup >/dev/null 2>&1 || { echo "cryptsetup not found." >&2; exit 1; }
    command -v systemd-run >/dev/null 2>&1 || { echo "systemd-run not found." >&2; exit 1; }
    command -v findmnt >/dev/null 2>&1 || { echo "findmnt not found." >&2; exit 1; }
    command -v systemd-escape >/dev/null 2>&1 || { echo "systemd-escape not found." >&2; exit 1; }

    if [[ -f "$STATE" ]]; then
        local existing_mnt
        existing_mnt="$(read_state_field MNT </dev/null || true)"
        if [[ -n "$existing_mnt" ]] && mountpoint -q "$existing_mnt" 2>/dev/null; then
            echo "$existing_mnt"
            exit 0
        else
            root_cleanup_partial "$(read_state_field NBD </dev/null || true)" "$MAPPER" "${existing_mnt:-$MNT}" "$UNIT" </dev/null
        fi
    fi

    modprobe nbd max_part=8 </dev/null || { echo "Failed to load nbd kernel module." >&2; exit 1; }
    local nbd
    nbd="$(find_free_nbd </dev/null)" || { echo "No free /dev/nbdX device available." >&2; exit 1; }

    # Resolve the backing mount unit explicitly so paths with spaces (e.g. "Mass Storage") work.
    # Double backslashes because systemd-run unescapes --property= values (otherwise \x20 -> x20).
    local backing_mnt mount_unit mount_unit_prop
    backing_mnt="$(findmnt -n -o TARGET --target "$VHD" </dev/null)" || { echo "Could not detect backing mount for $VHD" >&2; exit 1; }
    mount_unit="$(systemd-escape --path --suffix=mount "$backing_mnt" </dev/null)"
    mount_unit_prop="${mount_unit//\\/\\\\}"

    systemctl reset-failed "$UNIT" </dev/null 2>/dev/null || true

    # ExecStop invokes only system binaries (no callback to this user-writable script).
    local stop_cmd
    stop_cmd="/usr/bin/sh -c 'if /usr/bin/mountpoint -q ${MNT}; then /usr/bin/sync -f ${MNT} || true; /usr/bin/umount ${MNT} || true; fi; if [ -e /dev/mapper/${MAPPER} ]; then /usr/bin/cryptsetup close ${MAPPER} || true; fi; /usr/bin/qemu-nbd --disconnect ${nbd} || true; /usr/bin/rmdir ${MNT} 2>/dev/null || true; /usr/bin/rm -f ${STATE}'"

    local run_args=(
        --unit="$UNIT"
        --description="BitLocker VHD ($SAFE_BASE)"
        --property="Type=forking"
        --property="RemainAfterExit=yes"
        --property="TimeoutStopSec=45"
        --property="KillMode=mixed"
        --property="ExecStop=${stop_cmd}"
    )
    if [[ "$mount_unit" != "-.mount" ]]; then
        run_args+=(--property="Requires=${mount_unit_prop}" --property="After=${mount_unit_prop}")
    fi

    if ! systemd-run "${run_args[@]}" -- /usr/bin/qemu-nbd --cache=writethrough --connect="$nbd" "$VHD" </dev/null >/dev/null; then
        echo "Failed to attach VHD with qemu-nbd." >&2
        exit 1
    fi

    mkdir -p "$STATE_DIR" </dev/null
    printf 'VHD=%s\nNBD=%s\nMAPPER=%s\nMNT=%s\nUNIT=%s\n' \
        "$VHD" "$nbd" "$MAPPER" "$MNT" "$UNIT" > "$STATE"

    udevadm settle </dev/null 2>/dev/null || true
    sleep 0.5

    local parts=()
    mapfile -t parts < <(lsblk -rn -o PATH,FSTYPE "$nbd" </dev/null | awk '$2 == "BitLocker" { print $1 }')

    local part=""
    if [[ "${#parts[@]}" -eq 1 ]]; then
        part="${parts[0]}"
    elif [[ "${#parts[@]}" -gt 1 ]]; then
        root_cleanup_partial "$nbd" "$MAPPER" "$MNT" "$UNIT" </dev/null
        echo "Multiple BitLocker partitions found (${parts[*]}). This image needs manual selection." >&2
        exit 1
    else
        local layout
        layout="$(lsblk -f "$nbd" </dev/null 2>&1 || true)"
        root_cleanup_partial "$nbd" "$MAPPER" "$MNT" "$UNIT" </dev/null
        printf 'No BitLocker partition found inside this VHD.\n\n%s\n' "$layout" >&2
        exit 1
    fi

    if ! cryptsetup open --type bitlk --key-file=- "$part" "$MAPPER"; then
        root_cleanup_partial "$nbd" "$MAPPER" "$MNT" "$UNIT" </dev/null
        echo "Failed to unlock BitLocker partition (wrong password or recovery key?)." >&2
        exit 1
    fi

    mkdir -p "$MNT" </dev/null

    local target_uid target_gid fstype mount_opts
    target_uid="${PKEXEC_UID:-$(id -u </dev/null)}"
    target_gid="$(id -g "$target_uid" </dev/null 2>/dev/null || id -g </dev/null)"
    fstype="$(blkid -o value -s TYPE "/dev/mapper/$MAPPER" </dev/null 2>/dev/null || lsblk -rn -o FSTYPE "/dev/mapper/$MAPPER" </dev/null 2>/dev/null | head -n1 || true)"

    case "$fstype" in
        ntfs|ntfs3)
            mount_opts="rw,uid=${target_uid},gid=${target_gid},dmask=0022,fmask=0133,iocharset=utf8,windows_names"
            ;;
        exfat|vfat)
            mount_opts="rw,uid=${target_uid},gid=${target_gid},dmask=0022,fmask=0133"
            ;;
        *)
            mount_opts="rw"
            ;;
    esac

    if ! mount -o "$mount_opts" "/dev/mapper/$MAPPER" "$MNT" </dev/null; then
        root_cleanup_partial "$nbd" "$MAPPER" "$MNT" "$UNIT" </dev/null
        echo "Failed to mount decrypted filesystem read-write. If NTFS is marked dirty from an unsafe shutdown, repair it with chkdsk in Windows first." >&2
        exit 1
    fi

    echo "$MNT"
}

root_unmount() {
    local nbd=""
    local mapper="$MAPPER"
    local mnt="$MNT"
    local unit="$UNIT"

    if [[ -f "$STATE" ]]; then
        nbd="$(read_state_field NBD || true)"
        mapper="$(read_state_field MAPPER || echo "$MAPPER")"
        mnt="$(read_state_field MNT || echo "$MNT")"
        unit="$(read_state_field UNIT || echo "$UNIT")"
    fi

    if mountpoint -q "$mnt" 2>/dev/null; then
        sync -f "$mnt" 2>/dev/null || true
        if ! umount "$mnt"; then
            echo "Could not unmount $mnt. Close any open files or Dolphin tabs in it and try again." >&2
            exit 1
        fi
    fi

    if unit_exists "$unit"; then
        if ! systemctl stop "$unit"; then
            echo "Failed to stop $unit." >&2
            exit 1
        fi
    else
        if [[ -e "/dev/mapper/$mapper" ]]; then
            cryptsetup close "$mapper" || { echo "Failed to close /dev/mapper/$mapper." >&2; exit 1; }
        fi
        if [[ -n "$nbd" && "$nbd" == /dev/nbd* ]]; then
            qemu-nbd --disconnect "$nbd" 2>/dev/null || true
        fi
        rm -f "$STATE" 2>/dev/null || true
    fi

    if [[ -d "$mnt" ]] && ! mountpoint -q "$mnt" 2>/dev/null; then
        rmdir "$mnt" 2>/dev/null || true
    fi
}

user_mount() {
    # Skip all prompts if already mounted.
    if [[ -f "$STATE" ]]; then
        local existing_mnt
        existing_mnt="$(read_state_field MNT || true)"
        if [[ -n "$existing_mnt" ]] && mountpoint -q "$existing_mnt" 2>/dev/null; then
            notify_ok "BitLocker VHD Already Mounted" "$existing_mnt"
            if command -v dolphin >/dev/null 2>&1; then
                nohup setsid dolphin "$existing_mnt" >/dev/null 2>&1 &
            fi
            exit 0
        fi
    fi

    local key=""
    if ! key="$(kdialog --title "BitLocker VHD" --password "Enter BitLocker password or 48-digit recovery key for:
$(basename -- "$VHD")")"; then
        exit 0
    fi
    if [[ -z "$key" ]]; then
        exit 0
    fi

    local err_file out_mnt rc
    err_file="$(mktemp)"
    if out_mnt="$(printf '%s' "$key" | pkexec "$SELF" _root-mount "$VHD" 2>"$err_file")"; then
        unset key
        rm -f "$err_file"
        notify_ok "BitLocker VHD Mounted" "Read-write at $out_mnt"
        if command -v dolphin >/dev/null 2>&1; then
            nohup setsid dolphin "$out_mnt" >/dev/null 2>&1 &
        fi
    else
        rc=$?
        unset key
        local err_msg
        err_msg="$(cat "$err_file" 2>/dev/null || true)"
        rm -f "$err_file"
        # pkexec exits 126 when the user cancels the Polkit dialog.
        if [[ "$rc" -eq 126 ]]; then
            exit 0
        fi
        show_error "${err_msg:-Mount failed (exit code $rc).}"
        exit "$rc"
    fi
}

user_unmount() {
    local err_file rc
    err_file="$(mktemp)"
    if pkexec "$SELF" _root-unmount "$VHD" 2>"$err_file"; then
        rm -f "$err_file"
        notify_ok "BitLocker VHD Unmounted" "Safely closed and disconnected."
    else
        rc=$?
        local err_msg
        err_msg="$(cat "$err_file" 2>/dev/null || true)"
        rm -f "$err_file"
        if [[ "$rc" -eq 126 ]]; then
            exit 0
        fi
        show_error "${err_msg:-Unmount failed (exit code $rc).}"
        exit "$rc"
    fi
}

case "$ACTION" in
    mount) user_mount ;;
    unmount) user_unmount ;;
    _root-mount) root_mount ;;
    _root-unmount) root_unmount ;;
    *)
        show_error "Unknown action: $ACTION"
        exit 1
        ;;
esac
