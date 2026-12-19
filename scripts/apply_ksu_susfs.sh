#!/usr/bin/env bash
# /data/user/0/ai.antigem/files/home/.gemini/antigravity-cli/scratch/aurora-gki-susfs/scripts/apply_ksu_susfs.sh
# Bash / scripts/apply_ksu_susfs.sh / Linux CI / Patches AOSP common-android14-6.1 with KSU + simonpunk/susfs4ksu
set -euo pipefail

: "${KERNEL_ROOT:?KERNEL_ROOT must point to the synced repo root containing common/}"
KSU_VARIANT="${KSU_VARIANT:-kernelsu-next}"
SUSFS_BRANCH="${SUSFS_BRANCH:-gki-android14-6.1}"
KSU_MANUAL_HOOK="${KSU_MANUAL_HOOK:-false}"
SPOOF_UNAME_SUFFIX="${SPOOF_UNAME_SUFFIX:-}"
DIST_DIR="${DIST_DIR:-${KERNEL_ROOT}/../dist}"

COMMON_DIR="${KERNEL_ROOT}/common"
SUSFS_DIR="${KERNEL_ROOT}/susfs4ksu"
LOG_FILE="${DIST_DIR}/applied_patches.log"

mkdir -p "${DIST_DIR}"
: > "${LOG_FILE}"

log() {
  printf '[apply_ksu_susfs] %s\n' "$*" | tee -a "${LOG_FILE}"
}

die() {
  printf '[apply_ksu_susfs] ERROR: %s\n' "$*" >&2
  exit 1
}

[ -d "${COMMON_DIR}" ] || die "Missing kernel source dir: ${COMMON_DIR}"
[ -f "${COMMON_DIR}/Makefile" ] || die "Missing ${COMMON_DIR}/Makefile"

# 1. Remove '-dirty' flag from setlocalversion (optional suffix override)
SETLOCAL="${COMMON_DIR}/scripts/setlocalversion"
if [ -f "${SETLOCAL}" ]; then
  if [ -n "${SPOOF_UNAME_SUFFIX}" ]; then
    sed -i 's/echo "-dirty"//g' "${SETLOCAL}"
    sed -i 's/printf -- "-dirty"//g' "${SETLOCAL}"
    # Keep kernel release clean and inject requested suffix
    sed -i 's/-ab[0-9]*//g' "${SETLOCAL}"
    log "Disabled -dirty tag in setlocalversion (requested suffix: ${SPOOF_UNAME_SUFFIX})"
    printf 'CONFIG_LOCALVERSION="%s"\n' "${SPOOF_UNAME_SUFFIX}" >> "${COMMON_DIR}/arch/arm64/configs/gki_defconfig"
  else
    sed -i 's/echo "-dirty"//g' "${SETLOCAL}"
    sed -i 's/printf -- "-dirty"//g' "${SETLOCAL}"
    log "Disabled -dirty tag in setlocalversion"
  fi
fi

# 2. Integrate selected KernelSU implementation
log "Installing KSU variant: ${KSU_VARIANT}"
pushd "${KERNEL_ROOT}" >/dev/null
case "${KSU_VARIANT}" in
  kernelsu-next)
    # pershoot/KernelSU-Next dev-susfs includes built-in SUSFS v2.4.0 support
    # matching simonpunk/susfs4ksu (gki-android14-6.1, commit a660a45+)
    curl -fsSL "https://raw.githubusercontent.com/pershoot/KernelSU-Next/dev-susfs/kernel/setup.sh" | bash -s dev-susfs
    ;;
  kernelsu)
    curl -fsSL "https://raw.githubusercontent.com/tiann/KernelSU/main/kernel/setup.sh" | bash -s main
    ;;
  sukisu-ultra)
    curl -fsSL "https://raw.githubusercontent.com/SukiSU-Ultra/SukiSU-Ultra/main/kernel/setup.sh" | bash -s main
    ;;
  *)
    die "Unsupported KSU_VARIANT: ${KSU_VARIANT}"
    ;;
esac
popd >/dev/null

# Resolve KSU repo root dynamically from the symlink created in common/drivers/kernelsu
KSU_LINK="${COMMON_DIR}/drivers/kernelsu"
if [ -L "${KSU_LINK}" ] || [ -d "${KSU_LINK}" ]; then
  KSU_KERNEL_DIR="$(readlink -f "${KSU_LINK}")"
  KSU_REPO_DIR="$(dirname "${KSU_KERNEL_DIR}")"
else
  KSU_REPO_DIR=""
  for cand in "${KERNEL_ROOT}/KernelSU-Next" "${KERNEL_ROOT}/KernelSU" "${KERNEL_ROOT}/SukiSU-Ultra"; do
    if [ -d "${cand}" ]; then
      KSU_REPO_DIR="${cand}"
      break
    fi
  done
