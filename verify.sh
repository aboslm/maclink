#!/usr/bin/env bash
#
# verify.sh — check that the setup still matches the design.
#
#   remote-access-verify          (unprivileged checks)
#   sudo remote-access-verify     (adds the firewall checks)
#
# "Config drift" is the realistic failure: a package update or a settings
# change silently re-opens the door. Run this before you travel.

set -uo pipefail

WG_IF=${WG_IF:-wg0}
WG_PORT=${WG_PORT:-51820}
MAC_TUNNEL_ADDR=${MAC_TUNNEL_ADDR:-fd42::2}
CONF=/etc/wireguard/${WG_IF}.conf

# When run under sudo, look at the real user's home, not /root.
if [[ $EUID -eq 0 && -n ${SUDO_UID:-} ]]; then
  USER_HOME=$(getent passwd "$SUDO_UID" | cut -d: -f6)
else
  USER_HOME=${HOME:-/root}
fi
RDCONF=$USER_HOME/.config/rustdesk/RustDesk2.toml

PASS=0 FAILED=0 WARNED=0
ok()   { printf '  \033[32mPASS\033[0m  %s\n' "$*"; PASS=$((PASS + 1)); }
bad()  { printf '  \033[31mFAIL\033[0m  %s\n' "$*"; FAILED=$((FAILED + 1)); }
meh()  { printf '  \033[33mWARN\033[0m  %s\n' "$*"; WARNED=$((WARNED + 1)); }
head_() { printf '\n\033[1m%s\033[0m\n' "$*"; }

wg_up()  { [[ $(systemctl is-active "wg-quick@${WG_IF}.service" 2>/dev/null) == active ]]; }
rd_up()  { pgrep -x rustdesk >/dev/null 2>&1 || [[ $(systemctl is-active rustdesk 2>/dev/null) == active ]]; }
listen() { # port, proto
  local flag=-ltn; [[ $2 == u ]] && flag=-lun
  ss "$flag" 2>/dev/null | awk '{print $4}' | grep -qE "[:.]$1\$"
}

head_ "Tunnel config"
if [[ -r $CONF ]]; then
  ok "config present: $CONF"
  perms=$(stat -c '%a' "$CONF")
  [[ $perms == 600 ]] && ok "config is mode 600" || bad "config is mode $perms (should be 600)"
  grep -q '^\[Peer\]' "$CONF" && ok "Mac peer is configured" || bad "no [Peer] section — run: remote-access peer <key>"
  grep -qE "^Address *= *fd" "$CONF" && ok "tunnel uses a stable private address" || meh "tunnel address is not in fd00::/8"
elif [[ $EUID -ne 0 ]]; then
  meh "cannot read $CONF as a normal user — rerun with sudo for the full report"
else
  bad "missing $CONF"
fi

head_ "Exposure"
if wg_up; then
  listen "$WG_PORT" u && ok "${WG_PORT}/udp is listening (tunnel is ON, as expected)" ||
    bad "tunnel says up but ${WG_PORT}/udp is not listening"
  rd_up && ok "RustDesk is running (tunnel is ON)" || meh "RustDesk is not running; the tunnel is up without a server"
else
  listen "$WG_PORT" u && bad "${WG_PORT}/udp is listening while the tunnel is OFF" ||
    ok "no WireGuard listener while OFF"
  rd_up && bad "RustDesk is running while remote access is OFF" || ok "RustDesk is not running while OFF"
fi

head_ "Firewall allowlist"
if [[ $EUID -eq 0 ]]; then
  rules=$(ufw status verbose 2>/dev/null || true)
  grep -q "${WG_PORT}/udp" <<<"$rules" && ok "UDP ${WG_PORT} allowed" || bad "UDP ${WG_PORT} is not allowed (the tunnel cannot come up)"
  grep -q "$MAC_TUNNEL_ADDR" <<<"$rules" && ok "RustDesk restricted to ${MAC_TUNNEL_ADDR}" ||
    bad "no rule restricting RustDesk to ${MAC_TUNNEL_ADDR} — the whole tunnel can reach it"
  grep -qi 'deny (incoming)' <<<"$rules" && ok "default incoming deny" || bad "default incoming is not deny"
