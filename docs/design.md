# Design

Why this exists, what it is built out of, and what was rejected along the way.
If you only read one document in this repository, read this one.

## Problem

I want to reach my home desktop from a laptop while travelling, with three
non-negotiables:

1. **No third party sees the traffic, and ideally not the metadata either.**
   Commercial remote-desktop tools mediate every session through their
   infrastructure, and most require an account.
2. **Nothing is listening when I am not using it.** A remote-access daemon
   running 24/7 is a permanent attack surface for occasional use.
3. **I can explain every component and patch it myself.**

The machine is a Linux desktop on a residential connection with a delegated
IPv6 prefix. The client is a Mac.

## Constraints

| Constraint | Consequence |
|---|---|
| Residential IPv6 with a *rotating* delegated prefix | Endpoint cannot be a literal address |
| No port forwarding except what is strictly required | One UDP port, nothing else |
| Desktop must stay at the LUKS prompt if rebooted | Remote unlock is out of scope |
| No always-on daemon on the host | WireGuard in-kernel; toggle starts everything |
| The client device is trusted | No second factor beyond key possession |
| Single user, single peer | No device management, no RBAC |

## Architecture

```
        Mac (client)                            Linux host
 ┌───────────────────────┐              ┌────────────────────────────┐
 │ WireGuard app         │  UDP 51820   │ wg0  fd42::1/64            │
 │  fd42::2/64           │ ───────────► │  peer allowed: fd42::2/128 │
 │  AllowedIPs fd42::1   │   IPv6       │                            │
 └──────────┬────────────┘              │ ufw: 51820/udp             │
            │                           │      21115-21119 from      │
            │                           │      fd42::2 only          │
 ┌──────────▼────────────┐              │ ┌────────────────────────┐ │
 │ RustDesk client       │ ───────────► │ │ RustDesk server :21118 │ │
 └───────────────────────┘   over wg0   │ └────────────────────────┘ │
                                        │                            │
                                        │ systemd: wg-quick@wg0      │
                                        │          rustdesk          │
                                        │          ddns timer        │
                                        │          handshake alert   │
                                        └────────────────────────────┘
```

Everything above the WireGuard line is ordinary software. The interesting
decisions are the ones below it.

## Decisions

### D1 — WireGuard, not Tailscale/OpenVPN/IPsec

WireGuard is ~4k lines, in-kernel, no userspace daemon, and its handshake is
built on Noise_IK with Curve25519/ChaCha20-Poly1305/BLAKE2s. OpenVPN carries a
TLS stack; IPsec carries IKE; Tailscale carries a control plane and a daemon.

Tailscale would have been *less work* — it solves NAT traversal, discovery and
key distribution. It was rejected because the coordination server learns device
metadata, and because it is an always-running process, which conflicts with the
"nothing running" requirement.

**Cost:** I have to solve discovery and addressing myself.

### D2 — Direct IPv6, no relay

With globally routable addresses there is no NAT to traverse, so no STUN, no
TURN, no rendezvous service. Two hosts talk directly.

**Cost:** the design simply does not work on IPv4-only networks, and there is
no fallback. That is stated up front rather than hidden. A relay would fix it
and would also make this a service to operate, which is a different project.

### D3 — RustDesk as a dependency, not a fork

RustDesk is a large, cross-platform screen-sharing application. Reimplementing
it would mean owning a 200k-line codebase, its codecs, its platform quirks and
its CVEs. It is used unmodified (built from a pinned tag), and the value of
this project is the network path around it, not a new client.

**Cost:** bound to RustDesk's security posture. Mitigated by the allowlist:
only one tunnel address can reach its port.

### D4 — Allowlist at the tunnel layer

Two independent controls:

- `AllowedIPs = fd42::2/128` on the host's peer — WireGuard cryptokey routing
  drops packets from any other source address.
- `ufw` permits 21115-21119 only `in on wg0 from fd42::2`.

The second is redundant *given* the first. That redundancy is intentional: it
survives a misconfigured WireGuard peer, and it makes the intent legible to
anyone reading the firewall.

**Cost:** adding a second client requires editing the host config and the
firewall. That is a feature at this scale.

### D5 — Default off, nothing at boot

`wg-quick@wg0` is not enabled; `rustdesk.service` is not enabled. A single
command brings both up and a single command takes both down. When down, the
interface disappears and there is no socket to attack.

**Cost:** availability. A reboot while travelling means no access.

### D6 — DDNS for prefix rotation

The ISP re-delegates the /56 periodically (observed three times in one
evening). A hardcoded endpoint breaks silently. The Mac dials a DNS name; a
small updater publishes the current AAAA record on a timer.

Provider-agnostic: DuckDNS, Cloudflare, or RFC2136 for people who run their own
authoritative DNS.

**Cost:** one third party sees an AAAA record and nothing else. Truly removing
it requires a static prefix from the ISP, which is an order form, not code.

### D7 — Build from source, verify provenance

The AUR `rustdesk` recipe pins the upstream tag, the source tarball's sha256,
and the versions of vcpkg, Flutter and flutter_rust_bridge. Building locally
means the binary is reproducible from those inputs, and the installer records
the PKGBUILD hash and source line in `/etc/remote-access/rustdesk-provenance.txt`.

**Cost:** 30–60 minutes and a build toolchain.

### D8 — Verification over assertion

`remote-access-verify` checks the design's invariants: is anything listening
while OFF, is the allowlist present, is the DNS record current, is RustDesk
still pointed at a public relay, is the package the one we think it is.

This exists because during development two of those checks silently reported
success when they should have failed. A claim you cannot test is a guess.

## Alternatives considered

| Option | Why rejected |
|---|---|
| Tailscale | Coordination server + daemon; metadata exposure; conflicts with default-off |
| Plain WireGuard on a VPS | Works everywhere, but makes me operate a relay and adds a third party I control less than the endpoint |
| KRDP (KDE RDP server) | Smaller attack surface and can unlock the lock screen, but the good macOS client is closed source |
| Sunshine + Moonlight | Excellent latency, fully OSS, but game-oriented; Wayland capture is fragile |
| Apache Guacamole | Browser-based, server-heavy, wrong shape for this |
| Port-forwarded RDP/VNC | Unacceptable: internet-facing daemon |
| WireGuard + SSH X11 forwarding | Minimal surface, but not "a desktop" |

## Consequences

**Buys:** no relay, no account, no always-on daemon, one silent UDP port, one
peer, verifiable invariants.

**Costs:** IPv6-only, single client, manual key exchange, no remote unlock
after reboot, no management UI, and a support burden proportional to how many
people are told it works.

## Non-goals

Multi-user, multi-device, Windows/macOS hosts, NAT traversal, relay, billing,
high availability, session recording, audit trails.

## Open questions

- Pairing without a server: QR/short-code exchange would remove the manual key
  copy. Not designed yet.
- Should the handshake alert be event-driven rather than polled? WireGuard
  exposes no hook without a daemon.
- Is `custom-rendezvous-server = 127.0.0.1` a stable way to silence the public
  heartbeat, or will an upgrade break it?

## What I would do differently

- Write `verify` first, before trusting any of the claims.
- Test the installer in a clean VM from the start; the first run on the real
  machine surfaced six avoidable failures.
- Keep the package database current; a four-week-old sync database cost an
  hour of chasing nonexistent 404s.