fi

[ -n "${KSU_REPO_DIR}" ] && [ -d "${KSU_REPO_DIR}" ] || die "Expected KSU source directory missing (checked common/drivers/kernelsu and ${KERNEL_ROOT})"
log "KSU source installed at ${KSU_REPO_DIR} ($(git -C "${KSU_REPO_DIR}" rev-parse --short HEAD 2>/dev/null || echo 'no-git'))"

# 3. Clone simonpunk/susfs4ksu
rm -rf "${SUSFS_DIR}"
log "Cloning simonpunk/susfs4ksu branch=${SUSFS_BRANCH}"
git clone --depth=1 --single-branch -b "${SUSFS_BRANCH}" \
  https://gitlab.com/simonpunk/susfs4ksu.git "${SUSFS_DIR}"
log "SUSFS commit: $(git -C "${SUSFS_DIR}" rev-parse --short HEAD)"

# 4. Copy SUSFS core sources into common/
[ -d "${SUSFS_DIR}/kernel_patches/fs" ] || die "Missing susfs4ksu kernel_patches/fs"
[ -d "${SUSFS_DIR}/kernel_patches/include/linux" ] || die "Missing susfs4ksu kernel_patches/include/linux"

cp -af "${SUSFS_DIR}/kernel_patches/fs/." "${COMMON_DIR}/fs/"
cp -af "${SUSFS_DIR}/kernel_patches/include/linux/." "${COMMON_DIR}/include/linux/"
log "Copied SUSFS fs/ and include/linux/ sources into common/"

# 5. Apply KernelSU-side SUSFS patch (discover filename dynamically; skip if fork already includes SUSFS)
KSU_PATCH_DIR="${SUSFS_DIR}/kernel_patches/KernelSU"
if [ -f "${KSU_REPO_DIR}/kernel/Kconfig" ] && grep -q 'KSU_SUSFS' "${KSU_REPO_DIR}/kernel/Kconfig"; then
  log "SKIP KSU patch: ${KSU_VARIANT} already declares KSU_SUSFS in kernel/Kconfig"
