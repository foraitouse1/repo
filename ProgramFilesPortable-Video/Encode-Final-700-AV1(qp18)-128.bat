@echo off
chcp 65001 >nul
setlocal DisableDelayedExpansion

:: ==============================================================================
:: CONFIGURATION
:: ==============================================================================

set "_Preset=Presets\Final-700-AV1(qp18)-128.json"

:: ==============================================================================
:: PORTABLE PATH RESOLUTION
:: ==============================================================================

set "_Root=%~dp0"
set "_Root=%_Root:~0,-1%"

set "_HBCliFolder=%_Root%\HandBrakeCLI"
set "_PresetFile=%_HBCliFolder%\%_Preset%"
set "_ProcessedFolder=%_Root%\Processed"

:: ==============================================================================
:: SOURCE FOLDER RESOLUTION
:: ==============================================================================

set "_SourceFolder=%~1"

if not defined _SourceFolder (
    echo.
    echo ERROR: No source folder provided.
    echo Drag a folder onto this BAT file.
    echo.
    pause
    exit /b 1
)

:: Remove surrounding quotes if present

set "_SourceFolder=%_SourceFolder:"=%"

if not exist "%_SourceFolder%\" (
    echo.
    echo ERROR: Source folder does not exist:
    echo "%_SourceFolder%"
    echo.
    pause
    exit /b 1
)

:: Resolve full source path and preserve dragged folder name

for %%D in ("%_SourceFolder%") do (
    set "_SourceFolder=%%~fD"
    set "_SourceFolderName=%%~nxD"
)

:: ==============================================================================
:: VALIDATION
:: ==============================================================================

if not exist "%_HBCliFolder%\HandBrakeCLI.exe" (
    echo.
    echo ERROR: HandBrakeCLI.exe not found:
    echo "%_HBCliFolder%"
    echo.
    pause
    exit /b 1
)

if not exist "%_PresetFile%" (
    echo.
    echo ERROR: Preset file not found:
    echo "%_PresetFile%"
    echo.
    pause
    exit /b 1
)

if not exist "%_ProcessedFolder%\" (
    mkdir "%_ProcessedFolder%"
)

:: ==============================================================================
:: PRESET NAME EXTRACTION
:: ==============================================================================

set "_PresetName="

for /f "usebackq delims=" %%P in (`powershell -NoProfile -Command "$j=Get-Content -Raw -LiteralPath $env:_PresetFile | ConvertFrom-Json; if ($j.PresetList -and $j.PresetList[0].PresetName) {$j.PresetList[0].PresetName} elseif ($j.PresetName) {$j.PresetName}"`) do (
    set "_PresetName=%%P"
)

if not defined _PresetName (
    echo.
    echo ERROR: Could not extract PresetName from JSON.
    echo.
    pause
    exit /b 1
)

:: ==============================================================================
:: DESTINATION ROOT
:: ==============================================================================

set "_DestFolder=%_ProcessedFolder%\%_PresetName%"
set "_DestSourceFolder=%_DestFolder%\%_SourceFolderName%"

if not exist "%_DestSourceFolder%\" (
    mkdir "%_DestSourceFolder%"
)

if not exist "%_DestSourceFolder%\" (
    echo.
    echo ERROR: Could not create destination folder:
    echo "%_DestSourceFolder%"
    echo.
    pause
    exit /b 1
)

:: ==============================================================================
:: INITIALIZE COUNTERS
:: ==============================================================================

set "_ProcessedCount=0"
set "_SkippedCount=0"
set "_ErrorCount=0"
set "_FoundAny=0"

:: ==============================================================================
:: DISPLAY CONFIGURATION
:: ==============================================================================

echo.
echo ============================================================
echo Source      : %_SourceFolder%
echo Preset      : %_PresetName%
echo Destination : %_DestSourceFolder%
echo ============================================================
echo.

:: ==============================================================================
:: RECURSIVE VIDEO ENUMERATION
:: ==============================================================================

for /r "%_SourceFolder%" %%F in (*.mp4 *.mkv *.avi *.mov *.wmv *.flv *.webm *.m4v) do (
    if exist "%%~fF" (
        set "_FoundAny=1"
        call :ProcessFile "%%~fF"
    )
)

:: ==============================================================================
:: COMPLETION SUMMARY
:: ==============================================================================

echo.
echo ============================================================
echo PROCESSING COMPLETE
echo ============================================================
echo Processed : %_ProcessedCount%
echo Skipped   : %_SkippedCount%
echo Errors    : %_ErrorCount%
echo ============================================================

if "%_FoundAny%"=="0" (
    echo.
    echo No matching video files found.
)

if not "%_ErrorCount%"=="0" (
    echo.
    echo Some files could not be processed.
    pause
    exit /b 1
)

echo.
pause
exit /b 0


:: ==============================================================================
:: PROCESS INDIVIDUAL VIDEO
:: ==============================================================================

:ProcessFile

set "_InFile=%~1"
set "_FileDir=%~dp1"
set "_RelativeDir="

:: Calculate relative directory using PowerShell 5.1

for /f "usebackq delims=" %%R in (`powershell -NoProfile -Command "$s=[IO.Path]::GetFullPath($env:_SourceFolder).TrimEnd('\')+'\'; $d=[IO.Path]::GetFullPath($env:_FileDir).TrimEnd('\'); if ($d.StartsWith($s,[StringComparison]::OrdinalIgnoreCase)) {$d.Substring($s.Length)}"`) do (
    set "_RelativeDir=%%R"
)

:: Include the original dragged folder name

if defined _RelativeDir (
    set "_OutDir=%_DestSourceFolder%\%_RelativeDir%"
) else (
    set "_OutDir=%_DestSourceFolder%"
)

:: Construct output filename

set "_OutFile=%_OutDir%\%~n1.mp4"

:: Skip existing output

if exist "%_OutFile%" (
    echo [SKIP] %~nx1
    set /a _SkippedCount+=1
    exit /b 0
)

:: Create destination directory

if not exist "%_OutDir%\" (
    mkdir "%_OutDir%" 2>nul
)

if not exist "%_OutDir%\" (
    echo [ERROR] Could not create directory:
    echo "%_OutDir%"
    set /a _ErrorCount+=1
    exit /b 1
)

:: Encode

echo [ENCODING] %~nx1

"%_HBCliFolder%\HandBrakeCLI.exe" ^
    --preset-import-file "%_PresetFile%" ^
    -Z "%_PresetName%" ^
    -i "%_InFile%" ^
    -o "%_OutFile%"

if errorlevel 1 (
    echo [ERROR] HandBrakeCLI failed: %~nx1
    set /a _ErrorCount+=1
    exit /b 1
)

set /a _ProcessedCount+=1

echo [DONE] %~nx1

exit /b 0
