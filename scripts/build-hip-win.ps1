# Build BigMoeOnEdge with the HIP backend for gfx1100 (W7800) on Windows.
#
# Why hipcc as CXX: ggml/src/ggml-hip/CMakeLists.txt notes "CMake on Windows
# doesn't support the HIP language yet" and sets CXX_IS_HIPCC=TRUE on WIN32,
# then compiles the .cu sources as CXX. MSVC's cl.exe cannot parse clang's
# __attribute__ in ROCm's math_fwd.h, so CXX must be hipcc.bat.
[CmdletBinding()]
param(
    [string]$BuildDir = "build-hip",
    [switch]$ConfigureOnly
)

$ErrorActionPreference = "Stop"
$Root  = "E:\BigMoeOnEdge"
$Rocm  = "C:\Program Files\AMD\ROCm\7.2"
$Vs    = "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools"
$CMake = "C:\Program Files\CMake\bin\cmake.exe"

# --- MSVC environment (rc.exe, link.exe, Windows SDK) -----------------------
Write-Host "=== Importing MSVC x64 environment ===" -ForegroundColor Cyan
$vcvars = Join-Path $Vs "VC\Auxiliary\Build\vcvars64.bat"
if (-not (Test-Path $vcvars)) { throw "vcvars64.bat not found: $vcvars" }

# Capture the environment vcvars sets, then apply it to this process.
$envDump = Join-Path $env:TEMP "vcvars-dump.txt"
cmd /c "`"$vcvars`" >nul 2>&1 && set > `"$envDump`""
if ($LASTEXITCODE -ne 0) { throw "vcvars64.bat failed" }
Get-Content $envDump | ForEach-Object {
    if ($_ -match '^([^=]+)=(.*)$') {
        Set-Item -Path "env:$($matches[1])" -Value $matches[2] -ErrorAction SilentlyContinue
    }
}
Remove-Item $envDump -ErrorAction SilentlyContinue

# --- ROCm / HIP environment -------------------------------------------------
$env:HIP_PATH        = $Rocm
$env:HIP_PLATFORM    = "amd"
$env:ROCM_PATH       = $Rocm
$env:CMAKE_PREFIX_PATH = $Rocm
$env:PATH            = "$Rocm\bin;$env:PATH"

$hipcc = Join-Path $Rocm "bin\hipcc.bat"
if (-not (Test-Path $hipcc)) { throw "hipcc.bat not found: $hipcc" }

$buildPath = Join-Path $Root $BuildDir
Write-Host "=== Configuring HIP build (gfx1100, CXX=hipcc) ===" -ForegroundColor Cyan

$cmakeArgs = @(
    "-S", $Root,
    "-B", $buildPath,
    "-G", "Visual Studio 18 2026",
    "-DCMAKE_BUILD_TYPE=Release",
    "-DCMAKE_C_COMPILER=cl",
    "-DCMAKE_CXX_COMPILER=$hipcc",
    "-DGGML_HIP=ON",
    "-DGPU_TARGETS=gfx1100",
    "-DAMDGPU_TARGETS=gfx1100",
    "-DBMOE_BUILD_TESTS=OFF",
    "-DBMOE_BUILD_SERVER=ON",
    "-DLLAMA_CURL=OFF",
    # ROCm on Windows installs its CMake configs under lib\cmake, while ggml
    # only appends ${ROCM_PATH}/lib64/cmake. Point at them explicitly.
    "-DCMAKE_PREFIX_PATH=$Rocm",
    "-Dhip_DIR=$Rocm\lib\cmake\hip",
    "-Dhipblas_DIR=$Rocm\lib\cmake\hipblas",
    "-Drocblas_DIR=$Rocm\lib\cmake\rocblas"
)

& $CMake @cmakeArgs
if ($LASTEXITCODE -ne 0) { throw "cmake configure failed (exit $LASTEXITCODE)" }

if ($ConfigureOnly) {
    Write-Host "=== Configure OK (build skipped) ===" -ForegroundColor Green
    return
}

Write-Host "=== Building (this takes a while) ===" -ForegroundColor Cyan
& $CMake --build $buildPath --config Release -j $env:NUMBER_OF_PROCESSORS
if ($LASTEXITCODE -ne 0) { throw "build failed (exit $LASTEXITCODE)" }

Write-Host "=== Done ===" -ForegroundColor Green
Get-ChildItem (Join-Path $buildPath "bin") -ErrorAction SilentlyContinue |
    Select-Object Name, @{n='MB';e={[math]::Round($_.Length/1MB,1)}} |
    Format-Table -AutoSize
