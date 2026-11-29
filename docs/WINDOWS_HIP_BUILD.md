# 在 Windows 上编译 BigMoeOnEdge 的 HIP 后端（AMD GPU）

> 目标机器：Windows 11 + Radeon PRO W7800（gfx1100，Navi31，32GB）
> 结论：**系统 ROCm 7.2 的工具链与 VS 2026（MSVC 14.51）不兼容**，必须使用
> **TheRock nightly wheels 里的 ROCm 10.2（clang 24）** 并以 **clang 直编**（不用
> hipcc.bat），才能干净地编出 `ggml-hip` 模块。本文件记录完整方法论与踩坑链。

## 1. 背景

BigMoeOnEdge（MoE 流式引擎，三档缓存 VRAM/RAM/Flash）官方在 Windows 上只发布
CUDA 包；HIP 后端需自行编译。其 llama.cpp fork（Helldez 分支 `bmoe/expert-ready-hook-0411`）
的 `ggml-hip` 模块采用 CMake `GGML_HIP=ON` 构建。

编译难点不在 BigMoeOnEdge 本身，而在 ROCm 工具链与新版 MSVC 的兼容性。

## 2. 核心结论（先给答案）

| 项 | 值 |
|---|---|
| C 编译器 | `clang.exe`（ROCm 10.2 nightly，clang 24.0.0git） |
| C++ 编译器 | `clang++.exe`（同上，**不用 hipcc.bat**） |
| HIP 编译器 | `clang++.exe`（同上，显式指定 `CMAKE_HIP_COMPILER`） |
| 生成器 | Ninja（配 `vcvars64.bat` 的头文件/链接器，目标 MSVC ABI） |
| 架构 | `-DGPU_TARGETS=gfx1100`（W7800；其它卡改这里） |
| ROCm 来源 | TheRock nightly wheels（Python venv 方式安装，见 §5） |

## 3. 踩坑链（为什么必须这么做）

### 坑 1：ROCm 7.2（clang 21）+ VS 2026（MSVC 14.51）→ HIP 数学函数重载冲突

症状（TryCompile 即失败，20 个错误）：

```
__clang_cuda_math_forward_declares.h:92: error: __device__ function 'isgreater'
cannot overload __host__ __device__ function 'isgreater'
cmath:688: note: previous declaration is here   -> _CLANG_BUILTIN2(isgreater)
```

根因：VS 2026 的 MSVC STL 14.51 在 `#ifdef __clang__` 分支里为 `<cmath>` 增加了
宿主端 `isgreater/isless/...` 内置桥接（GH-4609 / `_CLANG_BUILTIN2`），而 HIP 头文件
也声明了同名 `__device__` 数学函数 → 重载冲突。`-U__clang__` 可消冲突但会连带
`__ceilf` 等声明缺失，属于死路。

> 这与先前 SGLang/Vulkan 项目的结论一致：**ROCm 7.2 clang 21 与 VS2026 STL
> 是工具链级不兼容**，不要在 7.2 上浪费时间。

### 坑 2：hipcc.bat 回显污染 CMake 的 compiler-rt 探测 → hip::host 白空格错误

配置到 `find_package(hip)` 时报：

```
Target "hip::host" links to item "  E:/BigMoeOnEdge>\"...hipcc\" -print-libgcc-file-name
--rtlib=compiler-rt ...  clang_rt.builtins-x86_64.lib"  (leading or trailing whitespace)
```

根因：`hipcc.bat` 没有 `@echo off`，执行时把整条命令行回显到 stdout；CMake 的
`hip-config-amd.cmake` 用 `execute_process(hipcc -print-libgcc-file-name --rtlib=compiler-rt)`
探测 compiler-rt 路径时把回显行一起捕获 → 路径带前后空白 → CMP0004 错误。
（这就是 PolyStrata 在其 `cmake/hip_backend.cmake` 注释里写过的 VS2026 cmath + HIP
7.2 构建失败的同类现象。）

