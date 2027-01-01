@echo off
chcp 65001 >nul
setlocal DisableDelayedExpansion

:: ==============================================================================
:: CONFIGURATION
:: ==============================================================================

set "_Debug=0"
if "%_Debug%"=="1" echo [DEBUG] Script started. _Debug=%_Debug%

set "_Preset=Presets\Final-500-H265(qp18)-96.json"
if "%_Debug%"=="1" echo [DEBUG] Set _Preset=%_Preset%

:: ==============================================================================
:: PORTABLE PATH RESOLUTION
:: ==============================================================================

set "_Root=%~dp0"
if "%_Debug%"=="1" echo [DEBUG] Raw _Root="%_Root%"

set "_Root=%_Root:~0,-1%"
if "%_Debug%"=="1" echo [DEBUG] Trimmed _Root="%_Root%"

set "_HBCliFolder=%_Root%\HandBrakeCLI"
if "%_Debug%"=="1" echo [DEBUG] Set _HBCliFolder="%_HBCliFolder%"

set "_PresetFile=%_HBCliFolder%\%_Preset%"
if "%_Debug%"=="1" echo [DEBUG] Set _PresetFile="%_PresetFile%"

set "_ProcessedFolder=%_Root%\Processed"
if "%_Debug%"=="1" echo [DEBUG] Set _ProcessedFolder="%_ProcessedFolder%"

:: ==============================================================================
:: SOURCE FOLDER RESOLUTION
:: ==============================================================================

set "_SourceFolder=%~1"
if "%_Debug%"=="1" echo [DEBUG] Raw argument %%~1 -> _SourceFolder="%_SourceFolder%"

if "%_Debug%"=="1" echo [DEBUG] Checking if _SourceFolder is defined...
if not defined _SourceFolder (
    if "%_Debug%"=="1" echo [DEBUG] _SourceFolder is NOT defined. Exiting with code 1.
    echo.
    echo ERROR: No source folder provided.
    echo Drag a folder onto this BAT file.
    echo.
    pause
    exit /b 1
)
if "%_Debug%"=="1" echo [DEBUG] _SourceFolder is defined: "%_SourceFolder%"

:: Remove surrounding quotes if present

set "_SourceFolder=%_SourceFolder:"=%"
if "%_Debug%"=="1" echo [DEBUG] Stripped quotes from _SourceFolder="%_SourceFolder%"

if "%_Debug%"=="1" echo [DEBUG] Checking if source folder exists: "%_SourceFolder%\"
if not exist "%_SourceFolder%\" (
    if "%_Debug%"=="1" echo [DEBUG] Source folder does NOT exist. Exiting with code 1.
    echo.
    echo ERROR: Source folder does not exist:
    echo "%_SourceFolder%"
    echo.
    pause
    exit /b 1
)
if "%_Debug%"=="1" echo [DEBUG] Source folder exists.

:: Resolve full source path and preserve dragged folder name

if "%_Debug%"=="1" echo [DEBUG] Resolving full path and folder name for _SourceFolder...
for %%D in ("%_SourceFolder%") do (
    set "_SourceFolder=%%~fD"
    set "_SourceFolderName=%%~nxD"
)
if "%_Debug%"=="1" echo [DEBUG] Resolved _SourceFolder="%_SourceFolder%"
if "%_Debug%"=="1" echo [DEBUG] Resolved _SourceFolderName="%_SourceFolderName%"

:: ==============================================================================
:: VALIDATION
:: ==============================================================================

if "%_Debug%"=="1" echo [DEBUG] Checking for HandBrakeCLI.exe: "%_HBCliFolder%\HandBrakeCLI.exe"
if not exist "%_HBCliFolder%\HandBrakeCLI.exe" (
    if "%_Debug%"=="1" echo [DEBUG] HandBrakeCLI.exe NOT found. Exiting with code 1.
    echo.
    echo ERROR: HandBrakeCLI.exe not found:
    echo "%_HBCliFolder%"
    echo.
    pause
    exit /b 1
)
if "%_Debug%"=="1" echo [DEBUG] HandBrakeCLI.exe found.

