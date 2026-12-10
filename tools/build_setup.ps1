# Build Centurion-Setup.exe: one file that installs the native port for the current user (no administrator rights).
#   powershell -ExecutionPolicy Bypass -File tools\build_setup.ps1 [-GameDir <folder with OVL0.OVL>] [-Out C:\work\centurion_dist]
# The game is built into -Out\stage (never the play folder, where a game may be running), with the game files copied
# from -GameDir; setup.exe carries them all as resources (see tools\setup\setup.c).
# The setup holds the original game's files: keep it for your own computers, never in the public repository.
param(
  [string]$Toolchain = 'C:\work\toolchain',
  [string]$GameDir   = 'C:\work\Centurion-native',
  [string]$Out       = 'C:\work\centurion_dist'
)
$ErrorActionPreference = 'Stop'
$repo  = Split-Path -Parent $PSScriptRoot
$bin   = Join-Path $Toolchain 'llvm-mingw-20261104-ucrt-aarch64\bin'
$stage = Join-Path $Out 'stage'
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
New-Item -ItemType Directory -Force $stage | Out-Null

& (Join-Path $PSScriptRoot 'build_windows.ps1') -Toolchain $Toolchain -Play $stage -GameDir $GameDir
Copy-Item (Join-Path $PSScriptRoot 'setup\README.txt') $stage

# the payload: exactly these files, in this order
$names = @('centurion.exe', 'SDL2.dll', 'cmap.bin', 'OVL0.OVL') +
         @(Get-ChildItem $stage -Include *.DAT, *.DIR -File -Recurse | Sort-Object Name | ForEach-Object Name) + @('README.txt')
foreach ($n in $names) { if (-not (Test-Path (Join-Path $stage $n))) { throw "missing from the stage: $n" } }
if ($names.Count -lt 18) { throw "only $($names.Count) files staged: are the game files in $GameDir?" }

$build = Join-Path $Out 'setup-build'
New-Item -ItemType Directory -Force $build | Out-Null
[IO.File]::WriteAllText((Join-Path $build 'list.txt'), ($names -join "`n") + "`n", (New-Object Text.UTF8Encoding $false))
$fwd = { param($p) $p -replace '\\', '/' }
$rc = @(
  "1 ICON `"$(& $fwd (Join-Path $repo 'port\centurion.ico'))`"",
  "1 24 `"$(& $fwd (Join-Path $PSScriptRoot 'setup\setup.manifest'))`"",
  "99 RCDATA `"$(& $fwd (Join-Path $build 'list.txt'))`""
)
for ($i = 0; $i -lt $names.Count; $i++) { $rc += "$(100 + $i) RCDATA `"$(& $fwd (Join-Path $stage $names[$i]))`"" }
Set-Content -Encoding ascii (Join-Path $build 'setup.rc') $rc

$res = Join-Path $build 'setup_res.o'
& (Join-Path $bin 'x86_64-w64-mingw32-windres.exe') (Join-Path $build 'setup.rc') -O coff -o $res
if ($LASTEXITCODE) { throw "windres failed ($LASTEXITCODE)" }

$hash = (git -C $repo rev-parse --short HEAD).Trim()
if (git -C $repo status --porcelain -- port tools/setup) { $hash += '+' }
$version = (Get-Date -Format 'yyyy.MM.dd') + " ($hash)"
# the version goes in through a header: Windows PowerShell 5.1 drops quotes inside a -D argument
Set-Content -Encoding ascii (Join-Path $build 'setup_version.h') "#define SETUP_VERSION `"$version`""
$exe = Join-Path $Out 'Centurion-Setup.exe'
& (Join-Path $bin 'x86_64-w64-mingw32-clang.exe') -O2 -Wall -Wextra -std=c11 -municode -mwindows -include (Join-Path $build 'setup_version.h') `
  (Join-Path $PSScriptRoot 'setup\setup.c') $res -lole32 -luuid -lshell32 -o $exe
if ($LASTEXITCODE) { throw "setup compile failed ($LASTEXITCODE)" }
$size = [math]::Round((Get-Item $exe).Length / 1MB, 1)
Write-Host "Built $exe ($size MB, version $version, $($names.Count) files)"
