#!/usr/bin/env bash
# /data/user/0/ai.antigem/files/home/.gemini/antigravity-cli/scratch/aurora-gki-susfs/scripts/package_ak3.sh
# Bash / scripts/package_ak3.sh / Linux CI / Packages built GKI Image into AnyKernel3 zip
set -euo pipefail

: "${DIST_DIR:?DIST_DIR must contain the built Image}"
AK3_NAME="${AK3_NAME:-AnyKernel3-aurora-susfs.zip}"
TMP_AK3="$(mktemp -d)"

cleanup() {
  rm -rf "${TMP_AK3}"
}
trap cleanup EXIT

[ -s "${DIST_DIR}/Image" ] || { echo "ERROR: Missing ${DIST_DIR}/Image" >&2; exit 1; }

git clone --depth=1 https://github.com/osm0sis/AnyKernel3.git "${TMP_AK3}/AnyKernel3"
rm -rf "${TMP_AK3}/AnyKernel3/.git" "${TMP_AK3}/AnyKernel3/README.md" "${TMP_AK3}/AnyKernel3/LICENSE"

cp "${DIST_DIR}/Image" "${TMP_AK3}/AnyKernel3/Image"

cat > "${TMP_AK3}/AnyKernel3/anykernel.sh" <<'EOF'
### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers
## Target: Xiaomi 14 Ultra (aurora / SM8650) GKI android14-6.1

properties() { '
kernel.string=GKI android14-6.1 + KSU + SUSFS (aurora)
do.devicecheck=0
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
supported.versions=14-16
supported.patchlevels=
'; }

BLOCK=auto;
IS_SLOT_DEVICE=1;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

. tools/ak3-core.sh;

split_boot;
flash_boot;
EOF

chmod +x "${TMP_AK3}/AnyKernel3/anykernel.sh"

(
  cd "${TMP_AK3}/AnyKernel3"
  zip -r9 "${DIST_DIR}/${AK3_NAME}" . -x '*.git*'
)

sha256sum "${DIST_DIR}/${AK3_NAME}" > "${DIST_DIR}/${AK3_NAME}.sha256"
ls -lh "${DIST_DIR}/${AK3_NAME}"
