# Why I built a serverless remote-access tool, and the three ways it locks me out

*(draft — edit before publishing)*

I wanted to reach my desktop from a laptop while travelling. Every option I
tried wanted something from me: an account, a relay, a daemon running all the
time, or all three.

So I built the narrow version: one WireGuard tunnel, one UDP port, one peer,
and a switch that exists only while I am using it.

## The design in four lines

- WireGuard in the kernel. No userspace daemon.
- The host at `fd42::1`, the laptop at `fd42::2`, talking over global IPv6.
- The desktop app (RustDesk) is reachable **only** from `fd42::2`.
- Nothing starts at boot. Off means the interface does not exist.

No relay, no account, no third party in the path except the DNS record that
tells the laptop where to dial.

## Why not Tailscale

Tailscale solves the hard parts — NAT traversal, discovery, key distribution —
and I would recommend it to most people. I rejected it for two reasons:
the coordination server learns metadata about which devices exist and when
they talk, and it is an always-running daemon. For this specific use, those
were the two things I was trying to avoid.

## The part that actually broke

Not the cryptography. The boring parts.

**My ISP rotates the IPv6 prefix.** It changed three times in one evening. A
hardcoded endpoint is a time bomb, so the laptop dials a DNS name and a timer
publishes the current AAAA record. This is the single most important piece of
the design, and it is also the least interesting to write.

**A package database went stale.** The build failed against every mirror with
404s. The mirrors were fine; my sync database was four weeks old and named
package versions that no longer existed. The diagnosis was a diff between the
local and mirror metadata — and it took far longer than it should have because
I trusted the error message instead of the data.

**My own verifier lied to me.** Twice. Once because `pacman -Q rustdesk`
matched a *provides* of a different package, so it reported "built from
source" for a prebuilt binary. Once because `ufw status` without `verbose`
does not print the default policy, so a correct firewall looked broken. Both
checks now compare the thing they claim to compare.

That last one is the lesson I keep re-learning: a check you have not seen fail
is not a check.

## The three ways it locks me out

1. **The prefix rotates** and the DNS record is stale.
2. **The machine reboots** and waits at the LUKS passphrase, where nothing
   userspace exists — including WireGuard.
3. **The hotel has no IPv6**, so there is no route at all.

Only the first is fixable in software. The second is a trade against
full-disk encryption. The third is a reason to keep a relay in reserve, which
is a different product.

## What I would do differently

Write the verifier first. Test the installer in a clean VM before running it
on the real machine. And never hand-wave "it works" — the whole point of the
project was to not trust a vendor, so trusting myself without evidence was
the obvious hypocrisy.

The code is a bash orchestration layer around WireGuard and RustDesk. The
interesting part is not the code. It is the constraints, and what they force
you to give up.

---

*Repository: <link>. Linux host, macOS client, IPv6 required. Not a product,
not audited, and it will lock you out in the three ways above.*
