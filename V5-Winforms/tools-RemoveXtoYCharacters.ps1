# tools-RemoveXtoYCharacters.ps1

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
$MenuItemText     = "Remove X to Y Characters..."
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
                            # Bypassed Join-Path here to prevent drive evaluation failures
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
# POPUP DIALOG WINDOW CREATION (Expanded Boundaries For Long Filenames)
# ------------------------------------------------------------------------------
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$displaySampleName = [System.IO.Path]::GetFileName($TargetContextPath)
if ([System.IO.Directory]::Exists($literalTarget)) {
    $sampledFiles = [System.IO.Directory]::GetFiles($literalTarget)
    if ($sampledFiles.Count -gt 0) {
        $firstSample = $sampledFiles[0]
        if ($firstSample.StartsWith("\\?\\")) { $firstSample = $firstSample.Substring(4) }
        $displaySampleName = [System.IO.Path]::GetFileName($firstSample)
    }
}

$promptForm = New-Object System.Windows.Forms.Form
$promptForm.Text = "Remove Range"
$promptForm.Size = New-Object System.Drawing.Size(520, 240)
$promptForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$promptForm.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
$promptForm.MaximizeBox = $false
$promptForm.MinimizeBox = $false
$promptForm.TopMost = $true

# Start Index (X) Input elements
$labelX = New-Object System.Windows.Forms.Label
$labelX.Text = "From Character Index (X):"
$labelX.Location = New-Object System.Drawing.Point(20, 22)
$labelX.Size = New-Object System.Drawing.Size(140, 20)
[void]$promptForm.Controls.Add($labelX)

$numX = New-Object System.Windows.Forms.NumericUpDown
$numX.Location = New-Object System.Drawing.Point(170, 20)
$numX.Size = New-Object System.Drawing.Size(80, 20)
$numX.Minimum = 1
$numX.Maximum = 1000
$numX.Value = 1
[void]$promptForm.Controls.Add($numX)

# End Index (Y) Input elements
$labelY = New-Object System.Windows.Forms.Label
$labelY.Text = "To Character Index (Y):"
$labelY.Location = New-Object System.Drawing.Point(20, 54)
$labelY.Size = New-Object System.Drawing.Size(140, 20)
[void]$promptForm.Controls.Add($labelY)

$numY = New-Object System.Windows.Forms.NumericUpDown
$numY.Location = New-Object System.Drawing.Point(170, 52)
$numY.Size = New-Object System.Drawing.Size(80, 20)
$numY.Minimum = 1
$numY.Maximum = 1000
$numY.Value = 1
[void]$promptForm.Controls.Add($numY)

# Preview Header Block
$labelPreviewHeading = New-Object System.Windows.Forms.Label
$labelPreviewHeading.Text = "Preview:"
$labelPreviewHeading.Location = New-Object System.Drawing.Point(20, 88)
$labelPreviewHeading.Size = New-Object System.Drawing.Size(460, 18)
$labelPreviewHeading.Font = New-Object System.Drawing.Font($labelPreviewHeading.Font, [System.Drawing.FontStyle]::Bold)
[void]$promptForm.Controls.Add($labelPreviewHeading)

$labelPreviewValue = New-Object System.Windows.Forms.Label
$labelPreviewValue.Text = ""
$labelPreviewValue.Location = New-Object System.Drawing.Point(20, 106)
$labelPreviewValue.Size = New-Object System.Drawing.Size(460, 50)
$labelPreviewValue.TextAlign = [System.Drawing.ContentAlignment]::TopLeft
$labelPreviewValue.ForeColor = [System.Drawing.Color]::DarkGreen
$labelPreviewValue.Font = New-Object System.Drawing.Font($labelPreviewValue.Font, [System.Drawing.FontStyle]::Bold)
[void]$promptForm.Controls.Add($labelPreviewValue)

# OK Button
$btnOk = New-Object System.Windows.Forms.Button
$btnOk.Text = "OK"
$btnOk.Location = New-Object System.Drawing.Point(320, 165)
$btnOk.Size = New-Object System.Drawing.Size(75, 25)
$btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
$promptForm.AcceptButton = $btnOk
[void]$promptForm.Controls.Add($btnOk)

# Cancel Button
$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = "Cancel"
$btnCancel.Location = New-Object System.Drawing.Point(405, 165)
$btnCancel.Size = New-Object System.Drawing.Size(75, 25)
$btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
$promptForm.CancelButton = $btnCancel
[void]$promptForm.Controls.Add($btnCancel)

