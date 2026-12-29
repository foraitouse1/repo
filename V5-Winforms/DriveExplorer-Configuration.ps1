# DriveExplorer-Configuration.ps1
# ==============================================================================
# LOCAL PROPERTIES MANAGER (Preserves non-app manual properties on save via util)
# ==============================================================================
$Configuration = [PSCustomObject]@{
    LoadFrameProperties = {
        param($form)
        $form.Size = New-Object System.Drawing.Size(1000, 700) 
        try {
            if ([System.IO.File]::Exists($ConfigFile)) {
                $props = Load-Properties -Path $ConfigFile
                if ($props.ContainsKey('Width') -and $props.ContainsKey('Height')) {
                    $form.Width  = [int]$props['Width']
                    $form.Height = [int]$props['Height']
                }
                if ($props.ContainsKey('X') -and $props.ContainsKey('Y')) {
                    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
                    $form.Location = New-Object System.Drawing.Point([int]$props['X'], [int]$props['Y'])
                }
            }
        } catch {
            $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
        }
    }
    SaveFrameProperties = {
        param($w, $h, $x, $y)
        try {
            $newValues = @{'Width' = "$w"; 'Height' = "$h"; 'X' = "$x"; 'Y' = "$y"}
            Save-Properties -Path $ConfigFile -Properties $newValues
        } catch {}
    }
}

function New-FileModel {
    param([System.IO.FileSystemInfo]$Item)
    $NextToLast = ""
    if ($Item.Attributes.HasFlag([System.IO.FileAttributes]::Directory)) {
        $NextToLast = $Item.Name
    } else {
        if ($Item.Parent) { $NextToLast = $Item.Parent.Name }
    }
    return [PSCustomObject]@{
        Name              = $Item.Name
        Path              = $Item.FullName
        NextToLast        = $NextToLast
        Size              = if ($Item.Length) { $Item.Length } else { 0 }
        IsDirectory       = $Item.Attributes.HasFlag([System.IO.FileAttributes]::Directory)
        CreationTime      = $Item.CreationTime
        LastModifiedTime  = $Item.LastWriteTime
    }
}