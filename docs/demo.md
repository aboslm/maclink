# Demo script (60–90 seconds, no editing)

Record at 1440p or above, terminal font large enough to read, no personal
addresses on screen. Show the *state changes*, not the code.

## Before recording

```bash
remote-access off
sudo remote-access-verify | tail -3     # expect failures: tunnel down
```

Blur any IPv6 address that appears, or use a throwaway prefix.

## Shot list

1. **0:00 — the switch is off.**
   Terminal: `remote-access status` → tunnel down, nothing listening.
   Narrate: "Nothing is running. No daemon, no port."

2. **0:10 — turn it on.**
   Click the panel icon (or run `remote-access on`).
   Terminal: `ss -lun | grep 51820` → one UDP socket.
   Narrate: "One port, only while I ask for it."

3. **0:20 — the Mac connects.**
   Cut to the Mac. WireGuard → toggle on. Show the handshake.
   `ping6 fd42::1` on the Mac → replies.

4. **0:30 — the desktop.**
   RustDesk → `fd42::1` → password → the PC desktop appears.
   Move a window, type a line in a terminal on the PC. Prove it is live.

5. **0:40 — the allowlist.**
   On the host: `sudo ufw status verbose | grep 21118` → restricted to
   `fd42::2`.
   Narrate: "Even inside the tunnel, only one address can reach the desktop."

6. **0:50 — verify.**
   `sudo remote-access-verify` → all green, `0 failed`.
   Scroll slowly past the provenance block.

7. **1:05 — turn it off.**
   Click the icon. `ss -lun | grep 51820` → nothing.
   Narrate: "The port no longer exists."

## After

- Add a GIF of steps 1–3 to the top of the README (keep it under 5 MB).
- Do not show: your real address, your DuckDNS token, the RustDesk password,
  or the contents of `/etc/wireguard`.
