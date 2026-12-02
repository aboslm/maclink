# Failure modes

Every one of these has happened or was observed during development. Each entry
is: symptom → how you notice → what to do → what remains.

## FM1 — The IPv6 prefix rotates

**Symptom:** the Mac's tunnel shows "Active" but no traffic; RustDesk says the
peer is unreachable. Nothing on the host looks wrong.

**Why:** residential ISPs re-delegate the prefix. The Mac's `Endpoint` still
contains the old address. Observed three times in a single evening on the
machine this was built on.

**Detect:** `remote-access-verify` compares the DNS record with the current
source address and fails on a mismatch. Without DDNS configured, compare
manually:

```bash
curl -6 -s https://ifconfig.co
```

**Fix:** with DDNS, nothing — the record updates within five minutes. Without
it, edit the Mac's `Endpoint` to the new address in brackets:
`[2001:db8::1]:51820`.

**Residual:** up to one timer interval of downtime during a rotation.

## FM2 — The host reboots and stops at the LUKS prompt

**Symptom:** total silence. No port, no handshake, no error anywhere.

**Why:** the root volume is encrypted. Until a human types the passphrase,
nothing userspace exists, including WireGuard.

**Detect:** you can't, remotely. This is the one failure with no remote signal.

**Fix:** don't reboot while travelling. Keep the machine on a UPS. The options
that restore remote access are: initramfs SSH unlock (dropbear + an extra
keyslot), or out-of-band hardware (PiKVM). Both reduce the value of full-disk
encryption; that trade was declined.

**Residual:** accepted, and documented so it is a decision rather than a
surprise.

## FM3 — The client network has no IPv6

**Symptom:** RustDesk cannot connect; the tunnel never handshakes.

**Why:** hotel Wi-Fi, captive portals, and some mobile APNs are IPv4-only or
NAT64. There is no route to the host's address.

**Detect:** on the Mac, check for a global IPv6 address before blaming anything
else. If `ifconfig` shows only `fe80::`, this is it.

**Fix:** none within this design. A relay or a second path over IPv4 would fix
it and would turn this into a service to operate.

**Residual:** permanent. Stated in the README.

## FM4 — The host suspends

**Symptom:** identical to FM2, but reversible.

**Why:** suspend powers down the NIC. No socket, no handshake.

**Detect:** `systemctl is-enabled sleep.target` reports `masked` when the
mitigation is in place.

**Fix:** `install.sh` masks `sleep`, `suspend`, `hibernate`, `hybrid-sleep`
unless run with `--allow-sleep`. `remote-access-verify` warns if they are not
masked.

**Residual:** higher idle power draw.

## FM5 — A package upgrade re-enables RustDesk at boot

**Symptom:** `rustdesk` is listening on 21118 with no tunnel up; the machine is
no longer "default off".

**Why:** package install scripts may re-enable services, and the RustDesk UI
can add an autostart entry.

**Detect:** `remote-access-verify` fails if the service is enabled at boot or
if an autostart file exists.

**Fix:**

```bash
systemctl disable rustdesk.service
rm -f ~/.config/autostart/rustdesk.desktop /etc/xdg/autostart/rustdesk.desktop
remote-access off
```

**Residual:** drift will recur; that is why the check exists.

## FM6 — A firewall rule disappears

**Symptom:** either the tunnel never comes up (missing 51820) or RustDesk is
reachable by more than the intended peer (missing allowlist).

**Why:** ufw state lives in `/etc/ufw`; a reset, a profile change, or a manual
`ufw reset` silently removes the rules.

**Detect:** `sudo remote-access-verify` — it fails on either condition.

**Fix:** re-run `sudo ./install.sh` (idempotent) and verify.

## FM7 — The Mac is lost or stolen

**Symptom:** someone holds the tunnel key.

**Why:** the design has no second factor; possession of the client key *is* the
credential.

**Detect:** the handshake alert fires when traffic resumes after a gap
(`remote-access-watch`, one-minute poll). It notifies locally and logs to the
journal.

**Fix:** immediately remove the peer on the host:

```bash
sudo sed -i '/^\[Peer\]/,$d' /etc/wireguard/wg0.conf
sudo systemctl restart wg-quick@wg0
```

Generate a new client keypair before re-adding a peer. Note that this requires
physical or existing access to the host.

**Residual:** there is no remote revocation path. That is a real limitation of
a no-server design.

## FM8 — A RustDesk vulnerability

**Symptom:** depends on the CVE.

**Why:** RustDesk is a large, network-facing application and has had
authentication and file-access bugs.

**Detect:** distribution advisories, RustDesk releases, `remote-access-verify`'s
provenance section.

**Fix:** patch and rebuild. The allowlist bounds the blast radius: an attacker
must already control the client device or the host.

**Residual:** patch lag.

## FM9 — The host's package database goes stale

**Symptom:** every mirror returns 404; the build cannot start.

**Why:** a month-old `pacman` sync database names package versions that have
been superseded and deleted from mirrors.

**Detect:** compare the local sync database with the mirror's:

```bash
tar -xzOf /var/lib/pacman/sync/extra.db "$(tar -tzf /var/lib/pacman/sync/extra.db | grep '^cmake-')desc" | grep -A1 VERSION
```

**Fix:** `sudo pacman -Syu`. `install.sh` now warns if any sync database is
older than seven days.

**Residual:** none, but a full upgrade is a change window, not a background
task.
