param(
    [string]$SdkDir = "",
    [string]$ReuseSrcDir = "",
    [string]$Abi = "",
    [string[]]$Only = @(),
    [int]$Jobs = [Environment]::ProcessorCount
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$WorkDir = Join-Path $RepoRoot "work"
$SrcDir = Join-Path $WorkDir "src"
$DistDir = Join-Path $RepoRoot "dist"

# Load versions.env
$Versions = @{}
Get-Content (Join-Path $RepoRoot "versions.env") | ForEach-Object {
    $line = $_.Trim()
    if ($line -and -not $line.StartsWith("#") -and $line.Contains("=")) {
        $idx = $line.IndexOf("=")
        $Versions[$line.Substring(0, $idx).Trim()] = $line.Substring($idx + 1).Trim()
    }
}

$ABI = if ($Abi) { $Abi } else { $Versions["ANDROID_ABI"] }
$PLATFORM = $Versions["ANDROID_PLATFORM"]
$API_LEVEL = $PLATFORM -replace '^android-', ''
$NDK_VERSION = $Versions["NDK_VERSION"]
$CMAKE_VERSION = $Versions["CMAKE_VERSION"]
$JNA_REF = $Versions["JNA_REF"]
$BuildDir = Join-Path $WorkDir "build\$ABI"

switch ($ABI) {
    "arm64-v8a" { $AndroidTarget = "aarch64-linux-android$API_LEVEL" }
    "x86_64"    { $AndroidTarget = "x86_64-linux-android$API_LEVEL" }
    default     { throw "Unsupported ABI: $ABI (supported: arm64-v8a, x86_64)" }
}

# Resolve Android SDK
if (-not $SdkDir) {
    $defaultSdk = Join-Path $env:LOCALAPPDATA "Android\Sdk"
    if ($env:ANDROID_SDK_ROOT) { $SdkDir = $env:ANDROID_SDK_ROOT }
    elseif ($env:ANDROID_HOME) { $SdkDir = $env:ANDROID_HOME }
    elseif (Test-Path $defaultSdk) { $SdkDir = $defaultSdk }
    else { throw "Android SDK not found. Pass -SdkDir or set ANDROID_SDK_ROOT." }
}

$NdkDir = Join-Path $SdkDir "ndk\$NDK_VERSION"
$CmakeBin = Join-Path $SdkDir "cmake\$CMAKE_VERSION\bin\cmake.exe"
$NinjaBin = Join-Path $SdkDir "cmake\$CMAKE_VERSION\bin\ninja.exe"
$ToolchainFile = Join-Path $NdkDir "build\cmake\android.toolchain.cmake"
$LlvmPrebuilt = Join-Path $NdkDir "toolchains\llvm\prebuilt\windows-x86_64"
$LlvmBin = Join-Path $LlvmPrebuilt "bin"
$LlvmSysroot = Join-Path $LlvmPrebuilt "sysroot"
$ClangResourceDir = (Get-ChildItem (Join-Path $LlvmPrebuilt "lib\clang") -Directory | Select-Object -First 1).FullName
$StripBin = Join-Path $LlvmBin "llvm-strip.exe"
$ReadelfBin = Join-Path $LlvmBin "llvm-readelf.exe"
$NmBin = Join-Path $LlvmBin "llvm-nm.exe"
$NdkBuildCmd = Join-Path $NdkDir "ndk-build.cmd"
$ClangBin = Join-Path $LlvmBin "clang.exe"
$ClangxxBin = Join-Path $LlvmBin "clang++.exe"

foreach ($p in @($NdkDir, $CmakeBin, $NinjaBin, $ToolchainFile, $StripBin, $NdkBuildCmd)) {
    if (-not (Test-Path $p)) { throw "Required tool/path missing: $p" }
}

New-Item -ItemType Directory -Force -Path $SrcDir, $BuildDir, $DistDir | Out-Null
$JniLibsOut = Join-Path $DistDir "jniLibs\$ABI"
$JnaOut = Join-Path $DistDir "assets\runtime\jna\$JNA_REF\natives\$ABI"
New-Item -ItemType Directory -Force -Path $JniLibsOut, $JnaOut | Out-Null

$OnlyList = @()
foreach ($item in $Only) {
    $OnlyList += ($item -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Should-Build([string]$Name) {
    if ($OnlyList.Count -eq 0) { return $true }
    return $OnlyList -contains $Name
}

function Ensure-Repo([string]$Name, [string]$Url, [string]$Ref) {
    if ($ReuseSrcDir) {
        $reused = Join-Path $ReuseSrcDir $Name
        if (Test-Path $reused) {
            Write-Host "[src] Reusing $Name from $reused"
            return (Resolve-Path $reused).Path
        }
    }
    $dest = Join-Path $SrcDir $Name
    if (-not (Test-Path $dest)) {
        Write-Host "[src] Cloning $Name ($Ref) from $Url ..."
        & git clone --depth 1 --branch $Ref $Url $dest 2>&1 | Out-Host
        if ($LASTEXITCODE -ne 0) {
            if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
            & git clone $Url $dest 2>&1 | Out-Host
            if ($LASTEXITCODE -ne 0) { throw "git clone failed for $Name" }
            & git -C $dest checkout $Ref 2>&1 | Out-Host
            if ($LASTEXITCODE -ne 0) { throw "git checkout $Ref failed for $Name" }
        }
    } else {
        Write-Host "[src] Using existing $dest"
    }
    return (Resolve-Path $dest).Path
}

function Invoke-CMakeBuild([string]$Name, [string]$SourcePath, [string[]]$ExtraArgs, [string[]]$Targets = @()) {
    $bdir = Join-Path $BuildDir $Name
    New-Item -ItemType Directory -Force -Path $bdir | Out-Null
    $args = @(
        "-S", $SourcePath,
        "-B", $bdir,
        "-G", "Ninja",
        "-DCMAKE_MAKE_PROGRAM=$NinjaBin",
        "-DCMAKE_TOOLCHAIN_FILE=$ToolchainFile",
        "-DANDROID_ABI=$ABI",
        "-DANDROID_PLATFORM=$PLATFORM",
        "-DCMAKE_BUILD_TYPE=MinSizeRel"
    ) + $ExtraArgs

    Write-Host "`n=== Configuring $Name ==="
    & $CmakeBin @args | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "CMake configure failed for $Name" }

    Write-Host "=== Building $Name ==="
    $buildArgs = @("--build", $bdir, "-j", "$Jobs")
    if ($Targets.Count -gt 0) {
        $buildArgs += "--target"
        $buildArgs += $Targets
    }
    & $CmakeBin @buildArgs | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "CMake build failed for $Name" }
    return $bdir
}

function Install-StrippedSo([string]$SrcSo, [string]$DestDir, [string]$DestName = "") {
    if (-not (Test-Path $SrcSo)) { throw "Built .so not found: $SrcSo" }
    if (-not $DestName) { $DestName = Split-Path $SrcSo -Leaf }
    $dst = Join-Path $DestDir $DestName
    Copy-Item -Force $SrcSo $dst
    & $StripBin --strip-unneeded $dst
    if ($LASTEXITCODE -ne 0) { throw "llvm-strip failed for $dst" }
    $len = (Get-Item $dst).Length
    Write-Host "[ok] $DestName ($([math]::Round($len / 1KB, 1)) KB)"
}

# 1. SDL3
if (Should-Build "sdl3") {
    $sdlSrc = Ensure-Repo "SDL3" $Versions["SDL3_REPO"] $Versions["SDL3_REF"]
    $b = Invoke-CMakeBuild "sdl3" $sdlSrc @(
        "-DSDL_SHARED=ON",
        "-DSDL_STATIC=OFF",
        "-DSDL_TESTS=OFF",
        "-DSDL_EXAMPLES=OFF",
        "-DSDL_CAMERA=OFF",
        "-DSDL_OPENGLES=OFF",
        "-DSDL_VULKAN=ON"
    )
    Install-StrippedSo (Join-Path $b "libSDL3.so") $JniLibsOut
}

# 2. FreeType
if (Should-Build "freetype") {
    $ftSrc = Ensure-Repo "freetype" $Versions["FREETYPE_REPO"] $Versions["FREETYPE_REF"]
    $b = Invoke-CMakeBuild "freetype" $ftSrc @(
        "-DBUILD_SHARED_LIBS=ON",
        "-DFT_DISABLE_BROTLI=ON",
        "-DFT_DISABLE_BZIP2=ON",
        "-DFT_DISABLE_HARFBUZZ=ON",
        "-DFT_DISABLE_PNG=ON",
        "-DFT_DISABLE_ZLIB=OFF"
    )
    Install-StrippedSo (Join-Path $b "libfreetype.so") $JniLibsOut
}

# 3. OpenAL Soft
if (Should-Build "openal") {
    $alSrc = Ensure-Repo "openal-soft" $Versions["OPENAL_REPO"] $Versions["OPENAL_REF"]
    $b = Invoke-CMakeBuild "openal" $alSrc @(
        "-DANDROID_STL=c++_shared",
        "-DALSOFT_UTILS=OFF",
        "-DALSOFT_EXAMPLES=OFF",
        "-DALSOFT_INSTALL=OFF",
        "-DALSOFT_BACKEND_OBOE=OFF",
        "-DALSOFT_BACKEND_SDL2=OFF",
        "-DALSOFT_BACKEND_SDL3=OFF"
    )
    Install-StrippedSo (Join-Path $b "libopenal.so") $JniLibsOut
}

# 4. SPIRV-Cross
if (Should-Build "spvc") {
    $spvcSrc = Ensure-Repo "SPIRV-Cross" $Versions["SPIRV_CROSS_REPO"] $Versions["SPIRV_CROSS_REF"]
    $b = Invoke-CMakeBuild "spvc" $spvcSrc @(
        "-DANDROID_STL=c++_shared",
        "-DSPIRV_CROSS_SHARED=ON",
        "-DSPIRV_CROSS_STATIC=OFF",
        "-DSPIRV_CROSS_CLI=OFF",
        "-DSPIRV_CROSS_ENABLE_TESTS=OFF",
        "-DSPIRV_CROSS_ENABLE_C_API=ON"
    )
    Install-StrippedSo (Join-Path $b "libspirv-cross-c-shared.so") $JniLibsOut
}

# 5. shaderc (NDK third_party/shaderc + shaderc_compat.c)
if (Should-Build "shaderc") {
    Write-Host "`n=== Building shaderc (NDK third_party) ==="
    $shadercBuild = Join-Path $BuildDir "shaderc"
    New-Item -ItemType Directory -Force -Path $shadercBuild | Out-Null
    $ndkShadercMk = Join-Path $NdkDir "sources\third_party\shaderc\Android.mk"
    & $NdkBuildCmd `
        "NDK_PROJECT_PATH=$shadercBuild" `
        "APP_BUILD_SCRIPT=$ndkShadercMk" `
        "APP_STL=c++_static" `
        "APP_ABI=$ABI" `
        "APP_PLATFORM=$PLATFORM" `
        "APP_MODULES=shaderc shaderc_util glslang SPIRV HLSL OGLCompiler OSDependent SPIRV-Tools SPIRV-Tools-opt" `
        "-j$Jobs"
    if ($LASTEXITCODE -ne 0) { throw "ndk-build failed for shaderc" }

    $compatSrc = Join-Path $RepoRoot "cmake\shaderc\shaderc_compat.c"
    $compatObj = Join-Path $shadercBuild "shaderc_compat.o"
    & $ClangBin "--target=$AndroidTarget" "--sysroot=$LlvmSysroot" "-resource-dir" $ClangResourceDir -O2 -fPIC -c $compatSrc -o $compatObj
    if ($LASTEXITCODE -ne 0) { throw "clang failed for shaderc_compat.c" }

    $objDir = Join-Path $shadercBuild "obj\local\$ABI"
    $outSo = Join-Path $shadercBuild "libshaderc.so"
    & $ClangxxBin "--target=$AndroidTarget" "--sysroot=$LlvmSysroot" "-resource-dir" $ClangResourceDir "-fuse-ld=lld" -shared "-Wl,-soname,libshaderc.so" `
        "-Wl,--whole-archive" `
        (Join-Path $objDir "libshaderc.a") `
        (Join-Path $objDir "libSPIRV-Tools.a") `
        (Join-Path $objDir "libSPIRV-Tools-opt.a") `
        "-Wl,--no-whole-archive" `
        $compatObj `
        (Join-Path $objDir "libshaderc_util.a") `
        (Join-Path $objDir "libglslang.a") `
        (Join-Path $objDir "libSPIRV.a") `
        (Join-Path $objDir "libHLSL.a") `
        (Join-Path $objDir "libOGLCompiler.a") `
        (Join-Path $objDir "libOSDependent.a") `
        -static-libstdc++ -lm -ldl "-Wl,--gc-sections" `
        -o $outSo
    if ($LASTEXITCODE -ne 0) { throw "clang++ link failed for libshaderc.so" }

    Install-StrippedSo $outSo $JniLibsOut
}

# 6. LWJGL 3.4.3 (core, opengl, stb, vma)
if (Should-Build "lwjgl") {
    $lwjglSrc = Ensure-Repo "lwjgl3" $Versions["LWJGL_REPO"] $Versions["LWJGL_REF"]
    $ffiSrc = Ensure-Repo "libffi" $Versions["LIBFFI_REPO"] $Versions["LIBFFI_REF"]
    $b = Invoke-CMakeBuild "lwjgl" (Join-Path $RepoRoot "cmake\lwjgl") @(
        "-DANDROID_STL=c++_shared",
        "-DLWJGL_ROOT=$($lwjglSrc.Replace('\','/'))",
        "-DLIBFFI_ROOT=$($ffiSrc.Replace('\','/'))"
    )
    foreach ($lib in @("liblwjgl.so", "liblwjgl_opengl.so", "liblwjgl_stb.so", "liblwjgl_vma.so")) {
        Install-StrippedSo (Join-Path $b $lib) $JniLibsOut
    }
}

# 7. JNA 5.19.1 (libjnidispatch.so)
if (Should-Build "jna") {
    $jnaSrc = Ensure-Repo "jna" $Versions["JNA_REPO"] $Versions["JNA_REF"]
    $lwjglSrc = Ensure-Repo "lwjgl3" $Versions["LWJGL_REPO"] $Versions["LWJGL_REF"]
    $ffiSrc = Ensure-Repo "libffi" $Versions["LIBFFI_REPO"] $Versions["LIBFFI_REF"]

    $commonXml = Get-Content (Join-Path $jnaSrc "common.xml") -Raw
    if ($commonXml -notmatch 'name="jni\.major"\s+value="([^"]+)"') { throw "Failed to parse jni.major from JNA common.xml" }
    $jniMajor = $Matches[1]
    if ($commonXml -notmatch 'name="jni\.minor"\s+value="([^"]+)"') { throw "Failed to parse jni.minor from JNA common.xml" }
    $jniMinor = $Matches[1]
    if ($commonXml -notmatch 'name="jni\.revision"\s+value="([^"]+)"') { throw "Failed to parse jni.revision from JNA common.xml" }
    $jniRev = $Matches[1]
    $jnaJniVer = "$jniMajor.$jniMinor.$jniRev"
    if ($commonXml -notmatch 'name="jni\.md5"\s+value="([^"]+)"') { throw "Failed to parse jni.md5 from JNA common.xml" }
    $jnaChecksum = $Matches[1]
    Write-Host "[jna] jni.version=$jnaJniVer checksum=$jnaChecksum"

    $jnaHeadersDir = Join-Path $BuildDir "jna-headers"
    $jnaClassesDir = Join-Path $BuildDir "jna-classes"
    New-Item -ItemType Directory -Force -Path $jnaHeadersDir, $jnaClassesDir | Out-Null

    $jnaJavaFiles = Get-ChildItem -Path (Join-Path $jnaSrc "src\com\sun\jna") -Filter "*.java" -Recurse | ForEach-Object { $_.FullName }
    Write-Host "=== Generating JNA JNI headers with javac -h ==="
    & javac -encoding UTF-8 -sourcepath (Join-Path $jnaSrc "src") -d $jnaClassesDir -h $jnaHeadersDir $jnaJavaFiles
    if ($LASTEXITCODE -ne 0) { throw "javac -h failed for JNA" }

    $b = Invoke-CMakeBuild "jna" (Join-Path $RepoRoot "cmake\jna") @(
        "-DJNA_ROOT=$($jnaSrc.Replace('\','/'))",
        "-DLIBFFI_ROOT=$($ffiSrc.Replace('\','/'))",
        "-DLWJGL_ROOT=$($lwjglSrc.Replace('\','/'))",
        "-DJNA_HEADERS_DIR=$($jnaHeadersDir.Replace('\','/'))",
        "-DJNA_JNI_VERSION=$jnaJniVer",
        "-DJNA_CHECKSUM=$jnaChecksum"
    )
    Install-StrippedSo (Join-Path $b "libjnidispatch.so") $JnaOut
}

# Verification & SHA256SUMS
Write-Host "`n=== Verification ==="
$allSos = @(
    Get-ChildItem -Path $JniLibsOut -Filter "*.so" -ErrorAction SilentlyContinue
    Get-ChildItem -Path $JnaOut -Filter "*.so" -ErrorAction SilentlyContinue
) | Sort-Object FullName

$shaLines = @()
foreach ($so in $allSos) {
    $rel = $so.FullName.Substring($DistDir.Length + 1).Replace('\', '/')
    $hash = (Get-FileHash -Algorithm SHA256 $so.FullName).Hash.ToLowerInvariant()
    $shaLines += "$hash  $rel"
    $needed = (& $ReadelfBin -d $so.FullName | Select-String 'NEEDED' | ForEach-Object { ($_ -replace '.*\[([^\]]+)\].*','$1') }) -join ", "
    Write-Host ("  {0,-48} {1,8:N1} KB  NEEDED: {2}" -f $so.Name, ($so.Length / 1KB), $needed)
}
Set-Content -Path (Join-Path $DistDir "SHA256SUMS.txt") -Value ($shaLines -join "`n") -Encoding UTF8

Write-Host "`nAll requested native binaries built successfully into: $DistDir"
