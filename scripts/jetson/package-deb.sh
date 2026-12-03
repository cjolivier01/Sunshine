#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK_DIR="${WORK_DIR:-${ROOT_DIR}/build-jetson}"

if [[ ! -x "${WORK_DIR}/sunshine-build/sunshine" ]]; then
  echo "Build output not found. Run scripts/jetson/build.sh first." >&2
  exit 1
fi

cpack --config "${WORK_DIR}/sunshine-build/CPackConfig.cmake" -G DEB
echo "Jetson DEB written under ${WORK_DIR}/sunshine-build/cpack_artifacts"
