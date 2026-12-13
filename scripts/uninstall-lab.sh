#!/usr/bin/env bash
# Remove only the educational wg1 lab. Never touches wg0 or the GCP overlay.
set -euo pipefail

WG_IFACE="${WG_IFACE:-wg1}"
WG_DIR="${WG_DIR:-/etc/wireguard}"
STATE_DIR="${STATE_DIR:-/var/lib/spark-wg-lab}"
OUT_DIR="${OUT_DIR:-./out}"
SYSCTL_FILE="/etc/sysctl.d/99-spark-wg-lab.conf"

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  echo "Usage: sudo ./scripts/uninstall-lab.sh [--yes]"; exit 0
fi
if [[ "$(id -u)" -ne 0 ]]; then echo "Run with sudo: sudo $0" >&2; exit 1; fi

cat <<EOF
This will remove only the local lab:
  - stop/disable wg-quick@$WG_IFACE (existing wg0 is not touched)
  - delete $WG_DIR/$WG_IFACE.conf
  - delete $STATE_DIR
  - delete client configs in $OUT_DIR created by the lab
  - delete $SYSCTL_FILE
EOF
if [[ "${1:-}" != "--yes" ]]; then
  read -r -p "Type 'yes' to continue: " answer
  [[ "$answer" == "yes" ]] || { echo "Aborted."; exit 0; }
fi

if systemctl list-unit-files | grep -q "^wg-quick@$WG_IFACE.service"; then
  systemctl disable --now "wg-quick@$WG_IFACE" 2>/dev/null || true
fi
rm -f "$WG_DIR/$WG_IFACE.conf"
rm -rf "$STATE_DIR"
rm -f "$SYSCTL_FILE"
find "$OUT_DIR" -maxdepth 1 -type f -name '*.conf' -delete 2>/dev/null || true

echo "Lab removed. Existing wg0 and its 10.80.0.0/16 membership were untouched."
echo "Verify with: ip -brief addr; systemctl status wg-quick@wg0"
