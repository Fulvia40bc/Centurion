# Build the player's installer: one Advanced-Civilization-Setup-<V>.exe for ARM64 and x64 PCs, with the game's files
# inside it (for players who own the game: Erik's family copy, never for publishing).
#   powershell -ExecutionPolicy Bypass -File tools\build_installer.ps1 -GameDir C:\path\to\the\installed\game
#       [-Dist C:\work\advciv_dist] [-Version V] [-Iscc C:\work\toolchain\innosetup\ISCC.exe]
# PowerShell 5.1 and 7. Steps:
#   1. the two player zips advciv-<V>-windows-arm64.zip / -x64.zip in -Dist (tools\package.ps1 makes them if missing;
#      without -Version, the newest pair there);
#   2. a fresh staging folder -Dist\installer_stage: game\ from -GameDir, common\ (the zips' files that are equal on
#      both architectures), arm64\ and x64\ (the files that differ: advciv.exe and the DLLs);
#   3. ISCC on tools\installer\advciv.iss; prints the installer's path, size and SHA-256.
# The game folder is only read. Left out of game\: save games (savgame*.dat), zip files, advciv.ini, ctest.txt, an
# AdvCiv\ subfolder (the port installed into the game folder), an earlier install's uninstaller (unins*.exe/.dat/.msg)
# and Setup files, desktop.ini and Thumbs.db. So the folder an earlier installer made can serve as -GameDir too
# (its ACIV.CFG then carries that player's settings). Nothing here goes into the
# repository: the staging folder and the installer stay under -Dist.
param(
  [Parameter(Mandatory = $true)][string]$GameDir,
  [string]$Dist    = 'C:\work\advciv_dist',
  [string]$Version = '',
  [string]$Iscc    = 'C:\work\toolchain\innosetup\ISCC.exe'
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

function Fail([string]$msg) { Write-Host "build_installer: $msg"; exit 1 }

# ---- the game folder --------------------------------------------------------------------------------------------
$GameDir = $GameDir.Trim().Trim('"')   # "C:\x\" passed through a command line arrives as C:\x" (the \" rule)
if (-not (Test-Path -LiteralPath $GameDir -PathType Container)) { Fail "no folder $GameDir" }
$GameDir = (Resolve-Path -LiteralPath $GameDir).ProviderPath.TrimEnd('\', '/')   # 'C:\x\' and 'E:\' keep their
                                     # separator in Resolve-Path, but the relative paths below are cut at length + 1
foreach ($f in @('AC_MAIN.EXE', 'ACIV.CT1', 'ACIV.CT2', 'ACIV.CT3', 'ACIV.CT4', 'ACIV.CT5', 'ACIV.CFG', 'ACIV.ICO')) {
  if (-not (Test-Path -LiteralPath (Join-Path $GameDir $f) -PathType Leaf)) { Fail "$GameDir has no ${f}: not an installed Advanced Civilization" }
}
if (-not (Test-Path -LiteralPath $Iscc -PathType Leaf)) { Fail "no Inno Setup compiler at $Iscc" }

# ---- 1. the two zips ----------------------------------------------------------------------------------------------
New-Item -ItemType Directory -Force $Dist | Out-Null
$Dist = (Resolve-Path -LiteralPath $Dist).ProviderPath.TrimEnd('\', '/')   # a full path: Get-Rel cuts FullName by it
if (-not $Version) {
  $arm = Get-ChildItem -LiteralPath $Dist -Filter 'advciv-*-windows-arm64.zip' | Sort-Object LastWriteTime -Descending |
    Select-Object -First 1
  if ($arm) { $Version = $arm.Name -replace '^advciv-(.*)-windows-arm64\.zip$', '$1' }
}
$zipArm = if ($Version) { Join-Path $Dist "advciv-$Version-windows-arm64.zip" } else { '' }
$zipX64 = if ($Version) { Join-Path $Dist "advciv-$Version-windows-x64.zip" } else { '' }
if (-not $Version -or -not (Test-Path -LiteralPath $zipArm) -or -not (Test-Path -LiteralPath $zipX64)) {
  Write-Host "build_installer: making the player zips (tools\package.ps1)"
  $pkgArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'package.ps1'), '-Out', $Dist)
  if ($Version) { $pkgArgs += @('-Version', $Version) }
  & powershell.exe @pkgArgs | Out-Host
  if ($LASTEXITCODE -ne 0) { Fail "package.ps1 failed ($LASTEXITCODE)" }
  if (-not $Version) {
    $arm = Get-ChildItem -LiteralPath $Dist -Filter 'advciv-*-windows-arm64.zip' | Sort-Object LastWriteTime -Descending |
      Select-Object -First 1
    $Version = $arm.Name -replace '^advciv-(.*)-windows-arm64\.zip$', '$1'
  }
  $zipArm = Join-Path $Dist "advciv-$Version-windows-arm64.zip"
  $zipX64 = Join-Path $Dist "advciv-$Version-windows-x64.zip"
  foreach ($z in @($zipArm, $zipX64)) { if (-not (Test-Path -LiteralPath $z)) { Fail "package.ps1 made no $z" } }
}
if ($Version -notmatch '^(\d{4})(\d{2})(\d{2})-') { Fail "version $Version does not start with yyyymmdd-" }
$numVer = '{0}.{1}.{2}.0' -f [int]$Matches[1], [int]$Matches[2], [int]$Matches[3]

# ---- 2. the staging folder ------------------------------------------------------------------------------------------
$stage = Join-Path $Dist 'installer_stage'
if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
$unz = Join-Path $stage 'unzipped'
foreach ($p in @('game', 'common', 'arm64', 'x64', 'unzipped\arm64', 'unzipped\x64')) {
  New-Item -ItemType Directory -Force (Join-Path $stage $p) | Out-Null
}
Expand-Archive -LiteralPath $zipArm -DestinationPath (Join-Path $unz 'arm64')
Expand-Archive -LiteralPath $zipX64 -DestinationPath (Join-Path $unz 'x64')

function Get-Rel([string]$root) {   # relative path -> SHA-256 of every file under $root
  $t = @{}
  foreach ($f in Get-ChildItem -LiteralPath $root -Recurse -File) {
    $t[$f.FullName.Substring($root.Length + 1)] = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
  }
  return $t
}
$rootArm = Join-Path $unz 'arm64\AdvCiv'
$rootX64 = Join-Path $unz 'x64\AdvCiv'
$hArm = Get-Rel $rootArm
$hX64 = Get-Rel $rootX64
if (-not $hArm.ContainsKey('advciv.exe') -or -not $hX64.ContainsKey('advciv.exe')) { Fail "a zip has no AdvCiv\advciv.exe" }
$nCommon = 0; $nArm = 0; $nX64 = 0
foreach ($rel in $hArm.Keys) {
  $isBinary = $rel -match '\.(exe|dll)$'
  if (-not $isBinary -and $hX64.ContainsKey($rel) -and $hX64[$rel] -eq $hArm[$rel]) {
    $dst = Join-Path (Join-Path $stage 'common') $rel
    New-Item -ItemType Directory -Force (Split-Path -Parent $dst) | Out-Null
    Copy-Item -LiteralPath (Join-Path $rootArm $rel) -Destination $dst
    $nCommon++
  } elseif ($isBinary -and $rel -notmatch '[\\/]') {
    Copy-Item -LiteralPath (Join-Path $rootArm $rel) -Destination (Join-Path $stage 'arm64')
    $nArm++
  } else {
    Fail "$rel differs between the two zips but is not a top-level .exe or .dll"
  }
}
foreach ($rel in $hX64.Keys) {
  if ($rel -match '\.(exe|dll)$' -and $rel -notmatch '[\\/]') {
    Copy-Item -LiteralPath (Join-Path $rootX64 $rel) -Destination (Join-Path $stage 'x64')
    $nX64++
  } elseif (-not $hArm.ContainsKey($rel)) {
    Fail "$rel is only in the x64 zip"
  }
}
Remove-Item -LiteralPath $unz -Recurse -Force

$nGame = 0; $skipped = New-Object System.Collections.Generic.List[string]
foreach ($f in Get-ChildItem -LiteralPath $GameDir -Recurse -File) {
  $rel = $f.FullName.Substring($GameDir.Length + 1)
  $top = ($rel -split '[\\/]')[0]
  if ($f.Name -like 'savgame*.dat' -or $f.Name -like '*.zip' -or $f.Name -eq 'advciv.ini' -or
      $f.Name -eq 'ctest.txt' -or $f.Name -like 'unins*.exe' -or $f.Name -like 'unins*.dat' -or
      $f.Name -like 'unins*.msg' -or $f.Name -like 'Advanced-Civilization-Setup-*.exe' -or
      $f.Name -eq 'desktop.ini' -or $f.Name -eq 'Thumbs.db' -or ($rel -match '[\\/]' -and $top -eq 'AdvCiv')) {
    $skipped.Add($rel); continue
  }
  $dst = Join-Path (Join-Path $stage 'game') $rel
  New-Item -ItemType Directory -Force (Split-Path -Parent $dst) | Out-Null
  Copy-Item -LiteralPath $f.FullName -Destination $dst
  $nGame++
}
Write-Host ("build_installer: staged {0} game files, {1} common, {2} ARM64 and {3} x64 files of the port {4}" -f
  $nGame, $nCommon, $nArm, $nX64, $Version)
if ($skipped.Count) { Write-Host ("build_installer: left out of the game folder: " + ($skipped -join ', ')) }

# ---- 3. compile ---------------------------------------------------------------------------------------------------
$iss = Join-Path $repo 'tools\installer\advciv.iss'
& $Iscc /Q "/DStage=$stage" "/DAppVer=$Version" "/DNumVer=$numVer" "/DOutDir=$Dist" $iss
if ($LASTEXITCODE -ne 0) { Fail "ISCC failed ($LASTEXITCODE)" }
$exe = Join-Path $Dist "Advanced-Civilization-Setup-$Version.exe"
if (-not (Test-Path -LiteralPath $exe)) { Fail "ISCC wrote no $exe" }
$i = Get-Item -LiteralPath $exe
Write-Host ("build_installer: {0}  {1:N1} MB  {2}" -f $i.FullName, ($i.Length / 1MB),
  (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLower())
