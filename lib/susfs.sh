#!/bin/bash
# ==============================================================================
# SUSFS v2.4.0 (Inline Hooks) Setup Module
#   - 补丁来源：susfs4ksu（分支 gki-android13-5.15，固定提交 $SUSFS_COMMIT）
#   - 仅应用内核侧主补丁 50_add_susfs_in_gki-android13-5.15.patch
#     SukiSU-Nova 原生内置 SUSFS 支持，驱动侧（KernelSU）不需要
#     10_enable_susfs_for_ksu.patch
# ==============================================================================

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$MODULE_DIR/common.sh"

setup_susfs() {
    log "Setting up SUSFS ${SUSFS_VERSION_EXPECT} (inline hooks) for gki-android13-5.15..."

    local susfs_dir
    susfs_dir="$(dirname "$KERNEL_SRC")/susfs4ksu"
    rm -rf "$susfs_dir"

    log "Cloning susfs4ksu ($SUSFS_BRANCH) from $SUSFS_REPO..."
    git clone --depth 1 -b "$SUSFS_BRANCH" "$SUSFS_REPO" "$susfs_dir"
    if ! git -C "$susfs_dir" cat-file -e "${SUSFS_COMMIT}^{commit}" 2>/dev/null; then
        git -C "$susfs_dir" fetch --depth 1 origin "$SUSFS_COMMIT"
        git -C "$susfs_dir" checkout -q FETCH_HEAD
    else
        git -C "$susfs_dir" checkout -q "$SUSFS_COMMIT"
    fi
    local got
    got="$(git -C "$susfs_dir" rev-parse HEAD)"
    if [ "$got" != "$SUSFS_COMMIT" ]; then
        error "SUSFS 提交不符：$got != $SUSFS_COMMIT"
        exit 1
    fi
    echo "SUSFS commit: $got"

    local ver
    ver="$(grep -m1 'SUSFS_VERSION' "$susfs_dir/kernel_patches/include/linux/susfs.h" || true)"
    echo "SUSFS version line: $ver"
    grep -q "SUSFS_VERSION \"${SUSFS_VERSION_EXPECT}\"" "$susfs_dir/kernel_patches/include/linux/susfs.h" || {
        error "SUSFS 版本不是 ${SUSFS_VERSION_EXPECT}：$ver"
        exit 1
    }

    local patch_name="50_add_susfs_in_gki-android13-5.15.patch"
    local patch_file="$susfs_dir/kernel_patches/$patch_name"
    test -f "$patch_file" || { error "缺少 SUSFS 主补丁：$patch_file"; exit 1; }
    test -f "$susfs_dir/kernel_patches/fs/susfs.c" || { error "缺少 fs/susfs.c"; exit 1; }
    test -f "$susfs_dir/kernel_patches/include/linux/susfs.h" || { error "缺少 include/linux/susfs.h"; exit 1; }

    cd "$KERNEL_SRC"
    cp "$patch_file" "./$patch_name"
    cp "$susfs_dir"/kernel_patches/fs/* fs/
    cp "$susfs_dir"/kernel_patches/include/linux/* include/linux/

    log "Applying SUSFS kernel patch ..."
    if ! patch -p1 --forward --no-backup-if-mismatch < "./$patch_name"; then
        error "SUSFS 主补丁应用失败，冲突文件："
        find . -name '*.rej' -not -path './KernelSU/*' -not -path './NoMount/*' -print || true
        exit 1
    fi
    rm -f "./$patch_name"

    local rej=""
    rej="$(find . -name '*.rej' -not -path './KernelSU/*' -not -path './NoMount/*' | head -n 20 || true)"
    if [ -n "$rej" ]; then
        error "SUSFS 应用后仍存在 .rej：$rej"
        exit 1
    fi

    test -f fs/susfs.c || { error "fs/susfs.c 不存在"; exit 1; }
    test -f include/linux/susfs.h || { error "include/linux/susfs.h 不存在"; exit 1; }
    grep -q 'obj-$(CONFIG_KSU_SUSFS) += susfs.o' fs/Makefile || { error "fs/Makefile 未接入 susfs.o"; exit 1; }

    log "✓ SUSFS ${SUSFS_VERSION_EXPECT} (inline hooks) applied."
}
