#!/usr/bin/env bash
#
# install.sh — one-time setup for the Remote Access switch.
#
#   sudo ./install.sh                 build RustDesk from source (default)
#   sudo ./install.sh --binary        use the prebuilt AUR package instead
#   sudo ./install.sh --skip-rustdesk do everything else, install RustDesk later
#   sudo ./install.sh --allow-sleep   do not mask suspend/hibernate
#
# What it does:
#   * installs wireguard-tools, ufw, libnotify, curl
#   * builds RustDesk from source (pinned tag + checksums) unless told otherwise
#   * generates the PC's WireGuard keypair (never leaves this machine)
#   * writes /etc/wireguard/wg0.conf        (nothing enabled at boot)
#   * installs the toggle, the DDNS updater and the drift checker
#   * installs a polkit rule so you can toggle without a password
#   * adds a KDE menu entry called "Remote Access"
#   * opens exactly one inbound port: UDP 51820
#   * restricts RustDesk to your Mac's tunnel address only
#
# It does not enable anything at boot. After this, remote access is OFF until
# you run `remote-access on`.

set -euo pipefail

SRC_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

WG_IF=${WG_IF:-wg0}
WG_PORT=${WG_PORT:-51820}
PC_TUNNEL_ADDR=${PC_TUNNEL_ADDR:-fd42::1}
MAC_TUNNEL_ADDR=${MAC_TUNNEL_ADDR:-fd42::2}
RD_PORTS=${RD_PORTS:-21115:21119}

say()  { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[31m[err ]\033[0m %s\n' "$*" >&2; exit 1; }

RD_MODE=${RD_MODE:-source}
ALLOW_SLEEP=${ALLOW_SLEEP:-0}
for arg in "$@"; do
  case "$arg" in
    --from-source)   RD_MODE=source ;;
    --binary)        RD_MODE=bin ;;
    --skip-rustdesk) RD_MODE=skip ;;
    --allow-sleep)   ALLOW_SLEEP=1 ;;
    -h|--help)       awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *)               die "unknown option: $arg" ;;
  esac
done

[[ $EUID -eq 0 ]] || die "run as root:  sudo ./install.sh"
TARGET_USER=${SUDO_USER:-}
[[ -n $TARGET_USER && $TARGET_USER != root ]] || die "run it with sudo from your normal user account"
TARGET_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)
[[ -d $TARGET_HOME ]] || die "cannot find home directory for $TARGET_USER"
command -v pacman >/dev/null || die "this installer targets Arch-based systems (pacman not found)"

INSTALL_LOG=/var/log/remote-access-install.log
install -m 644 /dev/null "$INSTALL_LOG" 2>/dev/null || true
exec > >(tee -a "$INSTALL_LOG") 2>&1
echo "install log: $INSTALL_LOG"

if [[ -n $(find /var/lib/pacman/sync -maxdepth 1 -name '*.db' -mtime +7 -print -quit 2>/dev/null) ]]; then
  warn "your pacman database is older than 7 days."
  warn "run 'sudo pacman -Syu' first, or package downloads will 404."
fi

say "Packages"
pacman -S --needed --noconfirm wireguard-tools ufw libnotify curl python-gobject gtk3
command -v nsupdate >/dev/null || warn "nsupdate not found; RFC2136 DDNS will not work (optional)"

say "RustDesk"
if [[ $RD_MODE == skip ]]; then
  warn "skipping RustDesk (--skip-rustdesk)"
elif pacman -Q rustdesk 2>/dev/null | grep -q "^rustdesk "; then
  echo "source build already installed: $(pacman -Q rustdesk)"
elif [[ $RD_MODE == bin ]] && pacman -Q rustdesk-bin >/dev/null 2>&1; then
  echo "binary already installed: $(pacman -Q rustdesk-bin)"
else
  AUR=""
  command -v yay  >/dev/null && AUR=$(command -v yay)
  command -v paru >/dev/null && AUR=$(command -v paru)
  [[ -n $AUR ]] || die "no yay/paru found; install one, or pass --skip-rustdesk"

  if [[ $RD_MODE == source ]]; then
    cat <<'EOS'
