#!/usr/bin/env bash
#
# uninstall.sh — remove everything install.sh added.
# Leaves packages and /etc/wireguard/pc.key in place (delete them yourself).

set -uo pipefail

WG_IF=${WG_IF:-wg0}
WG_PORT=${WG_PORT:-51820}
MAC_TUNNEL_ADDR=${MAC_TUNNEL_ADDR:-fd42::2}

[[ $EUID -eq 0 ]] || { echo "run as root: sudo ./uninstall.sh" >&2; exit 1; }
TARGET_USER=${SUDO_USER:-${1:-}}
TARGET_HOME=""
[[ -n $TARGET_USER ]] && TARGET_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)

echo "==> stopping"
systemctl stop "wg-quick@${WG_IF}.service" rustdesk.service 2>/dev/null || true
systemctl disable --now remote-access-ddns.timer 2>/dev/null || true
systemctl disable --now remote-access-watch.timer 2>/dev/null || true
systemctl disable --now remote-access-health.timer 2>/dev/null || true
if [[ -n ${TARGET_USER:-} ]]; then
  runuser -u "$TARGET_USER" -- env \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$TARGET_USER")/bus" \
    systemctl --user disable --now remote-access-web.service 2>/dev/null || true
fi

echo "==> removing units and scripts"
rm -f /etc/systemd/system/remote-access-ddns.service \
      /etc/systemd/system/remote-access-ddns.timer \
      /etc/systemd/system/remote-access-watch.service \
      /etc/systemd/system/remote-access-watch.timer \
      /usr/local/bin/remote-access \
      /usr/local/bin/ddns-update \
      /usr/local/bin/remote-access-watch \
      /usr/local/bin/remote-access-health \
      /usr/local/bin/remote-access-web \
      /usr/local/bin/remote-access-monitor \
      /usr/local/bin/remote-access-gui \
      /usr/local/bin/remote-access-verify \
      /etc/systemd/system/remote-access-health.service \
      /etc/systemd/system/remote-access-health.timer \
      /etc/systemd/system/remote-access-monitor.service \
      /usr/lib/systemd/user/remote-access-web.service
systemctl daemon-reload

echo "==> removing rules and config"
rm -f /etc/polkit-1/rules.d/50-remote-access.rules
rm -rf /etc/remote-access /var/lib/remote-access

if [[ -n $TARGET_HOME ]]; then
  rm -f "$TARGET_HOME/.local/share/applications/remote-access.desktop" \
        "$TARGET_HOME/.local/share/applications/remote-access-status.desktop"
fi

echo "==> firewall"
ufw delete allow "$WG_PORT"/udp >/dev/null 2>&1 || true
ufw delete allow in on "$WG_IF" from "$MAC_TUNNEL_ADDR" to any port 21115:21119 proto tcp >/dev/null 2>&1 || true
ufw delete allow in on "$WG_IF" from "$MAC_TUNNEL_ADDR" to any port 21116 proto udp >/dev/null 2>&1 || true

echo
echo "Removed. /etc/wireguard/${WG_IF}.conf and pc.key were left in place:"
echo "  sudo rm -f /etc/wireguard/${WG_IF}.conf /etc/wireguard/pc.key /etc/wireguard/pc.pub"
