# 接手文档：corot（Redmi K60 Ultra / MT6985）GKI 5.15.209 内核定制

> 面向下一个接手此项目的 Agent / 工程师。仓库是唯一权威来源，本机目录仅作缓存与备份。
> 最后更新：2026-12-25

## 1. 项目目标与当前状态

- 设备：Xiaomi corot（Redmi K60 Ultra，MT6985，代号 `corot`），MIUI 14 `V14.0.14.0.TMLCNXM`（Android 13），原厂内核 `5.15.78`，`boot` 分区 64MB。
- 目标：基于 **serein 路线的 GKI 5.15.209**（Bazel/Kleaf 构建，MTK 平台可引导）构建自定义内核，仅启用三项功能：
  1. **SukiSU-Nova**（builtin，版本 **35203**）
  2. **SUSFS v2.4.0**（inline hooks，内核侧补丁）
  3. **NoMount**（自动跟随 `maxsteeel/nomount` master 最新 commit，当前 `cd1cc931bafe07aafa42a5836fcaef0175a9d05a`）
- 明确**不要**：网络增强（BBRv3 / IPSet / Qdisc / CIFS）、ZRAM 改造、LZ4KD、任何内核 LZ4 升级补丁（内核 `lib/lz4`、`crypto/lz4`、zram 驱动保持上游原样）。
- 产物：`corot-sukisu-boot-lz4.img`（boot 镜像，可直接 fastboot 刷 `boot_a`）和 `anykernel.zip`（AnyKernel3 刷机包）。
- 当前状态（2026-12-25）：
  - 仓库：<https://github.com/Lockey-J/android_gki_kernel_5.15_common>，分支 **`serein`**（本仓库 fork 自 `serein-213/android_gki_kernel_5.15_common`，路径布局为 `common/` 内核树内容在仓库根）。
  - KPM 关闭版已构建校验通过并发布 Release：`corot-sukisu-susfs-nomount-20261225-2136`（run `51789805365`）。
  - KPM 开启版已构建校验通过并发布 Release：`corot-sukisu-susfs-nomount-kpm-20261225-2226`（run `51795655004`，`enable_kpm=true`，commit `0507b5b6fb`），全部 12 个步骤 success（含校验、上传、创建 Release）。该版 `CONFIG_KPM=y`、`CONFIG_KALLSYMS_ALL=y`。
    - `corot-sukisu-boot-lz4.img`（67,108,864 字节，sha256 `ea8c88c099f5940b5fce95c0d5903c59837470f7af3465be83a8fca90430dbfc`）
    - `anykernel.zip`（17,914,540 字节，sha256 `fd1a4c71db731533201c17543b31937caf25f0284a93539a2e5e1f5722ab9d1e`），内含 `Image.lz4`（sha256 `81a1fb23e68d5ac1e26df1bd1f853cbfd5a3278913f8302b047d83984ea46a45`）
    - 实机提取配置核对：`CONFIG_KPM=y`、`CONFIG_KALLSYMS_ALL=y`、`CONFIG_KSU=y`、`CONFIG_KSU_SUSFS=y`（10 项门禁子项全 y，另有 `CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER=y`）、`CONFIG_NOMOUNT=y`；`IP_SET`/`CIFS` 未开，BBRv3 未开，无 lz4kd 改造（`CONFIG_ZRAM=m` + `CONFIG_ZRAM_DEF_COMP_LZ4=y` 为 GKI 默认，未做任何 zram/lz4 改造）。
  - 实机尚未验证本次 serein 路线产物；在此之前设备保持原隐藏 root 状态（`boot_a` = `boot_a_hidden-ksu-20261225.img`，`init_boot_a` = `init_boot_a_20261225.img` LKM 版）。

## 2. 仓库与关键提交（branch `serein`）

| 提交 | 内容 |
|---|---|
| `6454843` | 初始改造：serein 路线接入 SukiSU-Nova/SUSFS/NoMount，去掉网络增强/ZRAM/LZ4KD |
| `fd674ca` | 校验改为基于产物/编译日志 |
| `f523f38` | NoMount 修复（`resolve_nomount_commit` 不污染 stdout 等） |
| `27da02c3f5` | Kleaf 配置修复（`CONFIG_KSU_SUSFS=y` + 关闭 KPM，按菜单顺序插入 `CONFIG_EXT4_FS=y` 前）、temp_monitor 脱管、工作流超时限制 |
| `0ee7ba1201` | 修复校验误判：不再 grep `vmlinux.symvers`，改为日志标记 + `extract-ikconfig` 配置门禁；NoMount commit 解析加 GitHub API 回退 |
| `fd746df9a7` | Release 步骤补 `--repo "$GITHUB_REPOSITORY"`（工作流根目录不是 git 仓库） |
| `0507b5b6fb` | 支持 KPM 开启版：`workflow_dispatch.inputs.enable_kpm`、`build_gki.sh --kpm`、按开关校验/命名 Release |

