# 04 — Add your first device

**Learning objective:** enroll a laptop or phone, explain what the generated
client file contains, and prove the tunnel works.

## Step 1 — generate the device config on the Spark

```bash
cd Spark-Guard-Network
sudo ./scripts/add-peer.sh my-laptop
```

The script:

1. picks an unused address (`10.90.0.2` for the first device);
2. generates a new private key, public key, and PSK for this device;
3. appends a `[Peer]` block to `/etc/wireguard/wg1.conf`;
4. applies the peer live with `wg set` (no hub restart);
5. writes `out/my-laptop.conf` with mode `0600`;
6. writes a receipt under `/var/lib/spark-wg-lab/peers/my-laptop/`.

Expected ending:

```text
Peer added: my-laptop
  Overlay IP:   10.90.0.2/32
  Public key:   <public key>
  Client file:  out/my-laptop.conf
  Receipt:      /var/lib/spark-wg-lab/peers/my-laptop/receipt.json
```

## Step 2 — inspect the client config

```bash
sudo cat out/my-laptop.conf
```

It contains a private key. That is expected; do not commit or publish this file.
The fields are:

| Field | Value in the lab | Meaning |
|---|---|---|
| `[Interface] PrivateKey` | generated on Spark | Device's identity. |
| `Address` | `10.90.0.2/32` | Device overlay address. |
| `MTU` | `1420` | Match the hub unless troubleshooting. |
| `[Peer] PublicKey` | hub public key | Who the device trusts as hub. |
| `PresharedKey` | generated per device | Optional extra handshake secret. |
| `Endpoint` | `10.0.0.31:51821` | Spark LAN address and UDP port. |
| `AllowedIPs` | `10.90.0.0/24` | Send only lab traffic via tunnel. |
| `PersistentKeepalive` | `25` | Keeps NAT/state alive; important for roaming devices. |

## Step 3 — move the config to the device

The scripts create `out/` as root-owned with restrictive permissions. The
`sudo` commands below make a user-readable copy for transport. To a Linux
laptop:

```bash
sudo cp out/my-laptop.conf /tmp/spark-lab.conf
sudo chown "$(id -un)":"$(id -gn)" /tmp/spark-lab.conf
scp /tmp/spark-lab.conf user@10.0.0.50:/tmp/spark-lab.conf
# On the laptop:
sudo install -m 600 /tmp/spark-lab.conf /etc/wireguard/wg1.conf
sudo systemctl enable --now wg-quick@wg1
```

For macOS/Windows/iOS/Android, import `out/my-laptop.conf` into the official
WireGuard app. On a phone you can display a QR code from the config with
`qrencode` if you prefer:

```bash
sudo apt install qrencode
sudo qrencode -t ansiutf8 < out/my-laptop.conf
```

## Step 4 — verify from both ends

On the device:

```bash
ping 10.90.0.1           # hub overlay address
sudo wg show wg1         # latest handshake should be recent
```

On the Spark:

```bash
sudo wg show wg1
sudo ./scripts/verify.sh
```

Expected `wg show wg1` on the Spark:

```text
interface: wg1
  public key: <hub public key>
  private key: (hidden)
  listening port: 51821

peer: <device public key>
  preshared key: (hidden)
  endpoint: 10.0.0.50:xxxxx
  allowed ips: 10.90.0.2/32
  latest handshake: 10 seconds ago
  transfer: ... received, ... sent
```

The handshake is the key proof: `wg` has authenticated the peer and traffic is
flowing. "Peer added" alone only proves config was written.

## Step 5 — add another device (and see allocation)

```bash
sudo ./scripts/add-peer.sh my-phone
```

Notice it picks `10.90.0.3`. Two peers can now reach each other through the hub
because IP forwarding is enabled. Try from the laptop:

```bash
ping 10.90.0.3
```

## Agent runbook

If you want an agent to repeat this procedure deterministically, follow
[AGENTS.md](../AGENTS.md). It includes exact prechecks, the commands, receipt
capture, and rollback safety rules.

## Checkpoint

- [ ] `sudo wg show wg1` shows a recent handshake
- [ ] the device can ping `10.90.0.1`
- [ ] two devices can ping each other by overlay IP
- [ ] private configs were not committed to git

Continue to [chapter 5](05-persistence-and-reboot.md).
