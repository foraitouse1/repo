# DriveExplorer.ps1
# ==============================================================================
# MAIN DRIVE EXPLORER CORE ENGINE (FULL CORE SCRIPT INTEGRATION)
# ==============================================================================
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName Microsoft.VisualBasic

# Native Windows API Call to capture keyboard buffer interrupts directly
$Signatures = @'
[DllImport("user32.dll")]
public static extern short GetKeyState(int nVirtKey);
'@
$KeyboardAPI = Add-Type -MemberDefinition $Signatures -Name "NativeKeyboard" -Namespace "Win32" -PassThru

# Dot-source the correct common utility script name
. (Join-Path $PSScriptRoot "util-Common.ps1")
$ConfigFile = Join-Path $PSScriptRoot "config.properties"

# ==============================================================================
# PERMANENT CROSS-PANEL COMMUNICATIONS BUS (Accessible by external scripts)
# ==============================================================================
$Global:DriveExplorerSession = @{
    LeftTreeInstance     = $null 
    RightTreeInstance    = $null
    LeftSelectedPath     = $null
    RightSelectedPath    = $null
    ActiveContextTree    = $null  
    ClipboardData        = $null  
    ClipboardAction      = $null  
    ClipboardOriginPanel = $null  
    LastScriptPath       = $null
    LastUndoLogPath      = $null
}

# Explicit Tracking Lists for Tracking Multi-Selection Ranges Across Tree UI Panels
$script:SelectedLeftNodes = New-Object System.Collections.Generic.List[System.Windows.Forms.TreeNode]
$script:SelectedRightNodes = New-Object System.Collections.Generic.List[System.Windows.Forms.TreeNode]

# Permanent Selection Anchor Nodes for Windows-style Shift-Range Selections
$script:LeftAnchorNode = $null
$script:RightAnchorNode = $null

# Dot-source auxiliary functional components safely
. (Join-Path $PSScriptRoot "DriveExplorer-Configuration.ps1")
. (Join-Path $PSScriptRoot "DriveExplorer-Selection.ps1")
. (Join-Path $PSScriptRoot "DriveExplorer-Navigation.ps1")

# ==============================================================================
# ENGINE SETUP & APPLICATION FORM INSTANCE
# ==============================================================================
$mainForm = New-Object System.Windows.Forms.Form
$mainForm.Text = "Drive Explorer"
$Configuration.LoadFrameProperties.Invoke($mainForm)

$mainForm.Add_FormClosing({
    if ($mainForm.WindowState -eq [System.Windows.Forms.FormWindowState]::Normal) {
        $Configuration.SaveFrameProperties.Invoke($mainForm.Width, $mainForm.Height, $mainForm.Left, $mainForm.Top)
    } elseif ($mainForm.WindowState -eq [System.Windows.Forms.FormWindowState]::Maximized) {
        $Configuration.SaveFrameProperties.Invoke($mainForm.RestoreBounds.Width, $mainForm.RestoreBounds.Height, $mainForm.RestoreBounds.Left, $mainForm.RestoreBounds.Top)
    }
    if ([System.IO.Directory]::Exists($PSScriptRoot)) {
        foreach ($file in [System.IO.Directory]::GetFiles($PSScriptRoot, "undo-*.log")) {
            try {
                if ([System.IO.File]::Exists($file)) {
                    $lines = [System.IO.File]::ReadAllLines($file) | Where-Object { $_.Trim() }
                    if ($lines.Count -le 1) { [System.IO.File]::Delete($file) }
                }
            } catch {}
        }
    }
})

$splitContainer = New-Object System.Windows.Forms.SplitContainer
$splitContainer.Dock = [System.Windows.Forms.DockStyle]::Fill
$splitContainer.Orientation = [System.Windows.Forms.Orientation]::Horizontal
$mainForm.Controls.Add($splitContainer)

$treeSplit = New-Object System.Windows.Forms.SplitContainer
$treeSplit.Dock = [System.Windows.Forms.DockStyle]::Fill
$treeSplit.Orientation = [System.Windows.Forms.Orientation]::Vertical
$treeSplit.BorderStyle = [System.Windows.Forms.BorderStyle]::Fixed3D
$splitContainer.Panel1.Controls.Add($treeSplit)