## 3. 关键文件职责

仓库内：
- `build_gki.sh`：主构建入口。参数 `--ksu`（三项功能）、`--kpm`（KPM 开启，隐含 `--ksu`）、`--ak3/--img`（仅打包）、`--profile`、`--no-clean`。流程：清理缓存 → `setup_workspace` → `make mrproper` → KSU/SUSFS/NoMount → `apply_config_fixes` → `customize_version` → Bazel（`tools/bazel run //common:kernel_aarch64_dist`）→ 整理 `out/dist` → `pack_image_artifacts` / `pack_anykernel`。
- `lib/ksu.sh`：拉取 SukiSU-Nova `builtin` 分支并固定 `SUKISU_COMMIT=c776d8abddc2e67a4cfed5f2b6acff0f6869ada1`；改写 `version.mk` 使版本号固定 `35203`（`30000 + 4207 + 996`）；将 `drivers/kernelsu` 符号链接到 `KernelSU/kernel` 并接入 `drivers/Kconfig`/`drivers/Makefile`。
- `lib/susfs.sh`：拉取 `simonpunk/susfs4ksu` 分支 `gki-android13-5.15` 固定 `50603784323cff57fac4bd751429c6b7b88b83dd`（v2.4.0），**只打内核侧补丁** `kernel_patches/50_add_susfs_in_gki-android13-5.15.patch`（SukiSU-Nova 驱动原生内置 SUSFS，无需驱动侧补丁）。
- `lib/nomount.sh`：解析 `maxsteeel/nomount` master 最新 commit（`git ls-remote` 失败回退 GitHub commits API，再回退硬编码兜底 `cd1cc931…`），下载 raw `kernel/setup.sh` 安装 `fs/nomount -> NoMount/kernel/src`，校验符号链接、fs/Kconfig 与 fs/Makefile 接入；commit 写入工作区根 `nomount_commit.txt`。
- `lib/config_fixes.sh`：唯一允许改 `arch/arm64/configs/gki_defconfig` 的地方（详见第 4 节）。
- `lib/pack.sh`：`Image` → `Image.lz4`（`lz4 -l -12` legacy，magic `02 21 4c 18`，并做解压回环 `cmp`）→ `mkbootimg --header_version 4 --kernel Image.lz4` → `avbtool add_hash_footer`（64MB、`SHA256_RSA2048`、props 见下）→ `out/corot-sukisu-boot-lz4.img`；打包 AnyKernel3 `out/anykernel.zip`（内含 `Image.lz4`，模板占位 Image 被替换）。
- `lib/version.sh`：`CONFIG_LOCALVERSION="-corot-sukisu-android13-8-YYYYMMDD"`。
- `lib/temp_monitor.sh`：后台温度监控；子壳已重定向 `</dev/null >/dev/null 2>&1`，防止占住 stdout 管道导致失败后步骤挂起。
- `anykernel_template/anykernel.sh`：corot 专用（`device.name1=corot`、`do.devicecheck=1`、`patch_vbmeta_flag=1`、`do.check_boot_version=0`，只认 `Image.lz4`）。
- `.github/workflows/build_gki_ksu.yml`：唯一使用的工作流（`workflow_dispatch`）。`.github/workflows/build_gki.yml` 已改为仅手动触发，不使用。
- `docs/`：无；本文件位于仓库根 `AGENT_HANDOFF.md`。

