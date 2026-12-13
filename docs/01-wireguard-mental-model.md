# 01 — WireGuard mental model

**Learning objectives:** understand what an overlay is, what keys do, why peers
need IP addresses, and why WireGuard has no central server but still needs one
machine to be the hub for this lab.

## The big picture

An **overlay network** is a private network that rides on top of another network
(the Internet, your LAN, or both). WireGuard gives each device a virtual network
interface, usually called `wg0`. Packets sent to that interface are encrypted
and sent to a peer.

```text
normal network:  laptop ---- router ---- switch ---- spark
overlay network: laptop wg0 =================== wg0 spark
```

Only devices that hold the right keys can decrypt the traffic. The underlying
network sees UDP packets; the overlay sees a private IP network.

## Keys are identity

Every WireGuard device has:

- a **private key** — secret, stays on that device; and
- a **public key** — derived from the private key, safe to share.

A peer entry says, in effect:

> "Traffic for `10.90.0.2` is authenticated by public key `abc...` and travels
> encrypted to the endpoint I know for that peer."

There are no usernames and passwords in WireGuard. The key pair **is** the
identity. A preshared key (PSK) is an optional extra symmetric secret mixed into
the handshake. This lab generates one per peer for defense in depth.

## Cryptokey routing

WireGuard combines a key with an IP route:

- `AllowedIPs` on a **client** says: "send traffic for these destinations into
  the tunnel."
- `AllowedIPs` on the **hub** says: "traffic for this destination belongs to
  this peer, and only that peer."

That is why each peer gets a unique `/32`, such as `10.90.0.2/32`. Reusing an
address breaks routing and makes the symptom look like a connectivity problem.

## Why one hub, even though WireGuard is peer-to-peer?

WireGuard peers can connect directly to each other, but you still need a
**rendezvous point** and consistent routing. For this lab the Spark is the hub:

- it has a stable address on the LAN (`10.0.0.31` in our example);
- it listens on `51821/udp`;
- it forwards packets between peer interfaces;
- new learners only need to reach the Spark, not every other peer.

No cloud VPS is required when the devices can reach the Spark directly.

## What "persistent" means

A working `wg show` does not mean the setup is persistent. Persistence means:

- configuration lives in `/etc/wireguard/wg1.conf`;
- a boot service (`wg-quick@wg1`) recreates the interface and routes;
- keys and address assignments live on disk, not in a shell command history;
- the configuration can be verified after a real reboot.

That is covered in [chapter 5](05-persistence-and-reboot.md).

## Checkpoint

Can you answer these?

1. What does the private key never leave? *(The device where it was generated.)*
2. Why must two peers not share `10.90.0.2/32`? *(The hub's cryptokey routing
   would have two possible destinations for the same prefix.)*
3. Does the hub need to be on the public Internet? *(No, not on a LAN. Remote
   devices need a reachable endpoint, such as port forwarding or a public VPS.)*

Continue to [chapter 2](02-lab-topology.md).
