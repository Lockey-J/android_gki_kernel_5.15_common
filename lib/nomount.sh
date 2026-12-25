#!/bin/bash
# ==============================================================================
# NoMount (VFS path redirection / mount meta-module) Setup Module
#   - 构建时解析 maxsteeel/nomount 的 master 最新 commit（可用 NOMOUNT_COMMIT 覆盖）
#   - 通过上游 kernel/setup.sh 安装：fs/nomount -> NoMount/kernel/src
# ==============================================================================

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$MODULE_DIR/common.sh"

# 只输出 commit（stdout 仅一行），日志一律不写 stdout，避免污染命令替换
resolve_nomount_commit() {
    local commit="${NOMOUNT_COMMIT:-}"
    if [ -z "$commit" ]; then
        commit="$(git ls-remote "$NOMOUNT_REPO_URL" refs/heads/master 2>/dev/null | awk 'NR==1{print $1}')"
    fi
    if [ -z "$commit" ]; then
        commit="$(curl -fsSL --max-time 20 "https://api.github.com/repos/maxsteeel/nomount/commits/master" 2>/dev/null \
            | grep -m1 '"sha"' | cut -d'"' -f4)"
    fi
    if [ -z "$commit" ]; then
        echo "$NOMOUNT_COMMIT_FALLBACK"
    else
        echo "$commit"
    fi
}

setup_nomount() {
    log "Setting up NoMount..."
    local commit
    commit="$(resolve_nomount_commit)"
    # 单行、无空白，便于日志与产物记录
    commit="$(printf '%s' "$commit" | tr -d '[:space:]')"
    case "$commit" in
        [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) ;;
        *) error "解析到的 NoMount commit 非法：[$commit]"; exit 1 ;;
    esac
    echo "$commit" > "$(dirname "$KERNEL_SRC")/nomount_commit.txt"

    if [ "${NOMOUNT_COMMIT:-}" = "" ]; then
        if [ "$commit" = "$NOMOUNT_COMMIT_FALLBACK" ]; then
            warn "无法解析 NoMount master 最新 commit，回退到兜底值 $NOMOUNT_COMMIT_FALLBACK"
        else
            log "NoMount 最新 master commit: $commit"
        fi
    else
        log "NoMount 指定 commit: $commit"
    fi

    local setup_sh="/tmp/nomount_setup.sh"
    local raw_url="https://raw.githubusercontent.com/maxsteeel/nomount/${commit}/kernel/setup.sh"
    log "Fetching NoMount setup.sh: $raw_url"
    curl -fsSL "$raw_url" -o "$setup_sh" || {
        error "无法下载 NoMount setup.sh：$raw_url"
        exit 1
    }

    cd "$KERNEL_SRC"
    rm -rf NoMount fs/nomount
    sh "$setup_sh" "$commit" || { error "NoMount setup.sh 执行失败"; exit 1; }

    test -d NoMount || { error "NoMount 目录不存在"; exit 1; }
    test "$(git -C NoMount rev-parse HEAD)" = "$commit" || {
        error "NoMount 提交不符：$(git -C NoMount rev-parse HEAD) != $commit"
        exit 1
    }
    test -L fs/nomount || { error "fs/nomount 符号链接不存在"; exit 1; }
    test -f fs/nomount/Kconfig || { error "fs/nomount/Kconfig 不存在"; exit 1; }
    grep -q 'source "fs/nomount/Kconfig"' fs/Kconfig || { error "fs/Kconfig 未接入 NoMount"; exit 1; }
    grep -q 'nomount' fs/Makefile || { error "fs/Makefile 未接入 NoMount"; exit 1; }

    log "✓ NoMount setup complete @ $commit"
}
