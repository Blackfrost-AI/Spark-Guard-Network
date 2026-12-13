# Plan: Spark WireGuard educational repo

## Goal

Create a self-contained educational repo in `/Volumes/craigssd/Spark-Guard-Network`
that teaches a beginner to build, verify, persist, extend, and remove a
WireGuard overlay hosted on an NVIDIA DGX Spark.

## Non-negotiables

- Educational and disposable: the demo overlay is not production infrastructure.
- Preserve the existing GCP `10.80.0.0/16` overlay and Spark `wg0`.
- Example interface `wg1`, subnet `10.90.0.0/24`, port `51821/udp`.
- Audience-facing docs must explain why, show expected output, and verify each step.
- No private keys, PSKs, or machine-specific secrets committed.
- Persistence and "add a device" agent instructions are first-class deliverables.
- Test artifacts should be removable; include a teardown guide.

## Repo layout

```text
README.md
AGENTS.md
LICENSE
.gitignore
docs/
  01-wireguard-mental-model.md
  02-lab-topology.md
  03-build-the-hub.md
  04-add-a-device.md
  05-persistence-and-reboot.md
  06-verify-and-troubleshoot.md
  07-remove-the-lab.md
  08-join-an-existing-overlay.md
scripts/
  install-hub.sh
  add-peer.sh
  verify.sh
  uninstall-lab.sh
templates/
  hub.conf.tmpl
  peer.conf.tmpl
tests/
  validate-repo.sh
plans/
research/
```

## Implementation phases

1. Confirm scope and record this plan (this file).
2. Write the README, agent add-device runbook, and learner documentation.
3. Write reusable templates and idempotent scripts.
4. Validate syntax, rendering, IP allocation, idempotency, and secret handling.
5. Build a temporary `wg1` lab on the Spark only if privilege permits; otherwise
   provide exact commands and verify all non-privileged paths. Do not touch `wg0`.
6. Verify reboot persistence where a live test is possible; record evidence.
7. Summarize outcomes, remaining limitations, and how to publish/use the repo.

## Acceptance criteria

- A new reader can follow the README without prior WireGuard knowledge.
- `./scripts/install-hub.sh` is safe to re-run and uses overridable defaults.
- `./scripts/add-peer.sh <name>` produces a client config and registers the peer.
- The hub and peer configs match: keys, IPs, ports, AllowedIPs.
- `verify.sh` checks service, interface, routes, handshakes, and connectivity.
- Docs cover teardown and do not rely on GCP for the standalone lab.
- A machine-oriented AGENTS.md gives safe, deterministic device-enrollment steps.
- All scripts pass `bash -n`; local validation passes.
- Final report distinguishes what was executed from what was only documented.
