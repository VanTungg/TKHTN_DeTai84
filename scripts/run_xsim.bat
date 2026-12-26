@echo off
setlocal
set VIVADO_BIN=C:\AMDDesignTools\2025.2\Vivado\bin
set ROOT_DIR=C:\Users\ACER\Downloads\HeThongNhung\DeTai84

cd /d "%ROOT_DIR%\sim" || exit /b 1

echo === [1/2] Compiling and simulating tb_dtree_core ===
call "%VIVADO_BIN%\xvlog.bat" ^
    "%ROOT_DIR%\ip_repo\dtree_ip_1_0\hdl\dtree_core.v" ^
    "%ROOT_DIR%\sim\tb_dtree_core.v" || exit /b 1

call "%VIVADO_BIN%\xelab.bat" -debug typical tb_dtree_core -s sim_core || exit /b 1
call "%VIVADO_BIN%\xsim.bat" sim_core -R || exit /b 1

echo.
echo === [2/2] Compiling and simulating tb_dtree_axi_ip ===
call "%VIVADO_BIN%\xvlog.bat" ^
    "%ROOT_DIR%\ip_repo\dtree_ip_1_0\hdl\dtree_core.v" ^
    "%ROOT_DIR%\ip_repo\dtree_ip_1_0\hdl\dtree_axi_lite.v" ^
    "%ROOT_DIR%\ip_repo\dtree_ip_1_0\hdl\dtree_ip.v" ^
    "%ROOT_DIR%\sim\tb_dtree_axi_ip.v" || exit /b 1

call "%VIVADO_BIN%\xelab.bat" -debug typical tb_dtree_axi_ip -s sim_axi || exit /b 1
call "%VIVADO_BIN%\xsim.bat" sim_axi -R || exit /b 1

echo.
echo === XSIM VERIFICATION FINISHED ===
exit /b 0
