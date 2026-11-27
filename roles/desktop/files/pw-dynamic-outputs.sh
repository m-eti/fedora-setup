#!/usr/bin/env bash
ALL_PID=""
SPLIT_PID=""
IN_VIRTUAL=0
LAST_REAL_SINK=""
LAST_VIRTUAL_SINK=""
LAST_SYNCED_VOL=""
declare -A SAVED_VOL

LAPTOP_SINK="alsa_output.pci-0000_69_00.6.analog-stereo"
MONITOR_SINK="alsa_output.pci-0000_69_00.1.hdmi-stereo"

cleanup() {
    [[ -n "$ALL_PID" ]] && kill "$ALL_PID" 2>/dev/null
    [[ -n "$SPLIT_PID" ]] && kill "$SPLIT_PID" 2>/dev/null
}
trap cleanup EXIT TERM INT

get_real_sinks() {
    pactl list short sinks 2>/dev/null | awk '$2 != "all_audio_outputs" && $2 != "stereo_split_sink" {print $2}'
}

get_vol() {
    pactl get-sink-volume "$1" 2>/dev/null | grep -oE '[0-9]+%' | head -n1
}

pre_sync_virtual() {
    # Keep virtual sinks matched to the active real sink volume ahead of time
    (( IN_VIRTUAL == 1 )) && return
    local src="${LAST_REAL_SINK:-$LAPTOP_SINK}"
    local vol
    vol=$(get_vol "$src")
    [[ -z "$vol" || "$vol" == "$LAST_SYNCED_VOL" ]] && return

    LAST_SYNCED_VOL="$vol"
    SAVED_VOL["$src"]="$vol"
    [[ -n "$ALL_PID" ]] && pactl set-sink-volume all_audio_outputs "$vol" 2>/dev/null
    [[ -n "$SPLIT_PID" ]] && pactl set-sink-volume stereo_split_sink "$vol" 2>/dev/null
}

sync_volumes() {
    local def s vol target_vol
    def=$(pactl get-default-sink 2>/dev/null)

    if [[ "$def" == "stereo_split_sink" || "$def" == "all_audio_outputs" ]]; then
        if (( IN_VIRTUAL == 0 )); then
            while read -r s; do
                [[ -z "$s" ]] && continue
                vol=$(get_vol "$s")
                [[ -n "$vol" ]] && SAVED_VOL["$s"]="$vol"
            done < <(get_real_sinks)

            target_vol="${LAST_SYNCED_VOL:-${SAVED_VOL[$LAPTOP_SINK]:-40%}}"
            pactl set-sink-volume "$def" "$target_vol" 2>/dev/null
            IN_VIRTUAL=1
        elif [[ -n "$LAST_VIRTUAL_SINK" && "$LAST_VIRTUAL_SINK" != "$def" ]]; then
            target_vol=$(get_vol "$LAST_VIRTUAL_SINK")
            [[ -n "$target_vol" ]] && pactl set-sink-volume "$def" "$target_vol" 2>/dev/null
        fi

        LAST_VIRTUAL_SINK="$def"

        if [[ "$def" == "stereo_split_sink" ]]; then
            for s in "$LAPTOP_SINK" "$MONITOR_SINK"; do
                pactl set-sink-mute "$s" 0 2>/dev/null
                pactl set-sink-volume "$s" 100% 2>/dev/null
            done
        else
            while read -r s; do
                [[ -z "$s" ]] && continue
                pactl set-sink-mute "$s" 0 2>/dev/null
                pactl set-sink-volume "$s" 100% 2>/dev/null
            done < <(get_real_sinks)
        fi
    else
        if (( IN_VIRTUAL == 1 )); then
            for s in "${!SAVED_VOL[@]}"; do
                pactl set-sink-volume "$s" "${SAVED_VOL[$s]}" 2>/dev/null
            done
            IN_VIRTUAL=0
            LAST_VIRTUAL_SINK=""
        fi
        if [[ -n "$def" ]]; then
            LAST_REAL_SINK="$def"
            LAST_SYNCED_VOL=""
            pre_sync_virtual
        fi
    fi
}

update_outputs() {
    local real_sinks count has_laptop has_monitor init_vol
    real_sinks=$(get_real_sinks)
    count=$(printf "%s\n" "$real_sinks" | grep -c . || true)
    has_laptop=$(printf "%s\n" "$real_sinks" | grep -Fx "$LAPTOP_SINK" || true)
    has_monitor=$(printf "%s\n" "$real_sinks" | grep -Fx "$MONITOR_SINK" || true)
    init_vol=$(get_vol "${LAST_REAL_SINK:-$LAPTOP_SINK}")
    init_vol="${init_vol:-40%}"

    if (( count >= 2 )); then
        if [[ -z "$ALL_PID" ]] || ! kill -0 "$ALL_PID" 2>/dev/null; then
            pipewire -c "$HOME/.config/pipewire/dynamic/all-outputs.conf" &
            ALL_PID=$!
            sleep 0.2
            pactl set-sink-volume all_audio_outputs "$init_vol" 2>/dev/null
        fi
    else
        if [[ -n "$ALL_PID" ]] && kill -0 "$ALL_PID" 2>/dev/null; then
            kill "$ALL_PID" 2>/dev/null
            wait "$ALL_PID" 2>/dev/null || true
        fi
        ALL_PID=""
    fi

    if [[ -n "$has_laptop" && -n "$has_monitor" ]]; then
        if [[ -z "$SPLIT_PID" ]] || ! kill -0 "$SPLIT_PID" 2>/dev/null; then
            pipewire -c "$HOME/.config/pipewire/dynamic/stereo-split.conf" &
            SPLIT_PID=$!
            sleep 0.2
            pactl set-sink-volume stereo_split_sink "$init_vol" 2>/dev/null
        fi
    else
        if [[ -n "$SPLIT_PID" ]] && kill -0 "$SPLIT_PID" 2>/dev/null; then
            kill "$SPLIT_PID" 2>/dev/null
            wait "$SPLIT_PID" 2>/dev/null || true
        fi
        SPLIT_PID=""
    fi

    sync_volumes
}

sleep 1
update_outputs

pactl subscribe 2>/dev/null | grep --line-buffered -E "Event '(new|remove)' on sink|Event 'change' on (sink|card|server)" | while read -r line; do
    if [[ "$line" == *"change' on server"* ]]; then
        sync_volumes
    elif [[ "$line" == *"change' on sink"* ]]; then
        pre_sync_virtual
    else
        sleep 0.2
        update_outputs
    fi
done
