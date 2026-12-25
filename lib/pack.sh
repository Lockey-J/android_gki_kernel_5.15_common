#!/bin/bash
# ==============================================================================
# Packaging Module (corot / Redmi K60 Ultra)
#   - out/Image, out/Image.gz, out/Image.lz4（lz4 legacy，magic 02 21 4c 18）
#   - out/corot-sukisu-boot-lz4.img（header v4 + lz4 内核 + 64MB AVB 哈希尾）
#   - out/anykernel.zip（AnyKernel3，内含 Image.lz4）
# ==============================================================================

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$MODULE_DIR/common.sh"

# Find the built kernel Image
# 优先从 dist 目录查找，这是 Bazel run --dist_dir 的标准输出位置
find_kernel_image() {
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    local dist_dir="$script_dir/out/dist"

    local image_path=""
    if [ -f "$dist_dir/Image" ]; then
        image_path="$dist_dir/Image"
    elif [ -f "$dist_dir/Image.gz" ]; then
        image_path="$dist_dir/Image.gz"
    fi

    if [ -z "$image_path" ]; then
        image_path=$(find "$WORKSPACE_DIR/out" -name Image 2>/dev/null | head -n 1)
    fi
    if [ -z "$image_path" ]; then
        image_path=$(find "$WORKSPACE_DIR" -name Image -path "*/out/*" 2>/dev/null | head -n 1)
    fi

    if [ -z "$image_path" ]; then
        error "Could not find built Kernel Image"
        error "Expected locations:"
        error "  - $dist_dir/Image"
        error "  - $dist_dir/Image.gz"
        error "  - $WORKSPACE_DIR/out/Image"
        error "Please run the build first or ensure the build completed successfully."
        exit 1
    fi

    echo "$image_path"
}

# 把构建出的 Image 统一转换成 corot 所需的 Image / Image.gz / Image.lz4
prepare_corot_images() {
    local image_path="$1"
    local out_dir="$2"

    mkdir -p "$out_dir"

    log "Creating Image / Image.gz / Image.lz4 (lz4 legacy)..."
    cp "$image_path" "$out_dir/Image"
    gzip -c -9 "$out_dir/Image" > "$out_dir/Image.gz"

    command -v lz4 >/dev/null 2>&1 || { error "缺少 lz4 命令（apt install lz4）"; exit 1; }
    lz4 -l -12 -f "$out_dir/Image" "$out_dir/Image.lz4"

    local magic
    magic=$(od -An -tx1 -N4 "$out_dir/Image.lz4" | tr -d ' \n')
    echo "Image.lz4 magic: $magic"
    if [ "$magic" != "02214c18" ]; then
        error "Image.lz4 magic 不是 lz4 legacy (02214c18): $magic"
        exit 1
    fi

    # 回环解压校验
    lz4 -d -f "$out_dir/Image.lz4" "$out_dir/Image.lz4.check" >/dev/null 2>&1
    cmp "$out_dir/Image" "$out_dir/Image.lz4.check" || { error "Image.lz4 回环校验失败"; exit 1; }
    rm -f "$out_dir/Image.lz4.check"

    ls -lh "$out_dir/Image" "$out_dir/Image.gz" "$out_dir/Image.lz4"
}