绕法：显式 `-DHIP_CXX_COMPILER=<clang++.exe>`（输出干净的单行路径），或干脆整体
不用 hipcc（见坑 3 的根治方案）。

### 坑 3：hipcc 会吞掉带引号的宏值 → FA_QUANTS 宏炸

即便绕过坑 2，`ggml-cuda.cu` 编译仍报：

```
ggml-cuda.cu:6453: error: use of undeclared identifier 'q4_0'
#define GGML_CUDA_FA_QUANTS q4_0-q4_0,q8_0-q8_0,f16-f16,bf16-bf16   // 引号丢了！
```

编译命令里 CMake 传的是 `-DGGML_CUDA_FA_QUANTS=\"q4_0-q4_0,...\"`（带转义引号）。
但 **hipcc.bat 和 hipcc.exe 内部重新拼接命令行时把引号剥离**，clang 收到的宏定义
没有引号 → 源码里 `features.push_back({"FA_QUANTS", GGML_CUDA_FA_QUANTS})` 把宏当
表达式展开。最小验证：`hipcc -DGGML_X=\"a,b\"` 编译，宏变成 `#define GGML_X a,b`；
同一命令直接用 `clang.exe -x hip` 则得到 `#define GGML_X "a,b"` ✅。

**根治方案：不用 hipcc，全程 clang 直编。** ggml 的 C++ 编译器设为 ROCm 的
`clang++.exe`，HIP 编译器同样设为 `clang++.exe`，并让 `.cu` 走 CMake 原生
`HIP` 语言路径（见坑 4）。

### 坑 4：ggml-hip 的 CMakeLists 在 Windows 强制 `CXX_IS_HIPCC=TRUE`

`ggml/src/ggml-hip/CMakeLists.txt` 原逻辑：

```cmake
# CMake on Windows doesn't support the HIP language yet
if (WIN32)
    set(CXX_IS_HIPCC TRUE)
else()
    string(REGEX MATCH "hipcc(\\.bat)?$" CXX_IS_HIPCC "${CMAKE_CXX_COMPILER}")
endif()
```

Windows 无条件走 hipcc 路径（`.cu` 当 CXX 语言编）。CMake ≥ 3.21 已原生支持 HIP
语言，因此打一个 4 行补丁，让显式提供了 `CMAKE_HIP_COMPILER` 时走原生 HIP 语言
（`LANGUAGE HIP` + `enable_language(HIP)`），`.cu` 由 clang++ 按 HIP 编译、宏引号
不再丢失：

```cmake
if (WIN32 AND CMAKE_HIP_COMPILER)
    set(CXX_IS_HIPCC FALSE)
else()
    string(REGEX MATCH "hipcc(\\.bat)?$" CXX_IS_HIPCC "${CMAKE_CXX_COMPILER}")
endif()
```

补丁存于仓库内 `third_party/patches/ggml-hip-win32-native-hip-language.patch`，
`configure-ninja.bat` 会在配置前自动应用（幂等）。

### 坑 5：clang ≥ 16 把 `-Wincompatible-pointer-types` 当 error

ggml 的纯 C 文件 `quants.c`（SSE4.2 CPU 后端）里
`_mm_prefetch(&x[ib] + sizeof(block_q4_0), _MM_HINT_T0)` 传非 `char*`，clang 16+ 在
C 语言下默认把该警告升级为错误。MSVC 无此问题，所以 llama.cpp 官方 Windows 构建
不踩。修法：给 C 编译器加 `-Wno-incompatible-pointer-types`（仅 C，无副作用）。

## 4. 构建步骤（照抄即可）

前置：
- 已安装 VS 2026 Build Tools（vcvars64 路径见下，按需改）
- 已按 §5 准备好 ROCm 10.2 nightly（`E:/PolyStrata/.rocm-win/...` 或自建 venv）
- Ninja（Python 的 Scripts 目录下有 ninja.exe 即可）

