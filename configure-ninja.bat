@echo off
setlocal
REM ===== BigMoeOnEdge HIP build (Ninja + ROCm 10.2 nightly, clang-only, PolyStrata-verified combo) =====
call "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat" || exit /b 1

set "ROC=E:/PolyStrata/.rocm-win/Lib/site-packages/_rocm_sdk_devel"
set "ROCM_PATH=%ROC%"
set "HIP_PATH=%ROC%"
set "PATH=%ROC%/bin;%ROC%/lib/llvm/bin;%PATH%"
set "NINJA_PY=C:\Users\29198\AppData\Local\Programs\Python\Python314\Scripts"
set "PATH=%NINJA_PY%;%PATH%"

set "HIP_FLAGS=--rocm-path=%ROC% --rocm-device-lib-path=%ROC%/lib/llvm/amdgcn/bitcode"

cmake -S E:\BigMoeOnEdge -B E:\BigMoeOnEdge\build-ninja -G Ninja ^
  -DCMAKE_BUILD_TYPE=Release ^
  -DCMAKE_MAKE_PROGRAM="%NINJA_PY%\ninja.exe" ^
  -DCMAKE_C_COMPILER=%ROC%/lib/llvm/bin/clang.exe ^
  "-DCMAKE_C_FLAGS=-Wno-incompatible-pointer-types" ^
  -DCMAKE_CXX_COMPILER=%ROC%/lib/llvm/bin/clang++.exe ^
  -DCMAKE_HIP_COMPILER=%ROC%/lib/llvm/bin/clang++.exe ^
  -DCMAKE_HIP_COMPILER_ROCM_ROOT=%ROC% ^
  "-DCMAKE_HIP_FLAGS=%HIP_FLAGS%" ^
  -DGGML_HIP=ON ^
  -DGGML_CUDA=OFF ^
  -DGGML_VULKAN=OFF ^
  -DGPU_TARGETS=gfx1100 ^
  -DAMDGPU_TARGETS=gfx1100 ^
  -DCMAKE_PREFIX_PATH=%ROC% ^
  -Dhip_DIR=%ROC%/lib/cmake/hip ^
  -Dhipblas_DIR=%ROC%/lib/cmake/hipblas ^
  -Drocblas_DIR=%ROC%/lib/cmake/rocblas
echo CONFIGURE_EXIT=%ERRORLEVEL%
exit /b %ERRORLEVEL%