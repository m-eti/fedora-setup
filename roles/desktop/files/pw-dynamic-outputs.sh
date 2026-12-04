#!/usr/bin/env bash
#
# Creates virtual PipeWire sinks when several physical outputs are present:
#   all_audio_outputs : plays on every physical output
#   stereo_split_sink : laptop speaker = left channel, monitor = right channel
#
# While a virtual sink is the default sink, the physical sinks are pinned to
# 100% and the virtual sink carries the user's volume. That volume is
# remembered across monitor reconnects (and reboots) in a small state file.
#
# CPU usage notes:
#   * Fully event driven: while nothing happens the script is blocked in `read`.
#   * No polling: a new virtual sink receives its volume as soon as its
#     "new sink" event arrives.
#   * Bursts of events (e.g. dragging the volume slider, hotplug storms) are
#     coalesced and handled in a single pass.
#   * Bash builtins are used instead of grep/awk/head wherever possible.

LAPTOP_SINK="alsa_output.pci-0000_69_00.6.analog-stereo"
MONITOR_SINK="alsa_output.pci-0000_69_00.1.hdmi-stereo"

ALL_PID=""
SPLIT_PID=""
IN_VIRTUAL=0
LAST_REAL_SINK=""
LAST_VIRTUAL_SINK=""
LAST_REAL_VOL=""
REAL_SINKS=()
declare -A SAVED_VOL     # physical sink volumes saved before entering virtual mode
declare -A PENDING_VOL   # virtual sinks still waiting to receive their volume

# Last volume the user set on a virtual sink (survives reconnects and reboots)
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/pw-dynamic-outputs"
STATE_FILE="$STATE_DIR/virtual-volume"
mkdir -p "$STATE_DIR"
VIRT_VOL=""
[[ -r "$STATE_FILE" ]] && read -r VIRT_VOL < "$STATE_FILE"
[[ "$VIRT_VOL" =~ ^[0-9]+%$ ]] || VIRT_VOL=""

cleanup() {
    [[ -n "$ALL_PID" ]] && kill "$ALL_PID" 2>/dev/null
    [[ -n "$SPLIT_PID" ]] && kill "$SPLIT_PID" 2>/dev/null
}
trap cleanup EXIT TERM INT

is_virtual() {
    [[ "$1" == "stereo_split_sink" || "$1" == "all_audio_outputs" ]]
}

is_alive() {
    [[ -n "$1" ]] && kill -0 "$1" 2>/dev/null
}

# Print the first channel volume of a sink, e.g. "40%" (no grep/head needed)
get_vol() {
    local out
    out=$(pactl get-sink-volume "$1" 2>/dev/null) || return 1
    [[ $out =~ ([0-9]+)% ]] && printf '%s' "${BASH_REMATCH[1]}%"
}

# Fill REAL_SINKS with all physical sinks (one pactl call, no awk)
refresh_real_sinks() {
    local name
    REAL_SINKS=()
    while read -r _ name _; do
        [[ -z "$name" ]] && continue
        is_virtual "$name" && continue
        REAL_SINKS+=("$name")
    done < <(pactl list short sinks 2>/dev/null)
}

has_real_sink() {
    local s
    for s in "${REAL_SINKS[@]}"; do
        [[ "$s" == "$1" ]] && return 0
    done
    return 1
}

save_virtual_vol() {
    VIRT_VOL="$1"
    printf '%s\n' "$VIRT_VOL" > "$STATE_FILE" 2>/dev/null
}

# Remember that a freshly started virtual sink still needs its volume.
# If no volume was ever stored, start from the current physical volume.
queue_virtual_vol() {
    if [[ -z "$VIRT_VOL" ]]; then
        local vol
        vol=$(get_vol "${LAST_REAL_SINK:-$LAPTOP_SINK}")
        save_virtual_vol "${vol:-40%}"
    fi
    PENDING_VOL["$1"]=1
}

# Try to give queued virtual sinks their volume; succeeds once the sink exists
apply_pending() {
    local sink
    for sink in "${!PENDING_VOL[@]}"; do
        if pactl set-sink-volume "$sink" "$VIRT_VOL" 2>/dev/null; then
            unset "PENDING_VOL[$sink]"
        fi
    done
}

# Put the remembered virtual volume on the given (already existing) sink
apply_virtual_vol() {
    local vol
    if [[ -z "$VIRT_VOL" ]]; then
        # Nothing stored yet: adopt whatever the sink currently has
        vol=$(get_vol "$1")
        save_virtual_vol "${vol:-40%}"
        return
    fi
    pactl set-sink-volume "$1" "$VIRT_VOL" 2>/dev/null
}

# Keep the last known volume of the default physical sink (used as a fallback)
track_real_vol() {
    local src="${LAST_REAL_SINK:-$LAPTOP_SINK}" vol
    vol=$(get_vol "$src")
    [[ -z "$vol" ]] && return
    LAST_REAL_VOL="$vol"
    SAVED_VOL["$src"]="$vol"
}

