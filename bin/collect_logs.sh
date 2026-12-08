#!/system/bin/sh
# HyperOS Log Exporter - Log Collection & ZIP Packager
# Author: SagarMahto

set -u

SELECTIONS="${1:-device,display,kernel,logcat,network,wifi,thermal,selinux,audio_cam}"
REDACT="${2:-0}"

OUT_DIR="/sdcard/Download"
[ -d "$OUT_DIR" ] || mkdir -p "$OUT_DIR" 2>/dev/null || OUT_DIR="/data/local/tmp"

DEV_ID="$(getprop ro.product.device 2>/dev/null | tr -cd 'A-Za-z0-9_-' | tr '[:upper:]' '[:lower:]')"
[ -n "$DEV_ID" ] || DEV_ID="$(getprop ro.product.board 2>/dev/null | tr -cd 'A-Za-z0-9_-' | tr '[:upper:]' '[:lower:]')"
[ -n "$DEV_ID" ] || DEV_ID="device"

STAMP="$(date +%Y%m%d_%H%M%S 2>/dev/null || echo '00000000_000000')"
ZIP_NAME="logs_${STAMP}_${DEV_ID}.zip"
ZIP_PATH="${OUT_DIR}/${ZIP_NAME}"

WORK_DIR="/data/local/tmp/hos_log_export_$$"
rm -rf "$WORK_DIR" 2>/dev/null || true
mkdir -p "$WORK_DIR" || {
    echo "{\"ok\":false,\"error\":\"Cannot create temp directory $WORK_DIR\"}"
    exit 1
}

cleanup() {
    rm -rf "$WORK_DIR" 2>/dev/null || true
}
trap cleanup EXIT

has_cat() {
    case ",$SELECTIONS," in
        *,"$1",*) return 0 ;;
        *) return 1 ;;
    esac
}

redact_stream() {
    if [ "$REDACT" = "1" ]; then
        sed -E \
            -e 's/([0-9]{1,3}\.){3}[0-9]{1,3}/[REDACTED_IP]/g' \
            -e 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/[REDACTED_MAC]/g'
    else
        cat
    fi
}

FILE_COUNT=0
add_header() {
    printf "=== %s (%s | %s) ===\n\n" "$1" "$DEV_ID" "$STAMP"
}

# Summary metadata (always included)
{
    add_header "EXPORT SUMMARY"
    echo "Device ID   : $DEV_ID"
    echo "Model       : $(getprop ro.product.model 2>/dev/null)"
    echo "Mod Device  : $(getprop ro.product.mod_device 2>/dev/null)"
    echo "Android     : $(getprop ro.build.version.release 2>/dev/null) (SDK $(getprop ro.build.version.sdk 2>/dev/null))"
    echo "ROM Build   : $(getprop ro.build.display.id 2>/dev/null)"
    echo "Incremental : $(getprop ro.build.version.incremental 2>/dev/null)"
    echo "Kernel      : $(uname -a 2>/dev/null)"
    echo "Timestamp   : $STAMP"
    echo "Selected    : $SELECTIONS"
    echo "Redact IP/MAC: $REDACT"
} > "$WORK_DIR/00_summary.txt"
FILE_COUNT=$((FILE_COUNT + 1))

if has_cat "device"; then
    {
        add_header "DEVICE & SYSTEM INFO"
        echo "--- getprop ---"
        getprop 2>/dev/null | redact_stream
        echo ""
        echo "--- df -h ---"
        df -h 2>/dev/null
        echo ""
        echo "--- free -m ---"
        free -m 2>/dev/null
        echo ""
        echo "--- uptime ---"
        uptime 2>/dev/null
        echo ""
        echo "--- ps -A ---"
        ps -A 2>/dev/null
    } > "$WORK_DIR/01_device_info.txt"
    FILE_COUNT=$((FILE_COUNT + 1))
fi

if has_cat "display"; then
    {
        add_header "DISPLAY & GRAPHICS"
        echo "--- SurfaceFlinger ---"
        dumpsys SurfaceFlinger 2>/dev/null
    } > "$WORK_DIR/02_display_surfaceflinger.txt"
    FILE_COUNT=$((FILE_COUNT + 1))

    {
        add_header "DISPLAY SERVICE & LAUNCHER GFXINFO"
        dumpsys display 2>/dev/null
        echo ""
        echo "--- gfxinfo com.miui.home ---"
        dumpsys gfxinfo com.miui.home 2>/dev/null
        echo ""
        echo "--- gfxinfo com.android.systemui ---"
        dumpsys gfxinfo com.android.systemui 2>/dev/null
    } > "$WORK_DIR/02_display_gfxinfo.txt"
    FILE_COUNT=$((FILE_COUNT + 1))
fi

