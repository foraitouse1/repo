# DriveExplorer-Handlers-MouseAndNav.ps1
# ==============================================================================
# EVENT LISTENERS - MOUSE HANDLERS & NAVIGATION CONTROLS
# ==============================================================================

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