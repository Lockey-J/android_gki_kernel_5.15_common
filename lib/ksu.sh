#!/bin/bash
# ==============================================================================
# SukiSU-Nova (builtin) Setup Module
#   - 固定提交：$SUKISU_COMMIT（builtin 分支），版本号固定 35203
#   - 以驱动内置形态接入内核树：drivers/kernelsu -> ../KernelSU/kernel
#   - SukiSU-Nova 原生内置 SUSFS 支持，驱动侧不需要额外补丁
# ==============================================================================

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$MODULE_DIR/common.sh"

setup_kernelsu() {
    log "Setting up SukiSU-Nova (builtin, pinned $SUKISU_COMMIT)..."

    cd "$KERNEL_SRC"

    # 清理上次构建残留
    rm -rf KernelSU drivers/kernelsu

    log "Cloning SukiSU-Nova from $SUKISU_REPO ($SUKISU_BRANCH)..."
    git clone --depth 1 --single-branch --no-tags --filter=blob:none --sparse \
        -b "$SUKISU_BRANCH" "$SUKISU_REPO" KernelSU
    cd KernelSU
    git sparse-checkout set kernel uapi

    if [ "$(git rev-parse HEAD)" != "$SUKISU_COMMIT" ]; then
        echo "HEAD $(git rev-parse HEAD) != pinned $SUKISU_COMMIT, fetching pinned commit..."
        if git fetch --depth 1 origin "$SUKISU_COMMIT" 2>/dev/null; then
            git checkout -q FETCH_HEAD
        else
            error "无法拉取固定提交 $SUKISU_COMMIT（SukiSU-Nova 版本将不可控）"
            exit 1
        fi
    fi
    if [ "$(git rev-parse HEAD)" != "$SUKISU_COMMIT" ]; then
        error "SukiSU-Nova 提交不符：$(git rev-parse HEAD) != $SUKISU_COMMIT"
        exit 1
    fi

    test -f kernel/Kbuild
    test -f kernel/Kconfig
    test -f kernel/kbuild-config/version.mk

    # 固定版本号为 35203 = 30000 + RELEASE_COMMITS + 996
    # 同时去掉 fetch --unshallow（Bazel 沙箱内无 .git/网络，避免构建期访问）
    sed -i '/fetch --unshallow/d' kernel/kbuild-config/version.mk
    sed -i -E "s|^RELEASE_COMMITS[[:space:]]*:=.*|RELEASE_COMMITS := ${SUKISU_MAIN_COMMITS}|" kernel/kbuild-config/version.mk
    sed -i -E "s|^KSU_RELEASE_VER[[:space:]]*:=.*|KSU_RELEASE_VER := 3.0.0|" kernel/kbuild-config/version.mk
    grep -nE "^VERSION_BASE|^VERSION_OFFSET|^RELEASE_COMMITS|^KSU_RELEASE_VER" kernel/kbuild-config/version.mk

    # 校验版本计算：30000 + 4207 + 996 = 35203
    local base offset commits
    base=$(grep -E '^VERSION_BASE' kernel/kbuild-config/version.mk | awk '{print $3}')
    offset=$(grep -E '^VERSION_OFFSET' kernel/kbuild-config/version.mk | awk '{print $3}')
    commits=$(grep -E '^RELEASE_COMMITS' kernel/kbuild-config/version.mk | awk '{print $3}')
    if [ $((base + offset + commits)) -ne 35203 ]; then
        error "SukiSU-Nova 版本计算异常：$base + $offset + $commits != 35203"
        exit 1
    fi

    # 校验 SukiSU-Nova Kconfig 内置 SUSFS 开关（配置脚本会逐项写入 gki_defconfig）
    for opt in KSU_SUSFS KSU_SUSFS_INLINE_HOOK KSU_SUSFS_SUS_PATH KSU_SUSFS_SUS_MOUNT \
        KSU_SUSFS_SUS_KSTAT KSU_SUSFS_SPOOF_UNAME KSU_SUSFS_ENABLE_LOG \
        KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
        KSU_SUSFS_OPEN_REDIRECT KSU_SUSFS_SUS_MAP; do
        if ! grep -qE "^[[:space:]]*config[[:space:]]+${opt}([[:space:]]|$)" kernel/Kconfig; then
            error "SukiSU-Nova kernel/Kconfig 缺少 config $opt（提交可能不匹配）"
            exit 1
        fi
    done

    cd "$KERNEL_SRC"

    # 以 symlink 形式挂进内核树（Bazel 源树内为相对路径符号链接）
    local rel
    rel="$(realpath --relative-to=drivers KernelSU/kernel)"
    ln -sfn "$rel" drivers/kernelsu
    if ! grep -q 'kernelsu' drivers/Makefile; then
        printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> drivers/Makefile
    fi
    if ! grep -q 'source "drivers/kernelsu/Kconfig"' drivers/Kconfig; then
        awk '
          { a[NR]=$0 }
          END {
            last=0
            for (i=1; i<=NR; i++) if (a[i] ~ /^endmenu[[:space:]]*$/) last=i
            for (i=1; i<=NR; i++) {
              if (i==last) print "source \"drivers/kernelsu/Kconfig\""
              print a[i]
            }
          }' drivers/Kconfig > drivers/Kconfig.tmp && mv drivers/Kconfig.tmp drivers/Kconfig
    fi

    if [ ! -L drivers/kernelsu ]; then error "drivers/kernelsu 符号链接创建失败"; exit 1; fi
    if [ ! -f drivers/kernelsu/Kconfig ]; then error "drivers/kernelsu/Kconfig 不存在"; exit 1; fi
    grep -n 'kernelsu' drivers/Makefile drivers/Kconfig

    # 供 SukiSU version.mk 在 Bazel 沙箱内确定分支显示名
    export KSU_BUILD_REF=builtin

    log "✓ SukiSU-Nova (35203, builtin) setup complete."
}
