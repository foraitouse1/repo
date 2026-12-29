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
$MenuItemText     = "Directory Undivide"
$Enabled          = $true
$AppliesToFile    = $false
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
    if ($UndoLogPath -and [System.IO.File]::Exists((Get-LiteralWin32Path $UndoLogPath))) {
        Write-Output ">>> Starting Rollback: Rebuilding folder structures..."
        
        $lines = [System.IO.File]::ReadAllLines((Get-LiteralWin32Path $UndoLogPath)) | ForEach-Object { $_.Trim() } | Where-Object { $_ }
        if ($lines.Count -gt 1) {
            # Loop backward to safely reconstruct nested structures from bottom-up
            for ($i = $lines.Count - 1; $i -ge 1; $i--) {
                # $columns = $lines[$i].Split(",") | ForEach-Object { $_.Trim('"').Replace('""', '"') }
		# Splits by comma only if it's followed by an even number of quotes (outside quotes)
		$columns = [regex]::Split($lines[$i], ',(?=(?:[^"]*"[^"]*")*[^"]*$)') | ForEach-Object { $_.Trim().Trim('"').Replace('""', '"') }
                if ($columns.Count -ge 3) {
                    $action       = $columns[0]
                    $currentPath  = $columns[1] # Path where file/folder sits now (promoted location)
                    $originalPath = $columns[2] # Path where file/folder lived originally (inside subfolder)

                    $literalCurrent = Get-LiteralWin32Path $currentPath
                    if ([System.IO.File]::Exists($literalCurrent) -or [System.IO.Directory]::Exists($literalCurrent)) {
                        try {
                            # Recreate destination parent directory branch if it was dropped during cleanup
                            $targetParent = [System.IO.Path]::GetDirectoryName($originalPath)
                            $literalParent = Get-LiteralWin32Path $targetParent
                            if (-not [System.IO.Directory]::Exists($literalParent)) {
                                [void][System.IO.Directory]::CreateDirectory($literalParent)
                            }

                            $literalOriginal = Get-LiteralWin32Path $originalPath
                            if ($action -eq "Rename" -and [System.IO.File]::Exists($literalCurrent)) {
                                [System.IO.File]::Move($literalCurrent, $literalOriginal)
                            } elseif ($action -eq "RenameDir" -and [System.IO.Directory]::Exists($literalCurrent)) {
                                [System.IO.Directory]::Move($literalCurrent, $literalOriginal)
                            } else {
                                # Absolute structural fallback
                                if ([System.IO.File]::Exists($literalCurrent)) {
                                    [System.IO.File]::Move($literalCurrent, $literalOriginal)
                                } else {
                                    [System.IO.Directory]::Move($literalCurrent, $literalOriginal)
                                }
                            }
                            Write-Output "Restored item to: $originalPath"
                        } catch {
                            Write-Output "ERROR during rollback: $_"
                        }
                    }
                }
            }
        }
        Write-Output ">>> Rollback Complete."
    } else {
        Write-Output "ERROR: Transaction log file missing: '$UndoLogPath'"
    }
    return
}

# ==============================================================================
# MODIFICATION EXECUTION MODE
# ==============================================================================
if (-not [System.IO.Directory]::Exists((Get-LiteralWin32Path $TargetContextPath))) {
    Write-Output "Error: Target directory path does not exist."
    return
}

$logCollection = New-Object System.Collections.Generic.List[PSCustomObject]
Write-Output ">>> Launching Directory Undivide on: $TargetContextPath"

try {
    # Get all immediate sub-items (First level children) via Win32 literal namespacing
    $firstLevelItems = [System.IO.Directory]::GetFileSystemEntries((Get-LiteralWin32Path $TargetContextPath))
    
    foreach ($firstLevelPath in $firstLevelItems) {
        # Format track input values to strip explicit prefix constraints
        $cleanFirstLevel = $firstLevelPath
        if ($cleanFirstLevel.StartsWith("\\?\\")) { $cleanFirstLevel = $cleanFirstLevel.Substring(4) }

        # We only care about undividing contents that are trapped inside subfolders
        if ([System.IO.Directory]::Exists((Get-LiteralWin32Path $cleanFirstLevel))) {
            $contents = [System.IO.Directory]::GetFileSystemEntries((Get-LiteralWin32Path $cleanFirstLevel))
            
            foreach ($itemPath in $contents) {
                $cleanItemPath = $itemPath
                if ($cleanItemPath.StartsWith("\\?\\")) { $cleanItemPath = $cleanItemPath.Substring(4) }

                $itemName = [System.IO.Path]::GetFileName($cleanItemPath)
                $destinationPath = Join-Path $TargetContextPath $itemName
                $isSubFolderElement = [System.IO.Directory]::Exists((Get-LiteralWin32Path $cleanItemPath))

                # Typo Fixed: Passed $isSubFolderElement explicitly to avoid Boolean missing parser errors
                $finalDestinationPath = Get-UniqueDestinationPath $destinationPath $isSubFolderElement

                try {
                    $literalSource = Get-LiteralWin32Path $cleanItemPath
                    $literalDest = Get-LiteralWin32Path $finalDestinationPath

                    if ([System.IO.File]::Exists($literalSource)) {
                        [System.IO.File]::Move($literalSource, $literalDest)
                        $actionType = "Rename"
                    } else {
                        [System.IO.Directory]::Move($literalSource, $literalDest)
                        $actionType = "RenameDir"
                    }

                    Write-Output "Promoted: $itemName -> root"
                    
                    # Aligned Schema: Directly match common tracking properties logic matrix
                    [void]$logCollection.Add([PSCustomObject]@{
                        Action     = $actionType
                        TargetPath = $finalDestinationPath
                        BackupPath = $cleanItemPath
                        Metadata   = "Promoted child from subfolder directory split"
                    })
                } catch {
                    Write-Output "Failed to promote item '$itemName': $_"
                }
            }
            
            # Clean up the first-level subfolder if it is now completely empty
            try {
                $literalFolder = Get-LiteralWin32Path $cleanFirstLevel
                if ([System.IO.Directory]::Exists($literalFolder) -and ([System.IO.Directory]::GetFileSystemEntries($literalFolder).Count -eq 0)) {
                    [System.IO.Directory]::Delete($literalFolder)
                    Write-Output "Cleaned up empty first-level directory: [ $([System.IO.Path]::GetFileName($cleanFirstLevel)) ]"
                }
            } catch {
                # Non-critical, suppress cleanup asset locks
            }
        }
    }
} catch {
    Write-Output "Critical failure scanning tree depth map: $_"
}

# Save transaction history map to local log container safely
Save-TransactionLog $logCollection $UndoLogPath

if ($logCollection.Count -gt 0) {
    Write-Output ">>> Operation Complete. $($logCollection.Count) child item(s) promoted to root folder."
} else {
    Write-Output ">>> No child items were found to promote."
}