本机（`D:\WorkbuddyLog\2026-12-24-14-27-37\`，下个 Agent 可复用也可忽略）：
- `serein-changes/`：**仅存放本次改造修改/新增的文件副本**，通过 `push_*.py` 以 GitHub Git Data API 提交（Windows 无法完整 checkout 仓库，因 `drivers/.../aux.c` 等 Windows 保留文件名；`serein-fork/` 只是对象库）。
- `push_kpm_support.py`：最新推送脚本模板（Blob→Tree→Commit→Ref），改 `files` 列表即可提交新改动。
- `deliver-20261225/`：KPM 关闭版 Release 产物本地副本（boot img、anykernel.zip、Image.lz4、build_ci.log）。
- `deliver-20261225-kpm/`：KPM 开启版 Release 产物本地副本（`corot-sukisu-boot-lz4.img`、`anykernel.zip`、`unzip/Image.lz4`、`unzip/anykernel.sh`、`extracted.config`、`Image`）。
- `build-51795655004/joblog.txt`：KPM 开启版 run 的完整任务日志（含校验输出；Artifact zip 因下载体积/时间未拉回，Release 资产已下载）。
- `build-51789805365/`、`build-51795655004/`：Actions 产物下载与日志。
- `corot-test/`：原厂 `stock-boot.img`、`stock-kernel.lz4`、`avbtool.py`/`avbtool_win.py`、`lz4.exe`、`boot_sign_key.pem` 等刷机/对比工具。
- `boot-backup-20261225/`：设备分区备份：`boot_a_hidden-ksu-20261225.img`（回滚用）、`boot_b_20261225.img`、`init_boot_a_20261225.img`（当前 LKM root 依赖）、`vbmeta_a_20261225.img`、`vendor_boot_a_20261225.img`。
- `corot-stock-5.15.78.config`：原厂内核配置（对照参考）。
- `ak3-work/`、`bisect-20261225/`、`fail3-20261225/`、`fail4-20261225/`、`runtest-full-1622/`：已废弃的旧 AnyKernel3 路线与失败日志，仅作历史记录，不要再走。

## 4. Kleaf 配置规则（最容易踩坑）

GKI Bazel/Kleaf 构建只读 `arch/arm64/configs/gki_defconfig`，并在构建时做 `savedefconfig` 一致性校验：**只接受与 Kconfig 默认值不同、且按 Kconfig 菜单顺序排列的项**；不匹配直接报 `ERROR: savedefconfig does not match common/.../gki_defconfig`。因此：

- 默认（KPM 关闭，`--ksu`）：
  - 只显式写入两项，插在 `CONFIG_EXT4_FS=y` 之前：
    - `# CONFIG_KPM is not set`
    - `CONFIG_KSU_SUSFS=y`
  - `CONFIG_KSU=y`、10 个 `CONFIG_KSU_SUSFS_*` 子项、`CONFIG_NOMOUNT=y` 都是 Kconfig 默认 `y`，**不要写进 defconfig**，由默认值生效，由校验步骤在产物 `.config` 中逐项确认。
- KPM 开启（`--kpm` / `enable_kpm=true`）：
  - `KPM` 默认 `y`，**不要写 `CONFIG_KPM=y`**（savedefconfig 会省略它导致不一致）。
  - `KPM` 会 `select KALLSYMS` 和 `select KALLSYMS_ALL`；`gki_defconfig` 原有的 `CONFIG_KALLSYMS_ALL=y` 会因此被 savedefconfig 省略，必须从 defconfig 删除（脚本已自动处理）。
  - 只写 `CONFIG_KSU_SUSFS=y`。
- 绝对不要手改/生成 `common/.config`（`build_gki.sh` 进入 Bazel 前会 `make mrproper` 清理），也不要把上述默认项写回 `gki_defconfig`。
- 其他约束：`LOCALVERSION` 由 `version.sh` 设置；`config_fixes.sh` 还会修 `stamp.bzl`（去掉 `-maybe-dirty`、注入 `SOURCE_DATE_EPOCH`）。

## 5. 构建与产物校验

GitHub Actions（唯一推荐构建方式）：
- Workflow：`build_gki_ksu.yml`，分支 `serein`，`workflow_dispatch` 输入：
  - `make_release`（boolean，默认 `true`）：成功后创建 Release。
  - `enable_kpm`（boolean，默认 `false`）：`true` 时走 `./build_gki.sh --ksu --kpm`。
- 触发示例（本机已登录 gh 时；或在 Actions 页面手动 Run workflow）：
  ```bash
  gh workflow run build_gki_ksu.yml -R Lockey-J/android_gki_kernel_5.15_common --ref serein \
    -f make_release=true -f enable_kpm=false
  ```
  API 等价：
  ```bash
  POST /repos/Lockey-J/android_gki_kernel_5.15_common/actions/workflows/build_gki_ksu.yml/dispatches
  {"ref":"serein","inputs":{"make_release":"true","enable_kpm":"true"}}
  ```
