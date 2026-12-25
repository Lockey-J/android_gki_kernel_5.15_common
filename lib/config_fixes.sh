#!/bin/bash
# ==============================================================================
# Kernel Configuration Fixes Module
#   目标：GKI android13-5.15 (5.15.209)
#         + SukiSU-Nova (builtin, 35203)
#         + SUSFS v2.4.0 (inline hooks)
#         + NoMount (latest)
#   不启用：网络增强（BBRv3 / IPSet / Qdisc / CIFS）、ZRAM / LZ4KD
#   （保持 GKI 原生 defconfig 默认值，不添加任何补丁或额外开关）
# ==============================================================================

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$MODULE_DIR/common.sh"

# 写入/覆盖 gki_defconfig 中的单行配置
# Bazel(Kleaf) 构建只读取 arch/arm64/configs/gki_defconfig，不使用 .config
set_defconfig() {
    local key="$1" val="$2"
    local defconfig="$KERNEL_SRC/arch/arm64/configs/gki_defconfig"
    if grep -qE "^${key}=" "$defconfig"; then
        sed -i "s|^${key}=.*|${key}=${val}|" "$defconfig"
    elif grep -qE "^# ${key} is not set" "$defconfig"; then
        sed -i "s|^# ${key} is not set|${key}=${val}|" "$defconfig"
    else
        printf '%s=%s\n' "$key" "$val" >> "$defconfig"
    fi
}

# Apply all configuration fixes
apply_config_fixes() {
    log "Applying kernel configuration fixes..."

    local GKI_DEFCONFIG="$KERNEL_SRC/arch/arm64/configs/gki_defconfig"

    # TMPFS_XATTR：SUSFS/NoMount/KSU 挂载元数据需要
    if ! grep -q '^CONFIG_TMPFS_XATTR=y' "$GKI_DEFCONFIG"; then
        log "Enabling TMPFS_XATTR..."
        sed -i '/^CONFIG_TMPFS=y$/a CONFIG_TMPFS_XATTR=y' "$GKI_DEFCONFIG"
        log "Added CONFIG_TMPFS_XATTR=y"
    fi

    # ---- SukiSU-Nova (builtin) + SUSFS v2.4.0 (inline hooks) + NoMount ----
    log "Enabling SukiSU-Nova + SUSFS v2.4.0 (inline hooks) + NoMount in gki_defconfig..."
    for opt in KSU KSU_SUSFS KSU_SUSFS_INLINE_HOOK KSU_SUSFS_SUS_PATH KSU_SUSFS_SUS_MOUNT \
        KSU_SUSFS_SUS_KSTAT KSU_SUSFS_SPOOF_UNAME KSU_SUSFS_ENABLE_LOG \
        KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
        KSU_SUSFS_OPEN_REDIRECT KSU_SUSFS_SUS_MAP NOMOUNT; do
        set_defconfig "CONFIG_$opt" y
    done

    if grep -qsE '^[[:space:]]*config[[:space:]]+KSU_MANUAL_SU([[:space:]]|$)' "$KERNEL_SRC/KernelSU/kernel/Kconfig"; then
        set_defconfig CONFIG_KSU_MANUAL_SU y
    fi

    # 注意：这里不要添加
    #   - CONFIG_IP_SET* / CONFIG_CIFS / CONFIG_NET_SCH_CAKE / BBRv3 等网络增强项
    #   - ZRAM 转模块 / zram.ko 进 system_dlkm_modules / LZ4KD 等改动
    # 保持 GKI 原生 defconfig 默认值即可

    # Fix: Patch stamp.bzl to remove -maybe-dirty suffix and enable custom timestamp
    if [ -f "$STAMP_BZL" ]; then
        log "Patching stamp.bzl..."
        # Remove -maybe-dirty suffix
        sed -i 's/export LOCALVERSION="-maybe-dirty"/export LOCALVERSION=""/' "$STAMP_BZL"

        # Inject current timestamp into stamp.bzl
        CURRENT_EPOCH=$(date +%s)
        sed -i "s/export SOURCE_DATE_EPOCH=0/export SOURCE_DATE_EPOCH=${CURRENT_EPOCH}/" "$STAMP_BZL"
        sed -i "s/              true/              export SOURCE_DATE_EPOCH=${CURRENT_EPOCH}/" "$STAMP_BZL"

        log "✓ stamp.bzl patched (removed -maybe-dirty, injected timestamp ${CURRENT_EPOCH})"
    fi

    log "Configuration fixes applied."
}
