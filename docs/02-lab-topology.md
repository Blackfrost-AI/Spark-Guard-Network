# 02 — Lab topology and addressing

**Learning objective:** predict exactly which interface, IP, port, and key each
machine will use before writing any config.

## Topology

```text
                       LAN: 10.0.0.0/24
   +------------------+       +------------------+
   | laptop           |       | phone            |
   | eth/WiFi 10.0.0.x|       | WiFi 10.0.0.x    |
   +--------+---------+
            |                         |
            +-----------+   +---------+
                        |   |
                   +----+---+----+
                   | DGX Spark   |
                   | enP7s7      |
                   | 10.0.0.31   |  <- LAN endpoint
                   |             |
                   | wg1         |
                   | 10.90.0.1/24|  <- overlay hub
                   +-------------+
                        |
                        |
                   +----+------------------+
                   | optional production   |
                   | wg0 = 10.80.10.37/32  |
                   | existing GCP overlay  |
                   +------------------------+
```

## Addressing plan

| Item | Value | Why |
|---|---|---|
| Lab interface | `wg1` | Avoids the existing production `wg0`. |
| Lab subnet | `10.90.0.0/24` | Separate from GCP's `10.80.0.0/16`. |
| Hub overlay IP | `10.90.0.1/24` | First address, easy to remember. |
| First device | `10.90.0.2/32` | One address per peer. |
| More devices | `10.90.0.3` ... `.254` | Allocated automatically. |
| WireGuard port | `51821/udp` | Avoids any other `51820` install. |
| LAN endpoint | `10.0.0.31:51821` | This Spark's LAN address. |
| Allowed IPs | `10.90.0.0/24` | Only lab traffic enters the tunnel. |
| MTU | `1420` | WireGuard's usual starting point; lower to `1380` if needed. |

## Why the client and hub AllowedIPs differ

On the **client**, `AllowedIPs = 10.90.0.0/24` means: "route the whole lab
subnet through the tunnel." The client only has one peer (the hub), so this is
valid and convenient.

On the **hub**, each peer has `AllowedIPs = 10.90.0.2/32`,
`10.90.0.3/32`, and so on. The hub needs to know which peer owns each individual
address. If every hub peer said `10.90.0.0/24`, WireGuard would not know where
to send a packet.

## What the overlay does not do

This standalone lab does **not**:

- route normal internet traffic through the Spark;
- expose your LAN to the Internet;
- change your production `wg0`/`10.80.0.0/16` tunnel;
- provide DNS to clients (an optional DNS server can be added later);
- require a cloud account, static public IP, or open router port for LAN-only
  devices.

## Checkpoint

- The Spark's LAN address: `ip -brief -4 addr`
- The existing production tunnel, if present: `ip -brief addr show wg0`
- The lab subnet: `10.90.0.0/24`

Continue to [chapter 3](03-build-the-hub.md).
