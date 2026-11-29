@echo off
rem BigMoeOnEdge gpt-oss-120b 命令行交互脚本 (W7800 HIP)
set "ROC=E:\PolyStrata\.rocm-win\Lib\site-packages\_rocm_sdk_devel"
set "PATH=%ROC%\bin;%PATH%"
set "ROCM_PATH=%ROC%"
cd /d E:\BigMoeOnEdge\build-ninja\bin
bmoe-cli.exe -m E:\models\gpt-oss-120b\gpt-oss-120b-Q4_K_M-00001-of-00002.gguf --auto --moe-stream --device-cache-mb 3000 --cache-mb 21000 --chatml