else
  meh "firewall checks skipped (run with sudo for the full report)"
fi

head_ "Stays off by default"
if systemctl is-enabled rustdesk.service >/dev/null 2>&1; then
  bad "rustdesk.service is enabled at boot"
else
  ok "rustdesk.service is not enabled at boot"
fi
for f in /etc/xdg/autostart/rustdesk.desktop "$USER_HOME/.config/autostart/rustdesk.desktop"; do
  [[ -e $f ]] && bad "autostart entry present: $f"
done
systemctl is-enabled remote-access-watch.timer >/dev/null 2>&1 &&
  ok "connection alert timer is enabled" || meh "connection alert timer is not enabled"
if systemctl is-enabled sleep.target >/dev/null 2>&1; then
  meh "suspend is not masked — if the PC sleeps, remote access stops"
else
  ok "suspend/hibernate are masked"
fi

head_ "RustDesk provenance"
if pacman -Q rustdesk 2>/dev/null | grep -q "^rustdesk "; then
  ok "built from source: $(pacman -Q rustdesk)"
  [[ -r /etc/remote-access/rustdesk-provenance.txt ]] &&
    sed 's/^/        /' /etc/remote-access/rustdesk-provenance.txt
elif pacman -Q rustdesk-bin >/dev/null 2>&1; then
  meh "prebuilt binary: $(pacman -Q rustdesk-bin) — replace with: yay -S rustdesk"
else
  bad "RustDesk is not installed"
fi

head_ "RustDesk settings"
if [[ -r $RDCONF ]]; then
  if grep -qE "^relay-server *= *'[^']+'" "$RDCONF" || grep -qE "^custom-rendezvous-server *= *'[^']+'" "$RDCONF"; then
    bad "RustDesk is still pointed at a relay/rendezvous server — turn off the public server in Settings"
  else
    ok "no relay / public rendezvous server configured"
  fi
  grep -qE "^direct-server *= *'?Y" "$RDCONF" && ok "direct IP access is enabled" ||
    meh "direct IP access is not enabled (Settings > Security > Enable direct IP access)"
else
  meh "RustDesk has not written a config yet ($RDCONF)"
fi

head_ "Address tracking"
if [[ -r /etc/remote-access/ddns.conf ]]; then
  # shellcheck disable=SC1091
  . /etc/remote-access/ddns.conf 2>/dev/null || true
  case "${PROVIDER:-}" in
    duckdns)            name="${DOMAIN:-}.duckdns.org" ;;
    cloudflare|rfc2136) name="${CF_RECORD:-${RECORD:-}}" ;;
    *)                  name="" ;;
  esac
  cur=$(ip -6 route get 2001:4860:4860::8888 2>/dev/null | sed -n 's/.* src \([^ ]*\).*/\1/p')
  if [[ -n $name ]]; then
    rec=$(getent ahostsv6 "$name" 2>/dev/null | awk 'NR==1{print $1}')
    if [[ -n $rec && $rec == "$cur" ]]; then
      ok "DNS record matches the current address ($name)"
    elif [[ -z $rec ]]; then
      bad "cannot resolve $name"
    else
      bad "DNS record ($rec) does not match current address ($cur) — run: remote-access ddns"
    fi
  else
    meh "PROVIDER not configured in /etc/remote-access/ddns.conf"
  fi
  systemctl is-enabled remote-access-ddns.timer >/dev/null 2>&1 &&
    ok "DDNS timer is enabled" || meh "DDNS timer is not enabled"
else
  meh "DDNS not configured — the Mac will lose the endpoint when the prefix rotates"
fi

printf '\n\033[1m%d passed, %d failed, %d warnings\033[0m\n' "$PASS" "$FAILED" "$WARNED"
[[ $FAILED -eq 0 ]] || exit 1