if "%_Debug%"=="1" echo [DEBUG] Checking for preset file: "%_PresetFile%"
if not exist "%_PresetFile%" (
    if "%_Debug%"=="1" echo [DEBUG] Preset file NOT found. Exiting with code 1.
    echo.
    echo ERROR: Preset file not found:
    echo "%_PresetFile%"
    echo.
    pause
    exit /b 1
)
if "%_Debug%"=="1" echo [DEBUG] Preset file found.

if "%_Debug%"=="1" echo [DEBUG] Checking if _ProcessedFolder exists: "%_ProcessedFolder%\"
if not exist "%_ProcessedFolder%\" (
    if "%_Debug%"=="1" echo [DEBUG] Creating _ProcessedFolder: "%_ProcessedFolder%"
    mkdir "%_ProcessedFolder%"
)
if "%_Debug%"=="1" echo [DEBUG] _ProcessedFolder ready: "%_ProcessedFolder%"

:: ==============================================================================
:: PRESET NAME EXTRACTION
:: ==============================================================================

set "_PresetName="
if "%_Debug%"=="1" echo [DEBUG] Cleared _PresetName="%_PresetName%"

if "%_Debug%"=="1" echo [DEBUG] Running PowerShell to extract PresetName from "%_PresetFile%"
for /f "usebackq delims=" %%P in (`powershell -NoProfile -Command "$j=Get-Content -Raw -LiteralPath $env:_PresetFile | ConvertFrom-Json; if ($j.PresetList -and $j.PresetList[0].PresetName) {$j.PresetList[0].PresetName} elseif ($j.PresetName) {$j.PresetName}"`) do (
    set "_PresetName=%%P"
)
if "%_Debug%"=="1" echo [DEBUG] Extracted _PresetName="%_PresetName%"

if "%_Debug%"=="1" echo [DEBUG] Checking if _PresetName is defined...
if not defined _PresetName (
    if "%_Debug%"=="1" echo [DEBUG] _PresetName is NOT defined. Exiting with code 1.
    echo.
    echo ERROR: Could not extract PresetName from JSON.
    echo.
    pause
    exit /b 1
)
if "%_Debug%"=="1" echo [DEBUG] _PresetName is defined: "%_PresetName%"

:: ==============================================================================
:: DESTINATION ROOT
:: ==============================================================================

set "_DestFolder=%_ProcessedFolder%\%_PresetName%"
if "%_Debug%"=="1" echo [DEBUG] Set _DestFolder="%_DestFolder%"

set "_DestSourceFolder=%_DestFolder%\%_SourceFolderName%"
if "%_Debug%"=="1" echo [DEBUG] Set _DestSourceFolder="%_DestSourceFolder%"

if "%_Debug%"=="1" echo [DEBUG] Checking if _DestSourceFolder exists: "%_DestSourceFolder%\"
if not exist "%_DestSourceFolder%\" (
    if "%_Debug%"=="1" echo [DEBUG] Creating _DestSourceFolder: "%_DestSourceFolder%"
    mkdir "%_DestSourceFolder%"
)

if "%_Debug%"=="1" echo [DEBUG] Verifying _DestSourceFolder was created: "%_DestSourceFolder%\"
if not exist "%_DestSourceFolder%\" (
    if "%_Debug%"=="1" echo [DEBUG] Failed to create _DestSourceFolder. Exiting with code 1.
    echo.
    echo ERROR: Could not create destination folder:
    echo "%_DestSourceFolder%"
    echo.
    pause
    exit /b 1
)
if "%_Debug%"=="1" echo [DEBUG] _DestSourceFolder ready: "%_DestSourceFolder%"

:: ==============================================================================
:: INITIALIZE COUNTERS
:: ==============================================================================

