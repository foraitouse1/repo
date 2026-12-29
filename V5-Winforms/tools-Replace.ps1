# tools-Replace.ps1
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
$MenuItemText     = "Replace"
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
    if ($UndoLogPath -and [System.IO.File]::Exists((Get-LiteralWin32Path $UndoLogPath))) {
        Write-Output ">>> Starting Rollback: Restoring original names..."
        
        $lines = [System.IO.File]::ReadAllLines((Get-LiteralWin32Path $UndoLogPath)) | ForEach-Object { $_.Trim() } | Where-Object { $_ }
        if ($lines.Count -gt 1) {
            for ($i = $lines.Count - 1; $i -ge 1; $i--) {
                # $columns = $lines[$i].Split(",") | ForEach-Object { $_.Trim('"') }
		# Splits by comma only if it's followed by an even number of quotes (outside quotes)
		$columns = [regex]::Split($lines[$i], ',(?=(?:[^"]*"[^"]*")*[^"]*$)') | ForEach-Object { $_.Trim().Trim('"') }
                if ($columns.Count -ge 3) {
                    $origName   = $columns[0]
                    $currentName = $columns[1]
                    $currentPath = $columns[2]

                    $literalCurrentPath = Get-LiteralWin32Path $currentPath
                    if ([System.IO.File]::Exists($literalCurrentPath) -or [System.IO.Directory]::Exists($literalCurrentPath)) {
                        try {
                            $parentDir = [System.IO.Path]::GetDirectoryName($currentPath)
                            # Bypassed Join-Path here to prevent internal engine drive parsing faults
                            $destinationFullPath = [System.IO.Path]::Combine($parentDir, $origName)
                            $literalDestination = Get-LiteralWin32Path $destinationFullPath

                            if ($literalCurrentPath -ne $literalDestination) {
                                [System.IO.File]::Move($literalCurrentPath, $literalDestination)
                            }
                            Write-Output "Restored: [ $currentName ] -> [ $origName ]"
                        } catch {
                            Write-Output "ERROR during rollback: $_"
                        }
                    } else {
                        Write-Output "CRITICAL: File missing: $currentPath"
                    }
                }
            }
        }
        
        # DIRECT ENGINE VIEWPORT INJECTION MUTATION (Forces full UI model normalization post-rollback)
        $activeTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $Global:DriveExplorerSession.LeftTreeInstance } else { $Global:DriveExplorerSession.RightTreeInstance }
        if ($activeTree -and $activeTree.SelectedNode) {
            $activeTree.SelectedNode.Nodes.Clear()
            Load-Children $activeTree.SelectedNode $activeTree.SelectedNode.Tag.FullName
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
$literalTarget = Get-LiteralWin32Path $TargetContextPath
if (-not ([System.IO.Directory]::Exists($literalTarget) -or [System.IO.File]::Exists($literalTarget))) {
    Write-Output "Error: Target path does not exist."
    return
}

# Step 1: Build the Interactive Input Form
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$form = New-Object System.Windows.Forms.Form
$form.Text = "Replace Characters"
$form.Size = New-Object System.Drawing.Size(350, 180)
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
$form.TopMost = $true

$lblFrom = New-Object System.Windows.Forms.Label
$lblFrom.Text = "From:"
$lblFrom.Location = New-Object System.Drawing.Point(15, 20)
$lblFrom.Size = New-Object System.Drawing.Size(45, 20)
[void]$form.Controls.Add($lblFrom)

$txtFrom = New-Object System.Windows.Forms.TextBox
$txtFrom.Location = New-Object System.Drawing.Point(65, 17)
$txtFrom.Size = New-Object System.Drawing.Size(250, 20)
[void]$form.Controls.Add($txtFrom)

$lblTo = New-Object System.Windows.Forms.Label
$lblTo.Text = "To:"
$lblTo.Location = New-Object System.Drawing.Point(15, 55)
$lblTo.Size = New-Object System.Drawing.Size(45, 20)
[void]$form.Controls.Add($lblTo)

$txtTo = New-Object System.Windows.Forms.TextBox
$txtTo.Location = New-Object System.Drawing.Point(65, 52)
$txtTo.Size = New-Object System.Drawing.Size(250, 20)
[void]$form.Controls.Add($txtTo)

$btnReplace = New-Object System.Windows.Forms.Button
$btnReplace.Text = "Replace"
$btnReplace.Location = New-Object System.Drawing.Point(140, 95)
$btnReplace.DialogResult = [System.Windows.Forms.DialogResult]::OK
[void]$form.Controls.Add($btnReplace)

$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = "Cancel"
$btnCancel.Location = New-Object System.Drawing.Point(225, 95)
$btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
[void]$form.Controls.Add($btnCancel)

$form.AcceptButton = $btnReplace
$form.CancelButton = $btnCancel

if ($form.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK -or [string]::IsNullOrEmpty($txtFrom.Text)) {
    return
}

$fromString = $txtFrom.Text
$toString   = $txtTo.Text

# ------------------------------------------------------------------------------
# DISK EVALUATION & BULK RENAME LOOP
# ------------------------------------------------------------------------------
$itemsToProcess = @()
if ([System.IO.Directory]::Exists($literalTarget)) {
    foreach ($f in [System.IO.Directory]::GetFiles($literalTarget)) {
        $itemsToProcess += $f
    }
} else {
    $itemsToProcess = @($TargetContextPath)
}

if ($itemsToProcess.Count -eq 0) {
    Write-Output "No files found to process."
    return
}

$logCollection = New-Object System.Collections.Generic.List[PSCustomObject]
Write-Output ">>> Launching Character Replacement on: $TargetContextPath"

# Structured template padding alignment row required to maintain data schema consistency
$logCollection.Add([PSCustomObject]@{
    OriginalName = "DUMMY_PAD"
    CurrentName  = "DUMMY_PAD"
    CurrentPath  = "DUMMY_PAD"
})

# Step 2: Loop through targets and replace strings
foreach ($itemPath in $itemsToProcess) {
    try {
        $workingPath = $itemPath
        if ($workingPath.StartsWith("\\?\\")) { $workingPath = $workingPath.Substring(4) }

        $itemName = [System.IO.Path]::GetFileName($workingPath)
        $parentDir = [System.IO.Path]::GetDirectoryName($workingPath)
        
        # CASE-INSENSITIVE CHECK: IndexOf string match checking with OrdinalIgnoreCase flag
        if ($itemName.IndexOf($fromString, [System.StringComparison]::OrdinalIgnoreCase) -gt -1) {
            # CASE-INSENSITIVE REPLACEMENT: Replaces all matching instances dynamically
            $newItemName = [regex]::Replace($itemName, [regex]::Escape($fromString), $toString, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            
            # Swapped Join-Path with clear robust string combination mechanism
            $finalDestinationPath = [System.IO.Path]::Combine($parentDir, $newItemName)

            $counter = 1
            $ext = [System.IO.Path]::GetExtension($newItemName)
            $nameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($newItemName)

            while ([System.IO.File]::Exists((Get-LiteralWin32Path $finalDestinationPath))) {
                $finalDestinationPath = [System.IO.Path]::Combine($parentDir, "$nameNoExt-$counter$ext")
                $counter++
            }

            $literalSource = Get-LiteralWin32Path $workingPath
            $literalDest = Get-LiteralWin32Path $finalDestinationPath

            if ($literalSource -ne $literalDest) {
                [System.IO.File]::Move($literalSource, $literalDest)
            }
            
            $assignedNewName = [System.IO.Path]::GetFileName($finalDestinationPath)
            Write-Output "Renamed: $itemName -> $assignedNewName"
            
            [void]$logCollection.Add([PSCustomObject]@{
                OriginalName = $itemName
                CurrentName  = $assignedNewName
                CurrentPath  = $finalDestinationPath
            })
        }
    } catch {
        Write-Output "Failed to rename '$([System.IO.Path]::GetFileName($itemPath))': $_"
    }
}

if ($logCollection.Count -gt 1) {
    $csvBuilder = New-Object System.Text.StringBuilder
    [void]$csvBuilder.AppendLine('"OriginalName","CurrentName","CurrentPath"')
    foreach ($row in $logCollection) {
        [void]$csvBuilder.AppendLine("""$($row.OriginalName)"",""$($row.CurrentName)"",""$($row.CurrentPath)""")
    }
    [System.IO.File]::WriteAllText((Get-LiteralWin32Path $UndoLogPath), $csvBuilder.ToString(), [System.Text.Encoding]::UTF8)
    Write-Output ">>> Operation Complete. $($logCollection.Count - 1) file(s) modified."
    
    # DIRECT ENGINE VIEWPORT INJECTION MUTATION (Forces full UI panel synchronization)
    $activeTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $Global:DriveExplorerSession.LeftTreeInstance } else { $Global:DriveExplorerSession.RightTreeInstance }
    if ($activeTree -and $activeTree.SelectedNode) {
        $activeTree.SelectedNode.Nodes.Clear()
        Load-Children $activeTree.SelectedNode $activeTree.SelectedNode.Tag.FullName
    }
} else {
    Write-Output ">>> No file modifications were made."
}