# DriveExplorer-Handlers-TreeMenu.ps1
# ==============================================================================
# EVENT LISTENERS - TREE SELECTION & CONTEXT MENU MANAGEMENT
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