$leftTree = New-Object System.Windows.Forms.TreeView
$leftTree.Dock = [System.Windows.Forms.DockStyle]::Fill
$leftTree.HideSelection = $false
$treeSplit.Panel1.Controls.Add($leftTree)

$rightTree = New-Object System.Windows.Forms.TreeView
$rightTree.Dock = [System.Windows.Forms.DockStyle]::Fill
$rightTree.HideSelection = $false
$treeSplit.Panel2.Controls.Add($rightTree)

$Global:DriveExplorerSession.LeftTreeInstance  = $leftTree
$Global:DriveExplorerSession.RightTreeInstance = $rightTree

$logConsole = New-Object System.Windows.Forms.TextBox
$logConsole.Dock = [System.Windows.Forms.DockStyle]::Fill
$logConsole.Multiline = $true
$logConsole.ReadOnly = $true
$logConsole.ScrollBars = [System.Windows.Forms.ScrollBars]::Both
$logConsole.WordWrap = $false
$splitContainer.Panel2.Controls.Add($logConsole)

$logContextMenu = New-Object System.Windows.Forms.ContextMenuStrip
$clearLogItem = New-Object System.Windows.Forms.ToolStripMenuItem("Clear Log Area")
$clearLogItem.add_Click({ $logConsole.Clear() })
[void]$logContextMenu.Items.Add($clearLogItem)
$logConsole.ContextMenuStrip = $logContextMenu

$splitContainer.FixedPanel = [System.Windows.Forms.FixedPanel]::Panel2 
$splitContainer.SplitterDistance = $mainForm.ClientSize.Height - 150   

$global:UndoTransactionStack = New-Object System.Collections.Generic.Stack[PSCustomObject]

$imageList = New-Object System.Windows.Forms.ImageList
$imageList.ImageSize = New-Object System.Drawing.Size(16, 16)

$bmpFolder = New-Object System.Drawing.Bitmap(16, 16)
$gFolder = [System.Drawing.Graphics]::FromImage($bmpFolder)
$gFolder.Clear([System.Drawing.Color]::Transparent)
$gFolder.FillRectangle([System.Drawing.Brushes]::Orange, 1, 4, 14, 10)
$gFolder.FillRectangle([System.Drawing.Brushes]::DarkOrange, 1, 2, 6, 3)
$gFolder.Dispose()

$bmpFile = New-Object System.Drawing.Bitmap(16, 16)
$gFile = [System.Drawing.Graphics]::FromImage($bmpFile)
$gFile.Clear([System.Drawing.Color]::Transparent)
$gFile.FillRectangle([System.Drawing.Brushes]::LightSteelBlue, 3, 1, 10, 14)
$gFile.DrawRectangle([System.Drawing.Pens]::SlateGray, 3, 1, 10, 14)
$gFile.Dispose()

[void]$imageList.Images.Add($bmpFolder) 
[void]$imageList.Images.Add($bmpFile)    

$leftTree.ImageList = $imageList
$rightTree.ImageList = $imageList

$rightClickMenu = New-Object System.Windows.Forms.ContextMenuStrip
$leftTree.ContextMenuStrip = $rightClickMenu
$rightTree.ContextMenuStrip = $rightClickMenu

function Write-Log([string]$message) {
    $timestamp = Get-Date -Format "HH:mm:ss"
    $logConsole.AppendText("[$timestamp] $message`r`n")
}

# ==============================================================================
# BASE NAVIGATION & FIXED TRANSACTION MENU REGISTRATION
# ==============================================================================
$refresh    = New-Object System.Windows.Forms.ToolStripMenuItem("Refresh")
$openFile   = New-Object System.Windows.Forms.ToolStripMenuItem("Open")
$copyItem   = New-Object System.Windows.Forms.ToolStripMenuItem("Copy")
$cutItem    = New-Object System.Windows.Forms.ToolStripMenuItem("Cut")
$pasteItem  = New-Object System.Windows.Forms.ToolStripMenuItem("Paste")
$deleteItem = New-Object System.Windows.Forms.ToolStripMenuItem("Delete")

$pasteItem.Enabled = $false

