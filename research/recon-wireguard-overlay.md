# Recon: WireGuard overlay on DGX Spark

**Date:** 2026-12-13 · **Scope:** read-only reconnaissance of the existing `10.80.0.0/16` overlay, the DGX Spark, and the GCP `redpillreader` hub. No changes were made. All commands below were executed and verified this session.

---

## 1. Goal (as understood)

Build an educational repo that teaches, end to end:

1. How to stand up a WireGuard overlay on a **DGX Spark**.
2. How to make it **persistent across restarts**.
3. **Agent instructions** for adding new devices to the overlay.

To model the repo on proven practice, study the existing `10.80.0.0/16` overlay whose hub is a GCP VPS in the `redpillreader` project. Then use the Spark itself as the build/test bed — giving the Spark its own overlay.

## 2. Control host and tooling

| Item | Value |
|---|---|
| Control machine | Mac mini (`Craigs-Mac-mini.local`, macOS, arm64) |
| Workspace | `/Volumes/craigssd/Spark-Guard-Network` (empty; new repo will live here) |
| `wg` / `wg-quick` | `/opt/homebrew/bin/wg`, `/opt/homebrew/bin/wg-quick` (Homebrew) |
| `gcloud` | `/Users/craigmac/.google-cloud-sdk/google-cloud-sdk/bin/gcloud` |
| GCP account / default project | `tal27416@gmail.com` / `blackfrost-ai-prod` (override with `--project`) |
| SSH key for Spark | `~/.ssh/id_ed25519` via `ssh spark` (→ `blackfrost_ai@10.0.0.31`) |
| SSH key for hub | `~/.ssh/google_compute_engine` via `ssh craigmac@10.80.0.1` (overlay path, `sudo -n` works) |
| Existing WG artifacts | `/Users/craigmac/craig/state/wireguard/` (configs, keys, enrollment scripts, receipts) |

## 3. Existing overlay — architecture (reference model)

```
                         Internet
                             |
              GCP us-west4-a, project redpillreader-249ec
              wg-hub (e2-micro)  34.16.180.142:51820/udp
              wg0 = 10.80.0.1/16   ens4 = 10.182.0.2/32
              NAT (MASQUERADE) + forwarding enabled
                             |
        ---------------------+---------------------
        |          |          |         |         |
   10.80.10.10  10.80.10.37  ...    10.80.10.50  etc.
   Mac mini     DGX Spark            (operator peer)
   (spoke)      (spoke)              (spoke)
```

### Hub facts (verified by CLI)

- **Instance:** `wg-hub`, zone `us-west4-a`, machine type `e2-micro`, external IP `34.16.180.142`, internal IP `10.182.0.2`.
- **Config:** `/etc/wireguard/wg0.conf`; `wg-quick@wg0` is `enabled` (survives reboot).
- **Address/listen:** `10.80.0.1/16`, UDP `51820`. GCP firewall rule `allow-wg-hub` permits `udp:51820`.
- **Routing:** `net.ipv4.ip_forward` on; `PostUp` adds `FORWARD -i/-o wg0 ACCEPT` and `POSTROUTING -o ens4 -j MASQUERADE`. `PostDown` removes them.
- **ACL persistence pattern:** `PreUp = /usr/bin/python3 /etc/wireguard/peer-acls/<peer>/rules.py` runs idempotent iptables scripts at boot, so per-peer firewall rules (chains `WGT38_FWD`, `WGF39_FWD`) are re-applied every start without a separate service.
- **DNS:** newer peers use `DNS = 10.80.0.1` (AdGuard Home on the hub, verified in peer `grant-ai-wg`); the original Mac spoke has no DNS line (split-tunnel only).
- **Conventions:** client `Address = 10.80.10.X/32`, `AllowedIPs = 10.80.0.0/16` (split tunnel), `MTU = 1380`, `PersistentKeepalive = 25`.

### Addressing in use (from live `wg show` + `wg0.conf`)