Building RustDesk from source. The AUR recipe pins:
  * rustdesk 1.5.3 tarball from github.com/rustdesk, with a sha256
  * hbb_common, vcpkg, flutter and flutter_rust_bridge, all pinned
  * a patch that removes the in-app update nag
Expect 30-60 minutes. Ctrl-C to stop and re-run with --binary or
--skip-rustdesk instead. The log goes to
/var/log/remote-access-rustdesk-build.log.
EOS
    if [[ -t 0 ]]; then
      read -r -p "Continue with the source build? [Y/n] " ans || true
      if [[ ${ans:-Y} =~ ^[Nn] ]]; then
        die "stopped — re-run with --binary or --skip-rustdesk"
      fi
    fi

    # Install build deps by explicit name. Letting yay resolve them stopped
    # the first attempt: "libappindicator" is a virtual package, pacman asked
    # which provider, and the transaction never completed.
    echo "installing build dependencies (non-interactive)"
    RD_DEPS=(base-devel rust ninja yasm nasm unzip zip git curl wget make
             pkgconf clang python python-toml python-yaml xdotool
             gst-plugins-base ffnvcodec-headers amf-headers libappindicator
             extra/cmake extra/patchelf)
    missing=()
    for p in "${RD_DEPS[@]}"; do
      pacman -Si "$p" >/dev/null 2>&1 || missing+=("$p")
    done
    ((${#missing[@]} == 0)) || die "unknown package(s): ${missing[*]}"
    # One at a time: a batch transaction aborts wholesale, which is how we got
    # "could not install" with no clue which package was the problem.
    tmp=$(mktemp)
    for p in "${RD_DEPS[@]}"; do
      printf '  %-24s ' "$p"
      if pacman -S --needed --noconfirm "$p" >"$tmp" 2>&1; then
        echo "ok"
      else
        echo "FAILED"
        tail -12 "$tmp" | sed 's/^/      /'
        rm -f "$tmp"
        die "build dependency failed: $p (full log: $INSTALL_LOG)"
      fi
    done
    rm -f "$tmp"

    RD_LOG=/var/log/remote-access-rustdesk-build.log
    echo "build log: $RD_LOG"
    # Only drop the working binary once every dependency is actually installed.
    if pacman -Q rustdesk-bin >/dev/null 2>&1; then
      echo "removing rustdesk-bin now (the packages collide on files)"
      pacman -Rns --noconfirm rustdesk-bin
    fi
    runuser -u "$TARGET_USER" -- "$AUR" -S --needed --noconfirm \
      --answerclean None --answerdiff None rustdesk 2>&1 | tee -a "$RD_LOG" ||
      die "source build failed — see $RD_LOG. Re-run with --binary to skip building."
  else
    runuser -u "$TARGET_USER" -- "$AUR" -S --needed --noconfirm rustdesk-bin ||
      die "rustdesk-bin install failed"
  fi
fi

install -d -m 755 /etc/remote-access
if pacman -Q rustdesk 2>/dev/null | grep -q "^rustdesk "; then
  {
    echo "package: $(pacman -Q rustdesk)"
    echo "built_from: source (github.com/rustdesk, sha256-checked by pacman)"
    echo "when: $(date -Is)"
    pkgdir=$(find "$TARGET_HOME/.cache" -maxdepth 3 -type d -name rustdesk 2>/dev/null | head -n1)
    if [[ -n ${pkgdir:-} && -f $pkgdir/PKGBUILD ]]; then
      echo "pkgbuild_sha256: $(sha256sum "$pkgdir/PKGBUILD" | cut -d' ' -f1)"
      grep -m1 'refs/tags' "$pkgdir/PKGBUILD" | sed 's/^/_source: /'
    fi
  } >/etc/remote-access/rustdesk-provenance.txt
  chmod 644 /etc/remote-access/rustdesk-provenance.txt
elif pacman -Q rustdesk-bin >/dev/null 2>&1; then
  { echo "package: $(pacman -Q rustdesk-bin)"; echo "built_from: prebuilt binary"; } \
    >/etc/remote-access/rustdesk-provenance.txt
fi

say "Keeping it off until asked"
# A package upgrade must never re-enable the service, and a UI toggle must
# never add an autostart entry without us noticing.
systemctl disable rustdesk.service >/dev/null 2>&1 || true
rm -f /etc/xdg/autostart/rustdesk.desktop \
      "$TARGET_HOME/.config/autostart/rustdesk.desktop"

if [[ $ALLOW_SLEEP -eq 0 ]]; then
  systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target >/dev/null
  echo "suspend/hibernate masked (use --allow-sleep to keep them)"
else
  echo "leaving suspend/hibernate enabled (--allow-sleep)"
fi

say "WireGuard keys"
install -d -m 700 /etc/wireguard
if [[ ! -s /etc/wireguard/pc.key ]]; then
  (umask 077; wg genkey >/etc/wireguard/pc.key)
fi
chmod 600 /etc/wireguard/pc.key
PC_PUB=$(wg pubkey </etc/wireguard/pc.key)
printf '%s\n' "$PC_PUB" >/etc/wireguard/pc.pub
chmod 644 /etc/wireguard/pc.pub

say "Mac peer"
MAC_PUB=${MAC_PUB:-}
if [[ -z $MAC_PUB && -t 0 ]]; then
  echo "Paste your Mac's WireGuard public key."
  echo "  (WireGuard app > your tunnel > Edit > the key labelled 'Public key')"
  read -r -p "Public key (empty = add later with 'remote-access peer'): " MAC_PUB || true
fi
if [[ -n $MAC_PUB ]] && ! [[ $MAC_PUB =~ ^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw480]=$ ]]; then
  warn "that does not look like a WireGuard public key (44 chars, ending in '='); continuing anyway"
fi

say "Tunnel config"
if [[ -f "/etc/wireguard/${WG_IF}.conf" ]]; then
  echo "keeping existing /etc/wireguard/${WG_IF}.conf (peer + keys untouched)"
  chmod 600 "/etc/wireguard/${WG_IF}.conf"
  [[ -n $MAC_PUB ]] && echo "peer already managed — change it with: remote-access peer <key>"
else
  {
    printf '[Interface]\n'
    printf 'Address = %s/64\n' "$PC_TUNNEL_ADDR"
    printf 'ListenPort = %s\n' "$WG_PORT"
    printf 'PrivateKey = %s\n' "$(cat /etc/wireguard/pc.key)"
    if [[ -n $MAC_PUB ]]; then
      printf '\n[Peer]\n'
      printf 'PublicKey = %s\n' "$MAC_PUB"
      printf 'AllowedIPs = %s/128\n' "$MAC_TUNNEL_ADDR"
    fi
  } >"/etc/wireguard/${WG_IF}.conf"
  chmod 600 "/etc/wireguard/${WG_IF}.conf"
  [[ -n $MAC_PUB ]] || warn "no peer yet: run 'remote-access peer <key>' before using it"
fi

say "The switch"
install -d -m 755 /etc/remote-access /var/lib/remote-access
install -m 755 "$SRC_DIR/remote-access"  /usr/local/bin/remote-access
install -m 755 "$SRC_DIR/ddns-update"    /usr/local/bin/ddns-update
install -m 755 "$SRC_DIR/remote-access-watch" /usr/local/bin/remote-access-watch
install -m 755 "$SRC_DIR/remote-access-health" /usr/local/bin/remote-access-health
install -m 755 "$SRC_DIR/remote-access-web"   /usr/local/bin/remote-access-web
install -m 755 "$SRC_DIR/remote-access-monitor" /usr/local/bin/remote-access-monitor
install -m 755 "$SRC_DIR/app/remote-access-gui" /usr/local/bin/remote-access-gui
install -m 755 "$SRC_DIR/verify.sh"      /usr/local/bin/remote-access-verify
install -d -m 755 /usr/lib/systemd/user
install -m 644 "$SRC_DIR/remote-access-web.service" /usr/lib/systemd/user/remote-access-web.service
install -m 600 "$SRC_DIR/ddns.conf.example" /etc/remote-access/ddns.conf.example

say "Polkit rule (toggle without a password)"
install -d -m 755 /etc/polkit-1/rules.d
sed "s/@USER@/${TARGET_USER}/g" "$SRC_DIR/50-remote-access.rules" \
  >/etc/polkit-1/rules.d/50-remote-access.rules
chmod 644 /etc/polkit-1/rules.d/50-remote-access.rules

say "KDE menu entry"
APP_DIR="$TARGET_HOME/.local/share/applications"
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_USER" "$APP_DIR"
for f in remote-access.desktop remote-access-status.desktop; do
  sed "s/@USER@/${TARGET_USER}/g" "$SRC_DIR/$f" >"$APP_DIR/$f"
  chown "$TARGET_USER:$TARGET_USER" "$APP_DIR/$f"
  chmod 644 "$APP_DIR/$f"
done

say "DDNS service"
install -m 644 "$SRC_DIR/remote-access-ddns.service" /etc/systemd/system/remote-access-ddns.service
install -m 644 "$SRC_DIR/remote-access-ddns.timer"   /etc/systemd/system/remote-access-ddns.timer
sed "s/@USER@/${TARGET_USER}/g" "$SRC_DIR/remote-access-watch.service" \
  >/etc/systemd/system/remote-access-watch.service
sed "s/@USER@/${TARGET_USER}/g" "$SRC_DIR/remote-access-health.service" \
  >/etc/systemd/system/remote-access-health.service
sed "s/@USER@/${TARGET_USER}/g" "$SRC_DIR/remote-access-monitor.service" \
  >/etc/systemd/system/remote-access-monitor.service
install -m 644 "$SRC_DIR/remote-access-watch.timer" /etc/systemd/system/remote-access-watch.timer
install -m 644 "$SRC_DIR/remote-access-health.timer" /etc/systemd/system/remote-access-health.timer
chmod 644 /etc/systemd/system/remote-access-watch.service \
          /etc/systemd/system/remote-access-health.service \
          /etc/systemd/system/remote-access-monitor.service
systemctl daemon-reload
systemctl enable --now remote-access-ddns.timer >/dev/null
systemctl enable --now remote-access-watch.timer >/dev/null
systemctl enable --now remote-access-health.timer >/dev/null

say "Firewall (allowlist only)"
ufw status numbered >/root/ufw-before-remote-access.txt 2>/dev/null || true
[[ -s /root/ufw-before-remote-access.txt ]] &&
  echo "previous rules saved to /root/ufw-before-remote-access.txt"
ufw --force default deny incoming >/dev/null
ufw --force default allow outgoing >/dev/null
ufw allow "$WG_PORT"/udp comment 'wireguard' >/dev/null
ufw allow in on "$WG_IF" from "$MAC_TUNNEL_ADDR" to any port "$RD_PORTS" proto tcp \
  comment 'rustdesk tcp, mac only' >/dev/null
ufw allow in on "$WG_IF" from "$MAC_TUNNEL_ADDR" to any port 21116 proto udp \
  comment 'rustdesk udp, mac only' >/dev/null
ufw --force enable >/dev/null

say "Mac profile"
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_USER" "$SRC_DIR/mac"
cat >"$SRC_DIR/mac/wg0-mac.conf" <<EOF
# Import this into the WireGuard app on the Mac.
# Replace REPLACE-ME.duckdns.org with the name you configured for DDNS.
[Interface]
Address = ${MAC_TUNNEL_ADDR}/64
PrivateKey = <the Mac's private key — generated by the WireGuard app>

[Peer]
PublicKey = ${PC_PUB}
Endpoint = REPLACE-ME.duckdns.org:${WG_PORT}
AllowedIPs = ${PC_TUNNEL_ADDR}/128
PersistentKeepalive = 25
EOF
chown "$TARGET_USER:$TARGET_USER" "$SRC_DIR/mac/wg0-mac.conf"

cat <<EOF

$(printf '\033[1mDone.\033[0m')

  PC public key : ${PC_PUB}
  PC tunnel addr: ${PC_TUNNEL_ADDR}
  Listening port: ${WG_PORT}/udp (only while switched ON)

Next:
  1. Configure DDNS:  sudoedit /etc/remote-access/ddns.conf
     (start from /etc/remote-access/ddns.conf.example)
  2. Verify:          remote-access-verify
  3. Turn it ON:      remote-access on
  4. Import mac/wg0-mac.conf into WireGuard on the Mac and set the Endpoint.
  5. Test from a phone hotspot, not from your home network.

Nothing is enabled at boot. If you reboot and nobody is at the keyboard,
the LUKS passphrase prompt stops everything — see README.md.
EOF
