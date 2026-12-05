#!/bin/bash

set -ouex pipefail

# Copy the contents of system_files/ of the git repo to /
cp -avf "/ctx/system_files"/. /

### Slim the image (packages Kinoite does not ship and this machine does not need from Bazzite)
# Round 1: NVIDIA firmware and Intel GPU/media/OpenCL stack
dnf5 remove -y nvidia-gpu-firmware libva-intel-media-driver \
    intel-opencl intel-opencl-clang intel-igc intel-igc-libs
# Round 2: Intel GPU/NPU firmware and Intel Wi-Fi firmware
# (mt7xxx-firmware is NOT removed: it drives the MT7925 Wi-Fi/Bluetooth)
dnf5 remove -y intel-gpu-firmware intel-npu-firmware \
    iwlwifi-mvm-firmware iwlwifi-mld-firmware iwlwifi-dvm-firmware iwlegacy-firmware

### Install packages

# this installs a package from fedora repos
dnf5 install -y tmux powertop podman-compose git chezmoi

### z13ctl (pinned release RPM)
# Moved from z13ctl-plus (aic0d3r fork) to upstream dahui/z13ctl.
# To update: get the version, RPM filename, and sha256 from
# https://github.com/dahui/z13ctl/releases, then fill them in below.
Z13CTL_VERSION="1.4.4"
Z13CTL_RPM="z13ctl_${Z13CTL_VERSION}_linux_amd64.rpm"
Z13CTL_SHA256="fa6e2ea27730cfde7bc803d42d0283960b73e9f19e07e56477298e0813cbe477"

curl -fsSL -o /tmp/z13ctl.rpm \
  "https://github.com/dahui/z13ctl/releases/download/v${Z13CTL_VERSION}/${Z13CTL_RPM}"
echo "${Z13CTL_SHA256}  /tmp/z13ctl.rpm" | sha256sum -c -
dnf5 install -y /tmp/z13ctl.rpm
rm -f /tmp/z13ctl.rpm

### z13gui (pinned release RPM)
# Moved from z13gui-plus (aic0d3r fork) to upstream dahui/z13gui.
# To update: get the version, RPM filename, and sha256 from
# https://github.com/dahui/z13gui/releases, then fill them in below.
Z13GUI_VERSION="1.4.2"
Z13GUI_RPM="z13gui_${Z13GUI_VERSION}_linux_amd64.rpm"
Z13GUI_SHA256="921fef1158d716c47162bf2f6842a6a811f4580196d86438b3d6f4281e0bc75b"

curl -fsSL -o /tmp/z13gui.rpm \
  "https://github.com/dahui/z13gui/releases/download/v${Z13GUI_VERSION}/${Z13GUI_RPM}"
echo "${Z13GUI_SHA256}  /tmp/z13gui.rpm" | sha256sum -c -
dnf5 install -y /tmp/z13gui.rpm
rm -f /tmp/z13gui.rpm

# Show what the packages installed (appears in the build log)
rpm -ql z13ctl z13gui

#### Example for enabling a System Unit File

systemctl enable podman.socket

# NOTE: the z13ctl and z13gui user daemons are intentionally NOT enabled
# here. Test per-user first; once they work, add:
#   systemctl --global enable z13ctl.socket z13ctl.service z13gui.service
#
# IMPORTANT: only one Z13 hardware daemon may run at a time. Do not leave
# z13ctl-plus / z13gui-plus installed or enabled alongside z13ctl / z13gui --
# they fight over the same hidraw devices.

### Build-time guard
# Fail the build (instead of silently publishing a broken image) if something this
# image depends on has gone missing, for example if the Bazzite base stops shipping
# the ryzen_smu kernel module or a z13 package fails to install its files.

KVER="$(ls /usr/lib/modules | sort -V | tail -1)"
echo "Guard: checking kernel ${KVER}"

# 1. ryzen_smu must exist for the kernel in the image
modinfo -k "${KVER}" ryzen_smu > /dev/null
echo "Guard: ryzen_smu module found, signer: $(modinfo -k "${KVER}" -F signer ryzen_smu || true)"

# 2. The z13 packages must be installed and have shipped their key files
rpm -q z13ctl z13gui
test -x /usr/bin/z13ctl
test -f /usr/lib/udev/rules.d/99-z13ctl.rules
test -f /usr/lib/systemd/user/z13ctl.service
test -f /usr/lib/systemd/user/z13ctl.socket

# 2b. The old -plus packages must be gone (only one hardware daemon allowed)
if rpm -q z13ctl-plus z13gui-plus &>/dev/null; then
    echo "Guard: FAILED -- z13ctl-plus/z13gui-plus still installed alongside z13ctl/z13gui" >&2
    exit 1
fi

# 3. Firmware and apps that must survive slimming
rpm -q mt7xxx-firmware amd-gpu-firmware amd-ucode-firmware linux-firmware \
       realtek-firmware alsa-sof-firmware cirrus-audio-firmware
rpm -q steam tailscale lutris umu-launcher terra-gamescope fish git podman

# 4. Dotfile manager
rpm -q chezmoi

echo "Guard: all checks passed"