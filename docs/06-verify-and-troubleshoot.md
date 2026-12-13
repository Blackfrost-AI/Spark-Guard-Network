# 06 — Verify and troubleshoot

**Learning objective:** diagnose failures by layer instead of randomly changing
settings. Work from physical/LAN → UDP → WireGuard → overlay IP → application.

## First: the read-only verifier

```bash
sudo ./scripts/verify.sh
```

It checks the service, interface, routes, WireGuard state, hub reachability, and
config expectations without changing anything.

## The five-minute checklist

Run on the Spark hub:

```bash
sudo systemctl status wg-quick@wg1 --no-pager
sudo wg show wg1
sudo ip -brief address show wg1
sudo ip route show dev wg1
sudo ss -lntup | grep 51821
```

Then on the client:

```bash
ping -c 3 10.90.0.1
sudo wg show wg1
```

A healthy peer row has:

- `latest handshake: ... ago` (not empty)
- `transfer: ... received, ... sent` (both increasing on traffic)
- `endpoint: <peer IP>:<port>`
- the expected `allowed ips`

## Symptom: interface missing

```text
Device "wg1" does not exist.
```

Check:

```bash
sudo systemctl status wg-quick@wg1 --no-pager
sudo journalctl -u wg-quick@wg1 -n 50 --no-pager
sudo test -f /etc/wireguard/wg1.conf && echo config-present
sudo wg-quick up wg1   # manual attempt; safe if wg1 is absent
```

Common causes: config syntax error, wrong interface name, missing `wg-quick`.

## Symptom: no handshake

A handshake requires the client to send traffic first and the hub to have the
matching peer public key. Check:

- client `PublicKey` equals the hub public key;
- hub `PublicKey` equals the client public key (not the private key);
- `Endpoint` is `SPARK_LAN_IP:51821`, not `10.90.0.1`;
- UDP 51821 is allowed by any host firewall;
- the client route sends `10.90.0.0/24` into the tunnel (`AllowedIPs`);
- client and hub MTU match for the first test (`1420`).

## Symptom: handshake works but ping fails

- Verify both overlay addresses: hub `10.90.0.1/24`, peer `10.90.0.2/32`.
- On the hub, ensure `AllowedIPs = 10.90.0.2/32` for that peer.
- On the client, use `ping 10.90.0.1`, not the Spark's LAN address.
- For peer-to-peer pings, confirm `cat /proc/sys/net/ipv4/ip_forward` is `1`.
- Check no other service on the Spark already uses `10.90.0.0/24`.

## Symptom: works, then drops on a phone/laptop

- Confirm `PersistentKeepalive = 25` on the roaming client.
- Compare `wg show` before and after; watch `latest handshake` and transfer.
- Check whether the device changed networks (LAN IP/endpoint changes are normal;
  WireGuard should re-establish).
- Lower MTU to `1380` if some sites/apps behave oddly while ping works.

## Symptom: endpoint changes after reboot

The Spark's LAN IP should be stable via DHCP reservation or static config. If
the router gives it a new LAN IP, update the client `Endpoint` values. An
optional stable local DNS name also helps. Check current address:

```bash
ip -brief -4 address show enP7s7
```

## Log and evidence collection

```bash
sudo journalctl -u wg-quick@wg1 -b --no-pager
sudo wg show wg1
sudo ./scripts/verify.sh | tee verify-output.txt
```

Do not paste real private keys into issue reports. Redact configs or share only
the public key, address, and handshake status.

## Checkpoint

- [ ] you can explain why no handshake differs from a working handshake + ping
- [ ] you know the difference between hub and client `AllowedIPs`
- [ ] you can locate the service logs and interface state
- [ ] you changed at most one variable at a time

Continue to [chapter 7](07-remove-the-lab.md).