elif [ -d "${KSU_PATCH_DIR}" ]; then
  shopt -s nullglob
  KSU_PATCHES=("${KSU_PATCH_DIR}"/*.patch)
  shopt -u nullglob
  if [ "${#KSU_PATCHES[@]}" -eq 0 ]; then
    log "No .patch files found in ${KSU_PATCH_DIR}"
  else
    for p in "${KSU_PATCHES[@]}"; do
      log "Checking KSU patch: $(basename "$p")"
      if patch -d "${KSU_REPO_DIR}" -p1 --dry-run --forward < "$p" >/dev/null 2>&1; then
        patch -d "${KSU_REPO_DIR}" -p1 --forward < "$p"
        log "APPLIED KSU patch: $(basename "$p")"
      elif patch -d "${KSU_REPO_DIR}" -p1 --dry-run --reverse < "$p" >/dev/null 2>&1; then
        log "ALREADY INTEGRATED in KSU: $(basename "$p")"
      else
        die "KSU patch failed to apply cleanly: $(basename "$p"). Check KSU branch/SUSFS compatibility."
      fi
    done
  fi
fi

# 6. Apply common/ kernel-side SUSFS patch (discover 50_add_susfs*.patch dynamically)
shopt -s nullglob
KERNEL_PATCHES=("${SUSFS_DIR}/kernel_patches"/50_add_susfs*.patch)
shopt -u nullglob
[ "${#KERNEL_PATCHES[@]}" -gt 0 ] || die "No 50_add_susfs*.patch found in ${SUSFS_DIR}/kernel_patches/"

for p in "${KERNEL_PATCHES[@]}"; do
  log "Applying kernel patch: $(basename "$p")"
  if patch -d "${COMMON_DIR}" -p1 --dry-run --forward < "$p" >/dev/null 2>&1; then
    patch -d "${COMMON_DIR}" -p1 --forward < "$p"
    log "APPLIED kernel patch: $(basename "$p")"
  else
    log "Strict dry-run failed for $(basename "$p"), trying fuzz=3 check..."
    patch -d "${COMMON_DIR}" -p1 -F3 --forward < "$p" || die "Kernel patch failed: $(basename "$p")"
    log "APPLIED kernel patch with fuzz=3: $(basename "$p")"
  fi
done

# 7. Append required Kconfig flags to gki_defconfig (only symbols declared by the KSU fork)
DEFCONFIG="${COMMON_DIR}/arch/arm64/configs/gki_defconfig"
KSU_KCONFIG="${KSU_REPO_DIR}/kernel/Kconfig"
[ -f "${DEFCONFIG}" ] || die "Missing ${DEFCONFIG}"

append_config() {
  local key="$1"
  local val="$2"
  sed -i "/^${key}=/d;/^# ${key} is not set/d" "${DEFCONFIG}"
  printf '%s=%s\n' "${key}" "${val}" >> "${DEFCONFIG}"
}

append_ksu_config_if_declared() {
  local key="$1"
  local val="$2"
  local sym="${key#CONFIG_}"
  if [ -f "${KSU_KCONFIG}" ] && grep -qE "^[[:space:]]*config[[:space:]]+${sym}([[:space:]]|$)" "${KSU_KCONFIG}"; then
    append_config "${key}" "${val}"
    log "Enabled ${key}=${val}"
  else
    log "Skipped ${key} (not declared in ${KSU_KCONFIG})"
  fi
}

append_config "CONFIG_KSU" "y"
append_config "CONFIG_KSU_SUSFS" "y"
for sym in \
  CONFIG_KSU_SUSFS_SUS_PATH \
  CONFIG_KSU_SUSFS_SUS_MOUNT \
  CONFIG_KSU_SUSFS_SUS_KSTAT \
  CONFIG_KSU_SUSFS_TRY_UMOUNT \
  CONFIG_KSU_SUSFS_SPOOF_UNAME \
  CONFIG_KSU_SUSFS_ENABLE_LOG \
  CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
  CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
  CONFIG_KSU_SUSFS_OPEN_REDIRECT \
  CONFIG_KSU_SUSFS_SUS_MAP \
  CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER; do
  append_ksu_config_if_declared "${sym}" "y"
done

if [ "${KSU_MANUAL_HOOK}" = "true" ]; then
  append_ksu_config_if_declared "CONFIG_KSU_MANUAL_HOOK" "y"
fi

# 7b. Materialize common/drivers/kernelsu symlink as a real directory for Kleaf/Bazel sandbox,
#     copy top-level uapi/ headers required by both kernel/ and preinit/runner/,
#     and bake the real KSU_VERSION / KSU_VERSION_TAG into Kbuild fallbacks.
if [ -L "${KSU_LINK}" ]; then
  KSU_GIT_COUNT="$(git -C "${KSU_REPO_DIR}" rev-list --count HEAD 2>/dev/null || echo '')"
  KSU_GIT_TAG="$(git -C "${KSU_REPO_DIR}" describe --tags --abbrev=0 2>/dev/null || echo '')"
  rm -f "${KSU_LINK}"
  cp -a "${KSU_KERNEL_DIR}" "${KSU_LINK}"
  log "Replaced kernelsu symlink with real directory copy for Kleaf sandbox"
  if [ -d "${KSU_REPO_DIR}/uapi" ]; then
    # Remove any relative symlinks (e.g. include/uapi -> ../../uapi) before creating real dirs
    rm -rf "${KSU_LINK}/uapi" "${KSU_LINK}/include/uapi"
    mkdir -p "${KSU_LINK}/uapi" "${KSU_LINK}/include/uapi"
    cp -af "${KSU_REPO_DIR}/uapi/." "${KSU_LINK}/uapi/"
    cp -af "${KSU_REPO_DIR}/uapi/." "${KSU_LINK}/include/uapi/"
    log "Copied ${KSU_REPO_DIR}/uapi into drivers/kernelsu/uapi and drivers/kernelsu/include/uapi"
  fi
  if [ -f "${KSU_LINK}/Kbuild" ]; then
    if [ -n "${KSU_GIT_COUNT}" ]; then
      KSU_VER="$((30000 + KSU_GIT_COUNT))"
      sed -i "s/^KSU_VERSION_FALLBACK := .*/KSU_VERSION_FALLBACK := ${KSU_VER}/" "${KSU_LINK}/Kbuild"
      log "Baked KSU_VERSION_FALLBACK=${KSU_VER} (git count=${KSU_GIT_COUNT})"
    fi
    if [ -n "${KSU_GIT_TAG}" ]; then
      sed -i "s/^KSU_VERSION_TAG_FALLBACK := .*/KSU_VERSION_TAG_FALLBACK := ${KSU_GIT_TAG}/" "${KSU_LINK}/Kbuild"
      log "Baked KSU_VERSION_TAG_FALLBACK=${KSU_GIT_TAG}"
    fi
  fi
fi

# Prevent build.config.gki check_defconfig from failing on added KSU/SUSFS symbols
for cfg in "${COMMON_DIR}/build.config.gki" "${COMMON_DIR}/build.config.gki.aarch64"; do
  if [ -f "${cfg}" ]; then
    sed -i 's/check_defconfig//g' "${cfg}"
    log "Cleared check_defconfig in $(basename "${cfg}")"
  fi
done

log "Finished patching common-android14-6.1 with ${KSU_VARIANT} + SUSFS (${SUSFS_BRANCH})"
