# tools-GenerateHandbrakeWorkfile.ps1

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
$MenuItemText     = "Generate Handbrake Workfile..."
$Enabled          = $true
$AppliesToFile    = $false
$AppliesToFolders = $true
$CanUndo          = $true

if (-not $TargetContextPath -and -not $UndoLogPath) { return }

# Video Extensions match default application configurations
$VIDEO_EXTENSIONS = @(".mp4", ".mkv", ".avi", ".mov", ".wmv", ".flv", ".webm", ".m4v")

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
# CONFIG.PROPERTIES PARSING ENGINE
# ==============================================================================
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $scriptDir "config.properties"

$cliDefaultDir = $TargetContextPath # Contextual fallback
$destDefaultDir = ""

if ([System.IO.File]::Exists((Get-LiteralWin32Path $configPath))) {
    [System.IO.File]::ReadAllLines((Get-LiteralWin32Path $configPath)) | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#")) {
            if ($line -match "^HandBrake\.cliDefaultDir\s*=\s*(.*)$") {
                $parsedCli = $Matches[1].Trim().Trim('"').Trim("'")
                if (-not [System.String]::IsNullOrWhiteSpace($parsedCli)) { $cliDefaultDir = $parsedCli }
            }
            elseif ($line -match "^HandBrake\.destDefaultDir\s*=\s*(.*)$") {
                $parsedDest = $Matches[1].Trim().Trim('"').Trim("'")
                if (-not [System.String]::IsNullOrWhiteSpace($parsedDest)) { $destDefaultDir = $parsedDest }
            }
        }
    }
}

