@echo off
chcp 65001 >nul
setlocal DisableDelayedExpansion

set "_Root=%~dp0"
set "_FFmpeg=%_Root%FFmpeg\bin\ffmpeg.exe"
set "_FFprobe=%_Root%FFmpeg\bin\ffprobe.exe"
set "_SeConv=%_Root%SeConv\SeConv.exe"
set "_ProcessedFolder=%_Root%Processed\[cc]"
set "_TempRoot=C:\Temp"

if "%~1"=="" (
    echo ERROR: Drag a folder onto this BAT file.
    pause
    exit /b 1
)

set "_SourceFolder=%~f1"
if not exist "%_SourceFolder%\" (
    echo ERROR: Source folder does not exist: "%_SourceFolder%"
    pause
    exit /b 1
)

for %%D in ("%_SourceFolder%") do set "_SourceFolderName=%%~nxD"

if not exist "%_FFprobe%" ( echo ERROR: Missing "%_FFprobe%" & pause & exit /b 1 )
if not exist "%_FFmpeg%"  ( echo ERROR: Missing "%_FFmpeg%"  & pause & exit /b 1 )
if not exist "%_SeConv%"  ( echo ERROR: Missing "%_SeConv%"  & pause & exit /b 1 )

if not exist "%_TempRoot%\" mkdir "%_TempRoot%" >nul 2>&1

set "_DestSourceFolder=%_ProcessedFolder%\%_SourceFolderName%"
if not exist "%_DestSourceFolder%\" mkdir "%_DestSourceFolder%"

set "_PsScript=%_TempRoot%\Extract-Subtitles-%RANDOM%-%RANDOM%.ps1"
set "_PayloadLine="

for /f "tokens=1 delims=:" %%L in ('findstr /n /c:"### POWERSHELL PAYLOAD ###" "%~f0"') do (
    set "_PayloadLine=%%L"
)

if not defined _PayloadLine (
    echo ERROR: Payload marker not found.
    pause
    exit /b 1
)

more +%_PayloadLine% "%~f0" > "%_PsScript%"

echo Source      : "%_SourceFolder%"
echo Destination : "%_DestSourceFolder%"
echo Temp        : "%_TempRoot%"
echo.

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%_PsScript%"
set "_ExitCode=%ERRORLEVEL%"

del "%_PsScript%" >nul 2>&1

echo.
pause
exit /b %_ExitCode%

### POWERSHELL PAYLOAD ###
$ErrorActionPreference = 'Stop'

$src     = $env:_SourceFolder
$dest    = $env:_DestSourceFolder
$ffm     = $env:_FFmpeg
$ffp     = $env:_FFprobe
$sec     = $env:_SeConv
$tempDir = Join-Path $env:_TempRoot ('seconv-' + [guid]::NewGuid().ToString('N'))

$exts = @('.mp4','.mkv','.avi','.mov','.wmv','.flv','.webm','.m4v','.m2ts','.ts')
$bitmap = @('hdmv_pgs_subtitle','dvd_subtitle','dvb_subtitle','xsub','dvb_teletext')
$codecExt = @{
    'subrip'            = '.srt'
    'srt'               = '.srt'
    'ass'               = '.ass'
    'ssa'               = '.ssa'
    'webvtt'            = '.vtt'
    'text'              = '.srt'
    'eia_608'           = '.srt'
    'hdmv_pgs_subtitle' = '.sup'
    'dvd_subtitle'      = '.sub'
    'dvb_subtitle'      = '.sup'
}

New-Item -ItemType Directory -Path $tempDir -Force | Out-Null

$processed = 0; $skipped = 0; $errors = 0; $unsupported = 0; $noSubs = 0

try {
    $files = @(Get-ChildItem -LiteralPath $src -Recurse -File | Where-Object { $exts -contains $_.Extension.ToLowerInvariant() })
    Write-Host ('Video files found: ' + $files.Count)

    foreach ($f in $files) {
        Write-Host ''
        Write-Host ('VIDEO: ' + $f.Name)

        $json = & $ffp -v error -select_streams s -show_entries stream=index,codec_name:stream_tags=language -of json $f.FullName 2>$null
        if ($LASTEXITCODE -ne 0) { Write-Host '[ERROR] ffprobe failed'; $errors++; continue }

        $tracks = @((($json -join "`n") | ConvertFrom-Json).streams)
        if ($tracks.Count -eq 0) { Write-Host '[NO SUBTITLES]'; $noSubs++; continue }

        $rel = $f.DirectoryName.Substring($src.TrimEnd('\').Length).TrimStart('\')
        $outDir = if ($rel) { Join-Path $dest $rel } else { $dest }
        New-Item -ItemType Directory -Path $outDir -Force | Out-Null

        $n = 0; $used = @{}
        foreach ($st in $tracks) {
            $n++
            $codec = ([string]$st.codec_name).ToLowerInvariant()
            if ($bitmap -contains $codec) { Write-Host ('[UNSUPPORTED] Track ' + $n + ' (' + $codec + ')'); $unsupported++; continue }

            $lang = if ($st.tags -and $st.tags.language) { ([string]$st.tags.language).ToLowerInvariant() -replace '[^a-z0-9_-]','' } else { '' }
            if ($tracks.Count -eq 1) {
                $outName = $f.BaseName + '.srt'
            }
            else {
                if (-not $lang) { $lang = 'track' + $n }
                if ($used.ContainsKey($lang)) { $lang = $lang + '.' + $n }
                $used[$lang] = $true
                $outName = $f.BaseName + '.' + $lang + '.srt'
            }

            $outFile = Join-Path $outDir $outName
            if (Test-Path -LiteralPath $outFile) { Write-Host ('[SKIP] ' + $outName); $skipped++; continue }

            Write-Host ('[EXTRACTING] Track ' + $n + ' (' + $codec + ') -> ' + $outName)

            if ($codec -eq 'mov_text') {
                $raw = Join-Path $tempDir ($f.BaseName + '.t' + $st.index + '.srt')
                & $ffm -nostdin -hide_banner -loglevel error -i $f.FullName -map ('0:' + $st.index) -c:s srt -f srt -y $raw
            }
            else {
                $ext = if ($codecExt.ContainsKey($codec)) { $codecExt[$codec] } else { '.mks' }
                $raw = Join-Path $tempDir ($f.BaseName + '.t' + $st.index + $ext)
                & $ffm -nostdin -hide_banner -loglevel error -i $f.FullName -map ('0:' + $st.index) -c:s copy -y $raw
            }

            if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $raw)) {
                Write-Host ('[ERROR] Demux failed: ' + $outName)
                $errors++
                continue
            }

            & $sec $raw subrip --output-filename:$outFile --remove-formatting --overwrite
            Remove-Item -LiteralPath $raw -Force -ErrorAction SilentlyContinue

            if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $outFile) -or (Get-Item -LiteralPath $outFile).Length -eq 0) {
                Write-Host ('[ERROR] SeConv failed: ' + $outName)
                if (Test-Path -LiteralPath $outFile) { Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue }
                $errors++
                continue
            }

            Write-Host ('[DONE] ' + $outName)
            $processed++
        }
    }
}
finally {
    Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host ''
    Write-Host ('Extracted: ' + $processed + ' | Skipped: ' + $skipped + ' | NoSubs: ' + $noSubs + ' | Unsupported: ' + $unsupported + ' | Errors: ' + $errors)
    if ($errors -gt 0) { exit 1 }
}