```bat
@echo off
call "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat"

set "ROC=E:/PolyStrata/.rocm-win/Lib/site-packages/_rocm_sdk_devel"
set "ROCM_PATH=%ROC%"
set "HIP_PATH=%ROC%"
set "PATH=%ROC%/bin;%ROC%/lib/llvm/bin;%PATH%"

cmake -S E:\BigMoeOnEdge -B E:\BigMoeOnEdge\build-ninja -G Ninja ^
  -DCMAKE_BUILD_TYPE=Release ^
  -DCMAKE_C_COMPILER=%ROC%/lib/llvm/bin/clang.exe ^
  "-DCMAKE_C_FLAGS=-Wno-incompatible-pointer-types" ^
  -DCMAKE_CXX_COMPILER=%ROC%/lib/llvm/bin/clang++.exe ^
  -DCMAKE_HIP_COMPILER=%ROC%/lib/llvm/bin/clang++.exe ^
  -DCMAKE_HIP_COMPILER_ROCM_ROOT=%ROC% ^
  "-DCMAKE_HIP_FLAGS=--rocm-path=%ROC% --rocm-device-lib-path=%ROC%/lib/llvm/amdgcn/bitcode" ^
  -DGGML_HIP=ON -DGGML_CUDA=OFF -DGGML_VULKAN=OFF ^
  -DGPU_TARGETS=gfx1100 ^
  -DCMAKE_PREFIX_PATH=%ROC% ^
  -Dhip_DIR=%ROC%/lib/cmake/hip ^
  -Dhipblas_DIR=%ROC%/lib/cmake/hipblas ^
  -Drocblas_DIR=%ROC%/lib/cmake/rocblas

cmake --build E:\BigMoeOnEdge\build-ninja -j 6
```

注意：`hip_DIR/hipblas_DIR/rocblas_DIR` 必须显式指向 `lib/cmake/<pkg>`（TheRock
wheel 是 `lib\cmake` 而非 Linux 的 `lib64\cmake`，ggml 只追加 `lib64/cmake`，
不显式传会找不到）。

## 5. 获取 TheRock ROCm 10.2 nightly（clang 24）

PolyStrata 已验证的安装方式（venv，不污染系统）：

```bat
python -m venv E:\PolyStrata\.rocm-win
E:\PolyStrata\.rocm-win\Scripts\pip install ^
  --extra-index-url https://nightly.repo.amd.com/rocm/whl-next/ ^
  'rocm-sdk-devel'   # 默认 10.2.0a20260930，clang 24.0.0git
```

wheel 解开后工具链位于
`<venv>/Lib/site-packages/_rocm_sdk_devel/`：
- 编译器：`lib/llvm/bin/clang.exe`、`clang++.exe`
- 设备库：`lib/llvm/amdgcn/bitcode/`（hip.bc、ockl.bc …）
- CMake 包：`lib/cmake/{hip,hipblas,rocblas}/`

不要用系统 `C:\Program Files\AMD\ROCm\7.2`（clang 21，坑 1 不兼容）。

## 6. 验证与产物

编译成功后：

```bat
bmoe-cli.exe --version          # 引擎版本（llama.cpp fork）
build-ninja\bin\ggml-hip.dll    # HIP 后端模块，与 bmoe 可执行文件同目录放置
```

启动前确认 `ggml-hip.dll` 旁有 ROCm 运行时 DLL（amdhip64、rocblas、hipblas 等，
打包 zip 已含，见 package_windows.py 的 DLL 清单逻辑）。运行期用
`bmoe-cli --device hip --model <gguf> --gpu-layers 999` 验证 HIP 加载。

## 7. 相关文件

- `configure-ninja.bat` —— 一键配置脚本（本方法论落地）
- `third_party/patches/ggml-hip-win32-native-hip-language.patch` —— CMakeLists 补丁
- `tools/hip/package_windows.py` —— 打 zip 发布包（参考 PolyStrata 结构改造）