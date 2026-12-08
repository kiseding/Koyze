# ohos-libmpv（预编译库）

本目录存放 OpenHarmony 预编译的 `libmpv.so` 与 `libc++_shared.so`
（`arm64-v8a` / `x86_64` 两个 ABI），供鸿蒙 HAP 的原生播放引擎
（`createMpvPlaybackEngine`，`lib/core/audio/`）使用。构建 HAP 前由
`scripts/ohos/stage-libmpv.sh` 拷贝到 `ohos/entry/libs/<abi>/`，
`scripts/ohos/fix-libmpv-needed.py` 负责补齐 `DT_NEEDED libc++_shared.so`。

## 内容与版本

| 文件 | 说明 |
| --- | --- |
| `<abi>/libmpv.so` | mpv `v0.41.0-dev-g6edeee00a-dirty`，内含静态链接的 FFmpeg（快照 `7dddf74`） |
| `<abi>/libc++_shared.so` | OpenHarmony SDK 的 C++ 运行时库 |

版本号与构建参数取自二进制内的字符串：

- meson：`-Dbuildtype=release -Ddefault_library=shared -Dstrip=true
  -Dlibmpv=true -Dcplayer=false -Dgpl=false -Dbuild-date=false
  -Dmanpage-build=disabled -Dohos=enabled -Dopensles=disabled
  -Dzlib=disabled -Degl-ohos=disabled -Dvulkan=disabled -Dgl=disabled
  -Dshaderc=disabled -Dlua=disabled -Dohos-video=disabled`，
  交叉编译（`aarch64-crossfile.ini`，链接参数含 `-lc++_shared`）。
- FFmpeg：`--enable-static --disable-shared --enable-version3 --enable-pic
  --disable-doc --disable-programs --enable-cross-compile ...`。

`-Dgpl=false` 表示该构建不含 GPL 组件，libmpv 按 LGPL 分发（见 LICENSE）。
版本串中的 `-dirty` 表示构建时源码树带有未提交的本地修改。

## 构建方式

构建脚本来自 <https://github.com/mpv-ohos/libmpv-ohos-build>（MIT，仅覆盖
构建脚本本身），mpv 与 FFmpeg 源码由该仓库的脚本下载并交叉编译。

## 许可证

- libmpv（mpv 部分）：GNU LGPL 2.1 或 later（mpv 上游 `LICENSE.LGPL`；
  mpv 默认 GPL-2.0+，`-Dgpl=false` / `--enable-lgpl` 构建按 LGPL 分发）。
- FFmpeg（静态链接进 libmpv.so）：GNU LGPL 3.0 或 later
  （`--enable-version3`；二进制内各 av* 库均标注
  "LGPL version 3 or later"）。
- `libc++_shared.so`：Apache License 2.0 with LLVM Exceptions
  （OpenHarmony `third_party` 的 libcxx / LLVM libc++）。

LGPL-2.1 与 LGPL-3.0 全文见同目录 LICENSE。按 LGPL 要求分发二进制时需提供
Corresponding Source：请使用上述构建脚本与对应源码快照（mpv `g6edeee00a`、
FFmpeg `7dddf74`）重新编译获得；静态链接的 FFmpeg 部分同理。
