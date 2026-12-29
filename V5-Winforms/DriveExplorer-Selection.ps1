# DriveExplorer-Selection.ps1
# ==============================================================================
# SELECTION LOGIC CORE UTILITY: TRUE WINDOWS FORMS MULTI-SELECT EMULATION
# ==============================================================================
function Handle-TreeMultiSelect {
    param(
        [System.Windows.Forms.TreeView]$Tree,
        [System.Collections.Generic.List[System.Windows.Forms.TreeNode]]$SelectionList,
        [System.Windows.Forms.TreeNode]$ClickedNode
    )

    if ($null -eq $ClickedNode) { return }

    # Native Virtual Key codes: VK_SHIFT = 0x10, VK_CONTROL = 0x11
    # If the high-order bit is 1, the key is down. (value < 0)
    $shiftPressed = ([Win32.NativeKeyboard]::GetKeyState(0x10) -lt 0)
    $ctrlPressed  = ([Win32.NativeKeyboard]::GetKeyState(0x11) -lt 0)

    # Manage anchor states cleanly
    if ($Tree -eq $leftTree) {
        if ($null -eq $script:LeftAnchorNode -or (-not $shiftPressed -and -not $ctrlPressed)) {
            $script:LeftAnchorNode = $ClickedNode
        }
        $anchorNode = $script:LeftAnchorNode
    } else {
        if ($null -eq $script:RightAnchorNode -or (-not $shiftPressed -and -not $ctrlPressed)) {
            $script:RightAnchorNode = $ClickedNode
        }
        $anchorNode = $script:RightAnchorNode
    }

    # Case 1: RANGE SELECTION (Shift Click)
    if ($shiftPressed -and $null -ne $anchorNode) {
        # Clear out current panel visual selection highlights completely
        foreach ($node in $SelectionList) {
            $node.BackColor = $Tree.BackColor
            $node.ForeColor = $Tree.ForeColor
        }
        $SelectionList.Clear()

        # Build structural flattened layout sequence
        $allNodes = New-Object System.Collections.Generic.List[System.Windows.Forms.TreeNode]
        $getNodesBlock = {
            param($nodeCollection, $subBlock)
            foreach ($n in $nodeCollection) {
                [void]$allNodes.Add($n)
                if ($n.IsExpanded -and $n.Nodes.Count -gt 0) {
                    & $subBlock $n.Nodes $subBlock
                }
            }
        }
        & $getNodesBlock $Tree.Nodes $getNodesBlock

        $idxAnchor = $allNodes.IndexOf($anchorNode)
        $idxClicked = $allNodes.IndexOf($ClickedNode)

        if ($idxAnchor -ne -1 -and $idxClicked -ne -1) {
            $start = [Math]::Min($idxAnchor, $idxClicked)
            $end = [Math]::Max($idxAnchor, $idxClicked)

            for ($i = $start; $i -le $end; $i++) {
                $node = $allNodes[$i]
                if (-not $SelectionList.Contains($node)) {
                    [void]$SelectionList.Add($node)
                }
                $node.BackColor = [System.Drawing.SystemColors]::Highlight
                $node.ForeColor = [System.Drawing.SystemColors]::HighlightText
            }
        }
    }
    # Case 2: INDIVIDUAL TOGGLE SELECTION (Ctrl Click)
    elseif ($ctrlPressed) {
        if ($SelectionList.Contains($ClickedNode)) {
            $SelectionList.Remove($ClickedNode)
            $ClickedNode.BackColor = $Tree.BackColor
            $ClickedNode.ForeColor = $Tree.ForeColor
        } else {
            [void]$SelectionList.Add($ClickedNode)
            $ClickedNode.BackColor = [System.Drawing.SystemColors]::Highlight
            $ClickedNode.ForeColor = [System.Drawing.SystemColors]::HighlightText
        }
    }
    # Case 3: EXPLICIT STANDARD SELECTION (Normal Click)
    else {
        foreach ($node in $SelectionList) {
            $node.BackColor = $Tree.BackColor
            $node.ForeColor = $Tree.ForeColor
        }
        $SelectionList.Clear()

        [void]$SelectionList.Add($ClickedNode)
        $ClickedNode.BackColor = [System.Drawing.SystemColors]::Highlight
        $ClickedNode.ForeColor = [System.Drawing.SystemColors]::HighlightText
    }
}