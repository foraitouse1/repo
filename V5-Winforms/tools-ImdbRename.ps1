# tools-ImdbRename.ps1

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
$MenuItemText     = "IMDB Rename..."
$Enabled          = $true
$AppliesToFile    = $true
$AppliesToFolders = $true
$CanUndo          = $true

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
# INTERCEPT UNDO / ROLLBACK MODE (Direct UI Synchronization Intercept)
# ==============================================================================
if ($Undo -or $PSBoundParameters.ContainsKey('Undo')) {
    if ([System.IO.File]::Exists($UndoLogPath)) {
        try {
            $lines = [System.IO.File]::ReadAllLines($UndoLogPath) | Where-Object { $_.Trim() } | Select-Object -Skip 1
            $workLine = $lines | Where-Object { $_ -and $_ -notlike '*DUMMY_PAD*' }
            
            if ($workLine) {
                $parts = $workLine.Split(',') | ForEach-Object { $_.Trim('"').Trim() }
                if ($parts.Count -ge 2) {
                    $currentPath  = Get-LiteralWin32Path $parts[0]
                    $originalPath = Get-LiteralWin32Path $parts[1]
                    
                    if ([System.IO.Directory]::Exists($currentPath)) {
                        if ([System.IO.Directory]::Exists($originalPath)) {
                            [System.IO.Directory]::Delete($originalPath, $true)
                        }
                        [System.IO.Directory]::Move($currentPath, $originalPath)
                        Write-Output "Rolled Back (Directory Intercept): $([System.IO.Path]::GetFileName($currentPath)) -> $([System.IO.Path]::GetFileName($originalPath))"
                        
                        $origName = [System.IO.Path]::GetFileName($originalPath)
                        
                        # DIRECT CORE WINDOWS UI STATE CORRECTION MATRIX
                        $activeTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $Global:DriveExplorerSession.LeftTreeInstance } else { $Global:DriveExplorerSession.RightTreeInstance }
                        if ($activeTree -and $activeTree.SelectedNode) {
                            $activeTree.SelectedNode.Text = $origName
                            $activeTree.SelectedNode.Tag = New-Object System.IO.DirectoryInfo($originalPath)
                        }
                        return
                    }
                }
            }
        } catch {
            Write-Output "Folder fallback intercept tracking error: $_"
        }
    }
    
    Invoke-GlobalRollback $UndoLogPath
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
# CONFIG PROPERTIES PARSER (Extracts API Key Entry)
# ==============================================================================
$ConfigFile = Join-Path $PSScriptRoot "config.properties"
$ApiKey = ""

if ([System.IO.File]::Exists((Get-LiteralWin32Path $ConfigFile))) {
    foreach ($line in [System.IO.File]::ReadLines((Get-LiteralWin32Path $ConfigFile))) {
        $trimmed = $line.Trim()
        if ($trimmed.StartsWith("#") -or $trimmed.StartsWith(";")) { continue }
        $idx = $trimmed.IndexOf('=')
        if ($idx -gt 0) {
            $key = $trimmed.Substring(0, $idx).Trim()
            $val = $trimmed.Substring($idx + 1).Trim()
            if ($key -eq "IMDBapikey") { $ApiKey = $val; break }
        }
    }
}

if ([System.String]::IsNullOrWhiteSpace($ApiKey)) {
    Write-Output "ERROR: 'IMDBapikey' missing from config.properties file."
    return
}

# ==============================================================================
# POPUP DIALOG WINDOW CREATION (IMDB Input Prompt)
# ==============================================================================
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$promptForm = New-Object System.Windows.Forms.Form
$promptForm.Text = "IMDB Movie Renamer"
$promptForm.Size = New-Object System.Drawing.Size(380, 150)
$promptForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$promptForm.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
$promptForm.MaximizeBox = $false
$promptForm.MinimizeBox = $false
$promptForm.TopMost = $true

$labelMsg = New-Object System.Windows.Forms.Label
$labelMsg.Text = "Enter IMDB ID or full URL:"
$labelMsg.Location = New-Object System.Drawing.Point(15, 18)
$labelMsg.Size = New-Object System.Drawing.Size(220, 20)
[void]$promptForm.Controls.Add($labelMsg)

$txtImdb = New-Object System.Windows.Forms.TextBox
$txtImdb.Location = New-Object System.Drawing.Point(15, 40)
$txtImdb.Size = New-Object System.Drawing.Size(335, 20)
[void]$promptForm.Controls.Add($txtImdb)

$btnOk = New-Object System.Windows.Forms.Button
$btnOk.Text = "OK"
$btnOk.Location = New-Object System.Drawing.Point(190, 75)
$btnOk.Size = New-Object System.Drawing.Size(75, 25)
$btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
$promptForm.AcceptButton = $btnOk
[void]$promptForm.Controls.Add($btnOk)

$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = "Cancel"
$btnCancel.Location = New-Object System.Drawing.Point(275, 75)
$btnCancel.Size = New-Object System.Drawing.Size(75, 25)
$btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
$promptForm.CancelButton = $btnCancel
[void]$promptForm.Controls.Add($btnCancel)

if ($promptForm.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
    Write-Output "Operation cancelled by user."
    return
}

# Extract the 'tt' ID from either a raw string or full path URL safely
$userInput = $txtImdb.Text.Trim()
if ($userInput -match "(tt\d+)") {
    $imdbID = $Matches[1]
} else {
    Write-Output "ERROR: Could not isolate a valid IMDB ID format (ttXXXXXXX) from your input."
    return
}

