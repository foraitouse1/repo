# DriveExplorer-Handlers.ps1
# ==============================================================================
# EVENT LISTENERS
# ==============================================================================

# CRITICAL ACTION: Kill native single-select highlights entirely
$leftTree.add_BeforeSelect({ param($sender, $e) $e.Cancel = $true })
$rightTree.add_BeforeSelect({ param($sender, $e) $e.Cancel = $true })

function Get-TreeSelectedPaths {
    param([string]$PanelContext)
    $activeList = if ($PanelContext -eq "Left") { $script:SelectedLeftNodes } else { $script:SelectedRightNodes }
    $paths = New-Object System.Collections.Generic.List[string]
    foreach ($node in $activeList) {
        if ($node.Tag -and $node.Tag.FullName) {
            [void]$paths.Add($node.Tag.FullName)
        }
    }
    return $paths
}

$rightClickMenu.Add_Opening({
    $triggerControl = $this.SourceControl -as [System.Windows.Forms.TreeView]
    if ($triggerControl -eq $leftTree) {
        $Global:DriveExplorerSession.ActiveContextTree = "Left"
    } else {
        $Global:DriveExplorerSession.ActiveContextTree = "Right"
    }

    if ($Global:DriveExplorerSession.ClipboardData -and $Global:DriveExplorerSession.ClipboardData.Count -gt 0) {
        $isLeft = ($Global:DriveExplorerSession.ActiveContextTree -eq "Left")
        $activeList = if ($isLeft) { $script:SelectedLeftNodes } else { $script:SelectedRightNodes }
        $selectedNode = if ($activeList.Count -gt 0) { $activeList[-1] } else { $null }

        if ($selectedNode -and $selectedNode.Tag) {
            $isDir = $selectedNode.Tag.Attributes.HasFlag([System.IO.FileAttributes]::Directory)
            $pasteItem.Enabled = $isDir
        } else {
            $pasteItem.Enabled = $false
        }
    } else {
        $pasteItem.Enabled = $false
    }
})

$copyItem.Add_Click({
    $context = $Global:DriveExplorerSession.ActiveContextTree
    $selectedPaths = Get-TreeSelectedPaths -PanelContext $context
    if ($selectedPaths.Count -gt 0) {
        $Global:DriveExplorerSession.ClipboardData = $selectedPaths
        $Global:DriveExplorerSession.ClipboardAction = "Copy"
        $Global:DriveExplorerSession.ClipboardOriginPanel = $context
        Write-Log "Copied $($selectedPaths.Count) item(s) to memory clipboard buffer."
    } else {
        Write-Log "Warning: Copy assignment aborted, no operational multi-selection nodes highlighted."
    }
})

$cutItem.Add_Click({
    $context = $Global:DriveExplorerSession.ActiveContextTree
    $selectedPaths = Get-TreeSelectedPaths -PanelContext $context
    if ($selectedPaths.Count -gt 0) {
        $Global:DriveExplorerSession.ClipboardData = $selectedPaths
        $Global:DriveExplorerSession.ClipboardAction = "Cut"
        $Global:DriveExplorerSession.ClipboardOriginPanel = $context
        Write-Log "Cut $($selectedPaths.Count) item(s) to memory clipboard buffer."
    } else {
        Write-Log "Warning: Cut assignment aborted, no operational multi-selection nodes highlighted."
    }
})

