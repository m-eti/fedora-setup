# Fedora Workstation Setup (ASUS ROG Flow X13)

Self-contained, idempotent, and revertible Ansible repository for managing Fedora Workstation system and GNOME customizations.

## Quick Start

1. Install Ansible and the GNOME `dconf` collection:

```bash
make bootstrap
```

2. Preview all changes safely without modifying the system (dry-run):

```bash
make check
```

3. Apply all optimizations (do NOT run with `sudo`; `-K` prompts for your sudo password only for system tasks):

```bash
make apply
```

4. Apply or revert a specific category using tags:

```bash
# Apply only PipeWire dynamic outputs
make apply TAG=pipewire

# Apply only the battery charge threshold service
make apply TAG=battery-threshold

# Revert only ACPI wakeups
make revert TAG=wakeups

# Revert all customizations
make revert
```

5. Verify current system state:

```bash
make verify
```

## Available Tags

| Tag | Scope | Source Tweaks |
| :--- | :--- | :--- |
| `boot`, `grub` | System | `amdgpu.dcdebugmask=0x10`, `GRUB_TIMEOUT=0` |
| `power`, `battery` | System | `powertop` + USB HID override, `snd_hda_intel` powersave, `pcie_aspm=force` + udev rule, VM guest package cleanup, `battery-threshold.service` |
| `battery-threshold` | System | `/etc/systemd/system/battery-threshold.service` (sets `BAT0` `charge_control_end_threshold` to `80`) |
| `wakeups` | System | `/usr/local/bin/disable-usb-wakeup.sh` + `disable-usb-wakeup.service` |
| `network` | System | `/etc/NetworkManager/conf.d/20-connectivity.conf` |
| `updates` | System + GNOME | Disable `dnf5-makecache.timer`, mask `packagekit.service`, disable GNOME Software auto-downloads |
| `gnome`, `shortcuts`, `alt-tab` | User | Alt+Tab window switching, Screenshot & Play/Pause shortcuts, GTK4 sort directories first, `localsearch-3.service` mask |
| `pipewire`, `audio` | User | `~/.local/bin/pw-dynamic-outputs.sh`, `all-outputs.conf`, `stereo-split.conf`, and `pw-dynamic-outputs.service` |
| `shell`, `xdg` | User | `alias open='xdg-open'` in `~/.bashrc` |

## Notes

See [docs/notes.md](docs/notes.md) for safety details and rollback caveats.
