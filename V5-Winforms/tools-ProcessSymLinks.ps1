# tools-ProcessSymLinks.ps1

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
$MenuItemText     = "Process Sym Links..."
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
# DEFINE EXPLICIT .NET MODEL TO FIX WINFORMS DATAGRID BINDING
# ==============================================================================
if (-not ("SymLinkGridItem" -as [type])) {
    Add-Type @"
    public class SymLinkGridItem {
        public string Filename { get; set; }
        public string Size { get; set; }
        public string FullPath { get; set; }
        public string LinkName { get; set; }
        public bool IsDirectory { get; set; }
    }
"@
}

# ==============================================================================
# HELPER FUNCTIONS (FILENAMING ENGINE)
# ==============================================================================
function Get-ManipulatedFilename {
    param([string]$filename)

    # Check if the filename starts with a 4-digit year followed by an optional character
    if ($filename -notmatch '^\d{4}') { return $filename }

    # Extract extension safely
    $ext = [System.IO.Path]::GetExtension($filename)
    $nameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($filename)

    $prefix = if ($nameNoExt.Length -ge 5) { $nameNoExt.Substring(0, 5) } else { $nameNoExt }
    $remaining = if ($nameNoExt.Length -ge 5) { $nameNoExt.Substring(5) } else { "" }

    $braceIndex = $remaining.IndexOf('{')
    $bracketIndex = $remaining.IndexOf('[')

    $insertPosition = -1
    if ($braceIndex -ne -1 -and ($bracketIndex -eq -1 -or $braceIndex -lt $bracketIndex)) {
        $insertPosition = $braceIndex
    } elseif ($bracketIndex -ne -1) {
        $insertPosition = $bracketIndex
    } else {
        return (($remaining.Trim() + " " + $prefix).Trim() + $ext)
    }

    $newBaseName = $remaining.Substring(0, $insertPosition).Trim() + " " + $prefix.Trim() + " " + $remaining.Substring($insertPosition).Trim()
    return ($newBaseName.Replace("  ", " ").Trim() + $ext)
}