# ------------------------------------------------------------------------------
# REUSABLE LIVE STRING-SLICE COMPILER ENGINE
# ------------------------------------------------------------------------------
$UpdateLivePreview = {
    $xVal = [int]$numX.Value
    $yVal = [int]$numY.Value
    
    if ($yVal -lt $xVal) {
        $labelPreviewValue.Text = "<Error: Index Y cannot be less than X>"
        $labelPreviewValue.ForeColor = [System.Drawing.Color]::OrangeRed
        $btnOk.Enabled = $false
        return
    } else {
        $btnOk.Enabled = $true
    }

    $sampleExt = [System.IO.Path]::GetExtension($displaySampleName)
    $sampleBase = [System.IO.Path]::GetFileNameWithoutExtension($displaySampleName)

    if ($sampleBase.Length -ge $xVal) {
        $start0 = $xVal - 1
        $end0 = $yVal - 1
        if ($end0 -ge $sampleBase.Length) {
            $end0 = $sampleBase.Length - 1
        }
        $diff = ($end0 - $start0) + 1
        
        $previewBase = $sampleBase.Remove($start0, $diff)
        if ([System.String]::IsNullOrWhiteSpace($previewBase)) {
            $labelPreviewValue.Text = "<Error: Name Cannot Be Empty>"
            $labelPreviewValue.ForeColor = [System.Drawing.Color]::Red
            $btnOk.Enabled = $false
        } else {
            $labelPreviewValue.Text = $previewBase + $sampleExt
            $labelPreviewValue.ForeColor = [System.Drawing.Color]::DarkGreen
        }
    } else {
        $labelPreviewValue.Text = "<Index X exceeds length>"
        $labelPreviewValue.ForeColor = [System.Drawing.Color]::OrangeRed
        $btnOk.Enabled = $false
    }
}

$numX.Add_ValueChanged({ $UpdateLivePreview.Invoke() })
$numY.Add_ValueChanged({ $UpdateLivePreview.Invoke() })

$UpdateLivePreview.Invoke()

if ($promptForm.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
    Write-Output "Operation cancelled by user."
    return
}

$fromIndex = [int]$numX.Value
$toIndex   = [int]$numY.Value

# ------------------------------------------------------------------------------
# DISK EVALUATION & RANGE REMOVAL LOOP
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
Write-Output ">>> Processing Rename Operation (Removing character index range $fromIndex to $toIndex)..."

# Structured alignment row required to conform cleanly with common utility log loaders
$logCollection.Add([PSCustomObject]@{
    OriginalName = "DUMMY_PAD"
    CurrentName  = "DUMMY_PAD"
    CurrentPath  = "DUMMY_PAD"
})

foreach ($filePath in $filesToProcess) {
    $workingPath = $filePath
    if ($workingPath.StartsWith("\\?\\")) { $workingPath = $workingPath.Substring(4) }

    $oldName = [System.IO.Path]::GetFileName($workingPath)
    $extension = [System.IO.Path]::GetExtension($workingPath)
    $nameWithoutExt = [System.IO.Path]::GetFileNameWithoutExtension($workingPath)
    
    if ($nameWithoutExt.Length -ge $fromIndex) {
        try {
            $startIndex0 = $fromIndex - 1
            $endIndex0 = $toIndex - 1
            if ($endIndex0 -ge $nameWithoutExt.Length) {
                $endIndex0 = $nameWithoutExt.Length - 1
            }
            
            $countToRemove = ($endIndex0 - $startIndex0) + 1
            $newNameWithoutExt = $nameWithoutExt.Remove($startIndex0, $countToRemove)
            $newName = $newNameWithoutExt + $extension

            if ([System.String]::IsNullOrWhiteSpace($newNameWithoutExt)) {
                Write-Output "Skipped (Operation would result in empty name): $oldName"
                continue
            }
            
            $parentDir = [System.IO.Path]::GetDirectoryName($workingPath)
            # Replaced Join-Path with robust pure string combination framework
            $newFullPath = [System.IO.Path]::Combine($parentDir, $newName)
            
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
            Write-Output "Failed to process range for $oldName : $_"
        }
    } else {
        Write-Output "Skipped (Filename without extension is too short): $oldName"
    }
}

if ($logCollection.Count -gt 1) {
    $csvData = New-Object System.Text.StringBuilder
    [void]$csvData.AppendLine('"OriginalName","CurrentName","CurrentPath"')
    foreach ($row in $logCollection) {
        [void]$csvData.AppendLine("""$($row.OriginalName)"",""$($row.CurrentName)"",""$($row.CurrentPath)""")
    }
    [System.IO.File]::WriteAllText((Get-LiteralWin32Path $UndoLogPath), $csvData.ToString(), [System.Text.Encoding]::UTF8)
    Write-Output ">>> Operation Complete. $($logCollection.Count - 1) file(s) modified."
    
    # DIRECT ENGINE VIEWPORT INJECTION MUTATION (Instantly refreshes tracking context trees)
    $activeTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $Global:DriveExplorerSession.LeftTreeInstance } else { $Global:DriveExplorerSession.RightTreeInstance }
    if ($activeTree -and $activeTree.SelectedNode) {
        $activeTree.SelectedNode.Nodes.Clear()
        Load-Children $activeTree.SelectedNode $activeTree.SelectedNode.Tag.FullName
    }
} else {
    Write-Output ">>> No file modifications were made."
}