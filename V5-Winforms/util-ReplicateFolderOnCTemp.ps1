Add-Type -AssemblyName System.Windows.Forms

# Prompt for source folder
$folderDialog = New-Object System.Windows.Forms.FolderBrowserDialog
$folderDialog.Description = "Select the source folder"
$folderDialog.ShowNewFolderButton = $false

if ($folderDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
    Write-Host "Operation cancelled."
    exit
}

# Source folder selected by the user
$SourceRoot = $folderDialog.SelectedPath

# Preserve the selected folder name under C:\Temp
$SelectedFolderName = Split-Path $SourceRoot -Leaf
$DestinationRoot = Join-Path "C:\Temp" $SelectedFolderName

# Create the destination root
New-Item -ItemType Directory -Path $DestinationRoot -Force | Out-Null

# Recreate the directory structure
Get-ChildItem -Path $SourceRoot -Directory -Recurse | ForEach-Object {

    $relativePath = $_.FullName.Substring($SourceRoot.Length).TrimStart('\')
    $destFolder = Join-Path $DestinationRoot $relativePath

    New-Item -ItemType Directory -Path $destFolder -Force | Out-Null
}

# Create empty .txt placeholder files
Get-ChildItem -Path $SourceRoot -File -Recurse | ForEach-Object {

    $relativePath = $_.FullName.Substring($SourceRoot.Length).TrimStart('\')
    $destFile = Join-Path $DestinationRoot ($relativePath + ".txt")

    $destDir = Split-Path $destFile -Parent
    New-Item -ItemType Directory -Path $destDir -Force | Out-Null

    New-Item -ItemType File -Path $destFile -Force | Out-Null
}

Write-Host ""
Write-Host "Completed successfully."
Write-Host "Source:      $SourceRoot"
Write-Host "Destination: $DestinationRoot"