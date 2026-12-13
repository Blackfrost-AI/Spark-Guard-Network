#!/usr/bin/env bash
# Read-only verification for the local Spark lab overlay.
set -euo pipefail

WG_IFACE="${WG_IFACE:-wg1}"
WG_DIR="${WG_DIR:-/etc/wireguard}"
WG_SUBNET="${WG_SUBNET:-10.90.0.0/24}"
HUB_IP="${WG_HUB_IP:-10.90.0.1}"
WG_CONF="$WG_DIR/$WG_IFACE.conf"

command -v ping >/dev/null 2>&1 || { echo "Missing command: ping (Ubuntu: sudo apt install iputils-ping)" >&2; exit 1; }
if [[ "$(id -u)" -ne 0 && -e "$WG_CONF" && ! -r "$WG_CONF" ]]; then
  echo "Some checks require root; re-run with sudo if wg output is missing." >&2
fi

echo "=== Service ==="
if systemctl is-active --quiet "wg-quick@$WG_IFACE"; then
  echo "PASS wg-quick@$WG_IFACE is active"
else
  echo "FAIL wg-quick@$WG_IFACE is not active"; FAILED=1
fi
systemctl is-enabled "wg-quick@$WG_IFACE" 2>/dev/null || true

echo "=== Interface ==="
if ip -brief address show dev "$WG_IFACE"; then
  echo "PASS $WG_IFACE exists"
else
  echo "FAIL $WG_IFACE missing"; FAILED=1
fi
ip route show dev "$WG_IFACE" || true

echo "=== WireGuard state ==="
if wg show "$WG_IFACE"; then
  echo "PASS wg show $WG_IFACE"
else
  echo "FAIL wg show $WG_IFACE"; FAILED=1
fi

echo "=== Hub reachability ==="
if ping -I "$WG_IFACE" -c 2 -W 2 "$HUB_IP"; then
  echo "PASS hub $HUB_IP reachable through $WG_IFACE"
else
  echo "FAIL hub $HUB_IP unreachable"; FAILED=1
fi

echo "=== Configuration cross-check ==="
echo "Config: $WG_CONF"
grep -E '^(Address|ListenPort|AllowedIPs|PublicKey|MTU)' "$WG_CONF" 2>/dev/null || true
echo "Expected subnet: $WG_SUBNET"

if [[ "${FAILED:-0}" -ne 0 ]]; then echo "VERIFY: FAIL"; exit 1; fi
echo "VERIFY: PASS"
