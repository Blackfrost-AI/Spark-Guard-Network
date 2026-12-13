# 03 — Build the hub, line by line

**Learning objective:** create a working WireGuard hub on the DGX Spark and
understand every configuration line. You can run the script, then read this
chapter to see what it did.

## Step 1 — install the tools

```bash
sudo apt update
sudo apt install -y wireguard-tools
```

`wireguard-tools` supplies `wg` and `wg-quick`. On modern Ubuntu the WireGuard
data path is built into the kernel, so no separate kernel module is needed.

Check:

```bash
wg --version
```

## Step 2 — run the lab hub installer

```bash
cd Spark-Guard-Network
sudo ./scripts/install-hub.sh
```

The script is **idempotent**: if `/etc/wireguard/wg1.conf` already exists, it
does not overwrite it. It then enables and starts `wg-quick@wg1`.

Expected ending:

```text
Lab hub is up.
  Interface:  wg1
  Subnet:     10.90.0.0/24
  Hub IP:     10.90.0.1
  UDP port:   51821
  LAN endpoint for peers: 10.0.0.31:51821
  Hub public key: <public value>
  Config: /etc/wireguard/wg1.conf
```

## Step 3 — read the generated config

```bash
sudo cat /etc/wireguard/wg1.conf
```

Example (private key replaced by a placeholder here):

```ini
[Interface]
Address = 10.90.0.1/24
ListenPort = 51821
PrivateKey = <generated hub private key>
MTU = 1420
```

Line by line:

| Line | Meaning |
|---|---|
| `[Interface]` | Settings for this machine's `wg1`. |
| `Address = 10.90.0.1/24` | The Spark's overlay address. `/24` is the lab subnet. |
| `ListenPort = 51821` | UDP port peers send encrypted packets to. |
| `PrivateKey = ...` | Generated on the Spark; never commit or paste it publicly. |
| `MTU = 1420` | Maximum packet size on the tunnel; a safe starting point. |

Each device gets its own `[Peer]` block appended by `add-peer.sh`:

```ini
[Peer]
PublicKey = <device public key>
PresharedKey = <per-device optional secret>
AllowedIPs = 10.90.0.2/32
```

## Step 4 — enable forwarding

The installer writes `/etc/sysctl.d/99-spark-wg-lab.conf` with
`net.ipv4.ip_forward=1` and applies it. This lets the hub move packets between
peers. Verify:

```bash
cat /proc/sys/net/ipv4/ip_forward   # should print 1
```

## Step 5 — verify the hub

```bash
sudo wg show wg1
ip -brief address show wg1
sudo systemctl status wg-quick@wg1 --no-pager
```

Expected `ip` output:

```text
wg1    UNKNOWN    10.90.0.1/24
```

Expected `wg show wg1` includes the interface public key, `listening port:
51821`, and no peers yet. That is normal — a hub with no devices has no handshakes.

## Step 6 — firewall, only if enabled

If `ufw` is active, allow the UDP port:

```bash
sudo ufw allow 51821/udp
```

The installer does not change cloud firewalls, routers, or GCP.

## Manual equivalent

If you want to perform the exact script steps by hand, use
`templates/hub.conf.tmpl`, generate keys, fill in the values, then:

```bash
sudo install -m 600 /path/to/wg1.conf /etc/wireguard/wg1.conf
sudo systemctl enable --now wg-quick@wg1
```

## Checkpoint

Before adding a device, confirm:

- [ ] `wg show wg1` works
- [ ] `wg1` has `10.90.0.1/24`
- [ ] `systemctl is-enabled wg-quick@wg1` prints `enabled`
- [ ] the hub public key is known (`sudo cat /var/lib/spark-wg-lab/hub-public.key`)

Continue to [chapter 4](04-add-a-device.md).
