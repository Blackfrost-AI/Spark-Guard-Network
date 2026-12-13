# 07 — Remove the lab safely

**Learning objective:** prove the lab is disposable and clean it up without
touching the Spark's production `wg0`, GCP overlay, or router.

## Preview the removal

```bash
sudo ./scripts/uninstall-lab.sh
```

Without `--yes`, the script prints what it will remove and waits for `yes`.

It removes only:

- the `wg-quick@wg1` service state (`disable --now`)
- `/etc/wireguard/wg1.conf`
- `/var/lib/spark-wg-lab/` (keys, state, receipts)
- `out/*.conf` in the repo
- `/etc/sysctl.d/99-spark-wg-lab.conf`

It does **not** remove the `wireguard-tools` package, does not touch
`/etc/wireguard/wg0.conf`, and does not change GCP, DNS, or firewall settings.

## Remove with no prompt

```bash
sudo ./scripts/uninstall-lab.sh --yes
```

## Verify cleanup

```bash
ip -brief address | grep -E 'wg0|wg1' || true
sudo systemctl status wg-quick@wg0 --no-pager | head -10   # production intact
sudo wg show wg0                                            # still works
ls -la /var/lib/spark-wg-lab 2>&1 || echo "lab state removed"
ls -la /etc/wireguard
```

On the clients, remove or deactivate the imported tunnel in the WireGuard app.
If a client was configured with `wg-quick`, on that client:

```bash
sudo systemctl disable --now wg-quick@wg1
sudo rm -f /etc/wireguard/wg1.conf
```

## Re-run the lab later

The repository is the persistent part. To build it again:

```bash
sudo ./scripts/install-hub.sh
sudo ./scripts/add-peer.sh my-laptop
```

New keys and addresses will be generated; old client configs become invalid
because they refer to the old hub identity. Distribute the new configs. That is
the correct "clean lab reset" behavior.

## Checkpoint

- [ ] `wg0` and its GCP overlay still work after removal
- [ ] `wg1` is gone and `wg-quick@wg1` is disabled
- [ ] lab keys/state are gone, or you know where they are
- [ ] you can rebuild the entire lab from the repo

Continue to [chapter 8](08-join-an-existing-overlay.md) for an optional variant.
