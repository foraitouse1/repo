# tools-DedupeDetector.ps1

param(
    [Parameter(Position=0)]
    [string]$TargetContextPath,
    
    [Parameter(Mandatory=$false)]
    [string]$UndoLogPath
)

# ==============================================================================
# MENU STATE CONFIGURATION (Read by Drive Explorer Engine at Startup)
# ==============================================================================
$MenuItemText     = "Detect Duplicate Assets..."
$Enabled          = $true
$AppliesToFile    = $false
$AppliesToFolders = $true
$CanUndo          = $false

if (-not $TargetContextPath) { return }

# Load UI Dependencies
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ==============================================================================
# INITIALIZE SHARED UTILITIES & STATE CONFIGURATION
# ==============================================================================
$commonPath = Join-Path $PSScriptRoot "util-Common.ps1"
if ([System.IO.File]::Exists($commonPath)) {
    . $commonPath
} else {
    Write-Output "ERROR: Core utility script missing at '$commonPath'"
    return
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$VIDEO_EXTENSIONS = @(".mp4", ".mkv", ".avi", ".mov", ".wmv", ".flv", ".webm", ".m4v")

# Read state parameters from config.properties if available
$script:shortNameReductionCharCount = 0
$script:matchRangeCount = 5
$script:ffprobeBinary = $null

$configPath = Join-Path $scriptDir "config.properties"
if ([System.IO.File]::Exists($configPath)) {
    Get-Content $configPath | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#")) {
            if ($line -match "^Configuration\.SHORT_NAME_REDUCTION_CHAR_COUNT\s*=\s*(\d+)") {
                $script:shortNameReductionCharCount = [int]$Matches[1]
            }
            if ($line -match "^ffmpegPath\s*=\s*(.*)$") {
                $ffmpegPath = $Matches[1].Trim().Trim('"').Trim("'")
                $script:ffprobeBinary = Join-Path $ffmpegPath "ffprobe.exe"
            }
        }
    }
}

# Target file paths to the required dependency tool script
$ccProcessorScript = Join-Path $scriptDir "tools-ProcessClosedCaptioning.ps1"

# Highlight Colors array matching the exact specification
$HighlightColors = @(
    [System.Drawing.Color]::Cyan,
    [System.Drawing.Color]::Magenta,
    [System.Drawing.Color]::Orange,
    [System.Drawing.Color]::Pink,
    [System.Drawing.Color]::Yellow
)

# ==============================================================================
# MAIN VIEWPORT SETUP (Structured Layout Engine)
# ==============================================================================
$dialog = New-Object System.Windows.Forms.Form
$dialog.Text = "File Viewer"
$dialog.Size = New-Object System.Drawing.Size(950, 650)
$dialog.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent

# Use a TableLayoutPanel to isolate sections and guarantee header visibility
$layoutContainer = New-Object System.Windows.Forms.TableLayoutPanel
$layoutContainer.Dock = [System.Windows.Forms.DockStyle]::Fill
$layoutContainer.RowCount = 2
$layoutContainer.ColumnCount = 1
[void]$layoutContainer.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 45)))
[void]$layoutContainer.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100)))
$dialog.Controls.Add($layoutContainer)

# Top Control Dock Panel
$topPanel = New-Object System.Windows.Forms.Panel
$topPanel.Dock = [System.Windows.Forms.DockStyle]::Fill
$topPanel.Padding = New-Object System.Windows.Forms.Padding(10, 10, 10, 5)

# Stepper 1: Reduction Count Label
$lblStepper = New-Object System.Windows.Forms.Label
$lblStepper.Text = "Short Name Reduction Character Count:"
$lblStepper.AutoSize = $true
$lblStepper.Location = New-Object System.Drawing.Point(12, 14)
$topPanel.Controls.Add($lblStepper)

# Stepper 1: Numeric Input
$numStepper = New-Object System.Windows.Forms.NumericUpDown
$numStepper.Minimum = 0
$numStepper.Maximum = 500
$numStepper.Value = $script:shortNameReductionCharCount
$numStepper.Width = 60
$numStepper.Location = New-Object System.Drawing.Point(($lblStepper.Right + 5), 12)
$topPanel.Controls.Add($numStepper)

# Stepper 2: Match Range Label
$lblMatchRange = New-Object System.Windows.Forms.Label
$lblMatchRange.Text = "Match Range:"
$lblMatchRange.AutoSize = $true
$lblMatchRange.Location = New-Object System.Drawing.Point(($numStepper.Right + 25), 14)
$topPanel.Controls.Add($lblMatchRange)

# Stepper 2: Numeric Input
$numMatchRange = New-Object System.Windows.Forms.NumericUpDown
$numMatchRange.Minimum = 1
$numMatchRange.Maximum = 500
$numMatchRange.Value = $script:matchRangeCount
$numMatchRange.Width = 60
$numMatchRange.Location = New-Object System.Drawing.Point(($lblMatchRange.Right + 5), 12)
$topPanel.Controls.Add($numMatchRange)

