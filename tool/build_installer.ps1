<#
.SYNOPSIS
  Builds the Windows installer: build\installer\EdnerRecords6-<version>-x64-setup.exe

.DESCRIPTION
  1. flutter build windows --release (leave it out with -SkipBuild).
  2. Gathers the program in build\installer\stage, with the Visual C++
     runtime beside it (so nothing else has to be installed).
  3. Compiles installer\edner_records_6.iss with Inno Setup 7.

  Inno Setup is looked for in build\tools\innosetup and in the usual
  places; -Iscc names another one. With -GetInnoSetup the version below is
  downloaded from its GitHub release (14 MB, licence: free for any use),
  checked, and unpacked into build\tools\innosetup. Nothing is installed.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tool\build_installer.ps1 -GetInnoSetup
#>
[CmdletBinding()]
param(
  [string] $Iscc,
  [switch] $GetInnoSetup,
  [switch] $SkipBuild
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$release = Join-Path $root 'build\windows\x64\runner\Release'
$out = Join-Path $root 'build\installer'
$stage = Join-Path $out 'stage'
$inno = Join-Path $root 'build\tools\innosetup'

# The release this script was tested with.
$innoUrl = 'https://github.com/jrsoftware/issrc/releases/download/is-7_1_1/innosetup-7.1.1-x64.exe'
$innoSha256 = '8a5a6711c3766a6e5fb74f280ba0e3551e719ce94538d901fdbd1f8f9920b3f0'

function Get-InnoSetup {
  $dir = Join-Path $root 'build\tools\innosetup-download'
  New-Item -ItemType Directory -Force $dir | Out-Null
  $file = Join-Path $dir 'innosetup.exe'
  Write-Host "Downloading $innoUrl"
  $ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest -UseBasicParsing -Uri $innoUrl -OutFile $file
  $hash = (Get-FileHash -Algorithm SHA256 $file).Hash
  if ($hash -ne $innoSha256) { throw "The download is not the expected file (SHA-256 $hash)." }
  if ((Get-AuthenticodeSignature $file).Status -ne 'Valid') { throw 'The download has no valid signature.' }
  # Portable: no registry entries, no shortcuts, no uninstaller.
  $arguments = '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER', '/PORTABLE=1', "/DIR=`"$inno`""
  $p = Start-Process -FilePath $file -ArgumentList $arguments -PassThru -Wait
  if ($p.ExitCode -ne 0) { throw "Unpacking Inno Setup failed (exit code $($p.ExitCode))." }
  Remove-Item -Recurse -Force $dir
}

function Find-Iscc {
  $places = @(
    $Iscc,
    (Join-Path $inno 'ISCC.exe'),
    "$env:LOCALAPPDATA\Programs\Inno Setup 7\ISCC.exe",
    "$env:ProgramFiles\Inno Setup 7\ISCC.exe",
    "${env:ProgramFiles(x86)}\Inno Setup 7\ISCC.exe"
  )
  foreach ($p in $places) { if ($p -and (Test-Path $p)) { return $p } }
  throw 'Inno Setup 7 was not found. Run again with -GetInnoSetup, or give its compiler with -Iscc.'
}

# The redistributable C++ runtime of the Visual Studio that builds the app.
function Find-Runtime {
  $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
  if (-not (Test-Path $vswhere)) { throw 'Visual Studio (Build Tools) was not found.' }
  $vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
  $dir = Get-ChildItem (Join-Path $vs 'VC\Redist\MSVC') -Directory |
    Where-Object { $_.Name -match '^\d+(\.\d+)+$' } |
    Sort-Object { [version] $_.Name } -Descending |
    ForEach-Object { Get-ChildItem (Join-Path $_.FullName 'x64') -Directory -Filter 'Microsoft.VC*.CRT' -ErrorAction SilentlyContinue } |
    Select-Object -First 1
  if (-not $dir) { throw 'The redistributable C++ runtime was not found in Visual Studio.' }
  return $dir.FullName
}

if ($GetInnoSetup -and -not (Test-Path (Join-Path $inno 'ISCC.exe'))) { Get-InnoSetup }
$compiler = Find-Iscc

$version = (Select-String -Path (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*(\d+\.\d+\.\d+)').Matches[0].Groups[1].Value

if (-not $SkipBuild) {
  Push-Location $root
  try {
    & flutter build windows --release
    if ($LASTEXITCODE -ne 0) { throw 'The build failed.' }
  } finally { Pop-Location }
}
if (-not (Test-Path (Join-Path $release 'edner_records_6.exe'))) { throw "There is no release build in $release." }

if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item -Recurse (Join-Path $release '*') $stage
# Left by the build tools, of no use to the program.
Get-ChildItem $stage -File | Where-Object { $_.Extension -in '.pdb', '.lib', '.exp', '.ilk' } | Remove-Item
$runtime = Find-Runtime
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item (Join-Path $runtime $dll) $stage
}

& $compiler /Qp "/DAppVersion=$version" "/DStageDir=$stage" "/DOutputDir=$out" (Join-Path $root 'installer\edner_records_6.iss')
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup reported an error.' }

$setup = Get-Item (Join-Path $out "EdnerRecords6-$version-x64-setup.exe")
$hash = (Get-FileHash -Algorithm SHA256 $setup).Hash.ToLower()
Write-Host ''
Write-Host ("{0}  ({1:N1} MB)" -f $setup.FullName, ($setup.Length / 1MB))
Write-Host "SHA-256 $hash"
