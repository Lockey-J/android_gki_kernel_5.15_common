#!/bin/bash
# ==============================================================================
# Kernel Configuration Fixes Module
#   目标：GKI android13-5.15 (5.15.209)
#         + SukiSU-Nova (builtin, 35203)
#         + SUSFS v2.4.0 (inline hooks)
#         + NoMount (latest)
#   关闭：KPM、网络增强（BBRv3 / IPSet / Qdisc / CIFS）、ZRAM 改造 / LZ4KD
#
#   重要（Kleaf savedefconfig 校验规则）：
#   Kleaf 构建时会对 gki_defconfig 做 savedefconfig 一致性校验，只接受
#   「与 Kconfig 默认值不同、且按 Kconfig 菜单顺序排列」的配置项。因此：
#     - CONFIG_KSU=y            → Kconfig 默认 y，不能写入 defconfig
#     - CONFIG_KSU_SUSFS_*=y    → KSU_SUSFS=y 时默认 y，不能写入 defconfig
#     - CONFIG_NOMOUNT=y        → Kconfig 默认 y，不能写入 defconfig
#   这些项由 Kconfig 默认值自动启用，由工作流 Verify 步骤在产物 config 中逐项校验。
#   本脚本只显式写入：
#     - CONFIG_KSU_SUSFS=y      → 默认 n，必须显式打开
#     - # CONFIG_KPM is not set → 默认 y，必须显式关闭（否则 KPM 被启用，
#       且 KPM select KALLSYMS_ALL 会使 defconfig 中的 CONFIG_KALLSYMS_ALL=y
#       被 savedefconfig 省略，触发校验失败）
# ==============================================================================

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$MODULE_DIR/common.sh"

# 在 gki_defconfig 的锚点行之前插入配置块（保持 Kconfig 菜单顺序，幂等）
insert_defconfig_before() {
    local anchor="$1"
    local block="$2"
    local defconfig="$KERNEL_SRC/arch/arm64/configs/gki_defconfig"

    # 先删除同名的已有配置行（无论 =y/m/n 或 is not set），避免重复
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        local key
        key="$(printf '%s' "$line" | sed -E 's/^# (CONFIG_[A-Za-z0-9_]+) is not set$/\1/; s/^(CONFIG_[A-Za-z0-9_]+)=.*$/\1/')"
        if [ -n "$key" ] && printf '%s' "$key" | grep -q '^CONFIG_'; then
            sed -i -E "/^(${key}=|# ${key} is not set$)/d" "$defconfig"
        fi
    done <<< "$block"

    if ! grep -qxF "$anchor" "$defconfig"; then
        warn "gki_defconfig 未找到锚点行 '$anchor'，改为追加配置块（可能导致 savedefconfig 校验失败）"
        printf '%s\n' "$block" >> "$defconfig"
        return
    fi

    awk -v anchor="$anchor" -v block="$block" '
        BEGIN { n = split(block, lines, "\n") }
        $0 == anchor && !done { for (i = 1; i <= n; i++) print lines[i]; done = 1 }
        { print }
    ' "$defconfig" > "$defconfig.tmp" && mv "$defconfig.tmp" "$defconfig"
}

# Apply all configuration fixes
apply_config_fixes() {
    log "Applying kernel configuration fixes..."

    local GKI_DEFCONFIG="$KERNEL_SRC/arch/arm64/configs/gki_defconfig"
    test -f "$GKI_DEFCONFIG" || { error "gki_defconfig 不存在：$GKI_DEFCONFIG"; exit 1; }

    # ---- 显式配置项（按 Kconfig 菜单顺序：drivers/KernelSU 末尾 → 紧邻 fs 之前）----
    # Kconfig 顺序：KernelSU 菜单内 config KPM 在 menu "KernelSU - SUSFS" 之前
    local block=""
    local kpm_enabled="${ENABLE_KPM:-false}"
    if grep -qsE '^[[:space:]]*config[[:space:]]+KPM([[:space:]]|$)' "$KERNEL_SRC/KernelSU/kernel/Kconfig"; then
        if [ "$kpm_enabled" = "true" ]; then
            # KPM 默认 y，不写入 defconfig；KPM select KALLSYMS_ALL 会让
            # savedefconfig 省略 CONFIG_KALLSYMS_ALL=y，因此需从 defconfig 删除显式行
            block="CONFIG_KSU_SUSFS=y"
            # 清理可能残留的 KPM 关闭项，保证幂等
            sed -i -E '/^# CONFIG_KPM is not set$/d; /^CONFIG_KPM=/d' "$GKI_DEFCONFIG"
            if grep -q '^CONFIG_KALLSYMS_ALL=y$' "$GKI_DEFCONFIG"; then
                sed -i '/^CONFIG_KALLSYMS_ALL=y$/d' "$GKI_DEFCONFIG"
                log "KPM enabled: removed explicit CONFIG_KALLSYMS_ALL=y (selected by KPM)"
            fi
        else
            block="# CONFIG_KPM is not set"$'\n'"CONFIG_KSU_SUSFS=y"
        fi
    else
        warn "SukiSU-Nova Kconfig 中未找到 config KPM，跳过 KPM 配置项"
        block="CONFIG_KSU_SUSFS=y"
    fi
    if [ "$kpm_enabled" = "true" ]; then
        log "Enabling CONFIG_KSU_SUSFS=y (KPM kept enabled via Kconfig default y)..."
    else
        log "Enabling CONFIG_KSU_SUSFS=y (+ disabling KPM) at canonical position in gki_defconfig..."
    fi
    insert_defconfig_before "CONFIG_EXT4_FS=y" "$block"

    # 不写入 defconfig（依赖 Kconfig 默认值自动启用，Verify 步骤检查产物 config）：
    #   CONFIG_KSU、所有 CONFIG_KSU_SUSFS_* 子项、CONFIG_NOMOUNT、CONFIG_TMPFS_XATTR
    # 不添加：
    #   CONFIG_IP_SET* / CONFIG_CIFS / CONFIG_NET_SCH_* / BBRv3 / ZRAM 改造 / LZ4KD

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
