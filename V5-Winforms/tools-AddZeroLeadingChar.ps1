# tools-AddZeroLeadingChar.ps1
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
$MenuItemText     = "Add Zero Leading Character"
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
    Invoke-GlobalRollback $UndoLogPath
    return
}

# ==============================================================================
# MODIFICATION EXECUTION MODE
# ==============================================================================
$logCollection = New-Object System.Collections.Generic.List[PSCustomObject]
Write-Output ">>> Launching Add Zero Leading Character on: $TargetContextPath"

$itemsToProcess = @()
$isContextDirectory = [System.IO.Directory]::Exists($TargetContextPath)

if ($isContextDirectory) {
    try {
        # CRITICAL FIX: Only grab FILES inside the directory, mirroring your Java file.isFile() check
        $itemsToProcess = [System.IO.Directory]::GetFiles($TargetContextPath)
        if ($itemsToProcess.Count -eq 0) {
            Write-Output "No files found in the directory."
            return
        }
    } catch {
        Write-Output "The provided path is not a directory or does not exist."
        return
    }
} else {
    if ([System.IO.File]::Exists($TargetContextPath)) {
        $itemsToProcess = @($TargetContextPath)
    } else {
        Write-Output "Error: Target path does not exist."
        return
    }
}

# Process each resolved target file string
foreach ($itemPath in $itemsToProcess) {
    try {
        $itemName = [System.IO.Path]::GetFileName($itemPath)
        $parentDir = [System.IO.Path]::GetDirectoryName($itemPath)
        
        # Check if the file name doesn't already start with "0"
        if (-not $itemName.StartsWith("0")) {
            $newFileName = "0" + $itemName
            $targetDest = Join-Path $parentDir $newFileName

            # Handle potential name collisions safely using standard util-Common file resolution
            $finalDestinationPath = Get-UniqueDestinationPath $targetDest $false

            $literalSource = Get-LiteralWin32Path $itemPath
            $literalDest = Get-LiteralWin32Path $finalDestinationPath

            [System.IO.File]::Move($literalSource, $literalDest)
            Write-Output "Renamed: $itemName to $([System.IO.Path]::GetFileName($finalDestinationPath))"
            
            [void]$logCollection.Add([PSCustomObject]@{
                OriginalPath = $itemPath
                CurrentPath  = $finalDestinationPath
            })
        } else {
            Write-Output "File already has leading zero: $itemName"
        }
    } catch {
        Write-Output "Failed to rename '$([System.IO.Path]::GetFileName($itemPath))': $_"
    }
}

# Save transaction history map to local log file container via common utility
Save-TransactionLog $logCollection $UndoLogPath

if ($logCollection.Count -gt 0) {
    Write-Output ">>> Operation Complete. $($logCollection.Count) file(s) formatted with a leading zero."
} else {
    Write-Output ">>> No eligible files were found to adjust."
}