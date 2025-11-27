<#
Interactive helper to ingest downloaded EDA assets (symbols/footprints/models/datasheets)
into the repo structure and register symbol/footprint libraries in KiCad 9+.

Run:
  pwsh -File tools/import_asset.ps1

You can also pre-fill parameters:
  pwsh -File tools/import_asset.ps1 -InputPath "C:\Downloads\LM555.zip" -PartNumber "LM555" -Variant "LM555CN" -FriendlyName "LM555 Timer"
#>

[CmdletBinding()]
param(
  [string]$InputPath,
  [string]$PartNumber,
  [string]$Variant,
  [string]$FriendlyName
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Definition
$repoRoot   = Split-Path -Parent $scriptRoot

function Prompt-Default {
  param([string]$Message, [string]$Default)
  $suffix = if ($Default) { " [$Default]" } else { "" }
  $resp = Read-Host "$Message$suffix"
  if ([string]::IsNullOrWhiteSpace($resp)) { return $Default }
  return $resp
}

function Sanitize-Name {
  param([string]$Value)
  if (-not $Value) { return "" }
  return ($Value -replace '[^A-Za-z0-9._+-]', '_')
}

function Get-KicadConfigFolder {
  $root = Join-Path $env:APPDATA 'kicad'
  if (-not (Test-Path $root)) { return $null }
  $dirs = Get-ChildItem -Path $root -Directory | Sort-Object Name -Descending
  if ($dirs.Count -eq 0) { return $null }
  return $dirs[0].FullName
}

function Ensure-Table {
  param([string]$TablePath, [string]$Header)
  if (-not (Test-Path $TablePath)) {
    $content = "($Header`n)"
    Set-Content -LiteralPath $TablePath -Value $content -Encoding UTF8
  }
}

function Add-LibEntry {
  param(
    [string]$TablePath,
    [string]$Header,
    [string]$LibName,
    [string]$Uri,
    [string]$Descr
  )

  Ensure-Table -TablePath $TablePath -Header $Header
  $raw = Get-Content -LiteralPath $TablePath -Raw
  $escaped = [regex]::Escape($LibName)
  if ($raw -match "\\(lib\\s+\\(name\\s+$escaped\\b") {
    Write-Host "KiCad lib '$LibName' already present in $TablePath" -ForegroundColor Yellow
    return
  }

  $normalizedUri = $Uri -replace '\\', '/'
  $line = "  (lib (name $LibName) (type ""KiCad"") (uri ""$normalizedUri"") (options """") (descr ""$Descr""))"

  if ($raw -notmatch "\\)\\s*$") {
    $raw = "($Header`n)"
  }
  $updated = $raw -replace "\\)\\s*$", "$line`n)"
  Set-Content -LiteralPath $TablePath -Value $updated -Encoding UTF8
  Write-Host "Added KiCad lib '$LibName' -> $normalizedUri" -ForegroundColor Green
}

function Copy-IfAny {
  param(
    [System.Collections.IEnumerable]$Items,
    [string]$DestinationFolder,
    [string]$RenameTo  # optional basename
  )
  if (-not $Items -or $Items.Count -eq 0) { return $null }
  if (-not (Test-Path $DestinationFolder)) {
    New-Item -ItemType Directory -Path $DestinationFolder | Out-Null
  }
  $copied = @()
  foreach ($item in $Items) {
    $targetName = if ($RenameTo) { "$RenameTo$($item.Extension)" } else { $item.Name }
    $dest = Join-Path $DestinationFolder $targetName
    Copy-Item -LiteralPath $item.FullName -Destination $dest -Force
    $copied += $dest
  }
  return $copied
}

# --- Gather inputs -----------------------------------------------------------
if (-not $InputPath) {
  $InputPath = Prompt-Default -Message "Path to folder or zip of assets" -Default ""
}
if (-not $InputPath) { throw "InputPath is required." }
if (-not (Test-Path $InputPath)) { throw "InputPath '$InputPath' not found." }
$resolvedInput = (Resolve-Path $InputPath).Path

$workingPath = $resolvedInput
$tempToDelete = $null
if ($resolvedInput.ToLower().EndsWith('.zip')) {
  $tmpRoot = Join-Path $repoRoot "tmp"
  if (-not (Test-Path $tmpRoot)) { New-Item -ItemType Directory -Path $tmpRoot | Out-Null }
  $tempToDelete = Join-Path $tmpRoot "extract_$([IO.Path]::GetFileNameWithoutExtension($resolvedInput))"
  if (Test-Path $tempToDelete) { Remove-Item -Recurse -Force $tempToDelete }
  New-Item -ItemType Directory -Path $tempToDelete | Out-Null
  Expand-Archive -LiteralPath $resolvedInput -DestinationPath $tempToDelete -Force
  $workingPath = $tempToDelete
  Write-Host "Extracted zip to $workingPath"
}

$defaultBase = Split-Path $workingPath -Leaf
$defaultBase = ($defaultBase -replace '\.zip$', '')
$FriendlyName = if ($FriendlyName) { $FriendlyName } else { $defaultBase }
$FriendlyName = Prompt-Default -Message "Friendly name" -Default $FriendlyName
$PartNumber = if ($PartNumber) { $PartNumber } else { $defaultBase }
$PartNumber = Sanitize-Name (Prompt-Default -Message "Base part number" -Default $PartNumber)
if (-not $Variant) { $Variant = Prompt-Default -Message "Variant/package code" -Default $PartNumber }
$Variant = Sanitize-Name $Variant

if (-not $PartNumber) { throw "PartNumber cannot be empty." }
if (-not $Variant) { throw "Variant cannot be empty." }

$partRoot = Join-Path $repoRoot ("parts\" + $PartNumber)
$symbolsDir = Join-Path $partRoot "symbols\kicad"
$footDir    = Join-Path $partRoot ("footprints\kicad\" + $Variant)
$modelsDir  = Join-Path $partRoot ("models\fusion\" + $Variant)
$datasDir   = Join-Path $partRoot "datasheets"

@($partRoot,$symbolsDir,$footDir,$modelsDir,$datasDir) | ForEach-Object {
  if (-not (Test-Path $_)) { New-Item -ItemType Directory -Path $_ | Out-Null }
}

# --- Collect files -----------------------------------------------------------
$files = Get-ChildItem -Path $workingPath -Recurse -File
$symbolFiles    = $files | Where-Object { $_.Extension -eq '.kicad_sym' -or $_.Extension -eq '.lib' }
$footprintFiles = $files | Where-Object { $_.Extension -eq '.kicad_mod' }
$modelFiles     = $files | Where-Object { $_.Extension -in @('.step','.stp','.wrl','.3mf') }
$datasheets     = $files | Where-Object { $_.Extension -eq '.pdf' }
$prettyDirs     = Get-ChildItem -Path $workingPath -Recurse -Directory -Filter '*.pretty'

if (-not $symbolFiles -and -not $footprintFiles -and $prettyDirs.Count -eq 0 -and -not $modelFiles -and -not $datasheets) {
  throw "No recognizable assets found under $workingPath"
}

# --- Copy assets into structure ---------------------------------------------
$primarySymbolPath = $null
$primarySymbolName = $null
if ($symbolFiles.Count -gt 0) {
  $copied = Copy-IfAny -Items @($symbolFiles[0]) -DestinationFolder $symbolsDir -RenameTo $PartNumber
  $primarySymbolPath = $copied[0]
  $primarySymbolName = Split-Path $primarySymbolPath -Leaf
  if ($symbolFiles.Count -gt 1) {
    $extra = Copy-IfAny -Items $symbolFiles[1..($symbolFiles.Count-1)] -DestinationFolder $symbolsDir
    Write-Host "Stored additional symbol files: $($extra -join ', ')" -ForegroundColor Yellow
  }
}

# Build a footprint library folder with all .kicad_mod
$prettyTarget = Join-Path $footDir "$PartNumber.pretty"
if (-not (Test-Path $prettyTarget)) { New-Item -ItemType Directory -Path $prettyTarget | Out-Null }
if ($prettyDirs.Count -gt 0) {
  foreach ($dir in $prettyDirs) {
    Copy-Item -Path (Join-Path $dir.FullName '*') -Destination $prettyTarget -Recurse -Force
  }
}
if ($footprintFiles.Count -gt 0) {
  Copy-Item -Path $footprintFiles.FullName -Destination $prettyTarget -Force
}
$hasFootprints = (Get-ChildItem -Path $prettyTarget -Filter *.kicad_mod -File -ErrorAction SilentlyContinue).Count -gt 0

if ($modelFiles.Count -gt 0) {
  Copy-IfAny -Items $modelFiles -DestinationFolder $modelsDir | Out-Null
}
if ($datasheets.Count -gt 0) {
  Copy-IfAny -Items $datasheets -DestinationFolder $datasDir | Out-Null
}

# --- Metadata stub ----------------------------------------------------------
$metaPath = Join-Path $partRoot "metadata.json"
if (-not (Test-Path $metaPath)) {
  $meta = [ordered]@{
    part_number  = $PartNumber
    friendly_name= $FriendlyName
    manufacturer = ""
    mpn          = ""
    lifecycle    = ""
    datasheet_url= ""
    notes        = "Auto-generated stub; update with real values."
    variant_map  = @([ordered]@{
      order_code   = $Variant
      package      = ""
      symbol_rel   = if ($primarySymbolName) { "symbols/kicad/$primarySymbolName" } else { "" }
      footprint_rel= if ($hasFootprints) { "footprints/kicad/$Variant/$PartNumber.pretty" } else { "" }
      model_rel    = if ($modelFiles.Count -gt 0) { "models/fusion/$Variant/" + $modelFiles[0].Name } else { "" }
      datasheet_rel= if ($datasheets.Count -gt 0) { "datasheets/" + $datasheets[0].Name } else { "" }
    })
  }
  ($meta | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $metaPath -Encoding UTF8
  Write-Host "Created metadata stub at $metaPath"
}

# --- Register in KiCad ------------------------------------------------------
$kicadConfig = Get-KicadConfigFolder
if (-not $kicadConfig) {
  Write-Host "KiCad config folder not found under %APPDATA%\\kicad; skipping KiCad registration." -ForegroundColor Yellow
} else {
  $symTable = Join-Path $kicadConfig 'sym-lib-table'
  $fpTable  = Join-Path $kicadConfig 'fp-lib-table'
  if ($primarySymbolPath) {
    $symName = "${PartNumber}_sym"
    Add-LibEntry -TablePath $symTable -Header 'kicad_sym_lib_table' -LibName $symName -Uri $primarySymbolPath -Descr "EDA_lib $PartNumber"
  } else {
    Write-Host "No symbol found; sym-lib-table not touched." -ForegroundColor Yellow
  }
  if ($hasFootprints) {
    $fpName = "${PartNumber}_fp"
    Add-LibEntry -TablePath $fpTable -Header 'kicad_fp_lib_table' -LibName $fpName -Uri $prettyTarget -Descr "EDA_lib $PartNumber ($Variant)"
  } else {
    Write-Host "No footprints found; fp-lib-table not touched." -ForegroundColor Yellow
  }
}

Write-Host "`nDone. Part stored at: $partRoot" -ForegroundColor Cyan
if ($tempToDelete -and (Test-Path $tempToDelete)) {
  Remove-Item -Recurse -Force $tempToDelete
}
