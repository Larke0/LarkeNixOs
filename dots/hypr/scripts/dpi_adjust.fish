#!/usr/bin/env fish

set -l DEVICE sobbing-rabbit
set -l PROFILE 1

set -l BASE_DPI 3200
set -l BASE_SENS -0.8
set -l GAIN 0.5

function dpi_to_sens
    set -l target_dpi $argv[1]
    set -l base_dpi $argv[2]
    set -l base_sens $argv[3]
    set -l gain $argv[4]

    set -l ratio (math "$base_dpi / $target_dpi")
    set -l sens (math "$base_sens + ($ratio - 1) * $gain")

    if test (math "$sens \> 1.0") -eq 1
        set sens 1.0
    else if test (math "$sens \< -1.0") -eq 1
        set sens -1.0
    end

    printf "%.2f\n" $sens
end

function find_dpi_slot
    set -l target_dpi $argv[1]
    set -l in_profile 0
    set -l lines (ratbagctl "$DEVICE" info)

    for line in $lines
        if string match -qr "^Profile $PROFILE:" "$line"
            set in_profile 1
            continue
        else if string match -qr '^Profile [0-9]+:' "$line"
            if test $in_profile -eq 1
                break
            end
        end

        if test $in_profile -eq 1; and string match -qr '^\s+[0-9]+:\s+[0-9]+dpi' "$line"
            set -l slot (string match -r -g 1 '^\s+([0-9]+):' "$line")
            set -l dpi (string match -r -g 1 ':\s+([0-9]+)dpi' "$line")
            if test "$dpi" = "$target_dpi"
                echo $slot
                return 0
            end
        end
    end

    return 1
end

if test (count $argv) -lt 1
    echo "Usage: "(status filename)" <target_dpi>" >&2
    echo "Example: "(status filename)" 1600" >&2
    exit 1
end

set -l TARGET_DPI $argv[1]

if not string match -qr '^[1-9][0-9]*$' "$TARGET_DPI"
    echo "Invalid DPI value: $TARGET_DPI" >&2
    exit 1
end

set -l SLOT (find_dpi_slot $TARGET_DPI)
if test $status -ne 0
    echo "DPI ($TARGET_DPI) not found as a resolution slot on $DEVICE profile $PROFILE." >&2
    exit 1
end

set -l TARGET_SENS (dpi_to_sens $TARGET_DPI $BASE_DPI $BASE_SENS $GAIN)

ratbagctl "$DEVICE" profile $PROFILE resolution active set $SLOT
hyprctl keyword input:sensitivity $TARGET_SENS

echo "Set $TARGET_DPI DPI (slot $SLOT) | Hyprland sensitivity: $TARGET_SENS"
