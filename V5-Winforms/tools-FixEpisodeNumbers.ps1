# tools-FixEpisodeNumbers.ps1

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
$MenuItemText     = "Fix Episode Numbers"
$Enabled          = $true
$AppliesToFile    = $false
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
# UNDO / ROLLBACK TRANSACTION MODE
# ==============================================================================
if ($Undo -or $PSBoundParameters.ContainsKey('Undo')) {
    Invoke-GlobalRollback $UndoLogPath
    return
}

# ==============================================================================
# MODIFICATION EXECUTION MODE
# ==============================================================================
if (-not [System.IO.Directory]::Exists((Get-LiteralWin32Path $TargetContextPath))) {
    Write-Output "Error: Target directory path does not exist."
    return
}

$logCollection = New-Object System.Collections.Generic.List[PSCustomObject]

# ------------------------------------------------------------------------------
# MODULAR PATTERN DEFINITIONS
# Add more rules here seamlessly. 
# '$1' references the Season digits, '$2' references the Episode digits.
# ------------------------------------------------------------------------------
$ReplacementRules = @(
    # Pattern 1: Matches "S01E01" -> converts to "01-01" (Case-Insensitive)
    @{
        RegexPattern     = "S(\d{2})E(\d{2})"
        RegexReplacement = '$1-$2'
    },
    
    # Pattern 2: Matches "S01 E01 -" -> converts to "01-01" (Case-Insensitive)
    @{
        RegexPattern     = "S(\d{2}) E(\d{2}) -"
        RegexReplacement = '$1-$2'
    }
    
    # <--- Drop future pattern sections right here following the same structure
)

try {
    # Isolate first level child files via Win32 literal namespaces
    $childFiles = [System.IO.Directory]::GetFiles((Get-LiteralWin32Path $TargetContextPath))
    if ($childFiles.Count -eq 0) {
        return
    }

    foreach ($filePath in $childFiles) {
        try {
            # Safely slice strings using regex to bypass standard PowerShell provider errors
            if ($filePath -match '^(?<Parent>.*)[\\/](?<Leaf>[^\\/]+)$') {
                $parentDir = $Matches['Parent']
                $fileName  = $Matches['Leaf']
            } else {
                continue
            }
            
            $matchedRule = $null
            $newItemName = $fileName

            # Scan sequentially through the rules until a matching pattern hits
            foreach ($rule in $ReplacementRules) {
                if ($fileName -match $rule.RegexPattern) {
                    $matchedRule = $rule
                    $newItemName = [regex]::Replace($fileName, $rule.RegexPattern, $rule.RegexReplacement, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
                    break 
                }
            }

            # If a pattern substitution successfully modified the filename string
            if ($matchedRule -and $newItemName -ne $fileName) {
                # Ensure the trailing slash layout matches what was returned natively
                $separator = if ($parentDir.EndsWith("\") -or $parentDir.EndsWith("/")) { "" } else { "\" }
                $targetDest = "${parentDir}${separator}${newItemName}"

                # Handle potential duplicate name collisions smoothly using util framework
                $finalDestinationPath = Get-UniqueDestinationPath $targetDest $false

                $literalSource = Get-LiteralWin32Path $filePath
                $literalDest = Get-LiteralWin32Path $finalDestinationPath

                [System.IO.File]::Move($literalSource, $literalDest)
                
                # Safe leaf name extraction for console logging output
                $finalLeafName = if ($finalDestinationPath -match '[^\\/]+$') { $Matches[0] } else { $newItemName }
                Write-Output "Renamed: $fileName to $finalLeafName"
                
                # Populating transaction fields explicitly aligned to match Export-UndoLog collection schemas
                [void]$logCollection.Add([PSCustomObject]@{
                    Action     = $finalDestinationPath # Column 1 (Current Location)
                    TargetPath = $filePath             # Column 2 (Original Location)
                    BackupPath = ""
                    Metadata   = ""
                })
            }
        } catch {
            $errLeaf = if ($filePath -match '[^\\/]+$') { $Matches[0] } else { $filePath }
            Write-Output "Failed to process file '$errLeaf': $_"
        }
    }
} catch {
    Write-Output "Critical error scanning directory target files: $_"
}

# Save transaction history map to local log file container
Save-TransactionLog $logCollection $UndoLogPath

if ($logCollection.Count -gt 0) {
    Write-Output ">>> Operation Complete. $($logCollection.Count) file(s) updated."
}