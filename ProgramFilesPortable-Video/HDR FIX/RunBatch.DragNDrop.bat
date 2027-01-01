@echo off
chcp 65001 >nul
setlocal DisableDelayedExpansion

REM ==========================================
REM PORTABLE PATH RESOLUTION
REM ==========================================

for %%R in ("%~dp0..") do set "_Root=%%~fR"

REM ==========================================
REM FFmpeg location (ProgramFilesPortable-Video\FFmpeg\bin)
REM ==========================================

set "FFMPEG=%_Root%\FFmpeg\bin\ffmpeg.exe"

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
set "FOLDER=%FOLDER:"=%"

if not exist "%FOLDER%\" (
    echo ERROR: Source folder does not exist:
    echo "%FOLDER%"
    pause
    exit /b 1
)

for %%D in ("%FOLDER%") do (
    set "FOLDER=%%~fD"
    set "_SourceFolderName=%%~nxD"
)

REM ==========================================
REM CONFIGURATION
REM ==========================================

REM Destination folder (relative to ProgramFilesPortable-Video)
set "DESTINATION=%_Root%\Processed\HDR FIX\%_SourceFolderName%"

REM Create destination folder if necessary
if not exist "%DESTINATION%\" mkdir "%DESTINATION%"

if not exist "%DESTINATION%\" (
    echo ERROR: Cannot create destination folder:
    echo "%DESTINATION%"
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
if exist "%OUTPUT%" goto :CV_Skip

echo.
echo ------------------------------------------
echo Converting: "%~nx1"
echo ------------------------------------------

"%FFMPEG%" -y -init_hw_device vulkan -i "%INPUT%" -vf "libplacebo=apply_dolbyvision=true:tonemapping=bt.2390:colorspace=bt709:color_primaries=bt709:color_trc=bt709:range=tv:format=yuv420p" -c:v libx264 -crf 18 -c:a copy "%OUTPUT%"

set "_LastError=%ERRORLEVEL%"
if not "%_LastError%"=="0" goto :CV_Fail

echo SUCCESS: "%~nx1"
set /a SUCCESS+=1
exit /b 0

:CV_Skip
echo SKIPPING: "%~nx1" - output already exists
set /a SKIPPED+=1
exit /b 0

:CV_Fail
echo FAILED: "%~nx1"
set /a FAILED+=1
if exist "%OUTPUT%" del "%OUTPUT%"
exit /b 1
