#!/bin/bash
# -------------------------------------------------------------------------
# Script: disable-usb-wakeup.sh
# Description: Advanced ACPI wakeup inhibitor for ASUS ROG Flow X13 (2023).
#              Disables unnecessary USB, Thunderbolt, Wi-Fi, SD Reader,
#              and empty PCIe bridges to achieve near-MacBook standby drain.
# -------------------------------------------------------------------------

# Target devices identified from /proc/acpi/wakeup and lspci tree:
# GPP6: MediaTek Wi-Fi / Bluetooth Bridge
# GPP7: Genesys Logic SD Card Reader Bridge
# GP12: USB4/Thunderbolt PCIe Tunnel Bridge
# GPP0: ASUS XG Mobile / Empty PCIe Bridge
TARGET_DEVICES=("GPP6" "GPP7" "GP12" "GPP0")

for DEV in "${TARGET_DEVICES[@]}"; do
    # Check if the device is currently enabled in ACPI
    if grep -qE "${DEV}.*\*enabled" /proc/acpi/wakeup; then
        echo "ACPI Wakeup: Disabling ${DEV} to prevent battery drain."
        echo "${DEV}" > /proc/acpi/wakeup
    else
        echo "ACPI Wakeup: ${DEV} is already disabled or not found. Skipping."
    fi
done
