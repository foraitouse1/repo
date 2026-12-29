# tools-RemoveNCharacters.ps1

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
$MenuItemText     = "Remove N Characters..."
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

# ------------------------------------------------------------------------------
# POPUP DIALOG WINDOW CREATION (Prompt for N Count)
# ------------------------------------------------------------------------------
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$promptForm = New-Object System.Windows.Forms.Form
$promptForm.Text = "Remove N Characters"
$promptForm.Size = New-Object System.Drawing.Size(280, 140)
$promptForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$promptForm.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
$promptForm.MaximizeBox = $false
$promptForm.MinimizeBox = $false

$label = New-Object System.Windows.Forms.Label
$label.Text = "Enter number of characters to remove:"
$label.Location = New-Object System.Drawing.Point(15, 15)
$label.Size = New-Object System.Drawing.Size(240, 20)
[void]$promptForm.Controls.Add($label)

$numInput = New-Object System.Windows.Forms.NumericUpDown
$numInput.Location = New-Object System.Drawing.Point(15, 35)
$numInput.Size = New-Object System.Drawing.Size(100, 20)
$numInput.Minimum = 1
$numInput.Maximum = 500
$numInput.Value = 1
[void]$promptForm.Controls.Add($numInput)

$btnOk = New-Object System.Windows.Forms.Button
$btnOk.Text = "OK"
$btnOk.Location = New-Object System.Drawing.Point(100, 70)
$btnOk.Size = New-Object System.Drawing.Size(75, 25)
$btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
$promptForm.AcceptButton = $btnOk
[void]$promptForm.Controls.Add($btnOk)

$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = "Cancel"
$btnCancel.Location = New-Object System.Drawing.Point(180, 70)
$btnCancel.Size = New-Object System.Drawing.Size(75, 25)
$btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
$promptForm.CancelButton = $btnCancel
[void]$promptForm.Controls.Add($btnCancel)

$promptForm.TopMost = $true

if ($promptForm.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
    Write-Output "Operation cancelled by user."
    return
}

$charCountToRemove = [int]$numInput.Value

# ------------------------------------------------------------------------------
# DISK EVALUATION & BULK RENAME LOOP
# ------------------------------------------------------------------------------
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
Write-Output ">>> Processing Rename Operation (Removing first $charCountToRemove characters)..."

# Structured template padding alignment row required to maintain data schema consistency
$logCollection.Add([PSCustomObject]@{
    OriginalName = "DUMMY_PAD"
    CurrentName  = "DUMMY_PAD"
    CurrentPath  = "DUMMY_PAD"
})

foreach ($filePath in $filesToProcess) {
    $workingPath = $filePath
    if ($workingPath.StartsWith("\\?\\")) { $workingPath = $workingPath.Substring(4) }
    
    $oldName = [System.IO.Path]::GetFileName($workingPath)
    
    if ($oldName.Length -gt $charCountToRemove) {
        $newName = $oldName.Substring($charCountToRemove)
        $parentDir = [System.IO.Path]::GetDirectoryName($workingPath)
        
        # Swapped Join-Path with clear robust string combination mechanism
        $newFullPath = [System.IO.Path]::Combine($parentDir, $newName)
        
        try {
            $literalSource = Get-LiteralWin32Path $workingPath
            $literalDest = Get-LiteralWin32Path $newFullPath

            if ($literalSource -ne $literalDest) {
                [System.IO.File]::Move($literalSource, $literalDest)
            }
            Write-Output "Renamed: $oldName -> $newName"
            
            [void]$logCollection.Add([PSCustomObject]@{
                OriginalName = $oldName
                CurrentName  = $newName
                CurrentPath  = $newFullPath
            })
        } catch {
            Write-Output "Failed to rename $oldName : $_"
        }
    } else {
        Write-Output "Skipped (Name is too short to remove $charCountToRemove chars): $oldName"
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