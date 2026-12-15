@echo off
setlocal EnableExtensions
title Safe System Cleanup - Strata Staff Global
color 0A

:: ============================================================
::  SAFE SYSTEM CLEANUP
::  Removes ONLY temporary / cache / log files that Windows
::  rebuilds by itself.
::  It NEVER touches: Documents, Desktop, Downloads, Pictures,
::  Videos, Music, browser data, emails, or any work files.
:: ============================================================

:: ---- Must run as Administrator
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo.
    echo  [!] Please right-click this file and choose "Run as administrator".
    echo.
    pause
    exit /b 1
)

set "LOG=%USERPROFILE%\Desktop\Cleanup-Log_%COMPUTERNAME%.txt"
set "TMPOUT=%TEMP%\cleanup_step.txt"
set "RESFILE=%TEMP%\cleanup_results.txt"

:: ---- Measure available disk space BEFORE cleanup
call :getfree FREE_BEFORE

cls
echo ============================================================
echo   SAFE SYSTEM CLEANUP
echo ============================================================
echo.
echo   AVAILABLE DISK SPACE RIGHT NOW (drive %SystemDrive%):
call :showfree "%FREE_BEFORE%"
echo.
echo   WHAT THIS TOOL WILL CLEAN (temporary files only):
echo.
echo    1. User Temp folder       : %TEMP%
echo    2. Windows Temp folder    : %SystemRoot%\Temp
echo    3. Prefetch folder        : %SystemRoot%\Prefetch
echo    4. Windows Update cache   : %SystemRoot%\SoftwareDistribution\Download
echo    5. Delivery Optimization  : update-sharing cache
echo    6. Crash dumps and error reports
echo    7. Thumbnail cache        : %LOCALAPPDATA%\Microsoft\Windows\Explorer
echo    8. Internet cache         : %LOCALAPPDATA%\Microsoft\Windows\INetCache
echo    9. Old Windows logs       : %SystemRoot%\Logs\CBS
echo   10. Windows component store: old update leftovers, official DISM
echo   11. DNS cache (flushdns)   : memory only, no files
echo   12. Recycle Bin            : emptied, items you already deleted
echo.
echo   WHAT THIS TOOL WILL NEVER TOUCH:
echo   Documents, Desktop, Downloads, Pictures, Videos, Music,
echo   browser bookmarks/passwords, emails, and any personal
echo   or company work files.
echo.
echo   NOTES:
echo   - Each step shows when it is finished and how much it freed.
echo   - A summary table of all steps is shown at the end.
echo   - Files in use by Windows are skipped automatically.
echo   - Windows Update services are stopped briefly, then restarted.
echo   - Step 10 can take 5 to 10 minutes. Please do not close the window.
echo   - A full report will be saved to your Desktop:
echo     %LOG%
echo.
echo ============================================================
set /p "GO=  Continue with the cleanup? (Y/N): "
if /i not "%GO%"=="Y" (
    echo.
    echo   Cancelled. Nothing was deleted.
    pause
    exit /b 0
)

:: ---- Start log and results file
if exist "%RESFILE%" del /q "%RESFILE%" >nul 2>&1
> "%LOG%" echo SAFE SYSTEM CLEANUP REPORT
>> "%LOG%" echo Computer : %COMPUTERNAME%
>> "%LOG%" echo User     : %USERNAME%
>> "%LOG%" echo Date/Time: %DATE% %TIME%
>> "%LOG%" echo ------------------------------------------------------------
>> "%LOG%" echo Available disk space BEFORE cleanup (drive %SystemDrive%):
call :showfree "%FREE_BEFORE%" >> "%LOG%"
>> "%LOG%" echo ------------------------------------------------------------

echo.
call :clean "1. User Temp folder" "%TEMP%"
call :clean "2. Windows Temp folder" "%SystemRoot%\Temp"
call :clean "3. Prefetch folder" "%SystemRoot%\Prefetch"

:: ---- 4. Windows Update download cache
call :svcstop wuauserv
call :svcstop bits
call :clean "4. Windows Update cache" "%SystemRoot%\SoftwareDistribution\Download"
call :svcstart bits
call :svcstart wuauserv

:: ---- 5. Delivery Optimization cache
call :svcstop dosvc
call :clean "5. Delivery Optimization cache" "%SystemRoot%\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache"
call :svcstart dosvc

:: ---- 6. Crash dumps and error reports (several folders, one step)
call :clean "6. Crash dumps and error reports" "%SystemRoot%\Minidump;%SystemRoot%\MEMORY.DMP;%ProgramData%\Microsoft\Windows\WER\ReportArchive;%ProgramData%\Microsoft\Windows\WER\ReportQueue;%LOCALAPPDATA%\CrashDumps"

:: ---- 7. Thumbnail cache (thumbcache files only)
call :clean "7. Thumbnail cache" "%LOCALAPPDATA%\Microsoft\Windows\Explorer" "thumbcache_*.db"

