#!/usr/bin/env bash
# Build a disposable WireGuard lab hub on the local DGX Spark.
# Educational/lab only: does not touch wg0, the 10.80.0.0/16 overlay, or GCP.
set -euo pipefail

WG_IFACE="${WG_IFACE:-wg1}"
WG_SUBNET="${WG_SUBNET:-10.90.0.0/24}"
# If the learner only overrides the subnet, derive the conventional first
# host (.1) so the default hub address remains valid for that subnet.
WG_HUB_IP="${WG_HUB_IP:-${WG_SUBNET%.*}.1}"
WG_PORT="${WG_PORT:-51821}"
WG_MTU="${WG_MTU:-1420}"
WG_DIR="${WG_DIR:-/etc/wireguard}"
STATE_DIR="${STATE_DIR:-/var/lib/spark-wg-lab}"
OUT_DIR="${OUT_DIR:-./out}"
ENABLE_FORWARD="${ENABLE_FORWARD:-1}"

usage() {
  cat <<'EOF'
Usage: sudo ./scripts/install-hub.sh

Environment overrides:
  WG_IFACE=wg1                 interface name (default: wg1)
  WG_SUBNET=10.90.0.0/24       lab subnet
  WG_HUB_IP=10.90.0.1          hub address inside that subnet
  WG_PORT=51821                UDP listen port
  WG_MTU=1420                  interface MTU
  WG_DIR=/etc/wireguard        config location
  STATE_DIR=/var/lib/spark-wg-lab  local lab state
  OUT_DIR=./out                client configs written here
  ENABLE_FORWARD=1             set IPv4 forwarding (0 to skip)

Safe to re-run. Existing wg0 and other WireGuard interfaces are left alone.
EOF
}
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then usage; exit 0; fi
if [[ "$(id -u)" -ne 0 ]]; then echo "Run with sudo: sudo $0" >&2; exit 1; fi

need() { command -v "$1" >/dev/null 2>&1 || { echo "Missing command: $1" >&2; exit 1; }; }
for cmd in wg wg-quick ip systemctl install; do need "$cmd"; done
if [[ "$ENABLE_FORWARD" == "1" ]]; then need sysctl; fi

PREFIX="${WG_SUBNET##*/}"
if [[ "$PREFIX" == "$WG_SUBNET" || ! "$PREFIX" =~ ^[0-9]+$ ]]; then
  echo "WG_SUBNET must use CIDR form, e.g. 10.90.0.0/24" >&2; exit 1
fi
WG_CONF="$WG_DIR/$WG_IFACE.conf"
PRIVATE_KEY_FILE="$STATE_DIR/hub-private.key"
PUBLIC_KEY_FILE="$STATE_DIR/hub-public.key"
HUB_ADDRESS_FILE="$STATE_DIR/hub-address"
mkdir -p "$WG_DIR" "$STATE_DIR" "$OUT_DIR"
chmod 700 "$WG_DIR" "$STATE_DIR"

# Detect the LAN address learners should use in Endpoint = ...
DEFAULT_IFACE="$(ip -4 route show default | awk 'NR==1 {print $5}')"
LAN_IP=""
if [[ -n "$DEFAULT_IFACE" ]]; then
  LAN_IP="$(ip -4 -o addr show dev "$DEFAULT_IFACE" 2>/dev/null | awk 'NR==1 {split($4,a,"/"); print a[1]}')"
fi
if [[ -z "$LAN_IP" ]]; then LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"; fi
[[ -n "$LAN_IP" ]] || { echo "Could not determine a LAN IP" >&2; exit 1; }
printf '%s\n' "$LAN_IP" > "$STATE_DIR/lan-endpoint"
# Do not clobber a previously stored subnet on a plain re-run: the learner
# may have installed with WG_SUBNET=... and rerun without that env var.
if [[ ! -f "$STATE_DIR/subnet" ]]; then
  printf '%s\n' "$WG_SUBNET" > "$STATE_DIR/subnet"
