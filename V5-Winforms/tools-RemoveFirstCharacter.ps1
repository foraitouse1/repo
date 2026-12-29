# tools-RemoveFirstCharacter.ps1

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
$MenuItemText     = "Remove First Character"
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
# UNDO / ROLLBACK TRANSACTION MODE
# ==============================================================================
if ($Undo -or $PSBoundParameters.ContainsKey('Undo')) {
    # Offload to the centralized global rollback engine in util-Common.ps1
    Invoke-GlobalRollback $UndoLogPath
    return
}

# ==============================================================================
# MODIFICATION EXECUTION MODE
# ==============================================================================
$literalTarget = Get-LiteralWin32Path $TargetContextPath
if (-not ([System.IO.Directory]::Exists($literalTarget) -or [System.IO.File]::Exists($literalTarget))) {
    Write-Output "Error: Target path does not exist."
    return
}

$filesToProcess = @()
if ([System.IO.Directory]::Exists($literalTarget)) {
    foreach ($f in [System.IO.Directory]::GetFiles($literalTarget)) {
        $filesToProcess += $f
    }
} else {
    $filesToProcess = @($TargetContextPath)
}

if ($filesToProcess.Count -eq 0) {
    Write-Output "No files found to process."
    return
}

$logCollection = New-Object System.Collections.Generic.List[PSCustomObject]
Write-Output ">>> Processing Rename Operation..."

foreach ($filePath in $filesToProcess) {
    try {
        # Safely extract parts using regular expressions to completely bypass standard "drive is null" provider errors
        if ($filePath -match '^(?<Parent>.*)[\\/](?<Leaf>[^\\/]+)$') {
            $parentDir = $Matches['Parent']
            $oldName   = $Matches['Leaf']
        } else {
            continue
        }
        
        if ($oldName.Length -gt 1) {
            $newName = $oldName.Substring(1)
            
            # Formulate the target destination with strict slash structure preservation
            $separator = if ($parentDir.EndsWith("\") -or $parentDir.EndsWith("/")) { "" } else { "\" }
            $newFullPath = "${parentDir}${separator}${newName}"
            
            $literalSource = Get-LiteralWin32Path $filePath
            $literalDest = Get-LiteralWin32Path $newFullPath

            [System.IO.File]::Move($literalSource, $literalDest)
            Write-Output "Renamed: $oldName -> $newName"
            
            # Align explicitly with Export-UndoLog standard matrix schemas
            [void]$logCollection.Add([PSCustomObject]@{
                Action     = $newFullPath   # Column 1: Where the file is now
                TargetPath = $filePath      # Column 2: Where the file originally lived
                BackupPath = ""
                Metadata   = ""
            })
        } else {
            Write-Output "Skipped (Name too short): $oldName"
        }
    } catch {
        $errLeaf = if ($filePath -match '[^\\/]+$') { $Matches[0] } else { $filePath }
        Write-Output "Failed to rename $errLeaf : $_"
    }
}

# Defer log persistence processing directly to the unified utility file matrix 
Save-TransactionLog $logCollection $UndoLogPath

if ($logCollection.Count -gt 0) {
    Write-Output ">>> Operation Complete. $($logCollection.Count) file(s) modified."
} else {
    Write-Output ">>> No file modifications were made."
}