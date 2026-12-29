# tools-ProcessClosedCaptioning.ps1

param(
    [Parameter(Position=0)]
    [string]$TargetContextPath,
    
    [Parameter(Mandatory=$false)]
    [string]$UndoLogPath,
    
    [switch]$Undo
)

# ==============================================================================
# MENU STATE CONFIGURATION (Read by Drive Explorer Engine at Startup)
# ==============================================================================
$MenuItemText     = "Process Closed Captioning"
$Enabled          = $true
$AppliesToFile    = $false
$AppliesToFolders = $true
$CanUndo          = $true

# Explicitly export the core inspection routine for external components
function Test-VideoHasCC([string]$filePath, [string]$ffprobeBinary) {
    try {
        $processInfo = New-Object System.Diagnostics.ProcessStartInfo
        $processInfo.FileName = $ffprobeBinary
        $processInfo.Arguments = "-show_streams `"$filePath`""
        $processInfo.RedirectStandardOutput = $true
        $processInfo.RedirectStandardError = $true
        $processInfo.UseShellExecute = $false
        $processInfo.CreateNoWindow = $true

        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $processInfo
        [void]$process.Start()

        $outputReader = $process.StandardOutput
        while (-not $outputReader.EndOfStream) {
            $line = $outputReader.ReadLine()
            if ($line -like "*codec_type=text*" -or $line -like "*codec_type=subtitle*" -or $line -like "*Subtitle: mov_text*") {
                $process.Kill()
                return $true
            }
        }
        $process.WaitForExit()
    } catch {
        Write-Output "Error running ffprobe checks against file asset: $_"
    }
    return $false
}

# Explicitly export dimension extraction matching the Java MediaDimensions implementation
function Get-VideoDimensions([string]$filePath, [string]$ffprobeBinary) {
    $dimensions = @{ Width = "N/A"; Height = "N/A" }
    try {
        $processInfo = New-Object System.Diagnostics.ProcessStartInfo
        $processInfo.FileName = $ffprobeBinary
        $processInfo.Arguments = "-v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 `"$filePath`""
        $processInfo.RedirectStandardOutput = $true
        $processInfo.RedirectStandardError = $true
        $processInfo.UseShellExecute = $false
        $processInfo.CreateNoWindow = $true

        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $processInfo
        [void]$process.Start()

        $output = $process.StandardOutput.ReadToEnd().Trim()
        $process.WaitForExit()

        if ($output -and $output -match "^(\d+)x(\d+)") {
            $dimensions.Width = $Matches[1]
            $dimensions.Height = $Matches[2]
        }
    } catch {
        Write-Output "Error pulling video matrix metadata: $_"
    }
    return $dimensions
}

# ==============================================================================
# EXECUTION GUARD
# If dot-sourced (called with . .\script.ps1), exit here so functions load 
# into scope without triggering file renames or directory processing.
# ==============================================================================
if ($MyInvocation.InvocationName -eq '.') { return }

if (-not $TargetContextPath -and -not $UndoLogPath) { return }

$VIDEO_EXTENSIONS = @(".mp4", ".mkv", ".avi", ".mov", ".wmv", ".flv", ".webm", ".m4v")

# ==============================================================================
# INITIALIZE SHARED UTILITIES
# ==============================================================================
$commonPath = Join-Path $PSScriptRoot "util-Common.ps1"
if ([System.IO.File]::Exists($commonPath)) {
    . $commonPath
} else {
    Write-Output "ERROR: Core utility script missing at '$commonPath'"
    return
}

# ==============================================================================
# UNDO / ROLLBACK TRANSACTION MODE
# ==============================================================================
if ($Undo -or $PSBoundParameters.ContainsKey('Undo')) {
    Invoke-GlobalRollback $UndoLogPath
    return
}

# ==============================================================================
# MODIFICATION EXECUTION MODE
# ==============================================================================
if (-not [System.IO.Directory]::Exists((Get-LiteralWin32Path $TargetContextPath))) {
    Write-Output "Error: Target directory path does not exist."
    return
}

# ------------------------------------------------------------------------------
# LOAD PROPERTIES FROM CONFIG.PROPERTIES
# ------------------------------------------------------------------------------
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $scriptDir "config.properties"
$ffmpegPath = $null

