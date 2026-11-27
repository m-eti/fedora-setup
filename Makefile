SHELL := /bin/bash
TAG ?= all

.PHONY: bootstrap check apply revert verify

bootstrap:
	sudo dnf install -y ansible-core python3-psutil ansible-collection-community-general
check:
	ansible-playbook site.yml --tags "$(TAG)" --check --diff -K

apply:
	ansible-playbook site.yml --tags "$(TAG)" -K

revert:
	ansible-playbook site.yml -e mode=revert --tags "$(TAG)" -K

verify:
	@echo "=== Kernel cmdline ==="
	@cat /proc/cmdline
	@echo ""
	@echo "=== PCIe ASPM policy ==="
	@cat /sys/module/pcie_aspm/parameters/policy 2>/dev/null || true
	@echo ""
	@echo "=== Battery charge threshold ==="
	@cat /sys/class/power_supply/BAT0/charge_control_end_threshold 2>/dev/null || true
	@echo ""
	@echo "=== ACPI wakeup (enabled) ==="
	@grep enabled /proc/acpi/wakeup || true
	@echo ""
	@echo "=== Services ==="
	@systemctl is-enabled powertop.service disable-usb-wakeup.service battery-threshold.service packagekit.service 2>/dev/null || true
	@systemctl --user is-enabled localsearch-3.service pw-dynamic-outputs.service 2>/dev/null || true
	@echo ""
	@echo "=== GNOME settings ==="
	@gsettings get org.gnome.desktop.wm.keybindings switch-windows
	@gsettings get org.gnome.shell.keybindings show-screenshot-ui
	@gsettings get org.gnome.settings-daemon.plugins.media-keys play
	@gsettings get org.gtk.gtk4.Settings.FileChooser sort-directories-first
