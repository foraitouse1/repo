# tools-ImdbLookup.ps1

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
$MenuItemText     = "IMDB Lookup & Rename"
$Enabled          = $true
$AppliesToFile    = $true
$AppliesToFolders = $true
$CanUndo          = $true # Set to true because it delegates to the Rename script

if (-not $TargetContextPath -and -not $UndoLogPath) { return }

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
# DELEGATED UNDO / ROLLBACK TRANSACTION MODE
# ==============================================================================
$RenameScriptPath = Join-Path $PSScriptRoot "tools-ImdbRename.ps1"

if ($Undo -or $PSBoundParameters.ContainsKey('Undo')) {
    if ([System.IO.File]::Exists((Get-LiteralWin32Path $RenameScriptPath))) {
        Write-Output ">>> Lookup wrapper forwarding Rollback request to ImdbRename..."
        # Forward the undo call directly to the Rename script to process the log
        & $RenameScriptPath -UndoLogPath $UndoLogPath -Undo
    } else {
        Write-Output "ERROR: Cannot undo. 'tools-ImdbRename.ps1' was not found."
    }
    return
}

# ==============================================================================
# INVOKE COMPONENT ANALYZER
# ==============================================================================
$AnalyzerPath = Join-Path $PSScriptRoot "util-FileFolderNameAnalyzer.ps1"
if (-not [System.IO.File]::Exists((Get-LiteralWin32Path $AnalyzerPath))) {
    Write-Output "ERROR: Dependency file missing: 'FileFolderNameAnalyzer.ps1' must be in the same folder."
    return
}

$Analysis = & $AnalyzerPath -Path $TargetContextPath
if (-not $Analysis) {
    Write-Output "ERROR: Failed to analyze source path properties."
    return
}

# ==============================================================================
# BROWSER PATH & QUERY CONFIGURATION
# ==============================================================================
$ChromeExecutable = "C:\Program Files\Google\Chrome\Application\chrome.exe"
$BaseSearchUrl    = "https://www.google.com/search?q="

if (-not [System.IO.File]::Exists((Get-LiteralWin32Path $ChromeExecutable))) {
    Write-Output "ERROR: Google Chrome installation not found at expected path: '$ChromeExecutable'"
    return
}

$cleanTitle = if ($Analysis.Title -eq "Unknown") { $Analysis.OriginalName } else { $Analysis.Title }

$searchText = "imdb"
if ($Analysis.IsDirectory) {
    $searchText += "+series+" + [uri]::EscapeDataString($cleanTitle)
} else {
    $searchText += "+movie+" + [uri]::EscapeDataString($cleanTitle)
}
$finalUrl = $BaseSearchUrl + $searchText

# ==============================================================================
# EXECUTE CHAINED WORKFLOW (Chrome Spawner -> Rename Script Hand-off)
# ==============================================================================
try {
    Write-Output "Launching Chrome Incognito for query: $cleanTitle..."
    
    $processStartInfo = New-Object System.Diagnostics.ProcessStartInfo
    $processStartInfo.FileName = $ChromeExecutable
    $processStartInfo.Arguments = "-incognito `"$finalUrl`""
    $processStartInfo.UseShellExecute = $false
    [System.Diagnostics.Process]::Start($processStartInfo) | Out-Null
    
    # Short pause to let Chrome take visual focus before the input dialog pops up
    Start-Sleep -Seconds 1

    if ([System.IO.File]::Exists((Get-LiteralWin32Path $RenameScriptPath))) {
        Write-Output "Handoff: Launching IMDB Rename Input Dialog..."
        # Call the Rename script directly, passing down the transaction parameters
        & $RenameScriptPath -TargetContextPath $TargetContextPath -UndoLogPath $UndoLogPath
    } else {
        Write-Output "ERROR: Chained execution failed. 'tools-ImdbRename.ps1' is missing."
    }

} catch {
    Write-Output "IMDB Lookup & Rename Workflow Failed: $_"
}