$pasteItem.Add_Click({
    $targetContext = $Global:DriveExplorerSession.ActiveContextTree
    $activeTree = if ($targetContext -eq "Left") { $leftTree } else { $rightTree }
    $activeList = if ($targetContext -eq "Left") { $script:SelectedLeftNodes } else { $script:SelectedRightNodes }
    $targetNode = if ($activeList.Count -gt 0) { $activeList[-1] } else { $null }

    if (-not $targetNode -or -not $targetNode.Tag) {
        Write-Log "Error: Missing structural deployment focus node descriptor."
        return
    }

    $destinationFolder = $targetNode.Tag.FullName

    $clipboardItems = $Global:DriveExplorerSession.ClipboardData
    $action = $Global:DriveExplorerSession.ClipboardAction
    if (-not $clipboardItems -or $clipboardItems.Count -eq 0) { return }

    Write-Log "Executing operational Paste ($action) for $($clipboardItems.Count) target item(s)..."
    
    $tempLogFile = Join-Path $PSScriptRoot "undo-$([Guid]::NewGuid().Guid).log"
    $actionHistoryLog = New-Object System.Collections.Generic.List[PSCustomObject]
    
    $actionHistoryLog.Add([PSCustomObject]@{
        Action     = "DUMMY_PAD"
        TargetPath = "DUMMY_PAD"
        BackupPath = "DUMMY_PAD"
        Metadata   = "DUMMY_PAD"
    })

    $collisions = New-Object System.Collections.Generic.List[string]
    foreach ($itemPath in $clipboardItems) {
        $itemName = [System.IO.Path]::GetFileName($itemPath)
        $computedDestPath = [System.IO.Path]::Combine($destinationFolder, $itemName)
        if ([System.IO.File]::Exists($computedDestPath) -or [System.IO.Directory]::Exists($computedDestPath)) {
            [void]$collisions.Add($itemName)
        }
    }

    $collisionResolution = "Rename"
    if ($collisions.Count -gt 0) {
        $dialog = New-Object System.Windows.Forms.Form
        $dialog.Text = "File Collision Warning"
        $dialog.Size = New-Object System.Drawing.Size(420, 260)
        $dialog.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
        $dialog.MaximizeBox = $false
        $dialog.MinimizeBox = $false
        $dialog.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent

        $lbl = New-Object System.Windows.Forms.Label
        $lbl.Text = "The following items already exist in the destination folder:"
        $lbl.Location = New-Object System.Drawing.Point(15, 15)
        $lbl.Size = New-Object System.Drawing.Size(380, 20)
        [void]$dialog.Controls.Add($lbl)

        $lst = New-Object System.Windows.Forms.ListBox
        $lst.Location = New-Object System.Drawing.Point(15, 40)
        $lst.Size = New-Object System.Drawing.Size(375, 84) # roughly 5 entries visible, scrollable
        $lst.ScrollAlwaysVisible = $true
        foreach ($c in $collisions) { [void]$lst.Items.Add($c) }
        [void]$dialog.Controls.Add($lst)

        $btnOverwrite = New-Object System.Windows.Forms.Button
        $btnOverwrite.Text = "Overwrite All"
        $btnOverwrite.Location = New-Object System.Drawing.Point(60, 150)
        $btnOverwrite.Size = New-Object System.Drawing.Size(130, 30)
        $btnOverwrite.DialogResult = [System.Windows.Forms.DialogResult]::Yes
        [void]$dialog.Controls.Add($btnOverwrite)

        $btnRename = New-Object System.Windows.Forms.Button
        $btnRename.Text = "Rename with (1)"
        $btnRename.Location = New-Object System.Drawing.Point(210, 150)
        $btnRename.Size = New-Object System.Drawing.Size(130, 30)
        $btnRename.DialogResult = [System.Windows.Forms.DialogResult]::No
        [void]$dialog.Controls.Add($btnRename)

        $dialog.AcceptButton = $btnRename
        $res = $dialog.ShowDialog()
        if ($res -eq [System.Windows.Forms.DialogResult]::Yes) {
            $collisionResolution = "Overwrite"
        }
        $dialog.Dispose()
    }

    $processedCount = 0

    foreach ($itemPath in $clipboardItems) {
        $literalSource = Get-LiteralWin32Path $itemPath
        $isDirItem = [System.IO.Directory]::Exists($literalSource)
        $isFileItem = [System.IO.File]::Exists($literalSource)

        if (-not $isDirItem -and -not $isFileItem) {
            Write-Log "Warning: Source artifact object missing across network space filesystem pipeline: $itemPath"
            continue
        }

        $itemName = [System.IO.Path]::GetFileName($itemPath)
        $computedDestPath = [System.IO.Path]::Combine($destinationFolder, $itemName)
        
        if ($collisionResolution -eq "Rename") {
            $uniqueDestPath = Get-UniqueDestinationPath -DestinationPath $computedDestPath -IsDirectory $isDirItem
        } else {
            $uniqueDestPath = $computedDestPath
        }
        $literalUniqueDest = Get-LiteralWin32Path $uniqueDestPath

        try {
            if ($action -eq "Copy") {
                if ($isDirItem) {
                    if ($collisionResolution -eq "Overwrite" -and [System.IO.Directory]::Exists($literalUniqueDest)) {
                        [System.IO.Directory]::Delete($literalUniqueDest, $true)
                    }
                    $allFiles = [System.IO.Directory]::GetFiles($literalSource, "*", [System.IO.SearchOption]::AllDirectories)
                    $allDirs  = [System.IO.Directory]::GetDirectories($literalSource, "*", [System.IO.SearchOption]::AllDirectories)
                    
                    [void][System.IO.Directory]::CreateDirectory($literalUniqueDest)
                    foreach ($dir in $allDirs) {
                        $relPath = $dir.Substring($literalSource.Length).TrimStart('\')
                        [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::Combine($literalUniqueDest, $relPath))
                    }
                    foreach ($file in $allFiles) {
                        $relPath = $file.Substring($literalSource.Length).TrimStart('\')
                        $targetCopyFile = [System.IO.Path]::Combine($literalUniqueDest, $relPath)
                        [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($targetCopyFile))
                        [System.IO.File]::Copy($file, $targetCopyFile, $true)
                    }
                } else {
                    [System.IO.File]::Copy($literalSource, $literalUniqueDest, $true)
                }

                $actionHistoryLog.Add([PSCustomObject]@{
                    Action     = $uniqueDestPath
                    TargetPath = ""
                    BackupPath = if ($isDirItem) { "Directory" } else { "File" }
                    Metadata   = "CopyPasteCreation"
                })
                $processedCount++
            } 
            elseif ($action -eq "Cut") {
                if ($isDirItem) {
                    if ($collisionResolution -eq "Overwrite" -and [System.IO.Directory]::Exists($literalUniqueDest)) {
                        [System.IO.Directory]::Delete($literalUniqueDest, $true)
                    }
                    [System.IO.Directory]::Move($literalSource, $literalUniqueDest)
                } else {
                    if ($collisionResolution -eq "Overwrite" -and [System.IO.File]::Exists($literalUniqueDest)) {
                        [System.IO.File]::Delete($literalUniqueDest)
                    }
                    [System.IO.File]::Move($literalSource, $literalUniqueDest)
                }

                $actionHistoryLog.Add([PSCustomObject]@{
                    Action     = $uniqueDestPath
                    TargetPath = $itemPath
                    BackupPath = if ($isDirItem) { "Directory" } else { "File" }
                    Metadata   = "CutPasteRelocation"
                })
                $processedCount++
            }
        } catch {
            Write-Log "Critical Error Processing File Matrix Operations: $_"
        }
    }

    if ($processedCount -gt 0) {
        $sbLog = New-Object System.Text.StringBuilder
        [void]$sbLog.AppendLine("Action,TargetPath,BackupPath,Metadata")
        foreach ($entry in $actionHistoryLog) {
            $act  = $entry.Action -replace '"', '""'
            $targ = $entry.TargetPath -replace '"', '""'
            $bak  = $entry.BackupPath -replace '"', '""'
            $meta = $entry.Metadata -replace '"', '""'
            [void]$sbLog.AppendLine("""$act"",""$targ"",""$bak"",""$meta""")
        }
        [System.IO.File]::WriteAllText($tempLogFile, $sbLog.ToString(), [System.Text.Encoding]::UTF8)

        $runtimeUndoEngineExecutor = {
            param([switch]$Undo, [string]$UndoLogPath)
            if ([System.IO.File]::Exists($UndoLogPath)) {
                $lines = [System.IO.File]::ReadAllLines($UndoLogPath) | Where-Object { $_.Trim() } | Select-Object -Skip 1
                for ($i = $lines.Count - 1; $i -ge 0; $i--) {
                    $parts = $lines[$i].Split(',') | ForEach-Object { $_.Trim('"').Trim() }
                    if ($parts.Count -ge 4) {
                        $currentDeployedLocation = Get-LiteralWin32Path $parts[0]
                        $originalSourceLocation  = Get-LiteralWin32Path $parts[1]
                        $typeFlag                = $parts[2]
                        $opMeta                  = $parts[3]

                        try {
                            if ($opMeta -eq "CopyPasteCreation") {
                                if ($typeFlag -eq "Directory" -and [System.IO.Directory]::Exists($currentDeployedLocation)) {
                                    [System.IO.Directory]::Delete($currentDeployedLocation, $true)
                                    Write-Output "Rollback Complete: Erased Copied Directory Folder: $currentDeployedLocation"
                                } elseif ($typeFlag -eq "File" -and [System.IO.File]::Exists($currentDeployedLocation)) {
                                    [System.IO.File]::Delete($currentDeployedLocation)
                                    Write-Output "Rollback Complete: Erased Copied File Target: $currentDeployedLocation"
                                }
                            } 
                            elseif ($opMeta -eq "CutPasteRelocation") {
                                if ($typeFlag -eq "Directory" -and [System.IO.Directory]::Exists($currentDeployedLocation)) {
                                    if ([System.IO.Directory]::Exists($originalSourceLocation)) { [System.IO.Directory]::Delete($originalSourceLocation, $true) }
                                    [System.IO.Directory]::Move($currentDeployedLocation, $originalSourceLocation)
                                    Write-Output "Rollback Complete: Restored Directory Root: $currentDeployedLocation -> $originalSourceLocation"
                                } elseif ($typeFlag -eq "File" -and [System.IO.File]::Exists($currentDeployedLocation)) {
                                    if ([System.IO.File]::Exists($originalSourceLocation)) { [System.IO.File]::Delete($originalSourceLocation) }
                                    [System.IO.File]::Move($currentDeployedLocation, $originalSourceLocation)
                                    Write-Output "Rollback Complete: Restored File Target: $currentDeployedLocation -> $originalSourceLocation"
                                }
                            }
                        } catch {
                            Write-Output "ERROR occurred inside paste subsystem transaction rollback handler routines: $_"
                        }
                    }
                }
            }
        }.GetNewClosure()

        $transactionItem = [PSCustomObject]@{
            ToolName   = "Paste Operation ($action)"
            ScriptPath = $runtimeUndoEngineExecutor
            LogPath    = $tempLogFile
            ActiveTree = $activeTree
        }
        $global:UndoTransactionStack.Push($transactionItem)
        $undoLastOperation.Enabled = $true

        if ($action -eq "Cut") {
            $Global:DriveExplorerSession.ClipboardData = $null
            $Global:DriveExplorerSession.ClipboardAction = $null
            
            $originContext = $Global:DriveExplorerSession.ClipboardOriginPanel
            $originTreeInstance = if ($originContext -eq "Left") { $leftTree } else { $rightTree }
            
            $originTreeInstance.BeginUpdate()
            if ($originTreeInstance.SelectedNode -and $originTreeInstance.SelectedNode.Parent) {
                $nodeToUpdate = $originTreeInstance.SelectedNode.Parent
                $nodeToUpdate.Nodes.Clear()
                Load-Children $nodeToUpdate $nodeToUpdate.Tag.FullName
                $nodeToUpdate.Expand()
            }
            $originTreeInstance.EndUpdate()
        }

        $activeTree.BeginUpdate()
        $targetNode.Nodes.Clear()
        Load-Children $targetNode $destinationFolder
        $targetNode.Expand()
        $activeTree.EndUpdate()

        Write-Output ">>> Paste processing complete. Active operations registered to Transaction Stack."
    } else {
        if ([System.IO.File]::Exists($tempLogFile)) { [System.IO.File]::Delete($tempLogFile) }
    }
})

$onMouseDownHandler = {
    param($sender, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right) {
        $hitTest = $this.HitTest($e.X, $e.Y)
        if ($hitTest -and $hitTest.Node) {
            $isLeft = ($this -eq $leftTree)
            
            # CRITICAL CORRECTION: Use type-safe lookup references against the Generic List variables explicitly
            if ($isLeft) {
                if ($script:SelectedLeftNodes.Contains($hitTest.Node)) {
                    # Already selected, keep selection intact
                } else {
                    foreach ($node in $script:SelectedLeftNodes) {
                        $node.BackColor = $this.BackColor
                        $node.ForeColor = $this.ForeColor
                    }
                    $script:SelectedLeftNodes.Clear()
                    [void]$script:SelectedLeftNodes.Add($hitTest.Node)
                    $hitTest.Node.BackColor = [System.Drawing.SystemColors]::Highlight
                    $hitTest.Node.ForeColor = [System.Drawing.SystemColors]::HighlightText
                }
            } else {
                if ($script:SelectedRightNodes.Contains($hitTest.Node)) {
                    # Already selected, keep selection intact
                } else {
                    foreach ($node in $script:SelectedRightNodes) {
                        $node.BackColor = $this.BackColor
                        $node.ForeColor = $this.ForeColor
                    }
                    $script:SelectedRightNodes.Clear()
                    [void]$script:SelectedRightNodes.Add($hitTest.Node)
                    $hitTest.Node.BackColor = [System.Drawing.SystemColors]::Highlight
                    $hitTest.Node.ForeColor = [System.Drawing.SystemColors]::HighlightText
                }
            }
        }
    }
}
$leftTree.Add_MouseDown($onMouseDownHandler)
$rightTree.Add_MouseDown($onMouseDownHandler)

$onBeforeExpandHandler = {
    param($sender, $e)
    $node = $e.Node
    if ($node -and $node.Tag) {
        if ($node.Nodes.Count -eq 1 -and $node.Nodes[0].Text -eq "<Empty>") {
            $this.BeginUpdate()
            $node.Nodes.Clear()
            Load-Children $node $node.Tag.FullName
            $this.EndUpdate()
        }
    }
}
$leftTree.Add_BeforeExpand($onBeforeExpandHandler)
$rightTree.Add_BeforeExpand($onBeforeExpandHandler)

# Multi-Select input actions evaluated precisely using real-time hardware status
$leftTree.Add_NodeMouseClick({
    param($sender, $e)
    if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left) { return }
    $node = $e.Node
    if ($node -and $node.Tag) {
        $Global:DriveExplorerSession.ActiveContextTree = "Left"
        Handle-TreeMultiSelect -Tree $leftTree -SelectionList $script:SelectedLeftNodes -ClickedNode $node
        $fileObj = $node.Tag
        $Global:DriveExplorerSession.LeftSelectedPath = $fileObj.FullName
        Configure-PopupMenu $fileObj
    }
})

$rightTree.Add_NodeMouseClick({
    param($sender, $e)
    if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left) { return }
    $node = $e.Node
    if ($node -and $node.Tag) {
        $Global:DriveExplorerSession.ActiveContextTree = "Right"
        Handle-TreeMultiSelect -Tree $rightTree -SelectionList $script:SelectedRightNodes -ClickedNode $node
        $fileObj = $node.Tag
        $Global:DriveExplorerSession.RightSelectedPath = $fileObj.FullName
        Configure-PopupMenu $fileObj
    }
})

$refresh.Add_Click({ Refresh-SelectedNode })

$openFile.Add_Click({
    $isLeft = ($Global:DriveExplorerSession.ActiveContextTree -eq "Left")
    $activeList = if ($isLeft) { $script:SelectedLeftNodes } else { $script:SelectedRightNodes }
    $selectedNode = if ($activeList.Count -gt 0) { $activeList[-1] } else { $null }

    if ($selectedNode -and $selectedNode.Tag) {
        try { Start-Process $selectedNode.Tag.FullName } 
        catch { Write-Log "Error running file system execution context: $_" }
    }
})