$undoLastOperation = New-Object System.Windows.Forms.ToolStripMenuItem("Undo Last Operation")
$undoLastOperation.Enabled = $false 
$undoLastOperation.Font = New-Object System.Drawing.Font($undoLastOperation.Font, [System.Drawing.FontStyle]::Bold)

# ------------------------------------------------------------------------------
# ATTACH BUILT-IN DELETE SUB-SYSTEM TO MENU TRIGGER
# ------------------------------------------------------------------------------
$deleteItem.Add_Click({
    $isLeft = ($Global:DriveExplorerSession.ActiveContextTree -eq "Left")
    $activeList = if ($isLeft) { $script:SelectedLeftNodes } else { $script:SelectedRightNodes }

    $targetPaths = @()
    if ($activeList.Count -gt 0) {
        $targetPaths = $activeList | ForEach-Object { if ($_.Tag) { $_.Tag.FullName } } | Select-Object -Unique
    }

    if ($targetPaths.Count -eq 0) {
        Write-Log "Warning: No items highlighted for delete processing."
        return
    }

    $dialog = New-Object System.Windows.Forms.Form
    $dialog.Text = "Confirm Delete Operation"
    $dialog.Size = New-Object System.Drawing.Size(440, 260)
    $dialog.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $dialog.MaximizeBox = $false
    $dialog.MinimizeBox = $false
    $dialog.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = "Are You Sure? The following item(s) will be sent to the Recycle Bin:"
    $lbl.Location = New-Object System.Drawing.Point(15, 15)
    $lbl.Size = New-Object System.Drawing.Size(400, 20)
    [void]$dialog.Controls.Add($lbl)

    $lst = New-Object System.Windows.Forms.ListBox
    $lst.Location = New-Object System.Drawing.Point(15, 40)
    $lst.Size = New-Object System.Drawing.Size(395, 84)
    $lst.ScrollAlwaysVisible = $true
    foreach ($path in $targetPaths) { [void]$lst.Items.Add($path) }
    [void]$dialog.Controls.Add($lst)

    $btnYes = New-Object System.Windows.Forms.Button
    $btnYes.Text = "Yes"
    $btnYes.Location = New-Object System.Drawing.Point(110, 150)
    $btnYes.Size = New-Object System.Drawing.Size(100, 30)
    $btnYes.DialogResult = [System.Windows.Forms.DialogResult]::Yes
    [void]$dialog.Controls.Add($btnYes)

    $btnNo = New-Object System.Windows.Forms.Button
    $btnNo.Text = "No"
    $btnNo.Location = New-Object System.Drawing.Point(220, 150)
    $btnNo.Size = New-Object System.Drawing.Size(100, 30)
    $btnNo.DialogResult = [System.Windows.Forms.DialogResult]::No
    [void]$dialog.Controls.Add($btnNo)

    $dialog.AcceptButton = $btnYes
    $dialog.CancelButton = $btnNo
    
    $confirm = $dialog.ShowDialog()
    $dialog.Dispose()
    
    if ($confirm -eq [System.Windows.Forms.DialogResult]::Yes) {
        $affectedParents = New-Object System.Collections.Generic.HashSet[string]
        
        foreach ($path in $targetPaths) {
            if ([string]::IsNullOrEmpty($path)) { continue }
            
            $parentDir = [System.IO.Path]::GetDirectoryName($path)
            if ($parentDir) { [void]$affectedParents.Add($parentDir) }
            
            try {
                if ([System.IO.File]::Exists($path) -or [System.IO.Directory]::Exists($path)) {
                    Write-Log "Moving artifact to Recycle Bin: $path"
                    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path, 'OnlyErrorDialogs', 'SendToRecycleBin') 2>$null
                    if ([System.IO.Directory]::Exists($path)) {
                        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($path, 'OnlyErrorDialogs', 'SendToRecycleBin')
                    }
                }
            } catch {
                Write-Log "Critical Failure dropping target artifact pipeline: $path. Exception: $_"
            }
        }

        if ($affectedParents.Count -gt 0) {
            $refreshPathsScriptBlock = {
                param($nodes, $pathsToFind, $cmd)
                foreach ($node in $nodes) {
                    if ($node.Tag -and $pathsToFind.Contains($node.Tag.FullName)) {
                        $node.Nodes.Clear()
                        Load-Children $node $node.Tag.FullName
                        $node.Expand()
                    }
                    if ($node.Nodes.Count -gt 0) {
                        Invoke-Command $cmd -ArgumentList $node.Nodes, $pathsToFind, $cmd
                    }
                }
            }
            
            $leftTree.BeginUpdate()
            Invoke-Command $refreshPathsScriptBlock -ArgumentList $leftTree.Nodes, $affectedParents, $refreshPathsScriptBlock
            $leftTree.EndUpdate()

            $rightTree.BeginUpdate()
            Invoke-Command $refreshPathsScriptBlock -ArgumentList $rightTree.Nodes, $affectedParents, $refreshPathsScriptBlock
            $rightTree.EndUpdate()
        }
    }
})