:: ---- 8. Internet cache
call :clean "8. Internet cache" "%LOCALAPPDATA%\Microsoft\Windows\INetCache"

:: ---- 9. Old Windows logs
call :clean "9. Old Windows logs" "%SystemRoot%\Logs\CBS"

:: ---- 10. Component store cleanup (official Windows tool)
echo.
echo [10. Windows component store]
echo   Location : %SystemRoot%\WinSxS, cleaned by the official DISM tool
echo   Status   : Running, this may take 5 to 10 minutes, please wait...
>> "%LOG%" echo [10. Windows component store]
>> "%LOG%" echo   Location : %SystemRoot%\WinSxS, cleaned by the official DISM tool
call :getfree D_BEFORE
set "DSTAT=Done"
dism /online /cleanup-image /startcomponentcleanup >nul 2>&1
if errorlevel 1 set "DSTAT=Skipped"
call :getfree D_AFTER
call :dismres

:: ---- 11. DNS flush
echo.
echo [11. DNS cache]
echo   Location : Computer memory, no files deleted
>> "%LOG%" echo [11. DNS cache]
>> "%LOG%" echo   Location : Computer memory, no files deleted
ipconfig /flushdns >nul 2>&1
if %errorlevel%==0 (set "DNSST=Done") else (set "DNSST=Failed")
echo   Status   : %DNSST%
echo   FINISHED - Nothing to free, memory only.
>> "%LOG%" echo   Status   : %DNSST%
>> "%LOG%" echo   FINISHED - Nothing to free, memory only.
>> "%RESFILE%" echo 11. DNS cache^|%DNSST%^|-1

:: ---- 12. Recycle Bin
echo.
echo [12. Recycle Bin]
>> "%LOG%" echo [12. Recycle Bin]
call :recycle

>> "%LOG%" echo ------------------------------------------------------------

:: ---- Measure available disk space AFTER cleanup
call :getfree FREE_AFTER
echo.
echo ============================================================
echo   SUMMARY OF ALL STEPS
echo ============================================================
call :summary
type "%TMPOUT%"
>> "%LOG%" echo SUMMARY OF ALL STEPS
type "%TMPOUT%" >> "%LOG%"
>> "%LOG%" echo ------------------------------------------------------------
>> "%LOG%" echo Only temporary files were removed. No personal data was deleted.

echo.
echo ============================================================
echo   DONE. Only temporary files were removed.
echo   No personal or work files were deleted.
echo   Report saved to: %LOG%
echo ============================================================
echo.
pause
exit /b 0


:: ------------------------------------------------------------
::  Subroutine: clean one or more locations as ONE step
::  Args: label, path or paths separated by semicolons,
::        optional file filter such as thumbcache_*.db
:: ------------------------------------------------------------
:clean
set "LABEL=%~1"
set "TARGET=%~2"
set "FILTER=%~3"
echo.
echo [%LABEL%]
echo   Location : %TARGET%
echo   Status   : Cleaning...
>> "%LOG%" echo [%LABEL%]
>> "%LOG%" echo   Location : %TARGET%
powershell -NoProfile -Command "function U($b){ if($b -ge 1GB){'{0:N2} GB' -f ($b/1GB)}else{'{0:N2} MB' -f ($b/1MB)} }; $flt=$env:FILTER; $tf=0;$td=0;$ts=0;$tb=[double]0;$any=$false; foreach($p in ($env:TARGET -split ';')){ if(-not (Test-Path -LiteralPath $p)){continue}; $any=$true; if($flt){$g={Get-ChildItem -LiteralPath $p -Force -File -Filter $flt -ErrorAction SilentlyContinue}}else{$g={Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue}}; $a=@(& $g); $n1=$a.Count; $b1=[double]($a | Measure-Object Length -Sum).Sum; if($flt){$a | Remove-Item -Force -ErrorAction SilentlyContinue}else{Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue}; $r=@(& $g); $n2=$r.Count; $b2=[double]($r | Measure-Object Length -Sum).Sum; $tf+=$n1; $td+=($n1-$n2); $ts+=$n2; $tb+=($b1-$b2) }; if(-not $any){ $st='Not found'; '  Status   : Not found, nothing to clean.' } else { $st='Done'; ('  Found    : {0} temp file(s)' -f $tf); ('  Deleted  : {0} file(s)' -f $td); ('  Skipped  : {0} file(s), in use by Windows, left untouched' -f $ts); '  Status   : Done' }; ('  FINISHED - Freed this step: {0}' -f (U $tb)); Add-Content -LiteralPath $env:RESFILE ('{0}|{1}|{2}' -f $env:LABEL,$st,$tb)" > "%TMPOUT%"
type "%TMPOUT%"
type "%TMPOUT%" >> "%LOG%"
exit /b 0


