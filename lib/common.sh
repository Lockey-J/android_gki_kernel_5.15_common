#!/bin/bash
# ==============================================================================
# Common Configuration and Utility Functions
# ==============================================================================

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Logging functions
log() { echo -e "${GREEN}[INFO] $1${NC}"; }
warn() { echo -e "${YELLOW}[WARN] $1${NC}"; }
error() { echo -e "${RED}[ERROR] $1${NC}"; }

# Workspace configuration
# Calculate absolute paths to avoid issues with where the script is run from
LIB_DIR_ABS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$LIB_DIR_ABS")"
WORKSPACE_DIR="$REPO_ROOT/../gki_build_workspace"
# Ensure WORKSPACE_DIR is absolute
WORKSPACE_DIR="$(realpath -m "$WORKSPACE_DIR")"

# 修正 KERNEL_SRC 指向源码根目录，避免 KernelSU setup 失败
KERNEL_SRC="$REPO_ROOT"
CLANG_DIR="$WORKSPACE_DIR/prebuilts/clang/host/linux-x86"
CLANG_VER="clang-r547379"
STAMP_BZL="$WORKSPACE_DIR/build/kernel/kleaf/impl/stamp.bzl"

# ==============================================================================
# 特性组件版本（全部固定到已验证的提交，可用同名环境变量覆盖）
# ==============================================================================

# SukiSU-Nova（builtin 形态，版本号固定 35203 = 30000 + 4207 + 996）
SUKISU_REPO="${SUKISU_REPO:-https://git.nya.shirkneko.top:20003/shirkneko/SukiSU.git}"
SUKISU_BRANCH="${SUKISU_BRANCH:-builtin}"
SUKISU_COMMIT="${SUKISU_COMMIT:-c776d8abddc2e67a4cfed5f2b6acff0f6869ada1}"
SUKISU_MAIN_COMMITS="${SUKISU_MAIN_COMMITS:-4207}"

# SUSFS v2.4.0（inline hooks，GKI android13-5.15 分支）
SUSFS_REPO="${SUSFS_REPO:-https://gitlab.com/simonpunk/susfs4ksu.git}"
SUSFS_BRANCH="${SUSFS_BRANCH:-gki-android13-5.15}"
SUSFS_COMMIT="${SUSFS_COMMIT:-50603784323cff57fac4bd751429c6b7b88b83dd}"
SUSFS_VERSION_EXPECT="${SUSFS_VERSION_EXPECT:-v2.4.0}"

# NoMount（默认在构建时自动取 master 最新 commit；取不到时回退到兜底值）
NOMOUNT_REPO_URL="${NOMOUNT_REPO_URL:-https://github.com/maxsteeel/nomount}"
NOMOUNT_COMMIT="${NOMOUNT_COMMIT:-}"
NOMOUNT_COMMIT_FALLBACK="cd1cc931bafe07aafa42a5836fcaef0175a9d05a"

# corot 原厂 boot 分区大小（64MB）与 AVB 签名参数
BOOT_PARTITION_SIZE="${BOOT_PARTITION_SIZE:-67108864}"
BOOT_AVB_ALGORITHM="${BOOT_AVB_ALGORITHM:-SHA256_RSA2048}"
BOOT_FINGERPRINT="${BOOT_FINGERPRINT:-Xiaomi/hal_mgvi_64_armv82_mt6985_cn/hal_mgvi_64_armv82_mt6985_cn:13/TP1A.220624.014/V14.0.14.0.TMLCNXM:user/release-keys}"
BOOT_OS_VERSION="${BOOT_OS_VERSION:-13}"
BOOT_SECURITY_PATCH="${BOOT_SECURITY_PATCH:-2023-10-01}"

# Get script directory
get_script_dir() {
    echo "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
}

# Cleanup function (can be overridden by other modules)
cleanup() {
    # This will be extended by temp_monitor.sh
    true
}

# Setup cleanup trap
trap cleanup EXIT