# Handle a sink "change" event: remember the user's volume
on_volume_event() {
    local def vol
    if (( IN_VIRTUAL == 1 )); then
        def=$(pactl get-default-sink 2>/dev/null)
        is_virtual "$def" || return
        vol=$(get_vol "$def")
        [[ -z "$vol" || "$vol" == "$VIRT_VOL" ]] && return
        save_virtual_vol "$vol"
    else
        track_real_vol
    fi
}

# Unmute the physical sinks and pin them to 100%.
# For the split sink only the two sinks it actually uses are touched.
pin_real_sinks() {
    local s
    local -a targets
    if [[ "$1" == "stereo_split_sink" ]]; then
        targets=("$LAPTOP_SINK" "$MONITOR_SINK")
    else
        targets=("${REAL_SINKS[@]}")
    fi
    for s in "${targets[@]}"; do
        pactl set-sink-mute "$s" 0 2>/dev/null
        pactl set-sink-volume "$s" 100% 2>/dev/null
    done
}

sync_volumes() {
    local def s vol
    def=$(pactl get-default-sink 2>/dev/null)

    if is_virtual "$def"; then
        refresh_real_sinks
        if (( IN_VIRTUAL == 0 )); then
            # Entering virtual mode: save physical volumes so they can be restored
            for s in "${REAL_SINKS[@]}"; do
                vol=$(get_vol "$s")
                [[ -n "$vol" ]] && SAVED_VOL["$s"]="$vol"
            done
            apply_virtual_vol "$def"
            IN_VIRTUAL=1
        elif [[ "$LAST_VIRTUAL_SINK" != "$def" ]]; then
            # Switched between virtual sinks: both share one remembered volume
            apply_virtual_vol "$def"
        fi
        LAST_VIRTUAL_SINK="$def"
        pin_real_sinks "$def"
    else
        if (( IN_VIRTUAL == 1 )); then
            # Leaving virtual mode: restore the physical volumes
            for s in "${!SAVED_VOL[@]}"; do
                pactl set-sink-volume "$s" "${SAVED_VOL[$s]}" 2>/dev/null
            done
            IN_VIRTUAL=0
            LAST_VIRTUAL_SINK=""
        fi
        if [[ -n "$def" ]]; then
            LAST_REAL_SINK="$def"
            track_real_vol
        fi
    fi
}

update_outputs() {
    refresh_real_sinks

    # Combined sink: needs at least two physical outputs
    if (( ${#REAL_SINKS[@]} >= 2 )); then
        if ! is_alive "$ALL_PID"; then
            pipewire -c "$HOME/.config/pipewire/dynamic/all-outputs.conf" &
            ALL_PID=$!
            queue_virtual_vol all_audio_outputs
        fi
    else
        if is_alive "$ALL_PID"; then
            kill "$ALL_PID" 2>/dev/null
            wait "$ALL_PID" 2>/dev/null
        fi
        ALL_PID=""
        unset 'PENDING_VOL[all_audio_outputs]'
    fi

    # Stereo split sink: needs both the laptop speaker and the monitor
    if has_real_sink "$LAPTOP_SINK" && has_real_sink "$MONITOR_SINK"; then
        if ! is_alive "$SPLIT_PID"; then
            pipewire -c "$HOME/.config/pipewire/dynamic/stereo-split.conf" &
            SPLIT_PID=$!
            queue_virtual_vol stereo_split_sink
        fi
    else
        if is_alive "$SPLIT_PID"; then
            kill "$SPLIT_PID" 2>/dev/null
            wait "$SPLIT_PID" 2>/dev/null
        fi
        SPLIT_PID=""
        unset 'PENDING_VOL[stereo_split_sink]'
    fi

    sync_volumes
}

# Classify one pactl event line into flags for the current burst
classify() {
    case "$1" in
        *"change' on server"*) need_sync=1 ;;
        *"change' on sink"*)   need_vol=1 ;;
        *)                     need_update=1 ;;
    esac
}

# Wait until the PipeWire/PulseAudio server answers (one-time, replaces a blind sleep)
until pactl info >/dev/null 2>&1; do
    sleep 0.5
done

update_outputs

# Process substitution (not a pipe) keeps all state in the main shell,
# so cleanup() can see the PIDs of the pipewire child processes.
while read -r line; do
    need_update=0
    need_sync=0
    need_vol=0
    classify "$line"

    # Coalesce the rest of the burst: wait briefly for follow-up events
    while read -r -t 0.05 line; do
        classify "$line"
    done

    # 1) Give freshly created virtual sinks their volume before anything reads it
    apply_pending
    # 2) Remember the user's latest volume
    (( need_vol )) && on_volume_event
    # 3) React to hotplug / default sink changes
    if (( need_update )); then
        update_outputs
    elif (( need_sync )); then
        sync_volumes
    fi
done < <(pactl subscribe 2>/dev/null | grep --line-buffered -E "Event '(new|remove)' on sink|Event 'change' on (sink|card|server)")
