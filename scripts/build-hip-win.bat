@echo off
REM Build BigMoeOnEdge with the HIP backend for gfx1100 (W7800) on Windows.
REM
REM Why hipcc as CXX: ggml/src/ggml-hip/CMakeLists.txt says "CMake on Windows
REM doesn't support the HIP language yet" and sets CXX_IS_HIPCC=TRUE on WIN32,
REM which then compiles the .cu sources as CXX. For that to work the C++ compiler
REM MUST be hipcc, otherwise MSVC's cl.exe chokes on clang's __attribute__ in
REM ROCm's math_fwd.h.
setlocal EnableDelayedExpansion

set "ROOT=%~dp0.."
set "ROCM=C:\Program Files\AMD\ROCm\7.2"
set "VS=C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools"
set "BUILD_DIR=build-hip"

echo === Initializing MSVC x64 environment (for rc.exe / link.exe / SDK) ===
call "%VS%\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 (
    echo [FAIL] vcvars64.bat failed
    exit /b 1
)

REM hipcc drives clang++; make sure its driver and the runtime DLLs are found.
set "HIP_PATH=%ROCM%"
set "HIP_PLATFORM=amd"
set "ROCM_PATH=%ROCM%"
set "CMAKE_PREFIX_PATH=%ROCM%"
set "PATH=%ROCM%\bin;%PATH%"

if not exist "%ROCM%\bin\hipcc.bat" (
    echo [FAIL] hipcc.bat not found under %ROCM%\bin
    exit /b 1
)

echo === Configuring (HIP gfx1100, CXX=hipcc) ===
cmake -S "%ROOT%" -B "%ROOT%\%BUILD_DIR%" ^
    -G Ninja ^
    -DCMAKE_BUILD_TYPE=Release ^
    -DCMAKE_C_COMPILER=cl ^
    -DCMAKE_CXX_COMPILER="%ROCM%\bin\hipcc.bat" ^
    -DGGML_HIP=ON ^
    -DGPU_TARGETS=gfx1100 ^
    -DAMDGPU_TARGETS=gfx1100 ^
    -DBMOE_BUILD_TESTS=OFF ^
    -DBMOE_BUILD_SERVER=ON ^
    -DLLAMA_CURL=OFF ^
    %*
if errorlevel 1 (
    echo [FAIL] cmake configure failed
    exit /b 1
)

echo === Building (this takes a while) ===
cmake --build "%ROOT%\%BUILD_DIR%" --config Release -j %NUMBER_OF_PROCESSORS%
if errorlevel 1 (
    echo [FAIL] build failed
    exit /b 1
)

echo === Done ===
echo Binaries in: %ROOT%\%BUILD_DIR%\bin
dir /b "%ROOT%\%BUILD_DIR%\bin\*.exe" 2>nul
dir /b "%ROOT%\%BUILD_DIR%\bin\*ggml-hip*" 2>nul
endlocal