# ==============================================================================
# UNDO / ROLLBACK TRANSACTION MODE
# ==============================================================================
if ($Undo -or $PSBoundParameters.ContainsKey('Undo')) {
    if ($UndoLogPath -and [System.IO.File]::Exists((Get-LiteralWin32Path $UndoLogPath))) {
        Write-Output ">>> Starting Rollback: Removing generated Handbrake workfiles and folders..."
        
        $lines = [System.IO.File]::ReadAllLines((Get-LiteralWin32Path $UndoLogPath)) | ForEach-Object { $_.Trim() } | Where-Object { $_ }
        $directoriesToClean = New-Object System.Collections.Generic.List[string]

        if ($lines.Count -gt 1) {
            # Safely process backward to clean files first, then directories
            for ($i = $lines.Count - 1; $i -ge 1; $i--) {
                # $columns = $lines[$i].Split(",") | ForEach-Object { $_.Trim('"') }
		# Splits by comma only if it's followed by an even number of quotes (outside quotes)
		$columns = [regex]::Split($lines[$i], ',(?=(?:[^"]*"[^"]*")*[^"]*$)') | ForEach-Object { $_.Trim().Trim('"') }
                if ($columns.Count -ge 2) {
                    $itemType = $columns[0]
                    $itemPath = $columns[1]
                    $literalPath = Get-LiteralWin32Path $itemPath

                    if ($itemType -eq "File" -and [System.IO.File]::Exists($literalPath)) {
                        try {
                            [System.IO.File]::Delete($literalPath)
                            Write-Output "Deleted generated file: $itemPath"
                        } catch {
                            Write-Output "ERROR removing file during rollback: $_"
                        }
                    } elseif ($itemType -eq "Directory") {
                        [void]$directoriesToClean.Add($itemPath)
                    }
                }
            }

            foreach ($dir in $directoriesToClean) {
                $literalDir = Get-LiteralWin32Path $dir
                if ([System.IO.Directory]::Exists($literalDir) -and ([System.IO.Directory]::GetFileSystemEntries($literalDir).Count -eq 0)) {
                    try {
                        [System.IO.Directory]::Delete($literalDir)
                        Write-Output "Removed empty generated directory: $dir"
                    } catch {
                        # Suppress platform context and explorer locks
                    }
                }
            }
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
# POPUP DIALOG WINDOW CREATION (WinForms UI Design Engine)
# ------------------------------------------------------------------------------
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$promptForm = New-Object System.Windows.Forms.Form
$promptForm.Text = "Generate Handbrake Workfile"
$promptForm.Size = New-Object System.Drawing.Size(600, 260)
$promptForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$promptForm.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
$promptForm.MaximizeBox = $false
$promptForm.MinimizeBox = $false
$promptForm.TopMost = $true

function Add-Label($text, $x, $y, $w, $h) {
    $label = New-Object System.Windows.Forms.Label
    $label.Text = $text
    $label.Location = New-Object System.Drawing.Point($x, $y)
    $label.Size = New-Object System.Drawing.Size($w, $h)
    $label.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    [void]$promptForm.Controls.Add($label)
}

Add-Label "CLI Location:" 20 22 100 20
$txtCliLoc = New-Object System.Windows.Forms.TextBox
$txtCliLoc.Location = New-Object System.Drawing.Point(130, 20)
$txtCliLoc.Size = New-Object System.Drawing.Size(320, 20)
$txtCliLoc.Text = $cliDefaultDir
[void]$promptForm.Controls.Add($txtCliLoc)

$btnBrowseCli = New-Object System.Windows.Forms.Button
$btnBrowseCli.Text = "Browse"
$btnBrowseCli.Location = New-Object System.Drawing.Point(460, 19)
$btnBrowseCli.Size = New-Object System.Drawing.Size(65, 23)
[void]$promptForm.Controls.Add($btnBrowseCli)

$btnOpenCli = New-Object System.Windows.Forms.Button
$btnOpenCli.Text = "^"
$btnOpenCli.Location = New-Object System.Drawing.Point(530, 19)
$btnOpenCli.Size = New-Object System.Drawing.Size(30, 23)
[void]$promptForm.Controls.Add($btnOpenCli)

Add-Label "Preset File:" 20 57 100 20
$txtPresetFile = New-Object System.Windows.Forms.TextBox
$txtPresetFile.Location = New-Object System.Drawing.Point(130, 55)
$txtPresetFile.Size = New-Object System.Drawing.Size(320, 20)
[void]$promptForm.Controls.Add($txtPresetFile)

$btnBrowsePreset = New-Object System.Windows.Forms.Button
$btnBrowsePreset.Text = "Browse"
$btnBrowsePreset.Location = New-Object System.Drawing.Point(460, 54)
$btnBrowsePreset.Size = New-Object System.Drawing.Size(65, 23)
[void]$promptForm.Controls.Add($btnBrowsePreset)

Add-Label "Preset Name:" 20 92 100 20
$cmbPresetName = New-Object System.Windows.Forms.ComboBox
$cmbPresetName.Location = New-Object System.Drawing.Point(130, 90)
$cmbPresetName.Size = New-Object System.Drawing.Size(320, 21)
$cmbPresetName.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
[void]$promptForm.Controls.Add($cmbPresetName)

Add-Label "Destination:" 20 127 100 20
$txtDest = New-Object System.Windows.Forms.TextBox
$txtDest.Location = New-Object System.Drawing.Point(130, 125)
$txtDest.Size = New-Object System.Drawing.Size(320, 20)
$txtDest.Text = $destDefaultDir
[void]$promptForm.Controls.Add($txtDest)

$btnBrowseDest = New-Object System.Windows.Forms.Button
$btnBrowseDest.Text = "Browse"
$btnBrowseDest.Location = New-Object System.Drawing.Point(460, 124)
$btnBrowseDest.Size = New-Object System.Drawing.Size(65, 23)
[void]$promptForm.Controls.Add($btnBrowseDest)

$btnOpenDest = New-Object System.Windows.Forms.Button
$btnOpenDest.Text = "^"
$btnOpenDest.Location = New-Object System.Drawing.Point(530, 124)
$btnOpenDest.Size = New-Object System.Drawing.Size(30, 23)
[void]$promptForm.Controls.Add($btnOpenDest)

$btnGen = New-Object System.Windows.Forms.Button
$btnGen.Text = "Generate"
$btnGen.Location = New-Object System.Drawing.Point(395, 175)
$btnGen.Size = New-Object System.Drawing.Size(80, 28)
$btnGen.DialogResult = [System.Windows.Forms.DialogResult]::OK
$promptForm.AcceptButton = $btnGen
[void]$promptForm.Controls.Add($btnGen)

$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = "Cancel"
$btnCancel.Location = New-Object System.Drawing.Point(485, 175)
$btnCancel.Size = New-Object System.Drawing.Size(80, 28)
$btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
$promptForm.CancelButton = $btnCancel
[void]$promptForm.Controls.Add($btnCancel)

# ------------------------------------------------------------------------------
# UI INTERACTION EVENTS IMPLEMENTATION
# ------------------------------------------------------------------------------
$InvokeFolderBrowser = {
    param($textBoxElement)
    $browser = New-Object System.Windows.Forms.FolderBrowserDialog
    if ([System.IO.Directory]::Exists((Get-LiteralWin32Path $textBoxElement.Text))) {
        $browser.SelectedPath = $textBoxElement.Text
    }
    if ($browser.ShowDialog($promptForm) -eq [System.Windows.Forms.DialogResult]::OK) {
        $textBoxElement.Text = $browser.SelectedPath
    }
}

$btnBrowseCli.Add_Click({ &$InvokeFolderBrowser $txtCliLoc })
$btnBrowseDest.Add_Click({ &$InvokeFolderBrowser $txtDest })

$btnOpenCli.Add_Click({ if ([System.IO.Directory]::Exists((Get-LiteralWin32Path $txtCliLoc.Text))) { Start-Process $txtCliLoc.Text } })
$btnOpenDest.Add_Click({ if ([System.IO.Directory]::Exists((Get-LiteralWin32Path $txtDest.Text))) { Start-Process $txtDest.Text } })

$btnBrowsePreset.Add_Click({
    $fileBrowser = New-Object System.Windows.Forms.OpenFileDialog
    $fileBrowser.Filter = "JSON Files (*.json)|*.json"
    if ([System.IO.Directory]::Exists((Get-LiteralWin32Path $txtCliLoc.Text))) {
        $fileBrowser.InitialDirectory = $txtCliLoc.Text
    }
    if ($fileBrowser.ShowDialog($promptForm) -eq [System.Windows.Forms.DialogResult]::OK) {
        $txtPresetFile.Text = $fileBrowser.FileName
        
        try {
            $cmbPresetName.Items.Clear()
            $jsonText = [System.IO.File]::ReadAllText((Get-LiteralWin32Path $fileBrowser.FileName))
            
            $matches = [regex]::Matches($jsonText, '"PresetName"\s*:\s*"([^"\\]*(?:\\.[^"\\]*)*)"')
            if ($matches.Count -gt 0) {
                foreach ($m in $matches) {
                    $val = $m.Groups[1].Value
                    if (-not $cmbPresetName.Items.Contains($val)) {
                        [void]$cmbPresetName.Items.Add($val)
                    }
                }
                if ($cmbPresetName.Items.Count -gt 0) { $cmbPresetName.SelectedIndex = 0 }
            } else {
                [void]$cmbPresetName.Items.Add("Default")
                $cmbPresetName.SelectedIndex = 0
            }
        } catch {
            [System.Windows.Forms.MessageBox]::Show("Error parsing preset JSON keys: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }
})

if ($promptForm.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
    Write-Output "Operation cancelled by user."
    return
}

# ------------------------------------------------------------------------------
# WORKFILE TRANSCRIPTION ENGINE
# ------------------------------------------------------------------------------
$cliDir = $txtCliLoc.Text
$destDir = $txtDest.Text
$presetPath = $txtPresetFile.Text
$selectedPreset = $cmbPresetName.SelectedItem

if (-not [System.IO.Directory]::Exists((Get-LiteralWin32Path $cliDir))) {
    Write-Output "Error: The specified CLI folder destination path is invalid."
    return
}
if ([System.String]::IsNullOrWhiteSpace($destDir)) {
    Write-Output "Error: A valid output destination folder path must be configured."
    return
}

$batFilePath = Join-Path $cliDir "HandBrakeWork.bat"
$logCollection = New-Object System.Collections.Generic.List[PSCustomObject]
$sbBatContent = New-Object System.Text.StringBuilder

[void]$sbBatContent.AppendLine("@echo off")
[void]$sbBatContent.AppendLine("chcp 65001 > nul")

Write-Output ">>> Scanning folder tree map under: $TargetContextPath"

$allItems = Get-ChildItem -LiteralPath $TargetContextPath -Recurse

foreach ($item in $allItems) {
    if (-not $item.PSIsContainer) {
        if ($VIDEO_EXTENSIONS -contains $item.Extension.ToLower()) {
            
            $relativeFolder = $item.DirectoryName.Substring($TargetContextPath.Length)
            $targetOutputFolder = Join-Path $destDir $relativeFolder
            $targetOutputFilePath = Join-Path $targetOutputFolder "$($item.BaseName).mp4"

            $commandLineStr = "HandBrakeCLI --preset-import-file `"$presetPath`" -Z `"$selectedPreset`" -i `"$($item.FullName)`" -o `"$targetOutputFilePath`""
            [void]$sbBatContent.AppendLine($commandLineStr)
            
            [void]$logCollection.Add([PSCustomObject]@{ Type = "Directory"; Path = $targetOutputFolder })
        }
    }
}

if ($logCollection.Count -gt 0) {
    try {
        $uniqueDirs = $logCollection | Select-Object -ExpandProperty Path -Unique
        foreach ($folder in $uniqueDirs) {
            $literalFolder = Get-LiteralWin32Path $folder
            if (-not [System.IO.Directory]::Exists($literalFolder)) {
                [void][System.IO.Directory]::CreateDirectory($literalFolder)
            }
        }

        $utf8Encoding = New-Object System.Text.UTF8Encoding($true)
        [System.IO.File]::WriteAllText((Get-LiteralWin32Path $batFilePath), $sbBatContent.ToString(), $utf8Encoding)
        
        Write-Output ">>> Successfully wrote safe Unicode batch instructions into work file: $batFilePath"

        $undoLogBuilder = New-Object System.Text.StringBuilder
        [void]$undoLogBuilder.AppendLine('"Type","Path"')
        [void]$undoLogBuilder.AppendLine("""File"",""$batFilePath""")
        
        $sortedDirs = $logCollection | Where-Object { $_.Type -eq "Directory" } | Sort-Object {$_.Path.Length} -Descending
        foreach ($row in $sortedDirs) {
            [void]$undoLogBuilder.AppendLine("""$($row.Type)"",""$($row.Path)""")
        }
        
        [System.IO.File]::WriteAllText((Get-LiteralWin32Path $UndoLogPath), $undoLogBuilder.ToString(), [System.Text.Encoding]::UTF8)
        Write-Output ">>> Processing metrics fully logged to Undo Transaction Manager."
        
    } catch {
        Write-Output "Critical writing anomaly encountered: $_"
    }
} else {
    Write-Output ">>> Process complete. No video matching file assets found to process."
}