# Security

This project is a personal-use recipe. It is **not audited**, has **no
maintainer support**, and comes with no warranty. It can expose a machine to
the internet; read the whole README before running it.

## What it assumes

- The host has a global IPv6 address and the router forwards UDP 51820.
- The client device (the Mac) is trusted. It holds the tunnel key.
- The host is physically controlled. Full-disk encryption is assumed.

## What it does not protect against

- A compromised client device.
- Someone with physical access to the host.
- Vulnerabilities in RustDesk, WireGuard or the kernel.
- Networks without inbound IPv6 (there is no relay: no path, no fallback).
- Total security. Nothing provides that.

## Reporting

Open a private security advisory on this repository
(GitHub → Security → Report a vulnerability) rather than a public issue.

Include: affected file, distro/version, and a minimal reproduction. Do not
include your private keys or public IP addresses.

## Browser panel

`remote-access web on` starts an optional status/control page. It is built to
be unreachable except from the paired device:

- it binds to `fd42::1` only, so the LAN and the internet have no route to it
- it rejects any client address other than the paired one
- every request requires a token from `~/.config/remote-access/web.token`
  (mode 600, generated on first start)
- it only renders status and toggles the switch: no file access, no uploads,
  no shell, no desktop streaming

It is **off by default**, and the tunnel being down is enough to stop it: the
process refuses to start if `wg0` is not active.

## Monitoring

The monitor reads metadata only: peer keys, endpoints, handshake times, byte
counters, sessions and listeners. It never captures packets and never sends
anything off the machine. Alerts are rule-based and carry the numbers that
fired them; there is no model and no scoring.

The event log is hash-chained, so deleting or editing an event breaks
`remote-access-monitor --verify-log`. That makes partial tampering detectable;
it does not make the log unforgeable against root.

## Design decisions worth knowing

- Exactly one inbound port: UDP 51820. Nothing listens when the tunnel is off.
- RustDesk is reachable only from the client tunnel address (`fd42::2`).
- RustDesk may be built from source with a pinned upstream tag and checksums,
  or installed as a prebuilt package. `remote-access-verify` reports which.
- Nothing is enabled at boot. The tunnel is brought up manually.
- The only third party is the dynamic-DNS provider, which sees one AAAA record.