if ([System.IO.File]::Exists((Get-LiteralWin32Path $configPath))) {
    [System.IO.File]::ReadAllLines((Get-LiteralWin32Path $configPath)) | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#") -and $line -match "^ffmpegPath\s*=\s*(.*)$") {
            $ffmpegPath = $Matches[1].Trim().Trim('"').Trim("'")
        }
    }
}

if ([System.String]::IsNullOrWhiteSpace($ffmpegPath)) {
    Write-Output "Error: 'ffmpegPath' variable definition missing or empty inside config.properties."
    return
}

# Resolve target binary location strictly using configuration parameter root
$ffprobeBinary = Join-Path $ffmpegPath "ffprobe.exe"

if (-not [System.IO.File]::Exists((Get-LiteralWin32Path $ffprobeBinary))) {
    Write-Output "Error: Binary not found at: '$ffprobeBinary'. Please check config.properties."
    return
}

$logCollection = New-Object System.Collections.Generic.List[PSCustomObject]

function Invoke-TrackedRename([string]$source, [string]$destination) {
    if ($source -eq $destination) { return $source }
    
    $litSource = Get-LiteralWin32Path $source
    $litDest = Get-LiteralWin32Path $destination
    
    if ([System.IO.File]::Exists($litSource) -and -not [System.IO.File]::Exists($litDest)) {
        try {
            [System.IO.File]::Move($litSource, $litDest)
            [void]$logCollection.Add([PSCustomObject]@{
                OriginalPath = $source
                CurrentPath  = $destination
            })
            return $destination
        } catch {
            Write-Output "Failed renaming run operation: $_"
        }
    }
    return $source
}

# ------------------------------------------------------------------------------
# CLOSED CAPTION SCANNING ENGINE
# ------------------------------------------------------------------------------
Write-Output ">>> Initializing Closed Captioning Processor on: $TargetContextPath"
Write-Output ">>> Utilizing target binary path source: $ffprobeBinary"

$filesToProcess = [System.IO.Directory]::GetFiles((Get-LiteralWin32Path $TargetContextPath))

foreach ($filePath in $filesToProcess) {
    # Remove long path prefix formatting if present to prevent parsing errors
    $workingPath = $filePath
    if ($workingPath.StartsWith("\\?\\")) { $workingPath = $workingPath.Substring(4) }

    $fileName = [System.IO.Path]::GetFileName($workingPath)
    $extension = [System.IO.Path]::GetExtension($workingPath)
    
    if ($VIDEO_EXTENSIONS -notcontains $extension.ToLower()) { continue }

    if ($fileName -like "* [no cc]*") {
        $normalizedName = $fileName -replace " \[no cc\]", " [nocc]"
        $targetRenamePath = Join-Path $TargetContextPath $normalizedName
        $workingPath = Invoke-TrackedRename $workingPath $targetRenamePath
        $fileName = [System.IO.Path]::GetFileName($workingPath)
    }

    if (-not ($fileName.Contains("cc]"))) {
        Write-Output "Probing file stream mapping data: $fileName"
        $hasCC = Test-VideoHasCC $workingPath $ffprobeBinary
        $suffix = if ($hasCC) { " [cc]" } else { " [nocc]" }
        
        $nameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($workingPath)
        $newFileName = "$nameNoExt$suffix$extension"
        $finalDestination = Join-Path $TargetContextPath $newFileName

        if (-not [System.IO.File]::Exists((Get-LiteralWin32Path $finalDestination))) {
            $workingPath = Invoke-TrackedRename $workingPath $finalDestination
            Write-Output "Processed Tag Added: $newFileName"
        } else {
            Write-Output "Skipping: Target metadata tag modification path already exists for '$newFileName'"
        }
    }
}

# Save transaction history map to local log file container via common module
Save-TransactionLog $logCollection $UndoLogPath

if ($logCollection.Count -gt 0) {
    Write-Output ">>> Operation Complete. $($logCollection.Count) filename metadata mappings adjusted successfully."
} else {
    Write-Output ">>> No file structures were modified."
}