# DataGrid view setup
$grid = New-Object System.Windows.Forms.DataGridView
$grid.Dock = [System.Windows.Forms.DockStyle]::Fill
$grid.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
$grid.MultiSelect = $false
$grid.AllowUserToAddRows = $false
$grid.ReadOnly = $true
$grid.RowHeadersVisible = $false
$grid.ColumnHeadersVisible = $true
$grid.AutoSizeColumnsMode = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::None

# Construct columns map
$cols = @(
    @{ Name = "Filename"; Type = "Text" },
    @{ Name = "Size"; Type = "Text" },
    @{ Name = "Directory"; Type = "Text" },
    @{ Name = "Short Name"; Type = "Text" },
    @{ Name = "Closed Caption"; Type = "Text"; Align = "Center" },
    @{ Name = "Frame Width"; Type = "Text"; Align = "Center" },
    @{ Name = "Frame Height"; Type = "Text"; Align = "Center" }
)

foreach ($c in $cols) {
    $col = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $col.Name = $c.Name
    $col.HeaderText = $c.Name
    $col.SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::Automatic
    if ($c.Align -eq "Center") {
        $col.DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleCenter
    }
    [void]$grid.Columns.Add($col)
}

# Add elements into their respective layout cells
$layoutContainer.Controls.Add($topPanel, 0, 0)
$layoutContainer.Controls.Add($grid, 0, 1)

# ==============================================================================
# DYNAMIC ENGINE FUNCTIONS
# ==============================================================================