# Pack Image.gz / Image.lz4 / corot-sukisu-boot-lz4.img
pack_image_artifacts() {
    log "Packing Image.gz, Image.lz4 and corot-sukisu-boot-lz4.img..."

    local image_path
    image_path=$(find_kernel_image)
    echo "Kernel Image: $image_path"

    local kernel_root out_dir
    kernel_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    out_dir="$kernel_root/out"

    prepare_corot_images "$image_path" "$out_dir"

    # 1. 选择 mkbootimg
    local mkbootimg_cmd
    if [ -n "${MKBOOTIMG:-}" ] && [ -f "${MKBOOTIMG:-}" ]; then
        mkbootimg_cmd="python3 $MKBOOTIMG"
    elif [ -f "$kernel_root/tools/mkbootimg/mkbootimg.py" ]; then
        export PYTHONPATH="$kernel_root/tools/mkbootimg:$PYTHONPATH"
        mkbootimg_cmd="python3 $kernel_root/tools/mkbootimg/mkbootimg.py"
    elif command -v mkbootimg >/dev/null 2>&1; then
        mkbootimg_cmd="mkbootimg"
    else
        error "mkbootimg not found. Please install Android build tools or set MKBOOTIMG."
        exit 1
    fi

    # 2. 生成 boot 镜像（header v4，无 ramdisk，无 cmdline，与原厂 corot boot 头结构一致）
    local boot_img="$out_dir/corot-sukisu-boot-lz4.img"
    rm -f "$boot_img"
    $mkbootimg_cmd --header_version 4 --kernel "$out_dir/Image.lz4" --output "$boot_img"

    # 3. AVB 哈希尾（corot boot 分区 64MB + 原厂 3 个 boot prop）
    local avb_cmd=""
    if [ -n "${AVBTOOL:-}" ]; then
        avb_cmd="python3 $AVBTOOL"
    elif command -v avbtool >/dev/null 2>&1; then
        avb_cmd="avbtool"
    fi
    if [ -z "$avb_cmd" ] || [ -z "${BOOT_SIGN_KEY:-}" ] || [ ! -f "${BOOT_SIGN_KEY:-}" ]; then
        error "缺少 avbtool（AVBTOOL / PATH）或签名密钥（BOOT_SIGN_KEY），无法生成可刷入的 AVB 哈希尾"
        exit 1
    fi
    log "Adding AVB hash footer (partition_size=$BOOT_PARTITION_SIZE, algorithm=$BOOT_AVB_ALGORITHM)..."
    $avb_cmd add_hash_footer \
        --partition_name boot \
        --partition_size "$BOOT_PARTITION_SIZE" \
        --image "$boot_img" \
        --algorithm "$BOOT_AVB_ALGORITHM" \
        --key "$BOOT_SIGN_KEY" \
        --prop "com.android.build.boot.os_version:${BOOT_OS_VERSION}" \
        --prop "com.android.build.boot.fingerprint:${BOOT_FINGERPRINT}" \
        --prop "com.android.build.boot.security_patch:${BOOT_SECURITY_PATCH}"

    $avb_cmd info_image --image "$boot_img" | head -25 || true
    ls -lh "$boot_img"
    log "✓ boot image created: $boot_img"
}

# Pack anykernel.zip
pack_anykernel() {
    log "Packing anykernel.zip..."

    local image_path
    image_path=$(find_kernel_image)

    local kernel_root out_dir
    kernel_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    out_dir="$kernel_root/out"
    mkdir -p "$out_dir"

    # 单独执行 --ak3 时可能还没有 Image.lz4，这里补生成
    if [ ! -f "$out_dir/Image.lz4" ] || [ ! -f "$out_dir/Image.gz" ]; then
        prepare_corot_images "$image_path" "$out_dir"
    fi

    local ak3_template="$kernel_root/anykernel_template"
    local anykernel_dir="$out_dir/anykernel_tmp"
    rm -rf "$anykernel_dir"

    if [ ! -d "$ak3_template" ]; then
        error "AnyKernel3 模板目录不存在：$ak3_template"
        exit 1
    fi
    cp -r "$ak3_template" "$anykernel_dir"

    # 模板中的 Image 是占位文件，替换为 corot 原厂同款 lz4 内核
    rm -f "$anykernel_dir/Image"
    cp "$out_dir/Image.lz4" "$anykernel_dir/Image.lz4"

    # 校验 anykernel.sh 关键字段（corot 专用）
    grep -q '^block=boot$' "$anykernel_dir/anykernel.sh" || { error "anykernel.sh block 异常"; exit 1; }
    grep -q '^patch_vbmeta_flag=1$' "$anykernel_dir/anykernel.sh" || { error "anykernel.sh patch_vbmeta_flag 异常"; exit 1; }
    grep -q '^device.name1=corot$' "$anykernel_dir/anykernel.sh" || { error "anykernel.sh device.name1 异常"; exit 1; }
    grep -q '^do.devicecheck=1$' "$anykernel_dir/anykernel.sh" || { error "anykernel.sh do.devicecheck 异常"; exit 1; }

    log "Creating anykernel.zip..."
    rm -f "$out_dir/anykernel.zip"
    cd "$anykernel_dir"
    zip -r "$out_dir/anykernel.zip" . > /dev/null
    cd "$kernel_root"
    rm -rf "$anykernel_dir"

    ls -lh "$out_dir/anykernel.zip"
    log "✓ anykernel.zip created: $out_dir/anykernel.zip"
}
