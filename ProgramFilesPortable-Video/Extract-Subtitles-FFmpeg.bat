
@echo off
chcp 65001 >nul
setlocal DisableDelayedExpansion

:: ==============================================================================
:: PORTABLE CONFIGURATION
:: ==============================================================================

set "_Root=%~dp0"

set "_FFmpeg=%_Root%FFmpeg\bin\ffmpeg.exe"
set "_FFprobe=%_Root%FFmpeg\bin\ffprobe.exe"

set "_ProcessedFolder=%_Root%Processed\[cc]"

:: ==============================================================================
:: SOURCE FOLDER RESOLUTION
:: ==============================================================================

if "%~1"=="" (
    echo.
    echo ERROR: No source folder provided.
    echo Drag a folder onto this BAT file.
    echo.
    pause
    exit /b 1
)

set "_SourceFolder=%~f1"

if not exist "%_SourceFolder%\" (
    echo.
    echo ERROR: Source folder does not exist:
    echo "%_SourceFolder%"
    echo.
    pause
    exit /b 1
)

for %%D in ("%_SourceFolder%") do set "_SourceFolderName=%%~nxD"

:: ==============================================================================
:: VALIDATE FFMPEG
:: ==============================================================================

if not exist "%_FFmpeg%" (
    echo.
    echo ERROR: ffmpeg.exe not found:
    echo "%_FFmpeg%"
    echo.
    pause
    exit /b 1
)

if not exist "%_FFprobe%" (
    echo.
    echo ERROR: ffprobe.exe not found:
    echo "%_FFprobe%"
    echo.
    pause
    exit /b 1
)

:: ==============================================================================
:: DESTINATION
:: ==============================================================================

set "_DestSourceFolder=%_ProcessedFolder%\%_SourceFolderName%"

if not exist "%_DestSourceFolder%\" mkdir "%_DestSourceFolder%"

if not exist "%_DestSourceFolder%\" (
    echo.
    echo ERROR: Could not create destination:
    echo "%_DestSourceFolder%"
    echo.
    pause
    exit /b 1
)

:: ==============================================================================
:: EXTRACT EMBEDDED POWERSHELL SCRIPT
:: ==============================================================================

set "_PsScript=%TEMP%\Extract-Subtitles-%RANDOM%-%RANDOM%.ps1"
set "_PayloadLine="

for /f "tokens=1 delims=:" %%L in ('findstr /n /c:"### POWERSHELL PAYLOAD ###" "%~f0"') do (
    set "_PayloadLine=%%L"
)

if not defined _PayloadLine (
    echo.
    echo ERROR: Embedded PowerShell script marker not found.
    echo.
    pause
    exit /b 1
)

more +%_PayloadLine% "%~f0" > "%_PsScript%"

if not exist "%_PsScript%" (
    echo.
    echo ERROR: Could not create temporary PowerShell script.
    echo.
    pause
    exit /b 1
)

for %%A in ("%_PsScript%") do (
    if %%~zA EQU 0 (
        echo.
        echo ERROR: Temporary PowerShell script is empty.
        echo.
        del "%_PsScript%" >nul 2>&1
        pause
        exit /b 1
    )
)

:: ==============================================================================
:: DISPLAY CONFIGURATION
:: ==============================================================================

echo.
echo ============================================================
echo CLOSED CAPTION / SUBTITLE EXTRACTION
echo ============================================================
echo Source      : "%_SourceFolder%"
echo Destination : "%_DestSourceFolder%"
echo ============================================================
echo.

:: ==============================================================================
:: EXECUTE POWERSHELL
:: ==============================================================================

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%_PsScript%"

set "_ExitCode=%ERRORLEVEL%"

:: ==============================================================================
:: CLEANUP
:: ==============================================================================

del "%_PsScript%" >nul 2>&1

echo.
if not "%_ExitCode%"=="0" (
    echo Some files could not be processed.
) else (
    echo Extraction completed successfully.
)

echo.
pause
exit /b %_ExitCode%


### POWERSHELL PAYLOAD ###

$ErrorActionPreference = 'Stop'

$src  = $env:_SourceFolder
$dest = $env:_DestSourceFolder
$ffm  = $env:_FFmpeg
$ffp  = $env:_FFprobe

$processed = 0
$skipped = 0
$errors = 0
$unsupported = 0
$noSubs = 0

