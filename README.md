# ModernCraftLauncher-Natives

[ModernCraftLauncher](https://github.com/Xirren/ModernCraftLauncher) 的预编译原生二进制与运行时构建仓库，支持 **`arm64-v8a`** 与 **`x86_64`**（`android-26`）。

## 两个独立在线构建工作流

为了避免每次调整原生 `.so` 都要等待 OpenJDK 25 交叉编译，仓库拆分为两个独立工作流与 Release 标签：

1. **原生 `.so`（`build-natives.yml`，约 5 分钟）**
   - 触发方式：推送 `natives-*` 标签（如 `natives-v1.0.0`）或手动 `workflow_dispatch`
   - 产物：`mcl-natives-arm64-v8a.tar.xz`、`mcl-natives-x86_64.tar.xz`
   - 包含 10 个 `.so`：`libSDL3.so`、`libfreetype.so`、`libopenal.so`、`libspirv-cross-c-shared.so`、`libshaderc.so`、`liblwjgl.so`、`liblwjgl_opengl.so`、`liblwjgl_stb.so`、`liblwjgl_vma.so`、`libjnidispatch.so`
2. **OpenJDK 25 精简运行时（`build-jre25.yml`，约 18 分钟）**
   - 触发方式：推送 `jre25-*` 标签（如 `jre25-v1.0.0`）或手动 `workflow_dispatch`
   - 产物：`mcl-jre25-arm64-v8a.tar.xz`、`mcl-jre25-x86_64.tar.xz`
   - 基于 [FCL-Team/Android-OpenJDK-Build](https://github.com/FCL-Team/Android-OpenJDK-Build) `Build_JRE_25` 交叉编译，`jlink --compress=zip-0` 裁剪后使用单流 `xz -9e` 压缩。

## 本地编译（Windows）

```powershell
# 编译 arm64-v8a（默认）
.\scripts\build-natives.ps1 -SdkDir "C:\path\to\android-sdk" -Abi arm64-v8a

# 编译 x86_64
.\scripts\build-natives.ps1 -SdkDir "C:\path\to\android-sdk" -Abi x86_64
```

## 本地编译（Linux）

```bash
export ANDROID_SDK_ROOT=/path/to/android-sdk
ANDROID_ABI=arm64-v8a bash scripts/build-natives.sh
ANDROID_ABI=x86_64 bash scripts/build-natives.sh
```
