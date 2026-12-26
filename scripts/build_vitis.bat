@echo off
setlocal
set VITIS=C:\AMDDesignTools\2025.2\Vitis\bin\vitis.bat
set SCRIPT=C:/Users/ACER/Downloads/HeThongNhung/DeTai84/scripts/build_vitis.py

echo === Building Vitis 2025.2 Platform and dtree_app.elf ===
call "%VITIS%" -s "%SCRIPT%"
if errorlevel 1 (
    echo Vitis build FAILED with code %ERRORLEVEL%
    exit /b %ERRORLEVEL%
)
echo Vitis build SUCCEEDED!
exit /b 0