- 构建环境：`ubuntu-latest`，runner 装 `lz4 patch zip ...`，repo sync 缓存（key `ubuntu-repo-sync-v1`），Bazel 每次清缓存（首次/每次约 30 分钟，其中 Bazel 编译约 15 分钟）；构建步骤上限 180 分钟。
- 产物（`out/`）：`corot-sukisu-boot-lz4.img`（64MB）、`anykernel.zip`、`Image.gz`、`Image.lz4`；Artifact 名 `corot-sukisu-susfs-nomount`（两种 KPM 版本同名，靠 run id 区分，保留 30 天），内含上述产物 + `build_ci.log` + `nomount_commit.txt`。
- 校验步骤（`Verify Artifacts and Config`）必须全过才会上传/发布：
  - `Image.lz4` magic = `02214c18`
  - `Image` 版本串含 `5.15.209-corot-sukisu-android13`
  - `build_ci.log` 含 `version: 35203`、`SUSFS v2.4.0 (inline hooks) applied`、`SUSFS_VERSION: v2.4.0`、`using SUSFS_INLINE_HOOK`、`NoMount setup complete`、`nomount_commit.txt` 为 40 位 hex
  - KPM 标记按 `enable_kpm`：开 → `-- KPM is enabled`；关 → `-- KPM is disabled`
  - 用 `common/scripts/extract-ikconfig out/Image` 提取真实 `.config`（本次已实测可用，路径 `/tmp/built_config`），逐项检查 `KSU`、`KSU_SUSFS`、10 个 `KSU_SUSFS_*`、`NOMOUNT`、`KALLSYMS_ALL` 全为 `y`；`CONFIG_KPM=y` 必须与 `enable_kpm` 一致；`CONFIG_TCP_CONG_BBR3`、`CONFIG_IP_SET` 不得出现。
  - 历史坑：不要用 `find out/dist -name 'vmlinux*'`（会匹配 `vmlinux.symvers` 误报 `susfs_init not found`）；`out/dist/extras` 是调试文件归档，`vmlinux` 不在 dist 根。
- 镜像生成细节（`lib/pack.sh`）：
  - `Image.lz4`：宿主机 `lz4 -l -12`（legacy 块格式，magic `02214c18`，与原厂 corot boot kernel 段一致），并 `lz4 -d` 回环比对。
  - boot：`mkbootimg --header_version 4 --kernel Image.lz4 --output corot-sukisu-boot-lz4.img`（无 ramdisk）。
  - AVB：`avbtool add_hash_footer --partition_size 67108864 --algorithm SHA256_RSA2048`，签名密钥每个 run 现生成（`boottools/boot_sign_key.pem`）；写入三个 prop：`com.android.build.boot.os_version=13`、`com.android.build.boot.fingerprint=Xiaomi/hal_mgvi_64_armv82_mt6985_cn/hal_mgvi_64_armv82_mt6985_cn:13/TP1A.220624.014/V14.0.14.0.TMLCNXM:user/release-keys`、`com.android.build.boot.security_patch=2023-10-01`。
- Release：tag 规则 `corot-sukisu-susfs-nomount[-kpm]-YYYYMMDD-HHMM`（Asia/Shanghai），资产为 boot img 与 anykernel.zip；`gh release create` 必须带 `--repo "$GITHUB_REPOSITORY"`（工作流 cwd 为 workspace 根，不是 git 仓库）。

## 6. 本地手动构建（备用）

在具备 Android 内核构建依赖的 Linux 环境（需 `repo`、`bazel`、`lz4`、`python3`、`avbtool.py` 等，工作流第 3–7 步可参考）：

```bash
./build_gki.sh --ksu          # 三项功能，KPM 关闭
./build_gki.sh --ksu --kpm    # 三项功能，KPM 开启
```
产物在 `out/`；`OUT` 固定为仓库内 `out/`，Bazel 工作区在 `gki_build_workspace/`。环境变量（`SUKISU_COMMIT`、`SUSFS_COMMIT`、`NOMOUNT_COMMIT`、`BOOT_*`）见工作流 `env:`。本机无 Linux 构建环境，实际均用 Actions。

## 7. 刷机与回滚（设备 corot）