# ------------------------------------------------------------------------------
# DYNAMIC EXTERNAL TOOL ENGINE & HISTORY MULTI-SELECTION LOOP ROUTING
# ------------------------------------------------------------------------------
$dynamicToolsList = New-Object System.Collections.Generic.List[System.Windows.Forms.ToolStripMenuItem]

$dynamicTool_Click = {
    param($sender, $e)
    
    $isLeft = ($Global:DriveExplorerSession.ActiveContextTree -eq "Left")
    $activeTree = if ($isLeft) { $leftTree } else { $rightTree }
    $activeList = if ($isLeft) { $script:SelectedLeftNodes } else { $script:SelectedRightNodes }

    $targetPaths = @()
    if ($activeList.Count -gt 0) {
        $targetPaths = $activeList | ForEach-Object { if ($_.Tag) { $_.Tag.FullName } }
    }

    if ($targetPaths.Count -eq 0) {
        Write-Log "Warning: No valid object paths highlighted for operation execution context."
        return
    }

    $scriptPath = $sender.Tag.ScriptPath
    $canUndo = $sender.Tag.CanUndo

    Write-Log "Executing tool [$($sender.Text)] on $($targetPaths.Count) selected item(s)..."

    foreach ($selectedPath in $targetPaths) {
        if ([string]::IsNullOrEmpty($selectedPath)) { continue }
        Write-Log "Processing target path context location: $selectedPath"

        try {
            if ($canUndo) {
                $tempLogFile = Join-Path $PSScriptRoot "undo-$([Guid]::NewGuid().Guid).log"
                $output = & $scriptPath -TargetContextPath $selectedPath -UndoLogPath $tempLogFile | Out-String
                
                if ([System.IO.File]::Exists($tempLogFile)) {
                    $transaction = [PSCustomObject]@{
                        ToolName   = $sender.Text
                        ScriptPath = $scriptPath
                        LogPath    = $tempLogFile
                        ActiveTree = $activeTree 
                    }
                    $global:UndoTransactionStack.Push($transaction)
                    $undoLastOperation.Enabled = $true
                    $Global:DriveExplorerSession.LastScriptPath = $scriptPath
                    $Global:DriveExplorerSession.LastUndoLogPath = $tempLogFile
                    Write-Log "Changes recorded for: [ $selectedPath ]. Undo track available."
                }
            } else {
                $output = & $scriptPath -TargetContextPath $selectedPath | Out-String
            }
            
            if (-not [System.String]::IsNullOrWhiteSpace($output)) {
                $output.Split("`n") | ForEach-Object {
                    $trimmed = $_.TrimEnd("`r")
                    if ($trimmed) { $logConsole.AppendText("$trimmed`r`n") }
                }
            }
        } catch {
            Write-Log "Error executing dynamic tool script ($($sender.Text)) on target '$selectedPath': $_"
        }
    }
    Refresh-Active-TreeInstance $activeTree
}

