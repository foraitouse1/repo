@echo off
setlocal DisableDelayedExpansion

REM ==========================================
REM CONFIGURATION
REM ==========================================

REM Destination folder (can be on another drive)
set "DESTINATION=C:\Peyman\Video"

REM ==========================================
REM FFmpeg location (same folder as this BAT)
REM ==========================================

set "FFMPEG=%~dp0ffmpeg.exe"

if not exist "%FFMPEG%" (
    echo ERROR: FFmpeg not found:
    echo "%FFMPEG%"
    pause
    exit /b 1
)

REM ==========================================
REM SOURCE FOLDER
REM ==========================================

if "%~1"=="" (
    echo Drag and drop a folder onto this BAT file.
    pause
    exit /b 1
)

set "FOLDER=%~1"

REM Create destination folder if necessary
if not exist "%DESTINATION%\" mkdir "%DESTINATION%"

if not exist "%DESTINATION%\" (
    echo ERROR: Cannot create destination folder.
    pause
    exit /b 1
)

REM ==========================================
REM CONVERSION
REM ==========================================

echo.
echo ==========================================
echo          VIDEO CONVERSION
echo ==========================================
echo.
echo Source:      "%FOLDER%"
echo Destination: "%DESTINATION%"
echo FFmpeg:      "%FFMPEG%"
echo.

set /a SUCCESS=0
set /a FAILED=0
set /a SKIPPED=0

REM Process supported video files
for %%F in ("%FOLDER%\*") do (
    if exist "%%~fF" (
        if not exist "%%~fF\" (
            if /I "%%~xF"==".mp4"  call :CONVERT "%%~fF"
            if /I "%%~xF"==".mkv"  call :CONVERT "%%~fF"
            if /I "%%~xF"==".avi"  call :CONVERT "%%~fF"
            if /I "%%~xF"==".mov"  call :CONVERT "%%~fF"
            if /I "%%~xF"==".m4v"  call :CONVERT "%%~fF"
            if /I "%%~xF"==".ts"   call :CONVERT "%%~fF"
            if /I "%%~xF"==".wmv"  call :CONVERT "%%~fF"
            if /I "%%~xF"==".webm" call :CONVERT "%%~fF"
        )
    )
)

echo.
echo ==========================================
echo             CONVERSION DONE
echo ==========================================
echo.
echo Successful: %SUCCESS%
echo Failed:     %FAILED%
echo Skipped:    %SKIPPED%
echo.
pause
exit /b


REM ==========================================
REM CONVERSION ROUTINE
REM ==========================================

:CONVERT

set "INPUT=%~1"
set "OUTPUT=%DESTINATION%\%~n1.Converted.mp4"

REM Skip if output already exists
if exist "%OUTPUT%" (
    echo SKIPPING: %~nx1 - output already exists
    set /a SKIPPED+=1
    exit /b
)

echo.
echo ------------------------------------------
echo Converting: %~nx1
echo ------------------------------------------

"%FFMPEG%" -y -init_hw_device vulkan -i "%INPUT%" -vf "libplacebo=apply_dolbyvision=true:tonemapping=bt.2390:colorspace=bt709:color_primaries=bt709:color_trc=bt709:range=tv:format=yuv420p" -c:v libx264 -crf 18 -c:a copy "%OUTPUT%"

if errorlevel 1 (
    echo FAILED: %~nx1
    set /a FAILED+=1
    if exist "%OUTPUT%" del "%OUTPUT%"
) else (
    echo SUCCESS: %~nx1
    set /a SUCCESS+=1
)

exit /b
