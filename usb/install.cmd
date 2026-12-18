@echo off
rem ASUS NovaGo TP370QL: unattended Windows install from this USB stick.
rem Started automatically at boot (X:\novago-start.cmd), or by hand: <stick>:\novago\install.cmd
rem   1. partition disk 0 (GPT: EFI 260 MB, MSR 16 MB, Windows rest)
rem   2. apply sources\install.esd (Win10 Pro) with /Verify, then add \novago\drivers with DISM
rem   3. write boot files WITHOUT firmware NVRAM (bcdboot hangs -> watchdog BSOD here)
rem   4. clean shutdown (so everything is flushed to disk)
setlocal
set ND=%~dp0
set USB=%~d0
set IMG=%USB%\sources\install.esd
if not exist %IMG% (echo %IMG% not found & exit /b 1)

cls
echo ================================================================
echo   ASUS NovaGo TP370QL - Windows 10 Pro install
echo ================================================================
echo list disk> X:\dp-list.txt
diskpart /s X:\dp-list.txt | find "Disk"
rem Sanity check: disk 0 must not be a USB drive and must be >= 50 GB (internal is 64-256 GB).
rem (The Setup WinPE has no findstr/timeout, only find.)
(echo select disk 0& echo detail disk) > X:\dp-chk.txt
diskpart /s X:\dp-chk.txt | find "Type" | find "USB" >nul && (echo Disk 0 is a USB drive, not the internal one - aborting, nothing was changed. & exit /b 1)
set D0SIZE=
set D0UNIT=
for /f "tokens=4,5" %%a in ('diskpart /s X:\dp-list.txt ^| find "Disk 0 "') do (set D0SIZE=%%a& set D0UNIT=%%b)
echo Disk 0: %D0SIZE% %D0UNIT% (internal)
if /i not "%D0UNIT%"=="GB" (echo Disk 0 is not 50-999 GB - aborting, nothing was changed. & exit /b 1)
if %D0SIZE% LSS 50 (echo Disk 0 is smaller than 50 GB - aborting, nothing was changed. & exit /b 1)

echo.
echo === [1/4] Partitioning disk 0
(
echo select disk 0
echo online disk noerr
echo attributes disk clear readonly noerr
echo clean
echo convert gpt
echo create partition efi size=260
echo format quick fs=fat32 label=System
echo assign letter=S
echo create partition msr size=16
echo create partition primary
echo format quick fs=ntfs label=Windows
echo assign letter=W
) > X:\dp.txt
diskpart /s X:\dp.txt >X:\dp.log || (type X:\dp.log & echo diskpart failed & exit /b 1)
if not exist W:\ (type X:\dp.log & echo W: missing after diskpart & exit /b 1)

echo.
echo === [2/4] Applying Windows (15-30 min over USB 2.0, progress may pause)
dism /Apply-Image /ImageFile:%IMG% /Index:1 /ApplyDir:W:\ /Verify || (echo DISM failed & exit /b 1)

echo.
echo === [2b/4] Adding NovaGo drivers to the installed Windows
if exist %ND%drivers (
  dism /Image:W:\ /Add-Driver /Driver:%ND%drivers /Recurse >X:\adddriver.log || (type X:\adddriver.log & echo Adding drivers failed & exit /b 1)
  find /c "successfully installed" X:\adddriver.log
) else (echo no %ND%drivers folder - skipping)

echo.
echo === [3/4] Writing boot files (no firmware access)
call %ND%fixboot.cmd >X:\fixboot.log 2>&1
if errorlevel 1 (type X:\fixboot.log & echo fixboot failed & exit /b 1)
if not exist S:\EFI\Boot\bootaa64.efi (type X:\fixboot.log & echo bootaa64.efi missing & exit /b 1)
if not exist S:\EFI\Microsoft\Boot\BCD (type X:\fixboot.log & echo BCD missing & exit /b 1)
echo boot files OK

echo.
echo === [4/4] Done.  Shutting down now.
echo     When it is off: REMOVE THE USB STICK, then power on.
echo     First boot shows "Getting devices ready", then the Windows setup screens.
wpeutil shutdown
