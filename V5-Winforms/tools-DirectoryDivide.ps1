# tools-DirectoryDivide.ps1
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
$MenuItemText     = "Directory Divide..."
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
        Write-Output ">>> Starting Rollback: Un-dividing folder batches..."
        
        # Read the file matrix safely via common framework utilities
        $lines = [System.IO.File]::ReadAllLines((Get-LiteralWin32Path $UndoLogPath)) | ForEach-Object { $_.Trim() } | Where-Object { $_ }
        $createdFolders = New-Object System.Collections.Generic.HashSet[string]

        if ($lines.Count -gt 1) {
            # Loop backward to safely move files back out to the parent root before cleaning folders
            for ($i = $lines.Count - 1; $i -ge 1; $i--) {
                # $columns = $lines[$i].Split(",") | ForEach-Object { $_.Trim('"') }
		# Splits by comma only if it's followed by an even number of quotes (outside quotes)
		$columns = [regex]::Split($lines[$i], ',(?=(?:[^"]*"[^"]*")*[^"]*$)') | ForEach-Object { $_.Trim().Trim('"') }
                if ($columns.Count -ge 2) {
                    # Standard Framework Layout: Action = CurrentPath, TargetPath = OriginalPath
                    $currentPath  = $columns[0]
                    $originalPath = $columns[1]

                    $literalCurrent = Get-LiteralWin32Path $currentPath
                    if ([System.IO.File]::Exists($literalCurrent)) {
                        try {
                            $literalOriginal = Get-LiteralWin32Path $originalPath
                            [System.IO.File]::Move($literalCurrent, $literalOriginal)
                            
                            # Track the parent batch directory that was holding this file
                            $batchFolder = [System.IO.Path]::GetDirectoryName($currentPath)
                            [void]$createdFolders.Add($batchFolder)
                        } catch {
                            Write-Output "ERROR moving file back during rollback: $_"
                        }
                    }
                }
            }

            # Clean up empty generated batch folders safely
            foreach ($folder in $createdFolders) {
                $literalFolder = Get-LiteralWin32Path $folder
                if ([System.IO.Directory]::Exists($literalFolder) -and ([System.IO.Directory]::GetFileSystemEntries($literalFolder).Count -eq 0)) {
                    try {
                        [System.IO.Directory]::Delete($literalFolder)
                        Write-Output "Removed empty batch folder: [ $([System.IO.Path]::GetFileName($folder)) ]"
                    } catch {
                        # Suppress system folder locks if active in windows file explorer
                    }
                }
            }
        }
        
        # DIRECT ENGINE VIEWPORT INJECTION MUTATION (Forces tree model normalization post-rollback)
        $activeTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $Global:DriveExplorerSession.LeftTreeInstance } else { $Global:DriveExplorerSession.RightTreeInstance }
        if ($activeTree -and $activeTree.SelectedNode) {
            $activeTree.SelectedNode.Nodes.Clear()
            # Reload children against the original root node path frame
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
if (-not [System.IO.Directory]::Exists((Get-LiteralWin32Path $TargetContextPath))) {
    Write-Output "Error: Target directory path does not exist."
    return
}

# ------------------------------------------------------------------------------
# POPUP DIALOG WINDOW CREATION (Batch Size Picker)
# ------------------------------------------------------------------------------
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$promptForm = New-Object System.Windows.Forms.Form
$promptForm.Text = "Directory Divide"
$promptForm.Size = New-Object System.Drawing.Size(300, 160)
$promptForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$promptForm.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
$promptForm.MaximizeBox = $false
$promptForm.MinimizeBox = $false
$promptForm.TopMost = $true

$labelMsg = New-Object System.Windows.Forms.Label
$labelMsg.Text = "Files per batch folder:"
$labelMsg.Location = New-Object System.Drawing.Point(20, 22)
$labelMsg.Size = New-Object System.Drawing.Size(140, 20)
[void]$promptForm.Controls.Add($labelMsg)

$numBatch = New-Object System.Windows.Forms.NumericUpDown
$numBatch.Location = New-Object System.Drawing.Point(165, 20)
$numBatch.Size = New-Object System.Drawing.Size(95, 20)
$numBatch.Minimum = 1
$numBatch.Maximum = 1000000
$numBatch.Value = 100
[void]$promptForm.Controls.Add($numBatch)

$btnOk = New-Object System.Windows.Forms.Button
$btnOk.Text = "OK"
$btnOk.Location = New-Object System.Drawing.Point(105, 75)
$btnOk.Size = New-Object System.Drawing.Size(75, 25)
$btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
$promptForm.AcceptButton = $btnOk
[void]$promptForm.Controls.Add($btnOk)

$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = "Cancel"
$btnCancel.Location = New-Object System.Drawing.Point(185, 75)
$btnCancel.Size = New-Object System.Drawing.Size(75, 25)
$btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
$promptForm.CancelButton = $btnCancel
[void]$promptForm.Controls.Add($btnCancel)

if ($promptForm.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
    Write-Output "Operation cancelled by user."
    return
}

$batchSize = [int]$numBatch.Value

# ------------------------------------------------------------------------------
# BATCH DIVISION PROCESSING ENGINE
# ------------------------------------------------------------------------------
# Gather files only (ignoring folders), sorted alphabetically by name
$filesToProcess = [System.IO.Directory]::GetFiles((Get-LiteralWin32Path $TargetContextPath)) | Sort-Object

$totalFiles = $filesToProcess.Count
if ($totalFiles -eq 0) {
    Write-Output ">>> No files found inside directory to partition."
    return
}

# Determine necessary folder count and required zero-padding length dynamically
$totalFoldersRequired = [Math]::Ceiling($totalFiles / $batchSize)
$paddingLength = $totalFoldersRequired.ToString().Length
if ($paddingLength -lt 2) { $paddingLength = 2 } # Minimum format "folder01"

$logCollection = New-Object System.Collections.Generic.List[PSCustomObject]
Write-Output ">>> Launching Division Engine. Splitting $totalFiles files into groups of $batchSize..."

# Add a template-compliant pad row to keep standard file array loading consistent
$logCollection.Add([PSCustomObject]@{
    Action     = "DUMMY_PAD"
    TargetPath = "DUMMY_PAD"
    BackupPath = ""
    Metadata   = ""
})

$fileCounter = 0
$folderIndex = 1

while ($fileCounter -lt $totalFiles) {
    # Generate the padded folder string name via pure .NET to entirely avoid path engine drive null errors
    $folderNameString = "folder" + $folderIndex.ToString().PadLeft($paddingLength, '0')
    $batchDirectoryPath = [System.IO.Path]::Combine($TargetContextPath, $folderNameString)
    $literalBatchDir = Get-LiteralWin32Path $batchDirectoryPath
    
    # Materialize directory branch if it hasn't been instantiated yet
    if (-not [System.IO.Directory]::Exists($literalBatchDir)) {
        [void][System.IO.Directory]::CreateDirectory($literalBatchDir)
    }

    # Slice the collection window for the current batch
    for ($i = 0; $i -lt $batchSize -and $fileCounter -lt $totalFiles; $i++) {
        $sourceFilePath = $filesToProcess[$fileCounter]
        
        # strip internal prefix formatting if returned raw from GetFiles
        $cleanSourcePath = $sourceFilePath
        if ($cleanSourcePath.StartsWith("\\?\\")) { $cleanSourcePath = $cleanSourcePath.Substring(4) }
        
        $fileName = [System.IO.Path]::GetFileName($cleanSourcePath)
        $destinationFilePath = [System.IO.Path]::Combine($batchDirectoryPath, $fileName)

        try {
            $literalSource = Get-LiteralWin32Path $cleanSourcePath
            $literalDest = Get-LiteralWin32Path $destinationFilePath

            [System.IO.File]::Move($literalSource, $literalDest)
            
            # Map parameters precisely to match common utility log matrix mapping requirements
            [void]$logCollection.Add([PSCustomObject]@{
                Action     = $destinationFilePath
                TargetPath = $cleanSourcePath
                BackupPath = ""
                Metadata   = ""
            })
        } catch {
            Write-Output "Failed to batch move file '$fileName': $_"
        }
        $fileCounter++
    }
    $folderIndex++
}

# Save transaction history map to local log container safely
Save-TransactionLog $logCollection $UndoLogPath

if ($logCollection.Count -gt 1) {
    Write-Output ">>> Operation Complete. Divided $totalFiles file(s) across $($folderIndex - 1) batch containers."
    
    # DIRECT ENGINE VIEWPORT INJECTION MUTATION (Forces tree model synchronization)
    $activeTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $Global:DriveExplorerSession.LeftTreeInstance } else { $Global:DriveExplorerSession.RightTreeInstance }
    if ($activeTree -and $activeTree.SelectedNode) {
        $activeTree.SelectedNode.Nodes.Clear()
        Load-Children $activeTree.SelectedNode $activeTree.SelectedNode.Tag.FullName
    }
} else {
    Write-Output ">>> No operations were performed."
}