- adb/fastboot：`D:\Soft\platform-tools`（确认 `adb devices` / `fastboot devices`）。
- 设备已解锁但做了隐藏：开机约 1 分钟后 `ro.boot.verifiedbootstate=green`、`ro.boot.flash.locked=1`；`fastboot` 刷分区时要用带槽位名 `boot_a`（初始化/`init_boot` 同理用 `init_boot_a`）。
- 刷入新内核（先备份当前 boot_a！）：
  ```bash
  fastboot flash boot_a D:\...\corot-sukisu-boot-lz4.img
  fastboot reboot
  ```
  或使用 `anykernel.zip` 在已有 root/rec 环境刷入。
- 回滚：
  ```bash
  fastboot flash boot_a D:\WorkbuddyLog\2026-12-24-14-27-37\boot-backup-20261225\boot_a_hidden-ksu-20261225.img
  ```
  如动了 `init_boot_a`，用 `init_boot_a_20261225.img` 恢复。
- 失败症状：卡开机动画，之后 AP_WDT 看门狗复位进入 LK recovery（旧路线见 `fail3-20261225/`、`fail4-20261225/`）。此时长按电源键重启进 fastboot 回滚即可。
- 当前设备状态以实际 `fastboot getvar current-slot`、备份文件为准；测试时一次只换一个分区，先 boot 再考虑 init_boot。

## 8. 已知问题与历史教训

- 旧 AnyKernel3 路线（`ak3-work/`，原厂 `corot-t-oss` 5.15.78 源码）已放弃：修过 `sec_rng` 重复注册 panic（defconfig 关 `HW_RANDOM_SECURE`），但产物仍卡开机动画/recovery，已全部回滚。不要再用旧路线。
- 已修复的坑：
  - `lib/nomount.sh` 的 commit 解析函数只能向 stdout 输出一行 commit，日志必须走 stderr/外部，否则 URL 被污染。
  - 温度监控后台子壳会继承 stdout，导致失败后 GitHub 步骤一直 `in_progress`；已在 `temp_monitor.sh` 重定向并给构建步骤加超时。
  - Kleaf `savedefconfig` 校验失败原因见第 4 节（默认值项写入 defconfig、`KSU_SUSFS=y` 位置、KPM select `KALLSYMS_ALL`）。
  - Release 步骤曾因 cwd 非 git 仓库失败（`fatal: not a git repository`），已加 `--repo`。
  - 校验曾误把 `vmlinux.symvers` 当 `vmlinux`（无 `susfs_init` 导出符号）误判失败。
  - Windows 无法 checkout 仓库，修改通过 GitHub API 提交（`push_*.py`）。
- 令牌：本机临时 `ghtoken.txt` 仅本地脚本使用；**不要把 token、私钥（`boot_sign_key.pem` 为每次 run 现生成，不入库）写进仓库或文档**。其他 Agent 请用自己环境已授权的 gh/API 凭据。

## 9. 下一步待办

1. ~~查看 run `51795655004`（KPM 开启版）结果~~：已成功并发布 Release `corot-sukisu-susfs-nomount-kpm-20261225-2226`，本地副本 `deliver-20261225-kpm/`。下一步实机刷入测试（KPM 关闭版与 KPM 开启版分别测试，建议先测关闭版，再测开启版）。
2. 实机验证清单：能开机进入系统；`uname -a` 版本为 `5.15.209-corot-sukisu-android13-8-20261225`；SukiSU 管理器识别 35203；SUSFS 功能模块可用（管理器里查看 SUSFS 状态）；NoMount 生效；KPM 管理器加载 KPM 模块（仅 KPM 开启版）。
3. 若实机失败：抓 `dmesg`/last_kmsg 或串口日志定位；先回滚 `boot_a_hidden-ksu-20261225.img` 保证可用性，再按第 4 节配置/日志继续排查（不要盲目重启或改生产配置）。
4. 如需更新部件版本：改 `build_gki_ksu.yml` 的 `SUKISU_COMMIT`/`SUKISU_MAIN_COMMITS`/`SUSFS_COMMIT` 并同步 `lib/ksu.sh`/`lib/susfs.sh` 中固定值；NoMount 无需改，自动解析最新 commit 并记录在 `nomount_commit.txt`。
5. 文档维护：任何配置/工作流改动后，同步更新本文件第 2、3、4、5 节。