# ==============================================================================
# METADATA RETRIEVAL & API TRANSACTION HOOK
# ==============================================================================
$originalName = $Analysis.OriginalName
$isFolder = $Analysis.IsDirectory
$literalPath = Get-LiteralWin32Path $TargetContextPath

Write-Output "Fetching data from OMDB API for ID: $imdbID..."
$apiUrl = "http://www.omdbapi.com/?apikey=$ApiKey&i=$imdbID"

try {
    $responseObj = Invoke-RestMethod -Uri $apiUrl -Method Get -TimeoutSec 10
    if ($responseObj.Response -eq "False") {
        Write-Output "API ERROR: $($responseObj.Error)"
        return
    }
} catch {
    Write-Output "CRITICAL: HTTP request failed connecting to OMDB: $_"
    return
}

# Process metadata strings exactly like the Java implementation rules (Robust Encoding Variant)
$year = if ($responseObj.Year) { $responseObj.Year.ToString() } else { "" }
if ($year -match "[-–—]") { $year = ($year -split "[-–—]")[0].Trim() }
$year = $year -replace "N/A", ""
if ($year.Length -gt 4) { $year = $year.Substring(0, 4) }
if ($year.Length -lt 4) { $year = "" }

# Strip out ALL commas to keep the downstream split logic completely clean
$genre = if ($responseObj.Genre) { $responseObj.Genre } else { "" }
$genre = ($genre -replace ",", " " -replace "N/A", "" -replace "Documentary", "Doc" -replace "Biography", "Bio").Trim() -replace "\s+", " "

$imdbRating = if ($responseObj.imdbRating) { $responseObj.imdbRating } else { "" }
$imdbRating = $imdbRating -replace "N/A", ""

# ==============================================================================
# NAME COMPOSER (Rebuilds canonical layout via analyzer properties)
# ==============================================================================
if ($TargetContextPath -match '^(?<Parent>.*)[\\/](?<Leaf>[^\\/]+)$') {
    $parentDirectory = $Matches['Parent']
} else {
    Write-Output "ERROR: Could not parse parent path container location cleanly."
    return
}

$cleanTitle = if ($Analysis.Title -eq "Unknown") { $originalName } else { $Analysis.Title }
$cleanTitle = $cleanTitle -replace ",", " "

$newName = ""
if ($isFolder) {
    #$newName = "$year $cleanTitle {$genre $imdbRating}".Trim() -replace "\s+", " "
    $newName = "$cleanTitle $year {$genre $imdbRating}".Trim() -replace "\s+", " "
} else {
    $ccTag = "nocc"
    if ($originalName -match "\[.*?\bcc\b.*?\]" -and -not ($originalName -match "\[.*?\bnocc\b.*?\]")) {
        $ccTag = "cc"
    }

    $bracketBlock = ""
    if (-not [System.String]::IsNullOrWhiteSpace($Analysis.Language)) {
        $bracketBlock = "[$($Analysis.Language) $ccTag]"
    } else {
        if ($originalName -match "\[.*?\]") {
            $bracketBlock = "[$ccTag]"
        }
    }

    $newName = "$year $cleanTitle {$genre $imdbRating}"
    if ($bracketBlock) { $newName += " $bracketBlock" }
    
    $newName = ($newName.Trim() -replace "\s+", " ") + $Analysis.Extension
}

# ==============================================================================
# EXECUTE ATOMIC TRANSACTION RENAME
# ==============================================================================
if ($originalName -eq $newName) {
    Write-Output "Metadata is already up-to-date. No renaming required."
    return
}

$separator = if ($parentDirectory.EndsWith("\") -or $parentDirectory.EndsWith("/")) { "" } else { "\" }
$newFullPath = "${parentDirectory}${separator}${newName}"
$literalDest = Get-LiteralWin32Path $newFullPath

try {
    if ($isFolder) {
        [System.IO.Directory]::Move($literalPath, $literalDest)
    } else {
        [System.IO.File]::Move($literalPath, $literalDest)
    }
    
    Write-Output "Successfully renamed: $originalName -> $newName"
    
    # Strip any possible commas out of the paths for the logging matrix
    $logActionPath = $newFullPath -replace ",", " "
    $logTargetPath = $TargetContextPath -replace ",", " "
    
    # Instantiate the exact strict collection object requested by util-Common
    $logCollection = New-Object System.Collections.Generic.List[PSCustomObject]
    
    # ROW 1 (DUMMY PAD ROW): Forces PowerShell to keep $lines an array upon file processing
    $logCollection.Add([PSCustomObject]@{
        Action     = "DUMMY_PAD"
        TargetPath = "DUMMY_PAD"
        BackupPath = ""
        Metadata   = ""
    })
    
    # ROW 2 (REAL WORK TRANSACTION ROW)
    $logCollection.Add([PSCustomObject]@{
        Action     = $logActionPath
        TargetPath = $logTargetPath
        BackupPath = ""
        Metadata   = ""
    })
    
    Save-TransactionLog $logCollection $UndoLogPath

    # DIRECT ENGINE VIEWPORT INJECTION MUTATION (Prevents stale path folder refresh logic errors)
    $activeTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $Global:DriveExplorerSession.LeftTreeInstance } else { $Global:DriveExplorerSession.RightTreeInstance }
    if ($activeTree -and $activeTree.SelectedNode) {
        $activeTree.SelectedNode.Text = $newName
        if ($isFolder) {
            $activeTree.SelectedNode.Tag = New-Object System.IO.DirectoryInfo($newFullPath)
        } else {
            $activeTree.SelectedNode.Tag = New-Object System.IO.FileInfo($newFullPath)
        }
    }

} catch {
    Write-Output "ERROR: Could not modify filesystem node targeting: $_"
}