try {
    if ([System.IO.Directory]::Exists($PSScriptRoot)) {
        foreach ($file in [System.IO.Directory]::GetFiles($PSScriptRoot, "tools-*.ps1")) {
            try {
                $content = [System.IO.File]::ReadAllText($file)
                $enabledMatch = [regex]::Match($content, '(?m)^\s*\$Enabled\s*=\s*\$(true|false)')
                $isEnabled = if ($enabledMatch.Success) { [System.Boolean]::Parse($enabledMatch.Groups[1].Value) } else { $true }
                
                if (-not $isEnabled) { continue }

                $menuTextMatch = [regex]::Match($content, '(?m)^\s*\[string\]\s*\$MenuItemText\s*=\s*["''](.+?)["'']|(?m)^\s*\$MenuItemText\s*=\s*["''](.+?)["'']')
                $appliesToFileMatch = [regex]::Match($content, '(?m)^\s*\$AppliesToFile\s*=\s*\$(true|false)')
                $appliesToFoldersMatch = [regex]::Match($content, '(?m)^\s*\$AppliesToFolders\s*=\s*\$(true|false)')
                $canUndoMatch = [regex]::Match($content, '(?m)^\s*\$CanUndo\s*=\s*\$(true|false)')
                
                $menuItemText = if ($menuTextMatch.Groups[1].Value) { $menuTextMatch.Groups[1].Value } else { $menuTextMatch.Groups[2].Value }

                if ($menuItemText) {
                    $appliesToFile   = if ($appliesToFileMatch.Success) { [System.Boolean]::Parse($appliesToFileMatch.Groups[1].Value) } else { $true }
                    $appliesToFolder = if ($appliesToFoldersMatch.Success) { [System.Boolean]::Parse($appliesToFoldersMatch.Groups[1].Value) } else { $true }
                    $canUndo         = if ($canUndoMatch.Success) { [System.Boolean]::Parse($canUndoMatch.Groups[1].Value) } else { $false }
                    
                    $dynamicItem = New-Object System.Windows.Forms.ToolStripMenuItem($menuItemText)
                    $dynamicItem.Tag = [PSCustomObject]@{
                        ScriptPath       = $file
                        AppliesToFile    = $appliesToFile
                        AppliesToFolders = $appliesToFolder
                        CanUndo          = $canUndo
                    }
                    $dynamicItem.add_Click($dynamicTool_Click)
                    $dynamicToolsList.Add($dynamicItem)
                }
            } catch {
                Write-Log "Failed parsing metadata from tool script: $file"
            }
        }
    }
} catch {
    Write-Log "Error scanning root tools path room: $_"
}

$sortedDynamicTools = $dynamicToolsList | Sort-Object Text
$menuLayout = New-Object System.Collections.Generic.List[System.Object]
$menuLayout.AddRange(@($refresh, $openFile, $copyItem, $cutItem, $pasteItem, $deleteItem))

if ($sortedDynamicTools.Count -gt 0) {
    [void]$menuLayout.Add("Separator")
    foreach ($toolItem in $sortedDynamicTools) { [void]$menuLayout.Add($toolItem) }
}
[void]$menuLayout.Add("Separator")
[void]$menuLayout.Add($undoLastOperation)

foreach ($item in $menuLayout) {
    if ($item -eq "Separator") {
        [void]$rightClickMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    } else {
        [void]$rightClickMenu.Items.Add($item)
    }
}

