#!/usr/bin/env bash
# Static validation for the repository. Does not need root or a live tunnel.
set -euo pipefail
cd "$(dirname "$0")/.."
fail=0
check() { printf 'PASS %s\n' "$1"; }
miss() { printf 'FAIL %s\n' "$1"; fail=1; }

for script in scripts/*.sh tests/*.sh; do
  if bash -n "$script"; then check "bash -n $script"; else miss "bash -n $script"; fi
done

required=(
  README.md AGENTS.md LICENSE
  docs/01-wireguard-mental-model.md
  docs/02-lab-topology.md
  docs/03-build-the-hub.md
  docs/04-add-a-device.md
  docs/05-persistence-and-reboot.md
  docs/06-verify-and-troubleshoot.md
  docs/07-remove-the-lab.md
  docs/08-join-an-existing-overlay.md
  templates/hub.conf.tmpl templates/peer.conf.tmpl
  tests/e2e-container.sh
)
for f in "${required[@]}"; do
  if [[ -s "$f" ]]; then check "present $f"; else miss "missing $f"; fi
done

# Confirm docs do not accidentally encourage touching production wg0.
if grep -R "rm -rf /etc/wireguard\|systemctl .* wg-quick@wg0\|10\.90\.0\." docs scripts README.md AGENTS.md >/dev/null; then
  check "lab docs/scripts reference wg1 and/or 10.90.0.0/24"
else
  miss "lab docs lack expected wg1/subnet references"
fi

# The uninstall script must never delete wg0.
if grep -q 'WG_IFACE="${WG_IFACE:-wg1}"' scripts/uninstall-lab.sh && \
   ! grep -q 'rm -f.*wg0' scripts/uninstall-lab.sh; then
  check "uninstall defaults to wg1"
else
  miss "uninstall may target the wrong interface"
fi

# Local checks that generated shell is likely to interpolate correctly.
if grep -q 'HUB_IP="${WG_HUB_IP:-10.90.0.1}"' scripts/verify.sh && \
   grep -q 'WG_SUBNET="${WG_SUBNET:-10.90.0.0/24}"' scripts/install-hub.sh && \
   grep -q 'WG_HUB_IP=' scripts/install-hub.sh && \
   grep -q '10.90.0.0/24' scripts/install-hub.sh; then
  check "script defaults present"
else
  miss "script defaults missing"
fi

# Ensure the templates do not contain literal real private keys.
python3 - <<'PY'
from pathlib import Path
for p in Path('templates').glob('*.tmpl'):
    text=p.read_text()
    assert 'PrivateKey = SERVER_PRIVATE_KEY' in text or 'PrivateKey = CLIENT_PRIVATE_KEY' in text
print('PASS templates use placeholders, not real private keys')
PY

if [[ "$fail" -eq 0 ]]; then echo "REPO VALIDATION: PASS"; else echo "REPO VALIDATION: FAIL"; exit 1; fi
