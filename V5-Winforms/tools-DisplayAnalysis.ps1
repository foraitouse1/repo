# tools-DisplayAnalysis.ps1

param(
    [string]$TargetContextPath
)

# ==============================================================================
# MENU STATE CONFIGURATION (Read by Drive Explorer Engine at Startup)
# ==============================================================================
$MenuItemText     = "Display Analysis"
$Enabled          = $false
$AppliesToFile    = $true
$AppliesToFolders = $true

if (-not $TargetContextPath) { return }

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
# EXECUTION LOGIC
# ==============================================================================
$analyzerPath = Join-Path $PSScriptRoot "util-FileFolderNameAnalyzer.ps1"

if ([System.IO.File]::Exists((Get-LiteralWin32Path $analyzerPath))) {
    $analysis = & $analyzerPath -Path $TargetContextPath

    if ($analysis) {
        Write-Output "=================================================="
        Write-Output "             METADATA ANALYSIS REPORT             "
        Write-Output "=================================================="
        Write-Output "Target Name : $($analysis.OriginalName)"
        Write-Output "Full Path   : $($analysis.FullPath)"
        Write-Output "Type        : $(if ($analysis.IsDirectory) { 'Folder/Show' } else { 'File/Movie' })"
        Write-Output "Extension   : $($analysis.Extension)"
        Write-Output "--------------------------------------------------"
        
        Write-Output "Title       : $(if ($analysis.Title) { $analysis.Title } else { 'Missing' })"
        Write-Output "Year        : $(if ($analysis.Year) { $analysis.Year } else { 'Missing' })"
        Write-Output "IMDB Rating : $(if ($analysis.ImdbRating) { $analysis.ImdbRating } else { 'Missing' })"
        Write-Output "Genres      : $(if ($analysis.Genres.Count -gt 0) { $analysis.Genres -join ', ' } else { 'Missing' })"
        Write-Output "Language    : $(if ($analysis.Language) { $analysis.Language } else { 'Missing' })"
        Write-Output "CC Tag      : $(if ($analysis.MissingPieces -contains 'CC/NoCC Tag') { 'Missing' } else { if ($analysis.HasCC) { 'cc' } else { 'nocc' } })"
        Write-Output "--------------------------------------------------"
        
        if ($analysis.MissingPieces.Count -gt 0) {
            Write-Output "Summary     : Partial Format (Missing: $($analysis.MissingPieces -join ', '))"
        } else {
            Write-Output "Summary     : Perfect Match!"
        }
        Write-Output "=================================================="
    }
}