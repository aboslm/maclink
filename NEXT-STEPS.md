# Next steps (do these before you travel)

Everything below is optional *today*. The setup works right now. These four
items are what remains between "working" and "finished".

## 1. DDNS — the important one

Without it, the Mac dials a fixed IPv6 address. Your ISP rotates the prefix
(it already did once), and when that happens the Mac simply stops connecting
until you come home and fix it.

Get a token at duckdns.org (sign in with GitHub/Google, create a subdomain
such as `mypc`), then:

```bash
sudo tee /etc/remote-access/ddns.conf >/dev/null <<'EOF'
PROVIDER=duckdns
DOMAIN=mypc
TOKEN=<your-duckdns-token>
EOF
sudo chmod 600 /etc/remote-access/ddns.conf
sudo systemctl start remote-access-ddns.service
sudo ./verify.sh
```

Then on the **Mac**, edit the WireGuard tunnel and change:

```
Endpoint = mypc.duckdns.org:51820
```

That replaces the long number and makes prefix rotation a non-event.

### If it stops connecting before you set up DDNS

Find the new address on the PC:

```bash
curl -6 -s https://ifconfig.co
```

Then on the Mac, edit the tunnel's `Endpoint` to that address in brackets:

```
Endpoint = [2001:db8::1]:51820
```

Untidy, but it works until DDNS is in place.

## 2. Build RustDesk from source

Currently the prebuilt AUR binary. The source build's dependency step failed;
run it and it will name the package that breaks:

```bash
cd .
sudo ./install.sh
```

It is idempotent — everything already configured is left alone. The log goes
to `/var/log/remote-access-install.log`. Expect 30-60 minutes once the deps
install.

## 3. Silence RustDesk's public-server heartbeat

RustDesk currently contacts `rs-ny.rustdesk.com` on startup. No traffic, no
relay — just "a device exists". To stop it:

1. `remote-access off`
2. Edit `~/.config/rustdesk/RustDesk2.toml`, under `[options]`, add:
   ```
   custom-rendezvous-server = '127.0.0.1'
   ```
3. `remote-access on`
4. Confirm 21118 is still listening: `ss -ltn | grep 21118`
5. Confirm no outbound connection: `ss -tn | grep -c ':21116'`

Direct IP access keeps working; the app just stops registering itself.

## 4. Run the full report

```bash
sudo ./verify.sh
```

Expect `0 failed`. If a firewall check fails, the allowlist is wrong and
RustDesk is reachable by anything on the tunnel.

---

## Routine

```bash
remote-access on      # before you leave the house
remote-access status  # what is actually running
remote-access off     # when you're back
```

The port only exists while it is on. That is the entire security model —
leave it off at home.
