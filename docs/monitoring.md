# Monitoring

A remote-access tool that is silent by default is also blind. This component
watches the tunnel and says something when the facts stop matching the design.

It is deliberately narrow. WireGuard is encrypted, so there is **no content
inspection** — not as a limitation to be fixed later, but as the reason the
design is private at all. What is observable is metadata.

## What it can see

| Source | Data |
|---|---|
| `wg show <if> dump` | peer keys, endpoints, allowed IPs, handshake time, rx/tx bytes |
| `ss -Htn state established` | desktop sessions and their source addresses |
| `ss -Hltn` | listeners in the desktop port range and on 51820 |
| `ss -Htn` | outbound connections to the vendor rendezvous port |
| config + DNS | tunnel config hash, published record vs current address |

Sampled every 3 seconds. No packet capture, no eBPF, no kernel module.

## Rules

| ID | Severity | Fires when | Why it matters |
|---|---|---|---|
| R01 | critical | a peer key appears that was not present at baseline | someone learned a key into the tunnel |
| R02 | warn | more than one peer | the design is one host, one client |
| R03 | critical | a desktop session comes from an address other than the paired one | the allowlist is not doing its job |
| R03b | warn | more than one desktop session | two people driving the same desktop |
| R04 | warn | something listens on the desktop ports while the desktop app is not running | unexpected server |
| R05 | warn | an outbound connection to the vendor rendezvous port | the heartbeat is not silenced |
| R06 | warn | more than 10 handshakes in 60 s | probe, scan or brute-force attempt |
| R07 | warn | byte counters advance while the tunnel is down | something is moving traffic that should not exist |
| R08 | warn | the DNS record does not match the current address | the prefix rotated; the client will fail to connect |
| R09 | warn | the tunnel config changed since baseline | an edit nobody recorded |

Every alert carries the numbers that fired it. There is no scoring, no model,
and no "anomaly" you cannot explain to yourself at 2 a.m.

## Event log

`/var/log/remote-access/events.jsonl`, one JSON object per line, chained:

```
hash[n] = sha256( hash[n-1] + canonical_json(event without hash) )
```

Edit or delete a line and the chain breaks:

```bash
remote-access-monitor --verify-log
# ok: 42 events, ok
# BROKEN: 17 events, chain broken
```

That does not make the log unforgeable — root can rewrite the whole file — but
it makes silent, partial tampering detectable, which is the realistic threat
for a single-user machine.

## Reading it

```bash
remote-access-monitor --snapshot     # current state as JSON
remote-access-monitor --events 20    # recent alerts, human readable
```

The GUI has a **Monitor** button; the browser panel shows throughput,
sessions, active alerts and the last four events, refreshed every 4 seconds.

## Honest limits

- **A compromised client looks normal.** If the paired device is doing the
  driving, there is nothing anomalous in the metadata.
- **A protocol-level exploit looks like traffic.** No DPI, so a RustDesk bug
  that speaks the right protocol is invisible.
- **No automatic blocking.** Alerts notify and log; they do not drop the
  tunnel. An `--enforce` mode would be easy to add and easy to misfire.
- **Three-second resolution.** Short bursts can be missed.
- **Baseline drift is silent.** If the first run happens after a compromise,
  the baseline is wrong.

## Why this is different

Commercial remote-access tools log in to someone's cloud and show you a
session list. Host IDS is blind to WireGuard. `wireguard_exporter` gives you
counters and no judgement.

This is a small, local, explainable layer that knows the *specific* shape of
this deployment — one peer, one desktop port, one address allowed — and
checks that shape continuously. No telemetry, no account, no model, and the
alerts are readable by the person who has to act on them.
