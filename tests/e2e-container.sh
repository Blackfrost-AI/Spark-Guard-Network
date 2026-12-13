#!/usr/bin/env bash
# End-to-end smoke test for the Spark lab scripts in a disposable Ubuntu
# container. Requires Docker on the host. Does not touch the host or Spark.
#
# It verifies:
#   - install-hub.sh creates wg1 and is idempotent
#   - add-peer.sh creates configs for automatic and explicit addresses
#   - duplicate names are rejected
#   - verify.sh passes
#   - a client in a separate network namespace actually handshakes and pings
#   - uninstall-lab.sh removes wg1 only
#
# The container uses a minimal systemctl shim because a plain Docker container
# has no systemd PID 1. Production use on the Spark uses real systemd.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v docker >/dev/null 2>&1 || { echo "Docker is required" >&2; exit 1; }

docker run --rm -i --cap-add NET_ADMIN --cap-add SYS_ADMIN -v "$PWD:/repo:ro" ubuntu:24.04 bash -s <<'CONTAINER'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq wireguard-tools iproute2 procps iputils-ping python3 >/dev/null
cp -a /repo /root/lab
cd /root/lab
chmod +x scripts/*.sh

# Minimal systemctl shim for a container without systemd.
cat > /usr/local/bin/systemctl <<'SHIM'
#!/usr/bin/env bash
set -u
state=/run/wg-lab-systemctl
mkdir -p "$state"
cmd="${1:-}"
shift || true
units=()
quiet=0
for arg in "$@"; do
  case "$arg" in
    --quiet) quiet=1 ;;
    --no-pager|--now|--all) ;;
    -*) ;;
    *) units+=("$arg") ;;
  esac
done
iface_for() { local u="$1"; printf '%s' "${u#wg-quick@}"; }
case "$cmd" in
  enable)
    for u in "${units[@]}"; do touch "$state/enabled-$u"; done
    ;;
  is-enabled)
    rc=0
    for u in "${units[@]}"; do
      if [[ -f "$state/enabled-$u" ]]; then echo enabled; else echo disabled; rc=1; fi
    done
    exit "$rc"
    ;;
  start)
    for u in "${units[@]}"; do wg-quick up "$(iface_for "$u")"; done ;;
  stop)
    for u in "${units[@]}"; do wg-quick down "$(iface_for "$u")" 2>/dev/null || true; done ;;
  restart)
    for u in "${units[@]}"; do
      iface="$(iface_for "$u")"
      wg-quick down "$iface" 2>/dev/null || true
      wg-quick up "$iface"
    done ;;
  is-active)
    rc=0
    for u in "${units[@]}"; do
      iface="$(iface_for "$u")"
      if ip link show "$iface" >/dev/null 2>&1; then
        [[ "$quiet" -eq 1 ]] || echo active
      else
        [[ "$quiet" -eq 1 ]] || echo inactive
        rc=1
      fi
    done
    exit "$rc"
    ;;
  disable)
    for u in "${units[@]}"; do
      rm -f "$state/enabled-$u"
      wg-quick down "$(iface_for "$u")" 2>/dev/null || true
    done ;;
  status)
    for u in "${units[@]}"; do
      iface="$(iface_for "$u")"
      ip -brief address show dev "$iface" 2>/dev/null || true
      wg show "$iface" 2>/dev/null || true
    done ;;
  list-unit-files)
    printf 'wg-quick@.service enabled\n'
    printf 'wg-quick@wg1.service enabled\n'
    ;;
  daemon-reload|is-system-running)
    ;;
  *)
    printf 'systemctl shim: unsupported command %s\n' "$cmd" >&2
    ;;
esac
SHIM
chmod +x /usr/local/bin/systemctl

./scripts/install-hub.sh
cp /etc/wireguard/wg1.conf /tmp/wg1.first
./scripts/install-hub.sh > /tmp/install-rerun.log
cmp /etc/wireguard/wg1.conf /tmp/wg1.first
echo 'PASS install is idempotent for wg1.conf'

./scripts/add-peer.sh laptop
./scripts/add-peer.sh tablet 10.90.0.8
if ./scripts/add-peer.sh laptop 2>/tmp/duplicate.err; then
  echo 'FAIL duplicate peer name was accepted' >&2; exit 1
else
  echo 'PASS duplicate peer names are rejected'
fi
grep -q 'Address = 10.90.0.2/32' out/laptop.conf
grep -q 'AllowedIPs = 10.90.0.2/32' /etc/wireguard/wg1.conf
grep -q 'Address = 10.90.0.8/32' out/tablet.conf
echo 'PASS generated configs match assigned addresses'
./scripts/verify.sh

# Build a separate client namespace connected to the hub namespace with veth.
ip netns add client
ip link add veth-hub type veth peer name veth-client
ip link set veth-client netns client
ip address add 172.31.90.1/30 dev veth-hub
ip link set veth-hub up
ip netns exec client ip address add 172.31.90.2/30 dev veth-client
ip netns exec client ip link set veth-client up
ip netns exec client ip link set lo up
ip netns exec client ip route add default via 172.31.90.1
cp out/laptop.conf /tmp/client-wg.conf
# The generated endpoint is the container's LAN address, reachable via veth.
ip netns exec client wg-quick up /tmp/client-wg.conf

# Traffic forces the handshake; poll instead of assuming instant readiness.
ok=0
for _ in $(seq 1 20); do
  if ip netns exec client ping -c 1 -W 1 10.90.0.1 >/dev/null 2>&1; then ok=1; break; fi
  sleep 0.5
done
[[ "$ok" -eq 1 ]] || { echo 'FAIL client could not ping hub' >&2; exit 1; }
ping -c 2 -W 2 10.90.0.2 >/dev/null
echo 'PASS client in separate netns pinged hub (and hub pinged client)'
wg show wg1 | tee /tmp/hub-wg-show.txt
ip netns exec client wg show

# Persistence check without a host reboot: restart wg-quick through the same
# service interface used on a real Spark. Peer state must be recreated from
# /etc/wireguard/wg1.conf, not from the script that originally added it.
./scripts/install-hub.sh > /tmp/install-before-restart.log
systemctl restart wg-quick@wg1
ok=0
for _ in $(seq 1 20); do
  if ip netns exec client ping -c 1 -W 1 10.90.0.1 >/dev/null 2>&1; then ok=1; break; fi
  sleep 0.5
done
[[ "$ok" -eq 1 ]] || { echo 'FAIL client did not recover after hub restart' >&2; exit 1; }
wg show wg1 | grep -q 'latest handshake'
echo 'PASS peer config and traffic survived a wg-quick restart'

# Custom subnet check: hub defaults should derive .1 from WG_SUBNET.
./scripts/uninstall-lab.sh --yes
WG_SUBNET=10.91.0.0/24 ./scripts/install-hub.sh > /tmp/custom-install.log
WG_SUBNET=10.91.0.0/24 ./scripts/add-peer.sh phone > /tmp/custom-add.log
grep -q 'Address = 10.91.0.1/24' /etc/wireguard/wg1.conf
grep -q 'Address = 10.91.0.2/32' out/phone.conf
grep -q 'AllowedIPs = 10.91.0.0/24' out/phone.conf
echo 'PASS custom subnet derives matching hub and peer addresses'

# Tear down the custom lab and confirm only wg1 was removed.
./scripts/uninstall-lab.sh --yes
if ip link show wg1 >/dev/null 2>&1; then echo 'FAIL wg1 still exists' >&2; exit 1; fi
[[ ! -e /etc/wireguard/wg1.conf ]]
[[ ! -e /var/lib/spark-wg-lab ]]
echo 'PASS uninstall removed wg1 and its state'
ip netns delete client
echo 'E2E: PASS'
CONTAINER