| IP | Peer / note |
|---|---|
| `10.80.0.1` | **Hub** (`wg-hub`, GCP) |
| `10.80.10.10` | Mac mini (this machine; first spoke) |
| `10.80.10.11`–`.23` | various spokes (see hub config for pubkeys) |
| `10.80.10.24` | `frosty` (was `quad`) |
| `10.80.10.26` | client control panel (`172.236.12.37`) |
| `10.80.10.29`–`.36` | assorted spokes; `.36` added 2026-08-18 |
| `10.80.10.37` | **`frosty-spark-1` (DGX Spark)** — added 2026-09-04 |
| `10.80.10.38` | restricted "Spark tmux" peer (TCP 2222 only to `.37`) |
| `10.80.10.39` | `vcruz305` restricted SSH peer |
| `10.80.10.40`–`.42` | `b300-test`, `frostbyte-prototype` (GCP us-central1-c), `grant-ai-wg` |
| `10.80.10.44`/`.45` | `lium-prod-a` / `lium-prod-b` (multiple keys per IP) |
| `10.80.10.50` | operator-requested peer (2026-11-10) |
| `10.80.10.100`, `.101` | reserved peers |

Note `.14` also advertises the LAN route `192.168.50.0/24`, and `.44`/`.45` demonstrate that one overlay IP can be served by more than one key/device.

## 4. DGX Spark — current state

| Item | Value |
|---|---|
| Hostname | `frosty-spark-1` |
| Hardware | NVIDIA **GB10** (Grace Blackwell Superchip — DGX Spark); `nvidia-smi` works |
| OS / arch | Ubuntu 24.04.5 LTS, `aarch64` |
| LAN address | `10.0.0.31/24` (`enP7s7`); SSH alias `spark` |
| WireGuard tools | `/usr/bin/wg`, `/usr/bin/wg-quick` |
| Current overlay identity | **`10.80.10.37/32` on `wg0`**, route `10.80.0.0/16 dev wg0` |
| Hub view | peer `baLDDP1m9hcUXOsnwjHMx2eEzvXe+cQWbE73gKLU4Tc=`, no PSK, endpoint `70.175.45.155:58665`, handshaking (20s), ~5.8 GiB rx / 23 GiB tx |
| Boot persistence | `wg-quick@wg0.service` = **enabled/active** |
| Extra resilience | `craig-spark-wg-recover.timer` (every 60s) → `craig-spark-wg-recover.service` → `/usr/local/sbin/craig-spark-wg-recover` |

### Existing Spark recovery mechanism (worth documenting in the repo)

Source + README + tests live in `/home/blackfrost_ai/craig-wg-recovery-20261005/` (owner-readable; `/etc/wireguard/wg0.conf` itself is `0700 root`, so reading it needs interactive `sudo`).

- Checks every minute, but only after a 120s boot grace and only when a physical NIC is up.
- Healthy if a forced-interface ping to `10.80.0.1` succeeds **or** the handshake is ≤300s old.
- Requires two failed samples ≥60s apart before restarting; 10-minute cooldown between restarts; state in `/run/craig-spark-wg-recovery/state.json`.
- Refuses to act on unexpected wg0 address, unexpected peer count, disabled/masked units, or pending systemd jobs — fails closed.
- Journal logs only; no network calls beyond the overlay ping.

### Verified connectivity (this session)

- Spark → hub: `ping -I wg0 10.80.0.1` → 0% loss, ~15 ms.
- Spark → Mac spoke: `ping 10.80.10.10` → 0% loss, ~32 ms.
- SSH to Spark and `ssh craigmac@10.80.0.1 sudo -n ...` both work from the Mac — these are the agent paths.

## 5. How peers are added today (agent pattern to formalize)

Reference implementation: `/Users/craigmac/craig/state/wireguard/create-peer50.py`. The flow:

1. Generate keypair + PSK locally (`wg genkey` / `wg pubkey` / `wg genpsk`).
2. Write client config to a known path, mode `0600` (template: `Address = 10.80.10.50/32`, hub pubkey, endpoint `34.16.180.142:51820`, `AllowedIPs = 10.80.0.0/16`, keepalive 25).
3. SSH to the hub **over the overlay** (`craigmac@10.80.0.1`, `google_compute_engine` key) and run `sudo -n python3` via stdin.
4. On the hub: take an `flock` lock, assert no address overlap and no duplicate pubkey, back up `wg0.conf`, append a commented `[Peer]` block, apply live with `wg set`, verify against `wg show wg0 dump`, and **roll back on any failure**.
5. Write a JSON receipt with the new public key, IP, file path, and verification status. Private material never printed.

