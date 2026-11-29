@echo off
rem BigMoeOnEdge gpt-oss-120b 服务启动脚本 (W7800 HIP)
rem 最优参数: auto 放置 + 专家流式 + 3GB 显存专家缓存 + 21GB RAM 缓存
set "ROC=E:\PolyStrata\.rocm-win\Lib\site-packages\_rocm_sdk_devel"
set "PATH=%ROC%\bin;%PATH%"
set "ROCM_PATH=%ROC%"
cd /d E:\BigMoeOnEdge\build-ninja\bin
bmoe-server.exe --host 127.0.0.1 --port 8765 --scan-dir E:\models --auto --moe-stream --device-cache-mb 3000 --cache-mb 21000