if has_cat "kernel"; then
    {
        add_header "KERNEL DMESG"
        dmesg 2>/dev/null
    } > "$WORK_DIR/03_kernel_dmesg.txt"
    FILE_COUNT=$((FILE_COUNT + 1))

    {
        add_header "KERNEL MEMORY, PSI & PSTORE"
        echo "--- /proc/meminfo ---"
        cat /proc/meminfo 2>/dev/null
        echo ""
        echo "--- /proc/swaps ---"
        cat /proc/swaps 2>/dev/null
        echo ""
        echo "--- /proc/pressure/memory ---"
        cat /proc/pressure/memory 2>/dev/null
        echo "--- /proc/pressure/io ---"
        cat /proc/pressure/io 2>/dev/null
        echo "--- /proc/pressure/cpu ---"
        cat /proc/pressure/cpu 2>/dev/null
        echo ""
        echo "--- /sys/fs/pstore ---"
        ls -la /sys/fs/pstore 2>/dev/null
        for p in /sys/fs/pstore/*; do
            [ -f "$p" ] && echo "=== $p ===" && cat "$p" 2>/dev/null
        done
    } > "$WORK_DIR/03_kernel_mem_psi.txt"
    FILE_COUNT=$((FILE_COUNT + 1))
fi

if has_cat "logcat"; then
    {
        add_header "LOGCAT CRASH BUFFER"
        logcat -d -b crash 2>/dev/null
    } > "$WORK_DIR/04_logcat_crash.txt"
    FILE_COUNT=$((FILE_COUNT + 1))

    {
        add_header "LOGCAT ERRORS (*:E)"
        logcat -d -b main,system,events *:E 2>/dev/null | redact_stream
    } > "$WORK_DIR/04_logcat_errors.txt"
    FILE_COUNT=$((FILE_COUNT + 1))

    {
        add_header "LOGCAT FULL (main,system,events)"
        logcat -d -b main,system,events 2>/dev/null | redact_stream
    } > "$WORK_DIR/04_logcat_full.txt"
    FILE_COUNT=$((FILE_COUNT + 1))
fi

if has_cat "network"; then
    {
        add_header "IP & NETWORK INTERFACES"
        echo "--- ip addr ---"
        ip addr 2>/dev/null | redact_stream
        echo ""
        echo "--- ip route ---"
        ip route 2>/dev/null | redact_stream
        echo ""
        echo "--- ip rule ---"
        ip rule 2>/dev/null
        echo ""
        echo "--- net props ---"
        getprop 2>/dev/null | grep -iE 'dns|net\.|ril\.|gsm\.|telephony' | redact_stream
        echo ""
        echo "--- dumpsys connectivity ---"
        dumpsys connectivity 2>/dev/null | head -n 400 | redact_stream
    } > "$WORK_DIR/05_network_ip.txt"
    FILE_COUNT=$((FILE_COUNT + 1))
fi

if has_cat "wifi"; then
    {
        add_header "WIFI LOGS"
        echo "--- /proc/net/wireless ---"
        cat /proc/net/wireless 2>/dev/null
        echo ""
        echo "--- dumpsys wifi ---"
        dumpsys wifi 2>/dev/null | redact_stream
    } > "$WORK_DIR/06_wifi.txt"
    FILE_COUNT=$((FILE_COUNT + 1))
fi

if has_cat "thermal"; then
    {
        add_header "THERMAL ZONES & BATTERY"
        for z in /sys/class/thermal/thermal_zone*; do
            [ -d "$z" ] || continue
            echo "$(basename "$z"): type=$(cat "$z/type" 2>/dev/null) temp=$(cat "$z/temp" 2>/dev/null) mode=$(cat "$z/mode" 2>/dev/null)"
        done
        echo ""
        echo "--- thermal_message ---"
        ls -la /sys/class/thermal/thermal_message 2>/dev/null
        for f in /sys/class/thermal/thermal_message/*; do
            [ -f "$f" ] && echo "$(basename "$f")=$(cat "$f" 2>/dev/null)"
        done
        echo ""
        echo "--- cooling_device ---"
        for c in /sys/class/thermal/cooling_device*; do
            [ -d "$c" ] || continue
            echo "$(basename "$c"): type=$(cat "$c/type" 2>/dev/null) cur=$(cat "$c/cur_state" 2>/dev/null)/$(cat "$c/max_state" 2>/dev/null)"
        done
        echo ""
        echo "--- dumpsys thermalservice ---"
        dumpsys thermalservice 2>/dev/null
        echo ""
        echo "--- dumpsys battery ---"
        dumpsys battery 2>/dev/null
    } > "$WORK_DIR/07_thermal_battery.txt"
    FILE_COUNT=$((FILE_COUNT + 1))
fi

if has_cat "selinux"; then
    {
        add_header "SELINUX & AVC DENIALS"
        echo "Enforce: $(getenforce 2>/dev/null)"
        echo ""
        echo "--- dmesg avc ---"
        dmesg 2>/dev/null | grep -i "avc:"
        echo ""
        echo "--- logcat avc ---"
        logcat -d -b main,system 2>/dev/null | grep -i "avc:"
    } > "$WORK_DIR/08_selinux_avc.txt"
    FILE_COUNT=$((FILE_COUNT + 1))
fi

if has_cat "audio_cam"; then
    {
        add_header "AUDIO & CAMERA"
        echo "--- dumpsys audio ---"
        dumpsys audio 2>/dev/null | head -n 300
        echo ""
        echo "--- dumpsys media.camera ---"
        dumpsys media.camera 2>/dev/null | head -n 300
    } > "$WORK_DIR/09_audio_camera.txt"
    FILE_COUNT=$((FILE_COUNT + 1))
fi

# Emit 16-bit or 32-bit little-endian raw bytes
le16() {
    v=$1
    b0=$((v & 255))
    b1=$(((v >> 8) & 255))
    printf "\\$(printf '%03o' $b0)\\$(printf '%03o' $b1)"
}

le32() {
    v=$1
    b0=$((v & 255))
    b1=$(((v >> 8) & 255))
    b2=$(((v >> 16) & 255))
    b3=$(((v >> 24) & 255))
    printf "\\$(printf '%03o' $b0)\\$(printf '%03o' $b1)\\$(printf '%03o' $b2)\\$(printf '%03o' $b3)"
}

# Pure-shell DEFLATE ZIP builder (uses stdin gzip -> 10B header + raw DEFLATE + 8B CRC32/ISIZE)
build_zip_from_dir() {
    src_dir="$1"
    out_zip="$2"

    if command -v zip >/dev/null 2>&1; then
        (cd "$src_dir" && zip -r -q "$out_zip" .) && return 0
    fi

    rm -f "$out_zip"
    cd_file="$WORK_DIR/.cd.bin"
    gz_tmp="$WORK_DIR/.entry.gz"
    : > "$out_zip"
    : > "$cd_file"
    offset=0
    count=0

    for f in "$src_dir"/*; do
        [ -f "$f" ] || continue
        name="$(basename "$f")"
        nlen=${#name}
        uncomp_sz=$(wc -c < "$f" | tr -d ' ')
        gzip -c < "$f" > "$gz_tmp"
        gz_sz=$(wc -c < "$gz_tmp" | tr -d ' ')
        comp_sz=$((gz_sz - 18))

        # Local File Header (30 bytes + name)
        {
            printf 'PK\003\004'
            le16 20
            le16 0
            le16 8
            le16 0
            le16 0
            dd if="$gz_tmp" bs=1 skip=$((gz_sz - 8)) count=4 2>/dev/null
            le32 "$comp_sz"
            le32 "$uncomp_sz"
            le16 "$nlen"
            le16 0
            printf '%s' "$name"
        } >> "$out_zip"

        # Raw DEFLATE payload (skip 10-byte gzip header, strip 8-byte trailer)
        tail -c +11 "$gz_tmp" | head -c "$comp_sz" >> "$out_zip"

        # Central Directory Entry (46 bytes + name)
        {
            printf 'PK\001\002'
            le16 20
            le16 20
            le16 0
            le16 8
            le16 0
            le16 0
            dd if="$gz_tmp" bs=1 skip=$((gz_sz - 8)) count=4 2>/dev/null
            le32 "$comp_sz"
            le32 "$uncomp_sz"
            le16 "$nlen"
            le16 0
            le16 0
            le16 0
            le16 0
            le32 0
            le32 "$offset"
            printf '%s' "$name"
        } >> "$cd_file"

        offset=$((offset + 30 + nlen + comp_sz))
        count=$((count + 1))
    done

    cd_sz=$(wc -c < "$cd_file" | tr -d ' ')
    cat "$cd_file" >> "$out_zip"

    # End of Central Directory (22 bytes)
    {
        printf 'PK\005\006'
        le16 0
        le16 0
        le16 "$count"
        le16 "$count"
        le32 "$cd_sz"
        le32 "$offset"
        le16 0
    } >> "$out_zip"

    rm -f "$cd_file" "$gz_tmp"
}

build_zip_from_dir "$WORK_DIR" "$ZIP_PATH"
chmod 0644 "$ZIP_PATH" 2>/dev/null || true

if [ -f "$ZIP_PATH" ]; then
    ZIP_BYTES=$(wc -c < "$ZIP_PATH" | tr -d ' ')
    echo "{\"ok\":true,\"path\":\"$ZIP_PATH\",\"name\":\"$ZIP_NAME\",\"bytes\":$ZIP_BYTES,\"files\":$FILE_COUNT,\"device\":\"$DEV_ID\"}"
    exit 0
else
    echo "{\"ok\":false,\"error\":\"Failed to write $ZIP_PATH\"}"
    exit 1
fi