fi
WG_SUBNET="$(cat "$STATE_DIR/subnet")"
PREFIX="${WG_SUBNET##*/}"

if [[ -f "$WG_CONF" ]]; then
  echo "Existing config found: $WG_CONF (not overwriting)"
  # Recover authoritative values from the existing config instead of
  # overwriting state with defaults that may differ from a custom install.
  existing_ip="$(awk -F'= *' '/^Address/ {print $2; exit}' "$WG_CONF")"
  existing_port="$(awk -F'= *' '/^ListenPort/ {print $2; exit}' "$WG_CONF")"
  [[ -n "$existing_ip" ]] && WG_HUB_IP="${existing_ip%%/*}"
  [[ -n "$existing_port" ]] && WG_PORT="$existing_port"
  if [[ ! -f "$PUBLIC_KEY_FILE" ]]; then
    awk -F'= *' '/^PrivateKey/ {print $2; exit}' "$WG_CONF" | wg pubkey > "$PUBLIC_KEY_FILE"
  fi
else
  echo "Creating $WG_CONF"
  umask 077
  wg genkey > "$PRIVATE_KEY_FILE"
  wg pubkey < "$PRIVATE_KEY_FILE" > "$PUBLIC_KEY_FILE"
  {
    printf '# Spark WireGuard lab hub — created by scripts/install-hub.sh\n'
    printf '# Lab only. Existing wg0/GCP overlay is intentionally separate.\n\n'
    printf '[Interface]\n'
    printf 'Address = %s/%s\n' "$WG_HUB_IP" "$PREFIX"
    printf 'ListenPort = %s\n' "$WG_PORT"
    printf 'PrivateKey = %s\n' "$(cat "$PRIVATE_KEY_FILE")"
    printf 'MTU = %s\n' "$WG_MTU"
    printf '\n'
  } > "$WG_CONF.tmp"
  chmod 600 "$WG_CONF.tmp"
  mv "$WG_CONF.tmp" "$WG_CONF"
fi
printf '%s\n' "$WG_HUB_IP" > "$HUB_ADDRESS_FILE"
printf '%s\n' "$WG_PORT" > "$STATE_DIR/listen-port"

if [[ "$ENABLE_FORWARD" == "1" ]]; then
  SYSCTL_FILE="/etc/sysctl.d/99-spark-wg-lab.conf"
  printf 'net.ipv4.ip_forward=1\n' > "$SYSCTL_FILE"
  if ! sysctl -p "$SYSCTL_FILE" >/dev/null 2>&1; then
    echo "Warning: could not apply $SYSCTL_FILE automatically."
    echo "         Set net.ipv4.ip_forward=1 manually if peers must reach each other."
  fi
fi

systemctl enable "wg-quick@$WG_IFACE" >/dev/null
if systemctl is-active --quiet "wg-quick@$WG_IFACE"; then
  echo "Restarting wg-quick@$WG_IFACE"
  systemctl restart "wg-quick@$WG_IFACE"
else
  echo "Starting wg-quick@$WG_IFACE"
  systemctl start "wg-quick@$WG_IFACE"
fi
systemctl is-active --quiet "wg-quick@$WG_IFACE"

# Verify the new interface only; do not depend on or modify wg0.
for _ in $(seq 1 20); do
  if ip link show dev "$WG_IFACE" >/dev/null 2>&1; then break; fi
  sleep 0.25
done
ip -brief address show dev "$WG_IFACE"
wg show "$WG_IFACE"
cat <<EOF

Lab hub is up.
  Interface:  $WG_IFACE
  Subnet:     $WG_SUBNET
  Hub IP:     $WG_HUB_IP
  UDP port:   $WG_PORT
  LAN endpoint for peers: $LAN_IP:$WG_PORT
  Hub public key: $(cat "$PUBLIC_KEY_FILE")
  Config: $WG_CONF

Next: sudo ./scripts/add-peer.sh laptop
EOF