Related ACL-restricted variants (`spark-tmux38-install.py`, `peer39-spark-20260920/extend-hub.py`) add a per-peer iptables chain and an idempotent `PreUp` hook so restrictions survive reboots too.

## 6. Persistence matrix (what survives a reboot today)

| Component | Mechanism | Restart-safe? |
|---|---|---|
| Hub `wg0` | `wg-quick@wg0` enabled + `PostUp`/`PostDown` NAT & forwarding | Yes (systemd) |
| Hub per-peer ACLs | idempotent `PreUp` Python scripts in `wg0.conf` | Yes |
| Spark `wg0` | `wg-quick@wg0` enabled | Yes |
| Spark tunnel self-heal | `craig-spark-wg-recover.timer` enabled | Yes |
| Mac mini spoke | `wg-quick up …` launched out-of-band by root (no active LaunchDaemon; old `com.craig.wireguard` plist was removed 2026-07-11) | Manually managed — note this gap |

## 7. Open design questions for the build phase

1. **"Spark's own overlay"** — two readings:
   - **(A)** Document the existing `10.80.0.0/16` membership of the Spark (peer `.37`) and make the repo around that.
   - **(B)** Build a **new isolated overlay hosted on the Spark** (e.g. a fresh `10.90.0.0/16` with the Spark as hub), using the GCP hub as the reference model, leaving production `10.80.0.0/16` untouched. This seems to match "use our Spark to build and test by giving the Spark its own overlay."
   - **Recommendation:** (B) for a genuinely educational, non-destructive repo; note (A) as the "join an existing overlay" chapter.
2. **Where does the repo live?** Proposed: this workspace root (`Spark-Guard-Network/`), as a Git repo with `docs/`, `scripts/`, `templates/`, `agent/` (runbooks), and `research/`.
3. **Secrets policy:** repo must contain templates and public keys only; private keys/PSKs generated on-device or referenced by path, never committed. Educational docs should explain key handling rather than publish live secrets.
4. **Scope of "add device" runbook:** a script (parameterized, idempotent, rollback-on-failure like `create-peer50.py`) plus a human runbook and a machine-readable receipt.

## 8. Repo outline (proposed, not yet created)

```
Spark-Guard-Network/
├── README.md                 # what this is, topology, quickstart
├── docs/
│   ├── 01-concepts.md        # WireGuard mental model: keys, peers, cryptokey routing
│   ├── 02-hub-on-spark.md    # full install on DGX Spark (Ubuntu 24.04, systemd)
│   ├── 03-persistence.md     # wg-quick enable, recovery timer, boot verification
│   ├── 04-add-device.md      # human runbook: add a peer
│   └── 05-troubleshooting.md # wg show, handshake, ping, MTU, NAT
├── scripts/
│   ├── install-hub.sh        # idempotent hub setup
│   ├── add-peer.sh           # parameterized peer enrollment
│   └── verify-overlay.sh     # health checks
├── templates/
│   ├── wg0-hub.conf.tmpl
│   └── peer.conf.tmpl
├── agent/AGENTS.md           # instructions an agent follows to add devices
├── research/                 # this recon + later findings
└── tests/                    # verification scripts / receipts
```

## 9. Evidence pointers

- Hub config / live state: `ssh craigmac@10.80.0.1 'sudo -n wg show'` and `sudo -n cat /etc/wireguard/wg0.conf`.
- Spark state: `ssh spark 'ip -br addr; ip route; systemctl status wg-quick@wg0 craig-spark-wg-recover.timer'`.
- Enrollment reference: `/Users/craigmac/craig/state/wireguard/create-peer50.py`.
- ACL/persistence reference: `/Users/craigmac/craig/state/wireguard/spark-tmux38-install.py`, `peer39-spark-20260920/extend-hub.py`.
- Spark recovery source: `/home/blackfrost_ai/craig-wg-recovery-20261005/` (README, `recover.py`, `install.sh`, `test_recover.py`).
