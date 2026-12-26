@echo off
setlocal
set XSDB=C:\AMDDesignTools\2025.2\Vitis\bin\xsdb.bat
set TCL=C:/Users/ACER/Downloads/HeThongNhung/DeTai84/scripts/program_arty35.tcl

echo === Programming Digilent Arty A7-35T (Topic 84 - dtree_ip) ===
call "%XSDB%" "%TCL%"
if errorlevel 1 (
    echo Programming FAILED with code %ERRORLEVEL%
    exit /b %ERRORLEVEL%
)
echo Programming SUCCEEDED!
exit /b 0
