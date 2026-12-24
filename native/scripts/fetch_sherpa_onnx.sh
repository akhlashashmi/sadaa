#!/usr/bin/env bash
set -euo pipefail

VERSION="${SHERPA_ONNX_VERSION:-2.0.4}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="${ROOT_DIR}/third_party/sherpa-onnx/linux-x64"

if [[ -f "${TARGET_DIR}/include/sherpa-onnx/c-api/c-api.h" && -f "${TARGET_DIR}/lib/libsherpa-onnx-c-api.so" ]]; then
  echo "sherpa-onnx v${VERSION} (linux-x64) already present at ${TARGET_DIR}"
  exit 0
fi

ARCHIVE_NAME="sherpa-onnx-v${VERSION}-linux-x64-shared-no-tts.tar.bz2"
URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/v${VERSION}/${ARCHIVE_NAME}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

echo "Downloading ${URL}..."
curl -fsSL "${URL}" -o "${TMP_DIR}/${ARCHIVE_NAME}"
tar -xjf "${TMP_DIR}/${ARCHIVE_NAME}" -C "${TMP_DIR}"

mkdir -p "${TARGET_DIR}"
EXTRACTED="$(find "${TMP_DIR}" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
cp -r "${EXTRACTED}/include" "${TARGET_DIR}/"
cp -r "${EXTRACTED}/lib" "${TARGET_DIR}/"

echo "Installed sherpa-onnx v${VERSION} (linux-x64) into ${TARGET_DIR}"
ls -lh "${TARGET_DIR}/lib"
