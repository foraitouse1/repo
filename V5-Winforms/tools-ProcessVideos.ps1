# tools-ProcessVideos.ps1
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
$MenuItemText     = "Process Videos Pipeline"
$Enabled          = $true
$AppliesToFile    = $false
$AppliesToFolders = $true
$CanUndo          = $false

if (-not $TargetContextPath) { return }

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
# PIPELINE CONFIGURATION MATRIX (EASY EXTENSION)
# ==============================================================================
# Add or remove tools from this array to change the execution chain.
# Each entry points to the filename of a script located in the same directory.
$ToolPipeline = @(
    "tools-DirectoryUndivide.ps1",
    "tools-ReplaceUnderscoreWithSpace.ps1",
    "tools-RemoveDirectoryName+SpaceFromChildNames.ps1",
    "tools-Replace' - 'WithSpace.ps1",
    "tools-FixEpisodeNumbers.ps1"
)

# ==============================================================================
# MODIFICATION EXECUTION MODE
# ==============================================================================
if (-not [System.IO.Directory]::Exists((Get-LiteralWin32Path $TargetContextPath))) {
    Write-Output "Error: Target directory path does not exist."
    return
}

Write-Output ">>> Launching Process Videos Pipeline on: $TargetContextPath"

$stepCounter = 1
foreach ($toolName in $ToolPipeline) {
    $toolScriptPath = Join-Path $PSScriptRoot $toolName
    Write-Output ">>> [Step $stepCounter/$($ToolPipeline.Count)] Invoking: $toolName"
    
    if (-not [System.IO.File]::Exists($toolScriptPath)) {
        Write-Output "CRITICAL ERROR: Step $stepCounter failed. Tool script missing at: '$toolScriptPath'"
        return
    }
    
    # Reset tracking variable for execution loop errors
    $hasStepError = $false
    
    # Generate standard "undo-" named transaction log per child tool step
    $activeUndoLogPath = Join-Path $PSScriptRoot "undo-$($toolName.Replace('.ps1', ''))-$([Guid]::NewGuid().Guid).log"

    try {
        # Execute script sequentially in synchronous step mode, capturing streams
        $output = & $toolScriptPath -TargetContextPath $TargetContextPath -UndoLogPath $activeUndoLogPath 2>&1
        
        foreach ($line in $output) {
            Write-Output $line
            # Catch standard error object footprints or internal custom script abort indicators
            if ($line -is [System.Management.Automation.ErrorRecord] -or $line.ToString().StartsWith("Error:", [System.StringComparison]::OrdinalIgnoreCase) -or $line.ToString().StartsWith("CRITICAL", [System.StringComparison]::OrdinalIgnoreCase)) {
                $hasStepError = $true
                $errorMessage = $line.ToString()
            }
        }
    } catch {
        $hasStepError = $true
        $errorMessage = $_.Exception.Message
    }
    
    if ($hasStepError) {
        Write-Output "CRITICAL ERROR: Pipeline execution halted at step $stepCounter ($toolName). Reason: $errorMessage"
        return
    }
    
    # Manually append this individual step's transaction context into the engine UI global stack register
    $childToolName = $toolName
    $runtimeChildUndoEngine = {
        param([switch]$Undo, [string]$UndoLogPath)
        $childScript = Join-Path $PSScriptRoot $childToolName
        if ([System.IO.File]::Exists($childScript)) {
            & $childScript -TargetContextPath $TargetContextPath -UndoLogPath $UndoLogPath -Undo:$true
        }
    }.GetNewClosure()

    $transactionItem = [PSCustomObject]@{
        ToolName   = $toolName.Replace(".ps1", "")
        ScriptPath = $runtimeChildUndoEngine
        LogPath    = $activeUndoLogPath
        ActiveTree = if ($Global:DriveExplorerSession.ActiveContextTree -eq "Left") { $leftTree } else { $rightTree }
    }
    $global:UndoTransactionStack.Push($transactionItem)
    $undoLastOperation.Enabled = $true
    
    $stepCounter++
}

Write-Output ">>> Pipeline Complete. All automated video sequence optimizations passed."