:: ------------------------------------------------------------
::  Subroutine: result line for the DISM step (measured by free space)
:: ------------------------------------------------------------
:dismres
powershell -NoProfile -Command "function U($b){ if($b -ge 1GB){'{0:N2} GB' -f ($b/1GB)}else{'{0:N2} MB' -f ($b/1MB)} }; $d=[math]::Max(0,[double]$env:D_AFTER-[double]$env:D_BEFORE); if($env:DSTAT -ne 'Done'){$d=0}; Add-Content -LiteralPath $env:RESFILE ('10. Windows component store|{0}|{1}' -f $env:DSTAT,$d); ('  Status   : {0}' -f $env:DSTAT); ('  FINISHED - Freed this step: {0}' -f (U $d))" > "%TMPOUT%"
type "%TMPOUT%"
type "%TMPOUT%" >> "%LOG%"
exit /b 0


:: ------------------------------------------------------------
::  Subroutine: measure and empty the Recycle Bin
:: ------------------------------------------------------------
:recycle
powershell -NoProfile -Command "function U($b){ if($b -ge 1GB){'{0:N2} GB' -f ($b/1GB)}else{'{0:N2} MB' -f ($b/1MB)} }; $b=[double]0; foreach($d in [System.IO.DriveInfo]::GetDrives()){ if($d.DriveType -eq 'Fixed' -and $d.IsReady){ $rb=Join-Path $d.RootDirectory.FullName '$Recycle.Bin'; if(Test-Path -LiteralPath $rb){ $b+=[double](Get-ChildItem -LiteralPath $rb -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum } } }; $n=@((New-Object -ComObject Shell.Application).NameSpace(0xA).Items()).Count; Clear-RecycleBin -Force -ErrorAction SilentlyContinue; Add-Content -LiteralPath $env:RESFILE ('12. Recycle Bin|Done|{0}' -f $b); '  Location : Recycle Bin, all drives'; ('  Emptied  : {0} item(s)' -f $n); '  Status   : Done'; ('  FINISHED - Freed this step: {0}' -f (U $b))" > "%TMPOUT%"
type "%TMPOUT%"
type "%TMPOUT%" >> "%LOG%"
exit /b 0


:: ------------------------------------------------------------
::  Subroutines: stop a service, then restart it only if it
::  was running before (leaves the PC exactly as it was found)
:: ------------------------------------------------------------
:svcstop
set "WAS_%~1="
sc query "%~1" | find "RUNNING" >nul && set "WAS_%~1=1"
net stop "%~1" >nul 2>&1
exit /b 0

:svcstart
if defined WAS_%~1 net start "%~1" >nul 2>&1
exit /b 0


:: ------------------------------------------------------------
::  Subroutine: read free bytes of the system drive into a variable
:: ------------------------------------------------------------
:getfree
powershell -NoProfile -Command "[System.IO.DriveInfo]::new($env:SystemDrive).AvailableFreeSpace" > "%TMPOUT%"
set /p "%~1=" < "%TMPOUT%"
exit /b 0


:: ------------------------------------------------------------
::  Subroutine: print one value as KB | MB | GB
:: ------------------------------------------------------------
:showfree
set "BYTES=%~1"
powershell -NoProfile -Command "$b=[double]$env:BYTES; '   Available : {0:N0} KB  |  {1:N2} MB  |  {2:N2} GB' -f ($b/1KB),($b/1MB),($b/1GB)"
exit /b 0


:: ------------------------------------------------------------
::  Subroutine: summary table of all steps + before/after space
:: ------------------------------------------------------------
:summary
powershell -NoProfile -Command "function U($b){ if($b -ge 1GB){'{0:N2} GB' -f ($b/1GB)}else{'{0:N2} MB' -f ($b/1MB)} }; function K($x){ '{0,14:N0} KB  |  {1,10:N2} MB  |  {2,8:N2} GB' -f ($x/1KB),($x/1MB),($x/1GB) }; $line='  ' + ('-' * 62); ('  {0,-38} {1,-10} {2,12}' -f 'STEP','STATUS','FREED'); $line; $tot=[double]0; if(Test-Path -LiteralPath $env:RESFILE){ foreach($r in (Get-Content -LiteralPath $env:RESFILE)){ $c=$r -split '\|'; $b=[double]$c[2]; if($b -lt 0){$f='memory only'}else{$f=U $b; $tot+=$b}; ('  {0,-38} {1,-10} {2,12}' -f $c[0],$c[1],$f) } }; $line; ('  {0,-38} {1,-10} {2,12}' -f 'TOTAL FREED (all steps)','',(U $tot)); ''; '  DISK SPACE (drive ' + $env:SystemDrive + ')'; $b=[double]$env:FREE_BEFORE; $a=[double]$env:FREE_AFTER; $d=[math]::Max(0,$a-$b); ('  BEFORE cleanup : {0}' -f (K $b)); ('  AFTER cleanup  : {0}' -f (K $a)); ('  SPACE FREED    : {0}' -f (K $d))" > "%TMPOUT%"
exit /b 0
