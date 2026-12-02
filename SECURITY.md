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

## Design decisions worth knowing

- Exactly one inbound port: UDP 51820. Nothing listens when the tunnel is off.
- RustDesk is reachable only from the client tunnel address (`fd42::2`).
- RustDesk may be built from source with a pinned upstream tag and checksums,
  or installed as a prebuilt package. `remote-access-verify` reports which.
- Nothing is enabled at boot. The tunnel is brought up manually.
- The only third party is the dynamic-DNS provider, which sees one AAAA record.
