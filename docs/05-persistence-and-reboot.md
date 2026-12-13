# 05 — Persistence across reboots

**Learning objective:** make the lab survive restarts, understand which pieces
provide persistence, and verify after a real reboot rather than assuming.

## What must survive

| Piece | Where it lives | Why it matters |
|---|---|---|
| Hub config | `/etc/wireguard/wg1.conf` | Recreates interface, address, port, peer keys, routes. |
| Private/public keys | `/var/lib/spark-wg-lab/` and `wg1.conf` | Identity and peer authentication. |
| Client configs | each device's WireGuard app or `/etc/wireguard/wg1.conf` | Device identity and routes. |
| Boot unit | `wg-quick@wg1.service` | systemd starts the tunnel after boot. |
| Forwarding | `/etc/sysctl.d/99-spark-wg-lab.conf` | Peers can reach each other. |
| Add-peer state | `/var/lib/spark-wg-lab/peers/` | Receipts for future audit/repair. |

## Enable the boot service

The installer runs:

```bash
sudo systemctl enable wg-quick@wg1
```

`enable` creates the boot symlink but does not necessarily start it. The
installer also starts/restarts it. Check both states:

```bash
sudo systemctl is-enabled wg-quick@wg1   # enabled
sudo systemctl is-active wg-quick@wg1    # active
sudo systemctl status wg-quick@wg1 --no-pager
```

`wg-quick@wg1` reads `/etc/wireguard/wg1.conf` and executes the equivalent of
`ip link add`, `wg setconf`, `ip address add`, and `ip route add`.

## Verify before reboot

```bash
sudo wg show wg1
sudo ./scripts/verify.sh
systemctl list-dependencies wg-quick@wg1 --no-pager 2>/dev/null | head -20
```

## Real reboot test

Only claim reboot persistence after you actually test it or clearly label it
"not yet tested." For the lab, schedule a convenient reboot:

```bash
sudo reboot
```

After the Spark returns, SSH in and verify:

```bash
sudo systemctl is-active wg-quick@wg1   # active
ip -brief address show wg1              # 10.90.0.1/24
sudo wg show wg1                        # peers and handshakes
sudo ./scripts/verify.sh
```

From a peer, generate traffic and check the hub counters/handshake:

```bash
ping 10.90.0.1
sudo wg show wg1
```

A handshake can take a few seconds after boot. No handshake immediately is not
always a failure; send traffic and wait ~10–20 seconds.

## Why no custom recovery timer in this lab

The Spark's production `wg0` has a custom recovery watchdog because it was
built for a specific deployment. This educational lab deliberately avoids that
complexity. If learners want a watchdog, add it as an optional advanced project:

- check `wg show wg1 latest-handshakes`;
- require repeated failures before restart;
- prevent overlapping restarts with a lock;
- log to journald;
- never auto-restart if the config or address is unexpected.

Document your own watchdog only after testing it; do not copy production
mechanisms blindly.

## Checkpoint

- [ ] `systemctl is-enabled wg-quick@wg1` prints `enabled`
- [ ] real reboot test completed, or docs say "not yet tested"
- [ ] peers show a fresh handshake after boot
- [ ] `out/<name>.conf` is unchanged and still imports successfully

Continue to [chapter 6](06-verify-and-troubleshoot.md).
