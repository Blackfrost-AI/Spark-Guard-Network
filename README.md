# Spark WireGuard Lab

Learn how to build a WireGuard overlay **on an NVIDIA DGX Spark** from scratch,
then add devices, verify it, make it survive reboots, and remove it cleanly.
This is a hands-on teaching lab, not a service you must keep running.

**What you will build**

```text
                 (optional internet/LAN)
                         |
                DGX Spark (this machine)
                wg1 = 10.90.0.1/24
                UDP 51821
          _____________|_____________ 
         |             |             |
    laptop .2      phone .3      second machine .4
```

The Spark becomes the hub. New devices get a config and an address in
`10.90.0.0/24`. The lab is deliberately separate from the existing GCP/production
overlay `10.80.0.0/16`.

## Requirements

- NVIDIA DGX Spark (DGX OS or Ubuntu 24.04; `aarch64`) and `sudo`
- WireGuard tools: `wg`, `wg-quick` (`sudo apt install wireguard-tools` if absent)
- A client device on the same LAN for the first test
- ~15 minutes

> The existing production `wg0` tunnel on this Spark is not modified. This repo
> creates `wg1`. You can run both at once. The scripts target Ubuntu/DGX OS.

## Quick start

```bash
git clone https://github.com/Blackfrost-AI/Spark-Guard-Network.git
cd Spark-Guard-Network
sudo ./scripts/install-hub.sh
# Note the printed LAN endpoint, e.g. 10.0.0.31:51821

sudo ./scripts/add-peer.sh my-laptop
# Copy ./out/my-laptop.conf to the laptop (it contains a private key).
# The file is root-owned; use: sudo cp ./out/my-laptop.conf /tmp/
# Then read/copy /tmp/my-laptop.conf as your normal user.
# Import/activate it, then:

sudo ./scripts/verify.sh
```

Expected hub interface:

```text
wg1    UNKNOWN    10.90.0.1/24
```

Expected `sudo wg show wg1` shows one `peer` with a recent handshake and
`allowed ips: 10.90.0.2/32` after a device connects.

## Learning path

1. [WireGuard mental model](docs/01-wireguard-mental-model.md)
2. [Lab topology and addressing](docs/02-lab-topology.md)
3. [Build the hub, line by line](docs/03-build-the-hub.md)
4. [Add your first device](docs/04-add-a-device.md)
5. [Persistence across reboots](docs/05-persistence-and-reboot.md)
6. [Verify and troubleshoot](docs/06-verify-and-troubleshoot.md)
7. [Tear the lab down](docs/07-remove-the-lab.md)
8. [Optional: join an existing overlay instead](docs/08-join-an-existing-overlay.md)

## Verify this repo without a Spark

On any machine with Docker:

```bash
./tests/e2e-container.sh
```

This disposable Ubuntu 24.04 test builds the hub, adds two peers, checks the
actual WireGuard handshake and ping, restarts the hub to prove the on-disk
configuration is sufficient, tests a custom subnet, and removes the lab.
It does not touch the Spark or GCP.

## Repository map

- `scripts/install-hub.sh` — idempotent hub setup; safe to re-run.
- `scripts/add-peer.sh NAME [IP]` — generates device keys/config and registers it.
- `scripts/verify.sh` — read-only health checks.
- `scripts/uninstall-lab.sh` — removes only this lab.
- `templates/` — annotated config examples.
- `AGENTS.md` — instructions an agent can follow to add a device.
- `docs/` — learner-facing explanations and checkpoints.
- `tests/validate-repo.sh` — static checks for this repo.
- `tests/e2e-container.sh` — runs the full lab in a disposable Ubuntu container,
  including a real handshake and ping, without touching your Spark.

## Safety and credentials

- Private keys live in `/var/lib/spark-wg-lab` on the Spark (mode `0700`) and
  in `out/<name>.conf` on the client (mode `0600`).
- `out/` and local key material are gitignored; never commit real private keys.
- Treat `out/<name>.conf` like a password: it can join the overlay.
- The lab uses its own keys; do not reuse production/GCP keys.

## License

MIT — see [LICENSE](LICENSE).
