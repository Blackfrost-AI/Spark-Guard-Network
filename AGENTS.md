# AGENTS.md — instructions for adding a device to the Spark lab

These instructions are for an AI agent or an operator who wants a deterministic
"add a device" procedure. The lab is educational. Do not modify the GCP hub or
the Spark's existing `wg0` production interface.

## Preconditions

- You are on the Spark that hosts the lab (`hostname` = `frosty-spark-1`).
- `/etc/wireguard/wg1.conf` exists and `wg-quick@wg1` is active.
- You can use `sudo`. Commands that write keys or configs run on the Spark.
- The new device is on the same LAN as the Spark, or the requester has supplied
  a reachable IP/port. If the endpoint is unknown, stop and report.
- Do not print, commit, or transmit private key material. Public keys, IP
  addresses, and status are safe to show.

## Procedure

1. Inspect before acting:

   ```bash
   sudo wg show wg1
   sudo grep -E '^(PublicKey|AllowedIPs|ListenPort)' /etc/wireguard/wg1.conf
   ip -brief address show dev wg1
   sudo cat /var/lib/spark-wg-lab/lan-endpoint
   ```

2. Choose a unique, shell-safe name (letters, digits, `-`, `_`), for example
   `learner-laptop`. Never reuse a name that already exists in
   `/etc/wireguard/wg1.conf`.

3. Run the repo script from the repo root:

   ```bash
   sudo ./scripts/add-peer.sh learner-laptop
   ```

   Optionally specify an address:
   `sudo ./scripts/add-peer.sh learner-laptop 10.90.0.10`

4. Capture the receipt:

   ```bash
   sudo cat /var/lib/spark-wg-lab/peers/learner-laptop/receipt.json
   ```

   This contains the public key, assigned address, endpoint, and client config
   path. Treat the private client config as a secret.

5. Give the learner the generated file `out/<name>.conf`. It is root-owned
   (mode 0600); copy it with `sudo cp out/<name>.conf /tmp/<name>.conf`
   and `sudo chown <user>:<group> /tmp/<name>.conf` before transferring it as
   the learner. They import it into the WireGuard app (mobile: scan QR /
   import file; desktop: import tunnel). The file contains the private key;
   transport it by an approved local method.

6. Verify after the learner activates the device:

   ```bash
   sudo wg show wg1
   sudo ping -I wg1 -c 2 10.90.0.1
   ```

   On the new device, test its overlay address and the hub (`10.90.0.1`).
   A current handshake proves the tunnel is alive. Update the receipt's
   `handshake_verified` to true only if you actually observed it.

## Rollback

If enrollment fails before the client is imported, remove the peer block from
`/etc/wireguard/wg1.conf` and its `/var/lib/spark-wg-lab/peers/<name>` state,
or restore from the backup you made before editing. Never edit a live config
without a backup and a successful `wg show` afterward.

## What not to do

- Don't use addresses in `10.80.0.0/16`; those belong to the existing GCP
  overlay and must not be reused here.
- Don't reuse private keys from the GCP overlay. Generate fresh lab keys.
- Don't open router or cloud firewall ports unless a remote device requires it.
- Don't leave the lab running just because it was tested. Tell the user it is
  disposable and provide teardown: `sudo ./scripts/uninstall-lab.sh`.
