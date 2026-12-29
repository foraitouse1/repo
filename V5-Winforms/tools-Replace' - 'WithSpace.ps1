# tools-Replace' - 'WithSpace.ps1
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
$MenuItemText     = "Replace [ Space-Dash-Space ] With Space"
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
    
    # DIRECT ENGINE VIEWPORT INJECTION MUTATION (Forces full UI model normalization post-rollback)
    $activeTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $Global:DriveExplorerSession.LeftTreeInstance } else { $Global:DriveExplorerSession.RightTreeInstance }
    if ($activeTree -and $activeTree.SelectedNode) {
        $activeTree.SelectedNode.Nodes.Clear()
        Load-Children $activeTree.SelectedNode $activeTree.SelectedNode.Tag.FullName
    }
    return
}

# ==============================================================================
# MODIFICATION EXECUTION MODE
# ==============================================================================
$logCollection = New-Object System.Collections.Generic.List[PSCustomObject]
$literalTarget = Get-LiteralWin32Path $TargetContextPath
$isContextDirectory = [System.IO.Directory]::Exists($literalTarget)

# Structured template padding alignment row required to maintain data schema consistency
$logCollection.Add([PSCustomObject]@{
    OriginalPath = "DUMMY_PAD"
    CurrentPath  = "DUMMY_PAD"
})

$itemsToProcess = @()
if ($isContextDirectory) {
    try {
        $itemsToProcess = [System.IO.Directory]::GetFileSystemEntries($literalTarget)
        if ($itemsToProcess.Count -eq 0) {
            return
        }
    } catch {
        Write-Output "The provided path is not a directory or does not exist."
        return
    }
} else {
    if ([System.IO.File]::Exists($literalTarget)) {
        $itemsToProcess = @($TargetContextPath)
    } else {
        Write-Output "Error: Target path does not exist."
        return
    }
}

foreach ($itemPath in $itemsToProcess) {
    try {
        $workingPath = $itemPath
        if ($workingPath.StartsWith("\\?\\")) { $workingPath = $workingPath.Substring(4) }

        $itemName = [System.IO.Path]::GetFileName($workingPath)
        $parentDir = [System.IO.Path]::GetDirectoryName($workingPath)
        
        # CASE-INSENSITIVE CHECK: Using PowerShell's case-insensitive -like operator
        if ($itemName -like "* - *") {
            # CASE-INSENSITIVE REPLACEMENT: Replaces ONLY the first occurrence of " - "
            $newItemName = [regex]::Replace($itemName, " - ", " ", [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            
            # Swapped fragile Join-Path out for Path Combination API
            $finalDestinationPath = [System.IO.Path]::Combine($parentDir, $newItemName)

            $counter = 1
            $literalCurrentCheck = Get-LiteralWin32Path $workingPath
            $isDir = [System.IO.Directory]::Exists($literalCurrentCheck)
            $ext = [System.IO.Path]::GetExtension($newItemName)
            $nameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($newItemName)

            while ([System.IO.File]::Exists((Get-LiteralWin32Path $finalDestinationPath)) -or [System.IO.Directory]::Exists((Get-LiteralWin32Path $finalDestinationPath))) {
                if ($isDir) {
                    $finalDestinationPath = [System.IO.Path]::Combine($parentDir, "$newItemName-$counter")
                } else {
                    $finalDestinationPath = [System.IO.Path]::Combine($parentDir, "$nameNoExt-$counter$ext")
                }
                $counter++
            }

            $literalSource = Get-LiteralWin32Path $workingPath
            $literalDest = Get-LiteralWin32Path $finalDestinationPath

            if ($literalSource -ne $literalDest) {
                if ($isDir) {
                    [System.IO.Directory]::Move($literalSource, $literalDest)
                } else {
                    [System.IO.File]::Move($literalSource, $literalDest)
                }
            }

            Write-Output "Renamed: $itemName to $([System.IO.Path]::GetFileName($finalDestinationPath))"
            
            [void]$logCollection.Add([PSCustomObject]@{
                OriginalPath = $workingPath
                CurrentPath  = $finalDestinationPath
            })
        }
    } catch {
        Write-Output "Failed to rename '$([System.IO.Path]::GetFileName($itemPath))': $_"
    }
}

# Write out transaction payload data mapping matrix if elements changed
Save-TransactionLog $logCollection $UndoLogPath

if ($logCollection.Count -gt 1) {
    Write-Output ">>> Operation Complete. $($logCollection.Count - 1) item(s) updated."
    
    # DIRECT ENGINE VIEWPORT INJECTION MUTATION (Instantly refreshes tracking context trees)
    $activeTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $Global:DriveExplorerSession.LeftTreeInstance } else { $Global:DriveExplorerSession.RightTreeInstance }
    if ($activeTree -and $activeTree.SelectedNode) {
        $activeTree.SelectedNode.Nodes.Clear()
        Load-Children $activeTree.SelectedNode $activeTree.SelectedNode.Tag.FullName
    }
} else {
    Write-Output ">>> No file modifications were made."
}