# ==============================================================================
# UNDO / ROLLBACK TRANSACTION MODE
# ==============================================================================
if ($Undo -or $PSBoundParameters.ContainsKey('Undo')) {
    if ($UndoLogPath -and [System.IO.File]::Exists((Get-LiteralWin32Path $UndoLogPath))) {
        Write-Output ">>> Starting Rollback: Removing created symbolic links..."
        
        $lines = [System.IO.File]::ReadAllLines((Get-LiteralWin32Path $UndoLogPath)) | ForEach-Object { $_.Trim() } | Where-Object { $_ }
        if ($lines.Count -gt 1) {
            for ($i = $lines.Count - 1; $i -ge 1; $i--) {
                # $columns = $lines[$i].Split(",") | ForEach-Object { $_.Trim('"') }
		# Splits by comma only if it's followed by an even number of quotes (outside quotes)
		$columns = [regex]::Split($lines[$i], ',(?=(?:[^"]*"[^"]*")*[^"]*$)') | ForEach-Object { $_.Trim().Trim('"') }
                if ($columns.Count -ge 3) {
                    $linkName   = $columns[1]
                    $linkPath   = $columns[2]

                    if ($linkPath -eq "DUMMY_PAD") { continue }

                    $literalLinkPath = Get-LiteralWin32Path $linkPath
                    if ([System.IO.File]::Exists($literalLinkPath) -or [System.IO.Directory]::Exists($literalLinkPath)) {
                        try {
                            # Verify target is actually a reparse point before destructive unlinking
                            $attribs = [System.IO.File]::GetAttributes($literalLinkPath)
                            if ($attribs -band [System.IO.FileAttributes]::ReparsePoint) {
                                if ([System.IO.Directory]::Exists($literalLinkPath)) {
                                    [System.IO.Directory]::Delete($literalLinkPath)
                                } else {
                                    [System.IO.File]::Delete($literalLinkPath)
                                }
                                Write-Output "Removed Symbolic Link: [ $linkName ]"
                            } else {
                                Write-Output "Skipped Rollback: Path is a standard asset, not a symlink: $linkPath"
                            }
                        } catch {
                            Write-Output "ERROR during rollback: $_"
                        }
                    } else {
                        Write-Output "Link already removed or missing: $linkPath"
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
if (-not ([System.IO.Directory]::Exists($TargetContextPath) -or [System.IO.File]::Exists($TargetContextPath))) {
    Write-Output "Error: Target path does not exist."
    return
}

# Gather targets recursively if directory, or single item array if file
$discoveredItems = @()
if ([System.IO.Directory]::Exists($TargetContextPath)) {
    $discoveredItems = [System.IO.Directory]::GetFileSystemEntries($TargetContextPath, "*", [System.IO.SearchOption]::AllDirectories)
} else {
    $discoveredItems = @($TargetContextPath)
}

# Initialize WinForms App Frame Engine
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$form = New-Object System.Windows.Forms.Form
$form.Text = "Must Be Running As Administrator - Process Sym Links"
$form.Size = New-Object System.Drawing.Size(750, 480)
$form.MinimumSize = New-Object System.Drawing.Size(550, 350)
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
$form.TopMost = $true

# Data Grid Component mapping
$dataGridView = New-Object System.Windows.Forms.DataGridView
$dataGridView.Dock = [System.Windows.Forms.DockStyle]::Fill
$dataGridView.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
$dataGridView.AllowUserToAddRows = $false
$dataGridView.AllowUserToDeleteRows = $false
$dataGridView.ReadOnly = $true
$dataGridView.RowHeadersVisible = $false
$dataGridView.AutoSizeColumnsMode = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::Fill

# Define explicitly mapped columns matching Type properties exactly
$col0 = New-Object System.Windows.Forms.DataGridViewTextBoxColumn; $col0.DataPropertyName = "Filename"; $col0.HeaderText = "Filename"; [void]$dataGridView.Columns.Add($col0)
$col1 = New-Object System.Windows.Forms.DataGridViewTextBoxColumn; $col1.DataPropertyName = "Size"; $col1.HeaderText = "Size"; [void]$dataGridView.Columns.Add($col1)
$col2 = New-Object System.Windows.Forms.DataGridViewTextBoxColumn; $col2.DataPropertyName = "FullPath"; $col2.HeaderText = "Source Full Path"; [void]$dataGridView.Columns.Add($col2)
$col3 = New-Object System.Windows.Forms.DataGridViewTextBoxColumn; $col3.DataPropertyName = "LinkName"; $col3.HeaderText = "Link Name"; [void]$dataGridView.Columns.Add($col3)

# Populate strong typed elements to satisfy DataGridView UI rendering engines
$bindingList = New-Object System.ComponentModel.BindingList[SymLinkGridItem]
foreach ($path in $discoveredItems) {
    if ($path.StartsWith("\\?\\")) { $path = $path.Substring(4) }
    $name = [System.IO.Path]::GetFileName($path)
    $isDir = [System.IO.Directory]::Exists($path)
    
    $sizeText = "DIR"
    if (-not $isDir) {
        try { $sizeText = (New-Object System.IO.FileInfo($path)).Length.ToString() } catch { $sizeText = "0" }
    }

    $item = New-Object SymLinkGridItem
    $item.Filename = $name
    $item.Size = $sizeText
    $item.FullPath = $path
    $item.LinkName = Get-ManipulatedFilename $name
    $item.IsDirectory = $isDir
    $bindingList.Add($item)
}
$dataGridView.DataSource = $bindingList

# Panel layouts
$tablePanel = New-Object System.Windows.Forms.Panel
$tablePanel.Dock = [System.Windows.Forms.DockStyle]::Fill
$tablePanel.Padding = New-Object System.Windows.Forms.Padding(10)
[void]$tablePanel.Controls.Add($dataGridView)

$bottomControlsPanel = New-Object System.Windows.Forms.Panel
$bottomControlsPanel.Dock = [System.Windows.Forms.DockStyle]::Bottom
$bottomControlsPanel.Height = 90

# Target Folder Selection Dialog Controller
$btnSelectFolder = New-Object System.Windows.Forms.Button
$btnSelectFolder.Text = "Select Destination Directory..."
$btnSelectFolder.Location = New-Object System.Drawing.Point(15, 15)
$btnSelectFolder.Size = New-Object System.Drawing.Size(180, 25)
[void]$bottomControlsPanel.Controls.Add($btnSelectFolder)

# Real-time path feedback label container 
$lblDestPathDisplay = New-Object System.Windows.Forms.Label
$lblDestPathDisplay.Text = "No directory selected."
$lblDestPathDisplay.Location = New-Object System.Drawing.Point(205, 20)
$lblDestPathDisplay.Size = New-Object System.Drawing.Size(515, 20)
$lblDestPathDisplay.Font = New-Object System.Drawing.Font($lblDestPathDisplay.Font, [System.Drawing.FontStyle]::Italic)
$lblDestPathDisplay.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
[void]$bottomControlsPanel.Controls.Add($lblDestPathDisplay)

$btnCreate = New-Object System.Windows.Forms.Button
$btnCreate.Text = "Create Sym Links"
$btnCreate.Location = New-Object System.Drawing.Point(15, 50)
$btnCreate.Size = New-Object System.Drawing.Size(150, 28)
[void]$bottomControlsPanel.Controls.Add($btnCreate)

[void]$form.Controls.Add($tablePanel)
[void]$form.Controls.Add($bottomControlsPanel)

# Global internal path reference variable 
$script:SelectedDestinationDirectoryPath = ""

# Context popup actions
$contextMenu = New-Object System.Windows.Forms.ContextMenuStrip
$menuSelectAll = New-Object System.Windows.Forms.ToolStripMenuItem("Select All")
$menuRefresh = New-Object System.Windows.Forms.ToolStripMenuItem("Refresh")
[void]$contextMenu.Items.Add($menuSelectAll)
[void]$contextMenu.Items.Add($menuRefresh)
$dataGridView.ContextMenuStrip = $contextMenu

# Event Subscriptions
$menuSelectAll.add_Click({ $dataGridView.SelectAll() })
$menuRefresh.add_Click({
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    $bindingList.Clear()
    $refreshed = if ([System.IO.Directory]::Exists($TargetContextPath)) { [System.IO.Directory]::GetFileSystemEntries($TargetContextPath, "*", [System.IO.SearchOption]::AllDirectories) } else { @($TargetContextPath) }
    foreach ($path in $refreshed) {
        if ($path.StartsWith("\\?\\")) { $path = $path.Substring(4) }
        $name = [System.IO.Path]::GetFileName($path)
        $isDir = [System.IO.Directory]::Exists($path)
        $sizeText = if ($isDir) { "DIR" } else { try { (New-Object System.IO.FileInfo($path)).Length.ToString() } catch { "0" } }
        
        $item = New-Object SymLinkGridItem
        $item.Filename = $name
        $item.Size = $sizeText
        $item.FullPath = $path
        $item.LinkName = Get-ManipulatedFilename $name
        $item.IsDirectory = $isDir
        $bindingList.Add($item)
    }
    $bindingList.ResetBindings()
    $form.Cursor = [System.Windows.Forms.Cursors]::Default
})

$btnSelectFolder.add_Click({
    $folderBrowser = New-Object System.Windows.Forms.FolderBrowserDialog
    $folderBrowser.Description = "Select Destination Directory (Supports Network & Local Drives)"
    $folderBrowser.ShowNewFolderButton = $true
    
    if ($folderBrowser.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK) {
        $script:SelectedDestinationDirectoryPath = $folderBrowser.SelectedPath
        $lblDestPathDisplay.Text = $script:SelectedDestinationDirectoryPath
        $lblDestPathDisplay.Font = New-Object System.Drawing.Font($lblDestPathDisplay.Font, [System.Drawing.FontStyle]::Regular)
    }
})

# Complete transaction submission collection initialization
$logCollection = New-Object System.Collections.Generic.List[PSCustomObject]
$logCollection.Add([PSCustomObject]@{ OriginalName = "DUMMY_PAD"; CurrentName = "DUMMY_PAD"; CurrentPath = "DUMMY_PAD" })

$btnCreate.add_Click({
    $destinationPath = $script:SelectedDestinationDirectoryPath.Trim()

    if ([string]::IsNullOrEmpty($destinationPath) -or -not [System.IO.Directory]::Exists($destinationPath)) {
        [System.Windows.Forms.MessageBox]::Show($form, "Please click 'Select Destination Directory...' to choose a valid target.", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        return
    }

    if ($dataGridView.SelectedRows.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show($form, "Please select items from the list to process.", "Information", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        return
    }

    # Extract target items straight from the bindingList using row indices to bypass DataBoundItem type bugs
    foreach ($row in $dataGridView.SelectedRows) {
        $item = $bindingList[$row.Index]
        if ($null -eq $item) { continue }
        
        $sourceFile = $item.FullPath
        $linkName = $item.LinkName
        $isDir = $item.IsDirectory

        try {
            $targetLinkFullPath = [System.IO.Path]::Combine($destinationPath, $linkName)

            # FIX: Use direct strong-typed static accelerator allocation to protect single-quotes/spaces in paths
            $sourceUri = [System.Uri]::new($sourceFile)
            $destUri = [System.Uri]::new($destinationPath + [System.IO.Path]::DirectorySeparatorChar)
            
            $relativePathString = ""
            if ($sourceUri.Scheme -eq $destUri.Scheme -and $sourceUri.Host -eq $destUri.Host) {
                $relativeUri = $destUri.MakeRelativeUri($sourceUri)
                $relativePathString = [System.Uri]::UnescapeDataString($relativeUri.ToString()).Replace('/', [System.IO.Path]::DirectorySeparatorChar)
            } else {
                # Fallback to absolute target string if crossing different root volumes
                $relativePathString = $sourceFile
            }

            # Use native cmd.exe mklink engine to guarantee full compatibility with PowerShell 5.1 and 7+
            if ($isDir) {
                cmd.exe /c mklink /d "`"$targetLinkFullPath`"" "`"$relativePathString`"" | Out-Null
            } else {
                cmd.exe /c mklink "`"$targetLinkFullPath`"" "`"$relativePathString`"" | Out-Null
            }
            
            [void]$logCollection.Add([PSCustomObject]@{
                OriginalName = $item.Filename
                CurrentName  = $linkName
                CurrentPath  = $targetLinkFullPath
            })
        } catch {
             # EXPLICIT FEEDBACK ENGINE LOGGING: Print any real errors crashing out the loop
             Write-Output "CRITICAL LINK ERROR for '$($item.Filename)': $_"
        }
    }

    $form.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $form.Close()
})

# Show UI modal display engine loop
$result = $form.ShowDialog()

# ------------------------------------------------------------------------------
# LOG SERIALIZATION & VIEWPORT POST-MUTATION
# ------------------------------------------------------------------------------
if ($logCollection.Count -gt 1) {
    $csvBuilder = New-Object System.Text.StringBuilder
    [void]$csvBuilder.AppendLine('"OriginalName","CurrentName","CurrentPath"')
    foreach ($row in $logCollection) {
        [void]$csvBuilder.AppendLine("""$($row.OriginalName)"",""$($row.CurrentName)"",""$($row.CurrentPath)""")
    }
    
    # Write output log to destination directory safely
    [System.IO.File]::WriteAllText($UndoLogPath, $csvBuilder.ToString(), [System.Text.Encoding]::UTF8)
    Write-Output ">>> Operation Complete. $($logCollection.Count - 1) symbolic link(s) established."
    
    # DIRECT ENGINE VIEWPORT INJECTION MUTATION (Forces full UI panel synchronization)
    $activeTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $Global:DriveExplorerSession.LeftTreeInstance } else { $Global:DriveExplorerSession.RightTreeInstance }
    if ($activeTree -and $activeTree.SelectedNode) {
        $activeTree.SelectedNode.Nodes.Clear()
        Load-Children $activeTree.SelectedNode $activeTree.SelectedNode.Tag.FullName
    }
} else {
    Write-Output ">>> No links were generated."
}