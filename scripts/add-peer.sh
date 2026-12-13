#!/usr/bin/env bash
# Add one device to the local Spark-hosted lab overlay and emit its config.
# Run ON the Spark hub. Existing peers are left alone.
set -euo pipefail

WG_IFACE="${WG_IFACE:-wg1}"
WG_DIR="${WG_DIR:-/etc/wireguard}"
STATE_DIR="${STATE_DIR:-/var/lib/spark-wg-lab}"
OUT_DIR="${OUT_DIR:-./out}"

usage() {
  cat <<'EOF'
Usage: sudo ./scripts/add-peer.sh NAME [IP]

Examples:
  sudo ./scripts/add-peer.sh laptop
  sudo ./scripts/add-peer.sh phone 10.90.0.8

Creates a private client config in ./out/NAME.conf (mode 0600) and registers
the peer on wg1. NAME must be unique and use [a-zA-Z0-9_-].
EOF
}
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then usage; exit 0; fi
if [[ $# -lt 1 || $# -gt 2 ]]; then usage; exit 1; fi
NAME="$1"
if [[ ! "$NAME" =~ ^[a-zA-Z0-9_-]+$ ]]; then echo "Invalid NAME: $NAME" >&2; exit 1; fi
if [[ "$(id -u)" -ne 0 ]]; then echo "Run with sudo: sudo $0 $*" >&2; exit 1; fi

WG_CONF="$WG_DIR/$WG_IFACE.conf"
[[ -f "$WG_CONF" ]] || { echo "Missing $WG_CONF. Run scripts/install-hub.sh first." >&2; exit 1; }
for f in hub-public.key subnet lan-endpoint listen-port; do
  [[ -f "$STATE_DIR/$f" ]] || { echo "Missing $STATE_DIR/$f" >&2; exit 1; }
done
HUB_PUBLIC_KEY="$(cat "$STATE_DIR/hub-public.key")"
WG_SUBNET="$(cat "$STATE_DIR/subnet")"
LAN_IP="$(cat "$STATE_DIR/lan-endpoint")"
WG_PORT="$(cat "$STATE_DIR/listen-port")"
PREFIX="${WG_SUBNET##*/}"
if [[ -f "$STATE_DIR/hub-address" ]]; then
  WG_HUB_IP="$(cat "$STATE_DIR/hub-address")"
else
  WG_HUB_IP="$(awk -F'= *' '/^Address/ {split($2,a,"/"); print a[1]; exit}' "$WG_CONF")"
fi
[[ -n "$WG_HUB_IP" ]] || { echo "Cannot determine hub address" >&2; exit 1; }

# A named peer appears exactly once in the managed block. Refuse duplicates.
if grep -q "^# LAB_PEER_NAME=$NAME\$" "$WG_CONF"; then
  echo "Peer '$NAME' already exists. Choose another name or inspect $WG_CONF." >&2
  exit 1
fi

if [[ $# -eq 2 ]]; then
  PEER_IP="$2"
else
  # Pick the first free host address from .2 through .254.
  PEER_IP=""
  if [[ ! "$PREFIX" =~ ^[0-9]+$ ]]; then
    echo "Invalid stored subnet prefix: $WG_SUBNET" >&2; exit 1
  fi
  for host in $(seq 2 254); do
    candidate="${WG_SUBNET%.*}.$host"
    if ! grep -q "AllowedIPs = $candidate/32" "$WG_CONF"; then PEER_IP="$candidate"; break; fi
  done
  [[ -n "$PEER_IP" ]] || { echo "No free address left in $WG_SUBNET" >&2; exit 1; }
fi

# Check for an address collision, including the hub and existing peers.
if grep -q "AllowedIPs = $PEER_IP/32" "$WG_CONF" || [[ "$PEER_IP" == "$WG_HUB_IP" ]]; then
  echo "Address already in use: $PEER_IP" >&2; exit 1
fi
if [[ ! "$PEER_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid IPv4 address: $PEER_IP" >&2; exit 1
fi
# Ensure a custom chosen peer address belongs to the lab subnet. This is a
# best-effort structural check; the hub's crypto routing remains authoritative.
if [[ "${PEER_IP%.*}" != "${WG_SUBNET%.*}" ]]; then
  echo "Warning: $PEER_IP is outside $WG_SUBNET; ensure the hub routes it." >&2
fi

PEER_DIR="$STATE_DIR/peers/$NAME"
[[ ! -e "$PEER_DIR" ]] || { echo "State already exists: $PEER_DIR" >&2; exit 1; }
mkdir -p "$PEER_DIR" "$OUT_DIR"
chmod 700 "$STATE_DIR" "$PEER_DIR"
umask 077
wg genkey > "$PEER_DIR/private.key"
wg pubkey < "$PEER_DIR/private.key" > "$PEER_DIR/public.key"
wg genpsk > "$PEER_DIR/preshared.key"
PEER_PUBLIC_KEY="$(cat "$PEER_DIR/public.key")"

{
  printf '\n# LAB_PEER_NAME=%s\n' "$NAME"
  printf '# Added %s by scripts/add-peer.sh\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf '[Peer]\n'
  printf 'PublicKey = %s\n' "$PEER_PUBLIC_KEY"
  printf 'PresharedKey = %s\n' "$(cat "$PEER_DIR/preshared.key")"
  printf 'AllowedIPs = %s/32\n' "$PEER_IP"
} >> "$WG_CONF"

# Apply the same peer live so no tunnel restart is required.
wg set "$WG_IFACE" peer "$PEER_PUBLIC_KEY" \
  preshared-key "$PEER_DIR/preshared.key" \
  allowed-ips "$PEER_IP/32"

CLIENT_CONF="$OUT_DIR/$NAME.conf"
{
  printf '# Spark lab device: %s\n' "$NAME"
  printf '# Import into the WireGuard app, or place at /etc/wireguard/wg1.conf on Linux.\n\n'
  printf '[Interface]\n'
  printf 'PrivateKey = %s\n' "$(cat "$PEER_DIR/private.key")"
  printf 'Address = %s/32\n' "$PEER_IP"
  printf 'MTU = 1420\n\n'
  printf '[Peer]\n'
  printf 'PublicKey = %s\n' "$HUB_PUBLIC_KEY"
  printf 'PresharedKey = %s\n' "$(cat "$PEER_DIR/preshared.key")"
  printf 'Endpoint = %s:%s\n' "$LAN_IP" "$WG_PORT"
  printf 'AllowedIPs = %s\n' "$WG_SUBNET"
  printf 'PersistentKeepalive = 25\n'
} > "$CLIENT_CONF.tmp"
chmod 600 "$CLIENT_CONF.tmp"
mv "$CLIENT_CONF.tmp" "$CLIENT_CONF"

RECEIPT="$STATE_DIR/peers/$NAME/receipt.json"
{
  printf '{\n'
  printf '  "name": "%s",\n' "$NAME"
  printf '  "address": "%s/32",\n' "$PEER_IP"
  printf '  "public_key": "%s",\n' "$PEER_PUBLIC_KEY"
  printf '  "client_config": "%s",\n' "$CLIENT_CONF"
  printf '  "endpoint": "%s:%s",\n' "$LAN_IP" "$WG_PORT"
  printf '  "allowed_ips": "%s",\n' "$WG_SUBNET"
  printf '  "created_utc": "%s",\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf '  "handshake_verified": false\n'
  printf '}\n'
} > "$RECEIPT"
chmod 600 "$RECEIPT"

wg show "$WG_IFACE"
cat <<EOF

Peer added: $NAME
  Overlay IP:   $PEER_IP/32
  Public key:   $PEER_PUBLIC_KEY
  Client file:  $CLIENT_CONF
  Receipt:      $RECEIPT

Next steps for the learner:
  1. Copy $CLIENT_CONF to the new device.
  2. Import/activate it in WireGuard.
  3. Test: ping $WG_HUB_IP and ping other peer addresses.
  4. Verify from the hub: sudo wg show $WG_IFACE
EOF
