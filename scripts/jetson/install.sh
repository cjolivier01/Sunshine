#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK_DIR="${WORK_DIR:-${ROOT_DIR}/build-jetson}"

if [[ ! -x "${WORK_DIR}/sunshine-build/sunshine" ]]; then
  echo "Build output not found. Run scripts/jetson/build.sh first." >&2
  exit 1
fi

systemctl --user stop app-dev.lizardbyte.app.Sunshine.service 2>/dev/null || true

if [[ -x /usr/bin/sunshine && ! -e /usr/bin/sunshine.pre-jetson ]]; then
  sudo cp --preserve=mode,timestamps /usr/bin/sunshine /usr/bin/sunshine.pre-jetson
fi

"${ROOT_DIR}/scripts/jetson/package-deb.sh"
deb_file="$(find "${WORK_DIR}/sunshine-build/cpack_artifacts" -maxdepth 1 -type f -name '*.deb' -printf '%T@ %p\n' | sort -nr | head -n1 | cut -d' ' -f2-)"
if [[ -z "${deb_file}" ]]; then
  echo "Jetson DEB was not created." >&2
  exit 1
fi

# Versions are commit hashes, so a newer build often sorts below the installed
# one, and a rebuild of the same commit carries the same version.
sudo apt install -y --reinstall --allow-downgrades "${deb_file}"

systemctl --user start app-dev.lizardbyte.app.Sunshine.service
systemctl --user --no-pager status app-dev.lizardbyte.app.Sunshine.service