set "_ProcessedCount=0"
if "%_Debug%"=="1" echo [DEBUG] Initialized _ProcessedCount=%_ProcessedCount%

set "_SkippedCount=0"
if "%_Debug%"=="1" echo [DEBUG] Initialized _SkippedCount=%_SkippedCount%

set "_ErrorCount=0"
if "%_Debug%"=="1" echo [DEBUG] Initialized _ErrorCount=%_ErrorCount%

set "_FoundAny=0"
if "%_Debug%"=="1" echo [DEBUG] Initialized _FoundAny=%_FoundAny%

:: ==============================================================================
:: DISPLAY CONFIGURATION
:: ==============================================================================

if "%_Debug%"=="1" echo [DEBUG] Displaying configuration banner.
echo.
echo ============================================================
echo Source      : "%_SourceFolder%"
echo Preset      : "%_PresetName%"
echo Destination : "%_DestSourceFolder%"
echo ============================================================
echo.

:: ==============================================================================
:: RECURSIVE VIDEO ENUMERATION
:: ==============================================================================

if "%_Debug%"=="1" echo [DEBUG] Starting recursive scan in "%_SourceFolder%"
for /r "%_SourceFolder%" %%F in (*.mp4 *.mkv *.avi *.mov *.wmv *.flv *.webm *.m4v) do (
    if "%_Debug%"=="1" echo [DEBUG] Enumerated candidate: "%%~fF"
    if exist "%%~fF" (
        set "_FoundAny=1"
        if "%_Debug%"=="1" echo [DEBUG] File exists. Set _FoundAny=1. Calling :ProcessFile "%%~fF"
        call :ProcessFile "%%~fF"
    )
)
if "%_Debug%"=="1" echo [DEBUG] Finished recursive scan. _FoundAny=%_FoundAny% _ProcessedCount=%_ProcessedCount% _SkippedCount=%_SkippedCount% _ErrorCount=%_ErrorCount%

:: ==============================================================================
:: COMPLETION SUMMARY
:: ==============================================================================

if "%_Debug%"=="1" echo [DEBUG] Displaying completion summary.
echo.
echo ============================================================
echo PROCESSING COMPLETE
echo ============================================================
echo Processed : %_ProcessedCount%
echo Skipped   : %_SkippedCount%
echo Errors    : %_ErrorCount%
echo ============================================================

if "%_Debug%"=="1" echo [DEBUG] Checking _FoundAny=%_FoundAny%
if "%_FoundAny%"=="0" (
    if "%_Debug%"=="1" echo [DEBUG] No video files were found.
    echo.
    echo No matching video files found.
)

if "%_Debug%"=="1" echo [DEBUG] Checking _ErrorCount=%_ErrorCount%
if not "%_ErrorCount%"=="0" (
    if "%_Debug%"=="1" echo [DEBUG] Errors occurred. Exiting with code 1.
    echo.
    echo Some files could not be processed.
    pause
    exit /b 1
)

if "%_Debug%"=="1" echo [DEBUG] Completed with no errors. Exiting with code 0.
echo.
pause
exit /b 0


:: ==============================================================================
:: PROCESS INDIVIDUAL VIDEO
:: ==============================================================================

:ProcessFile

if "%_Debug%"=="1" echo [DEBUG] --- Entered :ProcessFile ---
set "_InFile=%~1"
if "%_Debug%"=="1" echo [DEBUG] Set _InFile="%_InFile%"

set "_FileDir=%~dp1"
if "%_Debug%"=="1" echo [DEBUG] Set _FileDir="%_FileDir%"

set "_RelativeDir="
if "%_Debug%"=="1" echo [DEBUG] Cleared _RelativeDir="%_RelativeDir%"

:: Calculate relative directory using PowerShell 5.1

