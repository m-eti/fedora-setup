# Customization Notes & Safety Decisions

## Safety Upgrades Over Manual Text Notes

1. **Fedora UEFI GRUB safety:**
   - Kernel arguments (`amdgpu.dcdebugmask=0x10`, `pcie_aspm=force`) are managed with `grubby --update-kernel=ALL`, which updates BLS entries cleanly and reverts with `--remove-args`.
   - `GRUB_TIMEOUT` is updated in `/etc/default/grub` (with automatic backup) and regenerated to `/boot/grub2/grub.cfg` so Fedora's EFI stub at `/boot/efi/EFI/fedora/grub.cfg` is never overwritten.

2. **Safe privilege separation:**
   - Always run `make apply` / `make check` as your normal user (never `sudo make apply`).
   - `roles/system` elevates with `become: true` via `-K`; `roles/desktop` runs as your logged-in user so `dconf` and `systemctl --user` connect to your active desktop D-Bus session.

3. **PipeWire Dynamic Outputs:**
   - Running `make check` will show any diff against your existing `~/.config/systemd/user/pw-dynamic-outputs.service` (and `backup: true` preserves a backup before any change).

4. **Rollback caveats:**
   - Package removals (`virtualbox-guest-additions`, `open-vm-tools`, `spice-vdagent`) are skipped on `revert`; reinstall them manually with `dnf` only if needed.
   - Reverting `wakeups` disables the systemd service and removes the script; ACPI wakeup flags reset cleanly on the next reboot.
   - Reverting `battery-threshold` disables and removes `battery-threshold.service` and resets `/sys/class/power_supply/BAT0/charge_control_end_threshold` to `100` when the sysfs path exists.
