# Remote Access

[![ci](https://github.com/OWNER/maclink/actions/workflows/ci.yml/badge.svg)](https://github.com/OWNER/maclink/actions/workflows/ci.yml)

Switch on your PC from the Mac, over a WireGuard tunnel that exists only
while you're using it.

> **Status: personal-use recipe, not a product.** Linux host (Arch family),
> macOS client, IPv6 required. Unsigned, unaudited, no support. Read
> `SECURITY.md` before you trust it with anything.

- **Serverless** — no relay, no coordination server, no account. Two IPv6
  addresses talk directly.
- **One open port** — UDP 51820, and only while the switch is ON.
- **Nothing at boot** — no daemon, no autostart. WireGuard lives in the kernel.
- **Open source end to end** — WireGuard (GPLv2), RustDesk (AGPL-3.0),
  everything else here is bash you can read.
- **Allowlist inside the tunnel** — only your Mac's tunnel address can reach
  RustDesk, even if someone else somehow got onto the tunnel.

## Requirements

- Arch-based Linux host (CachyOS/Arch), systemd, pacman + yay
- A **global IPv6 address** and a router that lets UDP 51820 in
- macOS client with the WireGuard app and RustDesk
- No relay, no fallback: if the Mac's network has no IPv6, there is no path

## How it fits together

```
Mac ──[ WireGuard, ChaCha20-Poly1305 ]──► PC
      endpoint: your-ddns-name:51820         wg0: fd42::1
                                              │
                                              └─ RustDesk 21115-21119
                                                 from fd42::2 only
```

Most ISPs rotate the IPv6 prefix they delegate (the machine this was built on
changed mid-session), so the Mac dials a **DNS name**, not a literal address.
That record is the only third party in the design.

## Install

```bash
git clone <this repo> maclink && cd maclink
sudo ./install.sh
```

It installs `wireguard-tools`, `ufw`, `libnotify`, `curl`, and **builds
RustDesk from source** (pinned tag + sha256, no maintainer binary), generates
the PC keypair, writes
`/etc/wireguard/wg0.conf`, installs the scripts, adds a KDE menu entry, and
opens exactly one inbound port. Nothing is enabled at boot.

### 1. DDNS

Your prefix rotates, so something has to publish it. Copy the example and
fill in one provider:

```bash
sudo cp /etc/remote-access/ddns.conf.example /etc/remote-access/ddns.conf
sudo chmod 600 /etc/remote-access/ddns.conf
sudoedit /etc/remote-access/ddns.conf
```

- `duckdns` — free, five minutes, they see your address and nothing else.
- `cloudflare` — your own domain, API token with `Zone.DNS:Edit`.
- `rfc2136` — your own authoritative DNS via `nsupdate` + a TSIG key.

Test it:

```bash
sudo systemctl start remote-access-ddns.service
journalctl -t remote-access -n 5
remote-access status
```

### 2. Mac's public key

In the WireGuard app: create a tunnel, then copy the **Public key**. Give it
to the installer, or add it later:

```bash
remote-access peer <mac-public-key>
```

### 3. Mac tunnel

`install.sh` writes `mac/wg0-mac.conf`. Create a tunnel in the WireGuard app
on the Mac and set:

```
Address = fd42::2/64
PublicKey (peer) = <your PC's public key, printed by install.sh>
Endpoint = your-ddns-name:51820
AllowedIPs = fd42::1/128
PersistentKeepalive = 25
```

Leave **On-Demand off**. The whole point is that it's only on when you say so.

### 4. Router

Allow **UDP 51820 inbound** to any LAN host. Scope it to the prefix, not a
single address, or it breaks the next time the prefix rotates. No other
inbound rule, no port forwards.

## Daily use

```bash
remote-access on        # or click "Remote Access" in the KDE menu
remote-access status
remote-access off
```

On the Mac: WireGuard on → RustDesk → connect to `fd42::1` → done.
Turn both off when you're finished.

## Verify before travelling

```bash
sudo remote-access-verify
```

It checks the config permissions, whether anything is listening while OFF,
the firewall allowlist, whether RustDesk is still pointed at a public relay,
and whether the DNS record matches your current address. **Drift is the
realistic failure** — a package update or a settings toggle re-opens the door
silently.

Test from a phone hotspot, not from your home network. Working at home proves
nothing.

## What this protects against, honestly

| Threat | Covered |
|---|---|
| Internet scanners | Yes — no listener, nothing answers probes |
| ISP / relay operator seeing your screen | Yes — direct, end-to-end encrypted |
| Someone else with a tunnel key | Yes — RustDesk only accepts `fd42::2` |
| Tampered AUR binary | **Yes** — default path compiles the pinned upstream tag |
| Your Mac being compromised | **No** — it holds the key |
| Someone physically at the PC | **No** |
| Forgetting to switch it off | **No** — that's on you |

The source build is the default:

```bash
sudo ./install.sh              # build from source, 30-60 min
sudo ./install.sh --binary     # fast path, trusts the AUR maintainer
```

The build uses the AUR `rustdesk` recipe, which pins the upstream 1.5.3
tarball and its sha256, pins `hbb_common`, `vcpkg`, Flutter and
`flutter_rust_bridge`, and carries a patch that removes the in-app update nag.
What you actually got is recorded in `/etc/remote-access/rustdesk-provenance.txt`
and shown by `remote-access-verify`.

For the stronger option, swap RustDesk for KDE's `krdp` (smaller surface, can
unlock the lock screen) at the cost of a closed-source RDP client on the Mac.

## Documentation

- [`docs/design.md`](docs/design.md) — architecture, decisions, rejected
  alternatives, consequences. Start here.
- [`docs/failure-modes.md`](docs/failure-modes.md) — the nine ways this breaks,
  how to detect each, and what remains after the fix.
- [`docs/demo.md`](docs/demo.md) — 90-second demo shot list.
- [`SECURITY.md`](SECURITY.md) — threat model and disclosure policy.
- [`CHANGELOG.md`](CHANGELOG.md) — what changed, including the bugs found
  during development.

## Testing

Unprivileged and dependency-free:

```bash
./tests/run.sh
```

Covers argument handling, failure paths, the verifier, and static hygiene
(no personal paths or addresses in tracked files). CI runs the same suite plus
`shellcheck -S warning`.

## Traps

- **LUKS.** A reboot means a passphrase prompt on the physical console. If
  nobody is home, you're locked out. Don't reboot while travelling.
- **Suspend.** `install.sh` masks suspend/hibernate by default; pass
  `--allow-sleep` if you want them back.
- **Wayland screen capture.** RustDesk captures through the desktop portal.
  If the screen comes up black, use `rustdesk-kde-wayland-bin` from the AUR.
- **Lock screen.** A locked Wayland session blocks capture. Either disable
  auto-lock (physical access is then the tradeoff) or switch to `krdp`, which
  can unlock remotely.
- **IPv4-only Wi-Fi.** Hotel and some mobile networks have no IPv6. Then there
  is no path, and no software here can fix that.

## Files

```
/etc/wireguard/wg0.conf                     tunnel (mode 600)
/etc/wireguard/pc.key, pc.pub               keypair (never leaves the machine)
/etc/remote-access/ddns.conf                address publishing (mode 600)
/etc/polkit-1/rules.d/50-remote-access.rules   passwordless toggle, 3 units only
/usr/local/bin/remote-access                the switch
/usr/local/bin/ddns-update                  the publisher
/usr/local/bin/remote-access-verify         the drift checker
/usr/local/bin/remote-access-watch         connection alerts
~/.local/share/applications/remote-access.desktop
mac/wg0-mac.conf                            profile for the Mac
```

## Uninstall

```bash
sudo ./uninstall.sh
```