if "%_Debug%"=="1" echo [DEBUG] Running PowerShell to calculate _RelativeDir...
for /f "usebackq delims=" %%R in (`powershell -NoProfile -Command "$s=[IO.Path]::GetFullPath($env:_SourceFolder).TrimEnd('\')+'\'; $d=[IO.Path]::GetFullPath($env:_FileDir).TrimEnd('\'); if ($d.StartsWith($s,[StringComparison]::OrdinalIgnoreCase)) {$d.Substring($s.Length)}"`) do (
    set "_RelativeDir=%%R"
)
if "%_Debug%"=="1" echo [DEBUG] Calculated _RelativeDir="%_RelativeDir%"

:: Include the original dragged folder name

if "%_Debug%"=="1" echo [DEBUG] Determining _OutDir from _DestSourceFolder and _RelativeDir...
if defined _RelativeDir (
    set "_OutDir=%_DestSourceFolder%\%_RelativeDir%"
) else (
    set "_OutDir=%_DestSourceFolder%"
)
if "%_Debug%"=="1" echo [DEBUG] Set _OutDir="%_OutDir%"

:: Construct output filename

set "_OutFile=%_OutDir%\%~n1.mp4"
if "%_Debug%"=="1" echo [DEBUG] Set _OutFile="%_OutFile%"

:: Skip existing output

if "%_Debug%"=="1" echo [DEBUG] Checking if output already exists: "%_OutFile%"
if exist "%_OutFile%" goto :PF_Skip
if "%_Debug%"=="1" echo [DEBUG] Output does not exist yet.

:: Create destination directory

if "%_Debug%"=="1" echo [DEBUG] Checking if _OutDir exists: "%_OutDir%\"
if not exist "%_OutDir%\" (
    if "%_Debug%"=="1" echo [DEBUG] Creating _OutDir: "%_OutDir%"
    mkdir "%_OutDir%" 2>nul
)

if "%_Debug%"=="1" echo [DEBUG] Verifying _OutDir exists: "%_OutDir%\"
if not exist "%_OutDir%\" goto :PF_DirError
if "%_Debug%"=="1" echo [DEBUG] _OutDir ready: "%_OutDir%"

:: Encode

echo [ENCODING] "%~nx1"
if "%_Debug%"=="1" echo [DEBUG] Executing: "%_HBCliFolder%\HandBrakeCLI.exe" --preset-import-file "%_PresetFile%" -Z "%_PresetName%" -i "%_InFile%" -o "%_OutFile%"

"%_HBCliFolder%\HandBrakeCLI.exe" ^
    --preset-import-file "%_PresetFile%" ^
    -Z "%_PresetName%" ^
    -i "%_InFile%" ^
    -o "%_OutFile%"

set "_LastError=%ERRORLEVEL%"
if "%_Debug%"=="1" echo [DEBUG] HandBrakeCLI exited with _LastError=%_LastError%

if not "%_LastError%"=="0" goto :PF_EncodeError

set /a _ProcessedCount+=1
if "%_Debug%"=="1" echo [DEBUG] Encode succeeded. Incremented _ProcessedCount=%_ProcessedCount%

echo [DONE] "%~nx1"
if "%_Debug%"=="1" echo [DEBUG] --- Exiting :ProcessFile with code 0 ---
exit /b 0

:PF_Skip
echo [SKIP] "%~nx1"
set /a _SkippedCount+=1
if "%_Debug%"=="1" echo [DEBUG] Output exists. Incremented _SkippedCount=%_SkippedCount%. Returning 0.
exit /b 0

:PF_DirError
echo [ERROR] Could not create directory:
echo "%_OutDir%"
set /a _ErrorCount+=1
if "%_Debug%"=="1" echo [DEBUG] Failed to create _OutDir. Incremented _ErrorCount=%_ErrorCount%. Returning 1.
exit /b 1

:PF_EncodeError
echo [ERROR] HandBrakeCLI failed: "%~nx1"
set /a _ErrorCount+=1
if "%_Debug%"=="1" echo [DEBUG] Encode failed. Incremented _ErrorCount=%_ErrorCount%. Returning 1.
exit /b 1