$extensions = @(
    '.mp4','.mkv','.avi','.mov','.wmv',
    '.flv','.webm','.m4v','.m2ts','.ts'
)

$bitmap = @(
    'hdmv_pgs_subtitle',
    'dvd_subtitle',
    'dvb_subtitle',
    'xsub',
    'dvb_teletext'
)

# ==============================================================================
# WINDOWS COMMAND-LINE ARGUMENT QUOTING
# Compatible with Windows PowerShell 5.1
# ==============================================================================

function ConvertTo-NativeArgument {
    param([string]$Argument)

    if ($Argument.Length -eq 0) {
        return '""'
    }

    if ($Argument -notmatch '[\s"]') {
        return $Argument
    }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')

    $slashes = 0

    foreach ($ch in $Argument.ToCharArray()) {

        if ($ch -eq '\') {
            $slashes++
        }
        elseif ($ch -eq '"') {
            [void]$sb.Append(('\' * (2 * $slashes + 1)))
            [void]$sb.Append('"')
            $slashes = 0
        }
        else {
            if ($slashes -gt 0) {
                [void]$sb.Append(('\' * $slashes))
                $slashes = 0
            }

            [void]$sb.Append($ch)
        }
    }

    if ($slashes -gt 0) {
        [void]$sb.Append(('\' * (2 * $slashes)))
    }

    [void]$sb.Append('"')

    return $sb.ToString()
}

# ==============================================================================
# EXECUTE EXTERNAL PROCESS WITH TIMEOUT
# stdout and stderr are read asynchronously to prevent pipe deadlocks.
# ==============================================================================

function Invoke-Tool {
    param(
        [string]$Exe,
        [string[]]$Arguments,
        [int]$TimeoutMs
    )

    $psi = New-Object System.Diagnostics.ProcessStartInfo

    $psi.FileName = $Exe
    $psi.Arguments = (
        ($Arguments | ForEach-Object {
            ConvertTo-NativeArgument ([string]$_)
        }) -join ' '
    )

    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi

    try {
        [void]$process.Start()

        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()

        if (-not $process.WaitForExit($TimeoutMs)) {

            try {
                $process.Kill()
            }
            catch {}

            [void]$process.WaitForExit(10000)

            return [pscustomobject]@{
                TimedOut = $true
                ExitCode = -1
                StdOut = ''
                StdErr = 'Process timed out.'
            }
        }

        $process.WaitForExit()

        return [pscustomobject]@{
            TimedOut = $false
            ExitCode = $process.ExitCode
            StdOut = $stdoutTask.Result
            StdErr = $stderrTask.Result
        }
    }
    finally {
        $process.Dispose()
    }
}

# ==============================================================================
# MAIN PROCESSING
# ==============================================================================

try {

    Write-Host 'Scanning source recursively...'

    $files = @(
        Get-ChildItem -LiteralPath $src -Recurse -File |
        Where-Object {
            $extensions -contains $_.Extension.ToLowerInvariant()
        }
    )

    Write-Host ('Video files found: ' + $files.Count)

    foreach ($f in $files) {

        Write-Host ''
        Write-Host ('VIDEO: ' + $f.Name)

        try {

            # ------------------------------------------------------------------
            # PROBE ALL SUBTITLE STREAMS
            # ------------------------------------------------------------------

            $probe = Invoke-Tool $ffp @(
                '-v','error',
                '-select_streams','s',
                '-show_entries',
                'stream=index,codec_name:stream_tags=language,title',
                '-of','json',
                $f.FullName
            ) 120000

            if ($probe.TimedOut) {
                Write-Host '[ERROR] FFprobe timed out.'
                $errors++
                continue
            }

            if ($probe.ExitCode -ne 0) {
                Write-Host ('[ERROR] FFprobe failed: ' + $probe.StdErr)
                $errors++
                continue
            }

            $data = $probe.StdOut | ConvertFrom-Json
            $tracks = @($data.streams)

            if ($tracks.Count -eq 0) {
                Write-Host '[NO SUBTITLES]'
                $noSubs++
                continue
            }

            Write-Host ('Subtitle tracks found: ' + $tracks.Count)

            # ------------------------------------------------------------------
            # REPLICATE SOURCE DIRECTORY STRUCTURE
            # ------------------------------------------------------------------

            $relative = $f.DirectoryName.Substring(
                $src.TrimEnd('\').Length
            ).TrimStart('\')

            $outDir = $dest

            if ($relative) {
                $outDir = Join-Path $dest $relative
            }

            if (-not (Test-Path -LiteralPath $outDir)) {
                New-Item -ItemType Directory -Path $outDir -Force |
                    Out-Null
            }

            # ------------------------------------------------------------------
            # EXTRACT EVERY SUBTITLE TRACK
            # ------------------------------------------------------------------

            $trackNo = 0
            $used = @{}

            foreach ($st in $tracks) {

                $trackNo++

                $codec = [string]$st.codec_name

                # --------------------------------------------------------------
                # IMAGE-BASED SUBTITLES REQUIRE OCR
                # --------------------------------------------------------------

                if ($bitmap -contains $codec) {

                    Write-Host (
                        '[UNSUPPORTED IMAGE SUBTITLE] Track ' +
                        $trackNo + ' (' + $codec + ') - OCR required'
                    )

                    $unsupported++
                    continue
                }

                # --------------------------------------------------------------
                # LANGUAGE
                # --------------------------------------------------------------

                $lang = ''

                if ($st.tags -and $st.tags.language) {
                    $lang = (
                        [string]$st.tags.language
                    ).ToLowerInvariant() -replace '[^a-z0-9_-]',''
                }

                # --------------------------------------------------------------
                # OUTPUT FILENAME
                # --------------------------------------------------------------

                if ($tracks.Count -eq 1) {

                    $outName = $f.BaseName + '.srt'

                }
                else {

                    if (-not $lang) {
                        $lang = 'track' + $trackNo
                    }

                    if ($used.ContainsKey($lang)) {
                        $lang = $lang + '.' + $trackNo
                    }

                    $used[$lang] = $true

                    $outName = $f.BaseName + '.' + $lang + '.srt'
                }

                $outFile = Join-Path $outDir $outName

                # --------------------------------------------------------------
                # SKIP EXISTING FILES
                # --------------------------------------------------------------

                if (Test-Path -LiteralPath $outFile) {

                    Write-Host ('[SKIP] ' + $outName)
                    $skipped++
                    continue
                }

                # --------------------------------------------------------------
                # EXTRACT
                # --------------------------------------------------------------

                Write-Host (
                    '[EXTRACTING] Track ' +
                    $trackNo + ' (' + $codec + ') -> ' + $outName
                )

                $result = Invoke-Tool $ffm @(
                    '-nostdin',
                    '-hide_banner',
                    '-loglevel','error',
                    '-i',$f.FullName,
                    '-map',('0:' + $st.index),
                    '-c:s','srt',
                    '-f','srt',
                    '-n',
                    $outFile
                ) 1800000

                if ($result.TimedOut) {

                    Write-Host '[ERROR] FFmpeg timed out.'
                    $errors++
                    continue
                }

                if (
                    $result.ExitCode -ne 0 -or
                    -not (Test-Path -LiteralPath $outFile) -or
                    (Get-Item -LiteralPath $outFile).Length -eq 0
                ) {

                    Write-Host ('[ERROR] Extraction failed: ' + $outName)

                    if ($result.StdErr) {
                        Write-Host $result.StdErr
                    }

                    if (Test-Path -LiteralPath $outFile) {
                        Remove-Item -LiteralPath $outFile -Force `
                            -ErrorAction SilentlyContinue
                    }

                    $errors++
                    continue
                }

                Write-Host ('[DONE] ' + $outName)
                $processed++
            }
        }
        catch {
            Write-Host ('[ERROR] ' + $f.Name + ' : ' + $_)
            $errors++
        }
    }
}
catch {
    Write-Host ('[FATAL ERROR] ' + $_)
    $errors++
}

# ==============================================================================
# SUMMARY
# ==============================================================================

Write-Host ''
Write-Host '============================================================'
Write-Host 'SUBTITLE EXTRACTION COMPLETE'
Write-Host '============================================================'
Write-Host ('Extracted       : ' + $processed)
Write-Host ('Skipped         : ' + $skipped)
Write-Host ('No subtitles    : ' + $noSubs)
Write-Host ('Unsupported     : ' + $unsupported)
Write-Host ('Errors          : ' + $errors)
Write-Host '============================================================'

if ($errors -gt 0) {
    exit 1
}
else {
    exit 0
}