function Get-AllFiles([string]$dir, [System.Collections.Generic.List[System.IO.FileInfo]]$fileList) {
    try {
        $literalDir = Get-LiteralWin32Path $dir
        if (-not [System.IO.Directory]::Exists($literalDir)) { return }
        
        # Pull items leveraging Win32 namespace logic compatibility
        foreach ($itemPath in [System.IO.Directory]::GetFileSystemEntries($literalDir)) {
            $isSubDir = [System.IO.Directory]::Exists($itemPath)
            if ($isSubDir) {
                Get-AllFiles $itemPath $fileList
            } else {
                # Convert back to standard FileInfo structure for properties readability compatibility
                $cleanPath = $itemPath
                if ($cleanPath.StartsWith("\\?\")) { $cleanPath = $cleanPath.Substring(4) }
                [void]$fileList.Add((New-Object System.IO.FileInfo($cleanPath)))
            }
        }
    } catch {}
}

function Populate-GridData {
    $fileList = New-Object System.Collections.Generic.List[System.IO.FileInfo]
    Get-AllFiles $TargetContextPath $fileList
    
    $grid.Rows.Clear()
    
    foreach ($file in $fileList) {
        $name = $file.Name
        $shortName = ""
        if ($name.Length -gt $script:shortNameReductionCharCount) {
            $shortName = $name.Substring($script:shortNameReductionCharCount)
        }
        
        # Column stays explicitly blank on startup per requirements
        $rowIndex = $grid.Rows.Add($name, $file.Length, $file.DirectoryName, $shortName, "", "", "")
        $grid.Rows[$rowIndex].Tag = $file.FullName
    }
}

function Apply-DuplicateHighlighting {
    $prefixCount = @{}
    
    # Reset rows safely to grid default cell background style
    for ($i = 0; $i -lt $grid.Rows.Count; $i++) {
        $grid.Rows[$i].DefaultCellStyle.BackColor = $grid.DefaultCellStyle.BackColor
    }

    # Count frequencies of text groups to locate duplicates based on dynamic Match Range
    for ($i = 0; $i -lt $grid.Rows.Count; $i++) {
        $shortName = [string]$grid.Rows[$i].Cells["Short Name"].Value
        if ([System.String]::IsNullOrEmpty($shortName)) { continue }
        
        $prefix = if ($shortName.Length -ge $script:matchRangeCount) { $shortName.Substring(0, $script:matchRangeCount) } else { $shortName }
        $prefixCount[$prefix]++
    }

    # Assign matching group color assignments dynamically
    $assignedColors = @{}
    $colorIndex = 0

    for ($i = 0; $i -lt $grid.Rows.Count; $i++) {
        $shortName = [string]$grid.Rows[$i].Cells["Short Name"].Value
        if ([System.String]::IsNullOrEmpty($shortName)) { continue }
        
        $prefix = if ($shortName.Length -ge $script:matchRangeCount) { $shortName.Substring(0, $script:matchRangeCount) } else { $shortName }
        
        if ($prefixCount[$prefix] -gt 1) {
            if (-not $assignedColors.ContainsKey($prefix)) {
                $assignedColors[$prefix] = $HighlightColors[$colorIndex % $HighlightColors.Count]
                $colorIndex++
            }
            $grid.Rows[$i].DefaultCellStyle.BackColor = $assignedColors[$prefix]
        }
    }
}

function Update-DynamicReductionValues {
    $grid.SuspendLayout()
    
    # Recalculate cell content using current runtime criteria
    for ($i = 0; $i -lt $grid.Rows.Count; $i++) {
        $fileName = [string]$grid.Rows[$i].Cells["Filename"].Value
        if ($fileName.Length -gt $script:shortNameReductionCharCount) {
            $grid.Rows[$i].Cells["Short Name"].Value = $fileName.Substring($script:shortNameReductionCharCount)
        } else {
            $grid.Rows[$i].Cells["Short Name"].Value = ""
        }
    }
    
    # Process updated structural group background matching 
    Apply-DuplicateHighlighting
    $grid.ResumeLayout()
}

function Resize-ColumnWidths {
    foreach ($col in $grid.Columns) {
        $col.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::AllCells
        $w = $col.Width
        $col.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::None
        $col.Width = $w + 4
    }
}

# ==============================================================================
# CONTEXT MENU INTERACTION DISPATCHERS
# ==============================================================================
$contextMenu = New-Object System.Windows.Forms.ContextMenuStrip
$itemOpenFolder = New-Object System.Windows.Forms.ToolStripMenuItem("Open Containing Folder")
$itemPopulateData = New-Object System.Windows.Forms.ToolStripMenuItem("Populate Data")

[void]$contextMenu.Items.Add($itemOpenFolder)
[void]$contextMenu.Items.Add($itemPopulateData)

$itemOpenFolder.Add_Click({
    if ($grid.SelectedRows.Count -gt 0) {
        $row = $grid.SelectedRows[0]
        $fullPath = $row.Tag
        $literalPath = Get-LiteralWin32Path $fullPath
        if ($fullPath -and [System.IO.File]::Exists($literalPath)) {
            [System.Diagnostics.Process]::Start("explorer.exe", "/select,`"$fullPath`"")
        }
    }
})

$itemPopulateData.Add_Click({
    if ($grid.SelectedRows.Count -gt 0) {
        $row = $grid.SelectedRows[0]
        $fullPath = $row.Tag
        $literalPath = Get-LiteralWin32Path $fullPath
        
        if ($fullPath -and [System.IO.File]::Exists($literalPath) -and [System.IO.File]::Exists($ccProcessorScript)) {
            $ext = [System.IO.Path]::GetExtension($fullPath).ToLower()
            
            if ($VIDEO_EXTENSIONS -contains $ext) {
                # Ingest dependency methods safely
                . $ccProcessorScript
                
                # Process Closed Caption Evaluation
                if ((Get-Command Test-VideoHasCC -ErrorAction SilentlyContinue) -and $script:ffprobeBinary) {
                    $isContainerAssetCC = Test-VideoHasCC -filePath $fullPath -ffprobeBinary $script:ffprobeBinary
                    $row.Cells["Closed Caption"].Value = if ($isContainerAssetCC) { "cc" } else { "nocc" }
                }
                
                # Process Video Dimensions Extraction dynamically
                if ((Get-Command Get-VideoDimensions -ErrorAction SilentlyContinue) -and $script:ffprobeBinary) {
                    $dimensions = Get-VideoDimensions -filePath $fullPath -ffprobeBinary $script:ffprobeBinary
                    $row.Cells["Frame Width"].Value  = $dimensions.Width
                    $row.Cells["Frame Height"].Value = $dimensions.Height
                }
            }
        }
    }
})

# ==============================================================================
# UI INTERCEPT EVENTS
# ==============================================================================

# Dynamic monitor bound to character reduction changes
$numStepper.Add_ValueChanged({
    $script:shortNameReductionCharCount = [int]$numStepper.Value
    Update-DynamicReductionValues
})

# Dynamic monitor bound to Match Range step changes
$numMatchRange.Add_ValueChanged({
    $script:matchRangeCount = [int]$numMatchRange.Value
    $grid.SuspendLayout()
    Apply-DuplicateHighlighting
    $grid.ResumeLayout()
})

$grid.Add_CellMouseDown({
    param($sender, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right -and $e.RowIndex -ge 0) {
        $grid.ClearSelection()
        $grid.Rows[$e.RowIndex].Selected = $true
        $grid.CurrentCell = $grid.Rows[$e.RowIndex].Cells[$e.ColumnIndex]
        $contextMenu.Show([System.Windows.Forms.Control]::MousePosition)
    }
})

# ==============================================================================
# RUNTIME WORKSPACE ORCHESTRATION PIPELINE
# ==============================================================================
$dialog.Add_Shown({
    $grid.SuspendLayout()
    Populate-GridData
    Apply-DuplicateHighlighting
    Resize-ColumnWidths
    $grid.ResumeLayout()
})

[void]$dialog.ShowDialog()