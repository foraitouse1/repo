# util-Common.ps1

# ==============================================================================
# COMMON UTILITY SUBSYSTEM (SHARED CODES AND HELPER STRINGS)
# ==============================================================================

function Get-LiteralWin32Path {
    param([string]$Path)
    if ([System.String]::IsNullOrWhiteSpace($Path)) { return $Path }
    # Normalize path formatting and prepend the Win32 long path prefix if missing
    $fullyQualified = [System.IO.Path]::GetFullPath($Path)
    if (-not $fullyQualified.StartsWith("\\?\")) {
        if ($fullyQualified.StartsWith("\\")) {
            # UNC Network Path conversion
            return "\\?\UNC\" + $fullyQualified.Substring(2)
        }
        return "\\?\" + $fullyQualified
    }
    return $fullyQualified
}

function Get-UniqueDestinationPath {
    param(
        [string]$DestinationPath,
        [bool]$IsDirectory
    )
    if (-not $DestinationPath) { return $DestinationPath }
    
    $literalPath = Get-LiteralWin32Path $DestinationPath
    $exists = if ($IsDirectory) { [System.IO.Directory]::Exists($literalPath) } else { [System.IO.File]::Exists($literalPath) }
    
    if (-not $exists) { return $DestinationPath }

    $parentDir = [System.IO.Path]::GetDirectoryName($DestinationPath)
    $baseName  = [System.IO.Path]::GetFileNameWithoutExtension($DestinationPath)
    $extension = [System.IO.Path]::GetExtension($DestinationPath)
    $counter   = 1

    while ($exists) {
        $newName = if ($IsDirectory) { "${baseName} ($counter)" } else { "${baseName} ($counter)${extension}" }
        $checkPath = Join-Path $parentDir $newName
        $literalCheck = Get-LiteralWin32Path $checkPath
        
        $exists = if ($IsDirectory) { [System.IO.Directory]::Exists($literalCheck) } else { [System.IO.File]::Exists($literalCheck) }
        if (-not $exists) { return $checkPath }
        $counter++
    }
    return $DestinationPath
}

function Load-Properties {
    param([string]$Path)
    $properties = @{}
    if ([System.IO.File]::Exists($Path)) {
        try {
            $lines = [System.IO.File]::ReadAllLines($Path)
            foreach ($line in $lines) {
                $trimmed = $line.Trim()
                if ($trimmed.StartsWith("#") -or [System.String]::IsNullOrWhiteSpace($trimmed)) {
                    continue
                }
                $index = $trimmed.IndexOf('=')
                if ($index -gt 0) {
                    $key = $trimmed.Substring(0, $index).Trim()
                    $val = $trimmed.Substring($index + 1).Trim()
                    $properties[$key] = $val
                }
            }
        } catch {
            # Return empty baseline dictionary on system I/O exception
        }
    }
    return $properties
}

function Save-Properties {
    param(
        [string]$Path,
        [System.Collections.IDictionary]$Properties
    )
    try {
        $existing = @{}
        if ([System.IO.File]::Exists($Path)) {
            $existing = Load-Properties -Path $Path
        }
        
        foreach ($key in $Properties.Keys) {
            $existing[$key] = $Properties[$key]
        }
        
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.AppendLine("# Persistent Application Configurations Matrix Framework")
        [void]$sb.AppendLine("# Generated on: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
        
        foreach ($key in $existing.Keys) {
            [void]$sb.AppendLine("$key=$($existing[$key])")
        }
        
        [System.IO.File]::WriteAllText($Path, $sb.ToString(), [System.Text.Encoding]::UTF8)
    } catch {
        throw "Failed to preserve state configs properties matrix downstream: $_"
    }
}

function Export-UndoLog {
    param(
        [System.Collections.Generic.List[PSCustomObject]]$LogCollection,
        [string]$UndoLogPath
    )
    
    if (-not $LogCollection -or $LogCollection.Count -eq 0 -or -not $UndoLogPath) { 
        return 
    }
    
    try {
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.AppendLine("Action,TargetPath,BackupPath,Metadata")
        
        foreach ($entry in $LogCollection) {
            $action = $entry.Action -replace '"', '""'
            $target = $entry.TargetPath -replace '"', '""'
            $backup = $entry.BackupPath -replace '"', '""'
            $meta   = $entry.Metadata -replace '"', '""'
            [void]$sb.AppendLine("""$action"",""$target"",""$backup"",""$meta""")
        }
        
        [System.IO.File]::WriteAllText($UndoLogPath, $sb.ToString(), [System.Text.Encoding]::UTF8)
    } catch {
        # Gracefully handle unexpected ambient transaction logging failures
    }
}

function Invoke-GlobalRollback {
    param([string]$UndoLogPath)
    
    if (-not [System.IO.File]::Exists($UndoLogPath)) {
        Write-Output "Error: Rollback log file not found at '$UndoLogPath'"
        return
    }

    try {
        # Read lines, skipping the CSV header row
        $lines = [System.IO.File]::ReadAllLines($UndoLogPath) | Where-Object { $_.Trim() } | Select-Object -Skip 1
        if (-not $lines -or $lines.Count -eq 0) {
            Write-Output "Warning: Rollback log is empty."
            return
        }
        
        # Process entries in reverse order (LIFO) to safely unwind updates
        for ($i = $lines.Count -1; $i -ge 0; $i--) {
            $line = $lines[$i]
            if ([System.String]::IsNullOrWhiteSpace($line)) { continue }
            
            # Simple unquoting extraction from Action (CurrentPath) and TargetPath (OriginalPath)
            #$parts = $line.Split(',') | ForEach-Object { $_.Trim('"').Trim() }
	    $parts = [regex]::Split($line, ',(?=(?:[^"]*"[^"]*")*[^"]*$)') | ForEach-Object { $_.Trim().Trim('"') }
            
            if ($parts.Count -ge 2) {
                $currentPath  = Get-LiteralWin32Path $parts[0]
                $originalPath = Get-LiteralWin32Path $parts[1]

                if ([System.IO.File]::Exists($currentPath)) {
                    # If the source file somehow already exists at the target location, clear it before overwrite
                    if ([System.IO.File]::Exists($originalPath)) { 
                        [System.IO.File]::Delete($originalPath) 
                    }
                    
                    [System.IO.File]::Move($currentPath, $originalPath)
                    Write-Output "Rolled Back: $([System.IO.Path]::GetFileName($currentPath)) -> $([System.IO.Path]::GetFileName($originalPath))"
                } else {
                    Write-Output "Warning: Expected file missing, skipping rollback for: $currentPath"
                }
            }
        }
    } catch {
        Write-Output "Error during rollback execution handling routine: $_"
    }
}

# ==============================================================================
# COMPATIBILITY WRAPPERS / ALIASES
# ==============================================================================
function Save-TransactionLog {
    param(
        [System.Collections.Generic.List[PSCustomObject]]$LogCollection,
        [string]$UndoLogPath
    )
    Export-UndoLog -LogCollection $LogCollection -UndoLogPath $UndoLogPath
}