# ==============================================================================
# GLOBAL UNDO INVOCATION TRIGGER LOGIC
# ==============================================================================
$undoLastOperation.Add_Click({
    if ($global:UndoTransactionStack.Count -gt 0) {
        $lastJob = $global:UndoTransactionStack.Pop()
        Write-Log "Reversing last operation handled by [ $($lastJob.ToolName) ]..."
        
        # Track original parent folders affected by an undo operation
        $affectedUndoFolders = New-Object System.Collections.Generic.HashSet[string]
        
        try {
            # Inspect the CSV log prior to structural rollback execution to extract original locations
            if ([System.IO.File]::Exists($lastJob.LogPath)) {
                $lines = [System.IO.File]::ReadAllLines($lastJob.LogPath) | Where-Object { $_.Trim() } | Select-Object -Skip 1
                foreach ($line in $lines) {
                    $parts = $line.Split(',') | ForEach-Object { $_.Trim('"').Trim() }
                    if ($parts.Count -ge 4) {
                        $originalFileLocation = $parts[1]
                        $opMeta               = $parts[3]
                        
                        # Only Cut operations move files back to an old location during an Undo
                        if ($opMeta -eq "CutPasteRelocation" -and -not [string]::IsNullOrEmpty($originalFileLocation)) {
                            $parentDir = [System.IO.Path]::GetDirectoryName($originalFileLocation)
                            if ($parentDir) { [void]$affectedUndoFolders.Add($parentDir) }
                        }
                    }
                }
            }

            if ($lastJob.ScriptPath -is [scriptblock]) {
                $undoOutput = & $lastJob.ScriptPath -Undo -UndoLogPath $lastJob.LogPath | Out-String
            } else {
                $undoOutput = & $lastJob.ScriptPath -Undo -UndoLogPath $lastJob.LogPath | Out-String
            }
            if (-not [System.String]::IsNullOrWhiteSpace($undoOutput)) {
                $undoOutput.Split("`n") | ForEach-Object {
                    $trimmed = $_.TrimEnd("`r")
                    if ($trimmed) { $logConsole.AppendText("$trimmed`r`n") }
                }
            }
            if ([System.IO.File]::Exists($lastJob.LogPath)) { [System.IO.File]::Delete($lastJob.LogPath) }
            Write-Log "Rollback processing completed successfully."
        } catch {
            Write-Log "Error occurred executing rollback transaction processing routine: $_"
        }
        
        $undoLastOperation.Enabled = ($global:UndoTransactionStack.Count -gt 0)
        
        # 1. REFRESH DESTINATION PANEL (The active tree at the time of the paste)
        $targetTree = $lastJob.ActiveTree
        if (-not $targetTree) { $targetTree = $leftTree }
        
        $isLeft = ($targetTree -eq $leftTree)
        $activeList = if ($isLeft) { $script:SelectedLeftNodes } else { $script:SelectedRightNodes }
        $selectedNode = if ($activeList.Count -gt 0) { $activeList[-1] } else { $null }

        if ($selectedNode) {
            $targetTree.BeginUpdate()
            $targetToRefresh = if ($selectedNode.Tag -and (-not $selectedNode.Tag.Attributes.HasFlag([System.IO.FileAttributes]::Directory))) {
                $selectedNode.Parent
            } else {
                $selectedNode
            }
            if ($targetToRefresh -and $targetToRefresh.Tag) {
                $targetToRefresh.Nodes.Clear()
                Load-Children $targetToRefresh $targetToRefresh.Tag.FullName
                $targetToRefresh.Expand()
            }
            $targetTree.EndUpdate()
        }

        # 2. REFRESH ORIGIN PANEL (The opposing tree panel where items are returning to)
        if ($affectedUndoFolders.Count -gt 0) {
            $originTreeInstance = if ($targetTree -eq $leftTree) { $rightTree } else { $leftTree }
            $originTreeInstance.BeginUpdate()
            
            $refreshPathsScriptBlock = {
                param($nodes, $pathsToFind, $cmd)
                foreach ($node in $nodes) {
                    if ($node.Tag -and $pathsToFind.Contains($node.Tag.FullName)) {
                        $node.Nodes.Clear()
                        Load-Children $node $node.Tag.FullName
                        $node.Expand()
                    }
                    if ($node.Nodes.Count -gt 0) {
                        Invoke-Command $cmd -ArgumentList $node.Nodes, $pathsToFind, $cmd
                    }
                }
            }
            Invoke-Command $refreshPathsScriptBlock -ArgumentList $originTreeInstance.Nodes, $affectedUndoFolders, $refreshPathsScriptBlock
            
            $originTreeInstance.EndUpdate()
        }
    }
})

# Dot-source the refactored handlers sequentially
. (Join-Path $PSScriptRoot "DriveExplorer-Handlers-TreeMenu.ps1")
. (Join-Path $PSScriptRoot "DriveExplorer-Handlers-Paste.ps1")
. (Join-Path $PSScriptRoot "DriveExplorer-Handlers-MouseAndNav.ps1")

$mainForm.Add_Shown({
    $leftTree.BeginUpdate()
    $rightTree.BeginUpdate()
    Build-PC-Nodes $leftTree
    Build-PC-Nodes $rightTree
    $leftTree.EndUpdate()
    $rightTree.EndUpdate()
    try {
        $midpoint = [int]($treeSplit.Width / 2)
        if ($midpoint -gt 0) { $treeSplit.SplitterDistance = $midpoint }
    } catch {}
    Write-Log "Drive Explorer initialized successfully with dual synchronization trees."
})

[System.Windows.Forms.Application]::Run($mainForm)