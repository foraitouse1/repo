# DriveExplorer-Navigation.ps1
# ==============================================================================
# TREE POPULATION & DYNAMIC LOADING FUNCTIONS
# ==============================================================================
function Sort-Files([System.IO.FileSystemInfo[]]$items) {
    return $items | Sort-Object @{Expression={$_.Attributes.HasFlag([System.IO.FileAttributes]::Directory)}; Descending=$true}, @{Expression={$_.Name}; Ascending=$true}
}

function Load-Children([System.Windows.Forms.TreeNode]$node, [string]$path) {
    try {
        if ([System.String]::IsNullOrEmpty($path)) { return }

        if ($path -eq "Network_Virtual_Root") {
            Write-Log "Discovering network environment computers..."
            try {
                $shell = New-Object -ComObject Shell.Application
                $networkFolder = $shell.Namespace(18) 
                if ($networkFolder) {
                    foreach ($item in $networkFolder.Items()) {
                        if ($item.IsFolder) {
                            $serverNode = New-Object System.Windows.Forms.TreeNode($item.Name)
                            $serverNode.Tag = [PSCustomObject]@{
                                FullName   = "\\$($item.Name)"
                                Attributes = [System.IO.FileAttributes]::Directory
                            }
                            $serverNode.ImageIndex = 0
                            $serverNode.SelectedImageIndex = 0
                            [void]$serverNode.Nodes.Add("<Empty>")
                            [void]$node.Nodes.Add($serverNode)
                        }
                    }
                }
            } catch {
                Write-Log "Warning: Problem mapping ambient network neighborhood nodes: $_"
            }
            return
        }

        if ($path.StartsWith("\\") -and ($path.Split('\', [System.StringSplitOptions]::RemoveEmptyEntries).Count -eq 1)) {
            $shell = New-Object -ComObject Shell.Application
            $serverFolder = $shell.NameSpace($path)
            if ($serverFolder) {
                foreach ($item in $serverFolder.Items()) {
                    if ($item.IsFolder) {
                        $shareNode = New-Object System.Windows.Forms.TreeNode($item.Name)
                        $sharePath = Join-Path $path $item.Name
                        $shareNode.Tag = New-Object System.IO.DirectoryInfo($sharePath)
                        $shareNode.ImageIndex = 0
                        $shareNode.SelectedImageIndex = 0
                        [void]$shareNode.Nodes.Add("<Empty>")
                        [void]$node.Nodes.Add($shareNode)
                    }
                }
            }
            return
        }

        $dirInfo = New-Object System.IO.DirectoryInfo($path)
        $children = $dirInfo.GetFileSystemInfos()
        if ($children.Count -gt 0) {
            $sorted = Sort-Files $children
            foreach ($child in $sorted) {
                $childNode = New-Object System.Windows.Forms.TreeNode($child.Name)
                $childNode.Tag = $child
                if ($child.Attributes.HasFlag([System.IO.FileAttributes]::Directory)) {
                    $childNode.ImageIndex = 0
                    $childNode.SelectedImageIndex = 0
                    [void]$childNode.Nodes.Add("<Empty>") 
                } else {
                    $childNode.ImageIndex = 1
                    $childNode.SelectedImageIndex = 1
                }
                [void]$node.Nodes.Add($childNode)
            }
        } else {
            if ([System.IO.Directory]::Exists($path)) { [void]$node.Nodes.Add("<Empty>") }
        }
    } catch {
        Write-Log "Error reading directory listing for $path : $_"
    }
}

function Refresh-Active-TreeInstance([System.Windows.Forms.TreeView]$targetTree) {
    $isLeft = ($targetTree -eq $leftTree)
    $activeList = if ($isLeft) { $script:SelectedLeftNodes } else { $script:SelectedRightNodes }
    $selectedNode = if ($activeList.Count -gt 0) { $activeList[-1] } else { $null }

    if ($selectedNode -and $selectedNode.Tag) {
        $fileObj = $selectedNode.Tag
        $isDir = $fileObj.Attributes.HasFlag([System.IO.FileAttributes]::Directory)

        $targetTree.BeginUpdate()
        if (-not $isDir) {
            $parentNode = $selectedNode.Parent
            if ($parentNode) {
                $parentNode.Nodes.Clear()
                Load-Children $parentNode $parentNode.Tag.FullName
            }
        } else {
            $selectedNode.Nodes.Clear()
            Load-Children $selectedNode $fileObj.FullName
        }
        $targetTree.EndUpdate()
    }
}

function Refresh-SelectedNode {
    $activeTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $leftTree } else { $rightTree }
    Refresh-Active-TreeInstance $activeTree
}

function Configure-PopupMenu([object]$fileObj) {
    if (-not $fileObj -or -not $fileObj.Attributes) { return }
    $isDir = $fileObj.Attributes.HasFlag([System.IO.FileAttributes]::Directory)
    foreach ($toolItem in $sortedDynamicTools) {
        if ($toolItem.Tag) {
            if ($isDir) {
                $toolItem.Visible = $toolItem.Tag.AppliesToFolders
            } else {
                $toolItem.Visible = $toolItem.Tag.AppliesToFile
            }
        }
    }
}

function Build-PC-Nodes([System.Windows.Forms.TreeView]$targetTree) {
    $rootNode = New-Object System.Windows.Forms.TreeNode("This PC")
    $rootNode.ImageIndex = 0
    $rootNode.SelectedImageIndex = 0
    [void]$targetTree.Nodes.Add($rootNode)

    foreach ($drive in [System.IO.DriveInfo]::GetDrives()) {
        if ($drive.IsReady) {
            $driveNode = New-Object System.Windows.Forms.TreeNode($drive.Name)
            $driveNode.Tag = New-Object System.IO.DirectoryInfo($drive.Name)
            $driveNode.ImageIndex = 0
            $driveNode.SelectedImageIndex = 0
            [void]$driveNode.Nodes.Add("<Empty>")
            [void]$rootNode.Nodes.Add($driveNode)
        }
    }
    $rootNode.Expand()

    $networkRootNode = New-Object System.Windows.Forms.TreeNode("Network")
    $networkRootNode.Tag = [PSCustomObject]@{
        FullName   = "Network_Virtual_Root"
        Attributes = [System.IO.FileAttributes]::Directory
    }
    $networkRootNode.ImageIndex = 0
    $networkRootNode.SelectedImageIndex = 0
    [void]$networkRootNode.Nodes.Add("<Empty>")
    [void]$targetTree.Nodes.Add($networkRootNode)
}