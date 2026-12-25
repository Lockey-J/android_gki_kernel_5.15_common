### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers
## Adapted for Redmi K60 Ultra (corot) / SukiSU-Nova + SUSFS + NoMount

### AnyKernel setup
# global properties
properties() { '
kernel.string=SukiSU-Nova + SUSFS v2.4.0 + NoMount for Redmi K60 Ultra (corot)
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
# ak3-core.sh 的 check_boot_version 只读 $AKHOME/Image，本包只带 Image.lz4
# 置 1 会报 "Unable to read version from Image" 中止；版本守卫由下方 uname -r 完成
do.check_boot_version=0
device.name1=corot
device.name2=
device.name3=
device.name4=
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
keycheck.timeout=10
'; } # end properties


### AnyKernel install
## boot shell variables
block=boot
is_slot_device=auto
ramdisk_compression=auto
# 联发科（corot）关闭 vbmeta 校验：强制 magiskboot 重打包时写入 PATCHVBMETAFLAG
patch_vbmeta_flag=1
no_magisk_check=1

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh

# GKI 守卫：本内核仅适配 5.15 GKI
running_kernel=$(uname -r 2>/dev/null)
case $running_kernel in
    5.15*) ksu_supported=true ;;
    *) ksu_supported=false ;;
esac

ui_print " " "  -> 5.15 GKI supported: $ksu_supported"
$ksu_supported || abort "  -> Non-5.15 GKI device, abort."

# boot install
split_boot
if [ -f "split_img/ramdisk.cpio" ]; then
    unpack_ramdisk
    write_boot
else
    flash_boot
fi

ui_print " " "SukiSU-Nova + SUSFS + NoMount kernel for corot installed."
ui_print " " "Install the matching SukiSU-Nova manager APK if not already installed."
ui_print " "
