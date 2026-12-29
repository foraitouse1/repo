# FileFolderNameAnalyzer.ps1

param(
    [string]$Path
)

# Core initialization
if (-not $Path) { return $null }

# ==============================================================================
# INITIALIZE SHARED UTILITIES
# ==============================================================================
$commonPath = Join-Path $PSScriptRoot "util-Common.ps1"
if ([System.IO.File]::Exists($commonPath)) {
    . $commonPath
} else {
    Write-Output "ERROR: Core utility script missing at '$commonPath'"
    return $null
}

$literalPath = Get-LiteralWin32Path $Path
$isDir = [System.IO.Directory]::Exists($literalPath)
$isFile = [System.IO.File]::Exists($literalPath)

if (-not $isDir -and -not $isFile) { return $null }

# Base Object structure returned to the calling tools
$result = [PSCustomObject]@{
    IsDirectory   = $isDir
    OriginalName  = [System.IO.Path]::GetFileName($Path)
    FullPath      = [System.IO.Path]::GetFullPath($Path)
    Extension     = if ($isDir) { "N/A (Directory)" } else { [System.IO.Path]::GetExtension($Path) }
    ValidFormat   = $false  
    Year          = $null
    Title         = $null
    Genres        = @()
    ImdbRating    = $null
    Language      = $null
    HasCC         = $false
    MissingPieces = @()     
}

# Isolate the core string to parse (strip extension if it's a file)
$workingString = if ($isDir) { $result.OriginalName } else { [System.IO.Path]::GetFileNameWithoutExtension($Path) }
$workingString = $workingString.Trim()

# --------------------------------------------------------------------------
# PARSING LOGIC BLOCK (SHARED STRATEGY BETWEEN FILES & FOLDERS)
# --------------------------------------------------------------------------

# A. Extract Year (Look for 4 digits at the very beginning)
if ($workingString -match '^(?<Year>\d{4})\s+(?<Remainder>.*)$') {
    $result.Year = $Matches['Year']
    $workingString = $Matches['Remainder'].Trim()
} else {
    $result.MissingPieces += "Year"
}

# B. Extract Language and CC block (Look for trailing brackets [...] )
if ($workingString -match '^(?<Remainder>.*)\s+\[(?<InnerBrackets>.*?)\]$') {
    $inner = $Matches['InnerBrackets'].Trim()
    $workingString = $Matches['Remainder'].Trim()
    
    if ($inner -match '^(?<Lang>[A-Za-z]+)\s+(?<CC>cc|nocc)$') {
        $result.Language = $Matches['Lang'].Trim()
        if ($Matches['CC'] -eq 'cc') { $result.HasCC = $true }
    } elseif ($inner -match '^(?<CC>cc|nocc)$') {
        $result.MissingPieces += "Language"
        if ($Matches['CC'] -eq 'cc') { $result.HasCC = $true }
    } else {
        $result.Language = $inner
        $result.MissingPieces += "CC/NoCC Tag"
    }
} else {
    $result.MissingPieces += "Language"
    $result.MissingPieces += "CC/NoCC Tag"
}

# C. Extract Genres and IMDB Rating (Look for trailing braces {...} )
if ($workingString -match '^(?<Remainder>.*)\s+\{(?<InnerBraces>.+?)\}$') {
    $inner = $Matches['InnerBraces'].Trim()
    $workingString = $Matches['Remainder'].Trim()
    
    if ($inner -match '^(?<Genres>.*)\s+(?<Rating>\d\.\d)$') {
        $result.ImdbRating = [double]$Matches['Rating']
        if ($Matches['Genres']) {
            $result.Genres = $Matches['Genres'].Split(' ', [System.StringSplitOptions]::RemoveEmptyEntries)
        }
    } else {
        $result.Genres = $inner.Split(' ', [System.StringSplitOptions]::RemoveEmptyEntries)
        $result.MissingPieces += "IMDB Rating"
    }
} else {
    $result.MissingPieces += "Genres"
    $result.MissingPieces += "IMDB Rating"
}

# D. The Remainder is the Title
if (-not [System.String]::IsNullOrWhiteSpace($workingString)) {
    $result.Title = $workingString
    $result.ValidFormat = $true 
} else {
    $result.Title = "Unknown"
    $result.MissingPieces += "Title"
}

return $result