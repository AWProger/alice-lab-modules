#!/bin/sh
# Alice-Lab | Lite 2 Plum EVT2 | one read-only snapshot, no audio capture.
# The ALSA counters are frame positions, not proof of speech or audibility.
set -u
PATH=/bin:/usr/bin:/sbin:/usr/sbin
LC_ALL=C
export PATH LC_ALL

if [ "$(tr -d '\000' 2>/dev/null </proc/device-tree/model)" != 'Yandex Plum EVT2' ]; then
    printf '%s\n' '{"error":"unsupported_device"}'
    exit 1
fi

# Read only named GPIO inputs. No GPIO export or trigger changes.
gpio_level() {
    awk -v key="$1" '
        $0 ~ ("[|][[:space:]]*" key "[[:space:]]*\\)") {
            seen++
            sub(/^.*\)[[:space:]]*/, "")
            if ($1=="in" && ($2=="hi" || $2=="lo")) bit=$2
        }
        END { print (seen==1 && bit!="" ? bit : "unknown") }
    ' 2>/dev/null /sys/kernel/debug/gpio || printf unknown
}

pcm_status() {
    awk '
        /^closed$/ {state="CLOSED"}
        $1=="state:" && $2 ~ /^(OPEN|SETUP|PREPARED|RUNNING|XRUN|DRAINING|PAUSED|SUSPENDED|DISCONNECTED)$/ {state=$2}
        $1=="hw_ptr" && $NF ~ /^[0-9]+$/ {frames=$NF}
        $1=="avail_max" && $NF ~ /^[0-9]+$/ {peak=$NF}
        END {
            printf "{\"state\":\"%s\",\"hw_frames\":%s,\"avail_max\":%s}", \
                (state ? state : "UNKNOWN"), (frames!="" ? frames : "null"), (peak!="" ? peak : "null")
        }
    ' 2>/dev/null "/proc/asound/card0/pcm$1/sub0/status" || printf null
}

# TTS1 uses CLOCK_MONOTONIC, unlike /proc/uptime which includes suspension.
# Never infer lease expiry from wall time or expose the timestamp.
lease_state() {
    path=/data/opt/alice-voice/tts.lease
    if [ ! -x /data/opt/alice-voice ] || [ -L "$path" ]; then
        printf unknown
    elif [ ! -e "$path" ]; then
        printf absent
    elif [ -f "$path" ] && [ -r "$path" ]; then
        head -c 48 "$path" 2>/dev/null | awk '
            NR==1 && /^TTS1 [0-9]+$/ && length($2)<=14 {valid=1}
            END {print (NR==1 && valid ? "present" : "invalid")}
        '
    else
        printf unknown
    fi
}

printf '{"schema":1,"mute_switch_gpio":"%s","mute_key_gpio":"%s","tts_lease":"%s","playback":%s,"capture":%s,"pdm":%s}\n' \
    "$(gpio_level mute-switch)" "$(gpio_level mute-key)" "$(lease_state)" \
    "$(pcm_status 0p)" "$(pcm_status 0c)" "$(pcm_status 1c)"
