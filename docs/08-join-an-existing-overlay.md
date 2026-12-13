# 08 — Optional: join an existing overlay instead

**Learning objective:** understand that the Spark can be a peer of an existing
overlay and a hub of its own lab at the same time.

## Why this matters

Hosting a new overlay is useful for learning, but production networks are often
already built. The Spark in this environment is already a member of the GCP
`10.80.0.0/16` overlay as `10.80.10.37/32` on `wg0`. That is a separate role
from being the `wg1` lab hub.

```text
Existing production overlay       New educational lab
GCP hub 10.80.0.1                 Spark local hub
        |                         10.90.0.1
   Spark wg0 10.80.10.37          Spark wg1
        |                         |
 existing peers                 laptop/phone
```

## Compare the configs

Existing production peer (`wg0`) typically has:

```ini
[Interface]
Address = 10.80.10.37/32
PrivateKey = <production key>
MTU = 1380

[Peer]
PublicKey = <GCP hub public key>
Endpoint = 34.16.180.142:51820
AllowedIPs = 10.80.0.0/16
PersistentKeepalive = 25
```

Our new lab hub (`wg1`) has:

```ini
[Interface]
Address = 10.90.0.1/24
ListenPort = 51821
PrivateKey = <new lab key>
MTU = 1420
```

Different interface names, subnets, ports, keys, and roles can coexist.

## What changes when you only join (no hosting)

1. Ask the existing overlay operator to allocate an unused `/32`.
2. Generate a fresh keypair on the Spark; send only the public key.
3. The operator adds the `[Peer]` to the existing hub.
4. The operator returns the hub public key and endpoint.
5. You write `/etc/wireguard/wg0.conf` (or a non-conflicting name), with:
   - `Address = <assigned /32>`
   - `AllowedIPs = <remote overlay CIDR>`
   - `Endpoint = <hub public IP>:51820`
   - optional `DNS` only if the operator provides it.
6. `sudo systemctl enable --now wg-quick@wg0`
7. Verify `wg show wg0`, route, and ping the remote hub.

## If you want the existing overlay to reach lab peers (advanced)

Do not do this unless the existing hub operator approves. They would add
`10.90.0.0/24` to the Spark peer's `AllowedIPs`, and you would need routing/NAT
for return traffic. The standalone lab deliberately avoids that dependency so
it can be taught without production changes.

## Checkpoint

- [ ] you can distinguish a peer-only config from a hub config
- [ ] you know why this lab does not need GCP
- [ ] you can explain how both interfaces can coexist on one Spark

You now have the full picture: build, verify, persist, extend, and remove.
