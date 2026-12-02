# Changelog

All notable changes to this project. Format loosely follows
[Keep a Changelog](https://keepachangelog.com/); versions follow SemVer.

## [0.3.0] — 2026-12-02

### Added

- `remote-access-monitor` — metadata-only monitoring for the tunnel.
  Ten named rules (unknown peer, unexpected session source, extra session,
  unexpected listener, vendor heartbeat, handshake flood, counters advancing
  while down, DNS drift, config change), each with the numbers that fired it.
- Hash-chained event log (`/var/log/remote-access/events.jsonl`) with
  `--verify-log`, so partial tampering is detectable.
- `--snapshot`, `--events`, `--self-test`; the self-test exercises the rules
  and proves that an edited line breaks the chain.
- GUI **Monitor** dialog: live throughput, session count, active alerts, last
  events.
- Browser panel shows throughput, sessions, alerts and recent events.
- File browser panel and monitor are started and stopped with the switch.

### Notes

- No content inspection. WireGuard is encrypted; the monitor sees metadata and
  says so.
- Alerts do not block traffic. Blocking is a deliberate non-goal: a false
  positive that drops the tunnel is worse than a warning.
- Three-second sampling: sub-three-second bursts can be missed.

## [0.2.0] — 2026-12-02

### Added

- `app/remote-access-gui` — a single-window GTK3 app: live state, one switch,
  pairing block with copy, DNS settings, verifier output, browser-panel toggle.
  The desktop entry now launches it.
- `remote-access-web` — optional status/control panel. Binds to the tunnel
  address only, answers only the paired client, requires a token, and renders
  status rather than streaming the desktop. Enabled with `remote-access web on`.
- `remote-access-health` + a daily timer — runs the verifier and raises a
  critical notification when an invariant drifts.
- CI now also lints the health and web components.

### Changed

- `remote-access help` is generated from the script header, so it cannot drift
  from the documented commands.
- Installer installs the app, the web panel, the health check and the user unit.

## [0.1.0] — 2026-11-13

First working version. Built and used on CachyOS (Arch-based) with KDE
Plasma 6 on Wayland; client on macOS.

### Added

- `remote-access` — one switch for the tunnel and the desktop server:
  `on`, `off`, `toggle`, `status`, `peer`, `ddns`, `version`.
- `install.sh` — idempotent setup: dependencies, key generation, tunnel
  config, polkit rule, KDE launchers, systemd timers, firewall allowlist.
  Refuses to overwrite an existing tunnel config.
- `ddns-update` — publishes the current global IPv6 address to DuckDNS,
  Cloudflare or an RFC2136-capable server, with change detection and caching.
- `remote-access-verify` — checks the design's invariants and reports
  failures rather than assumptions.
- `remote-access-watch` — notifies when a new handshake arrives after a gap.
- `uninstall.sh` — removes everything the installer added.
- RustDesk built from a pinned upstream tag with checksum-verified inputs;
  provenance recorded in `/etc/remote-access/rustdesk-provenance.txt`.
- Firewall allowlist: RustDesk reachable only from the client tunnel address.
- Nothing enabled at boot; suspend/hibernate masked by default.
- Documentation: design decisions and rejected alternatives, failure modes,
  demo script, security policy.

### Known limitations

- IPv6-only. No relay, no NAT traversal, no fallback for IPv4-only networks.
- One host, one client, manual key exchange.
- Linux host (Arch family) only; macOS client uses the stock WireGuard and
  RustDesk apps.
- A reboot stops at the LUKS prompt; there is no remote unlock.
- DDNS requires an account with a provider unless you run your own DNS.
- Not audited. No support.

### Fixed during development

- Installer stalled on a virtual-package prompt; dependencies are now named
  explicitly and installed non-interactively.
- `pacman -Q <name>` matched a `provides`, causing false "already installed"
  and false provenance results.
- Re-running the installer would rewrite the tunnel config and drop the peer.
- The prebuilt RustDesk was removed before the source build was guaranteed to
  succeed, leaving the host without a desktop server.
- Mirror 404s caused by a stale package database are now detected up front.

[0.1.0]: https://github.com/OWNER/maclink/releases/tag/v0.1.0
