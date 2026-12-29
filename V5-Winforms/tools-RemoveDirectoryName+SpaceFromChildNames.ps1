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
$MenuItemText     = "Remove Parent Directory Name From Children"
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

$logCollection = New-Object System.Collections.Generic.List[PSCustomObject]
$parentDirectoryName = [System.IO.Path]::GetFileName($TargetContextPath)

try {
    $childFiles = [System.IO.Directory]::GetFiles((Get-LiteralWin32Path $TargetContextPath))
    if ($childFiles.Count -eq 0) {
        return
    }

    foreach ($filePath in $childFiles) {
        try {
            $workingPath = $filePath
            if ($workingPath.StartsWith("\\?\\")) { $workingPath = $workingPath.Substring(4) }
            $fileName = [System.IO.Path]::GetFileName($workingPath)
            
            # CASE-INSENSITIVE CHECK: Explicitly forced using OrdinalIgnoreCase parameter via regex match
            $escapedParent = [regex]::Escape($parentDirectoryName)
            if ($fileName -match "^$escapedParent[\s\-_]+(?<Remainder>.*)$") {
                $newFileName = $Matches['Remainder']
                $finalDestinationPath = Join-Path $TargetContextPath $newFileName

                $counter = 1
                $ext = [System.IO.Path]::GetExtension($newFileName)
                $nameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($newFileName)

                while ([System.IO.File]::Exists((Get-LiteralWin32Path $finalDestinationPath))) {
                    $finalDestinationPath = Join-Path $TargetContextPath "$nameNoExt-$counter$ext"
                    $counter++
                }

                $literalSource = Get-LiteralWin32Path $workingPath
                $literalDest = Get-LiteralWin32Path $finalDestinationPath

                [System.IO.File]::Move($literalSource, $literalDest)
                Write-Output "Renamed: $fileName to $([System.IO.Path]::GetFileName($finalDestinationPath))"
                
                # Populating fields configured to directly match Export-UndoLog collection mappings
                [void]$logCollection.Add([PSCustomObject]@{
                    Action     = $finalDestinationPath # Mapping to expected rollback path structure
                    TargetPath = $workingPath           # Mapping to original structural location
                    BackupPath = ""
                    Metadata   = ""
                })
            }
        } catch {
            Write-Output "Failed to process file '$([System.IO.Path]::GetFileName($filePath))': $_"
        }
    }
} catch {
    Write-Output "Critical error scanning directory target files: $_"
}

# Write out transaction payload data mapping matrix if elements changed
Save-TransactionLog $logCollection $UndoLogPath

if ($logCollection.Count -gt 0) {
    Write-Output ">>> Operation Complete. $($logCollection.Count) file(s) updated."
}