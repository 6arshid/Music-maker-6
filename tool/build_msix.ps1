<#
.SYNOPSIS
  Builds the MSIX package for the Microsoft Store:
  build\msix\EdnerRecords6-<version>.0-x64.msix

.DESCRIPTION
  1. flutter build windows --release (leave it out with -SkipBuild).
  2. Lays out the program, the Visual C++ runtime, windows\msix\AppxManifest.xml
     and windows\msix\Assets in build\msix\layout, and makes resources.pri.
  3. Packs it with MakeAppx and, unless -NoSign, signs it with SignTool.

  The Store signs every package again with its own certificate, so the
  signature made here is only for installing the package on a computer of
  your own before uploading it. The certificate must name the publisher of
  the manifest (CN=44315FA5-...).

  Signing keys never belong in the repository. The certificate and its
  password are read from, in this order:
    -Pfx / -PasswordFile
    the environment variables MM6_SIGN_PFX and MM6_SIGN_PASSWORD
    %USERPROFILE%\.mm6-signing\MusicMaker6.pfx and password.txt
  -NewTestCertificate makes a self-signed certificate in that last folder.

  The Windows SDK (MakeAppx, MakePri, SignTool) must be installed.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tool\build_msix.ps1 -NewTestCertificate
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tool\build_msix.ps1 -SkipBuild -NoSign
#>
[CmdletBinding()]
param(
  [switch] $SkipBuild,
  [switch] $NoSign,
  [switch] $NewTestCertificate,
  [string] $Pfx,
  [string] $PasswordFile
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$release = Join-Path $root 'build\windows\x64\runner\Release'
$out = Join-Path $root 'build\msix'
$layout = Join-Path $out 'layout'
$manifestSource = Join-Path $root 'windows\msix\AppxManifest.xml'
$assets = Join-Path $root 'windows\msix\Assets'
$keys = Join-Path $env:USERPROFILE '.mm6-signing'

function Find-SdkTool([string] $name) {
  $kits = "${env:ProgramFiles(x86)}\Windows Kits\10\bin"
  $tool = Get-ChildItem $kits -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^\d+(\.\d+)+$' } |
    Sort-Object { [version] $_.Name } -Descending |
    ForEach-Object { Join-Path $_.FullName "x64\$name" } |
    Where-Object { Test-Path $_ } |
    Select-Object -First 1
  if (-not $tool) { throw "$name was not found. Install the Windows SDK." }
  return $tool
}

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

# The publisher the certificate must carry: the one in the manifest.
$publisher = ([xml] (Get-Content -Raw -Encoding UTF8 $manifestSource)).Package.Identity.Publisher

function New-TestCertificate {
  New-Item -ItemType Directory -Force $keys | Out-Null
  $pfxPath = Join-Path $keys 'MusicMaker6.pfx'
  if (Test-Path $pfxPath) { throw "$pfxPath is there already; delete it first to make a new one." }
  $bytes = New-Object byte[] 24
  [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
  $plain = [Convert]::ToBase64String($bytes)
  $cert = New-SelfSignedCertificate -Type Custom -Subject $publisher -KeyUsage DigitalSignature `
    -FriendlyName 'Edner records 6 test signing' -CertStoreLocation 'Cert:\CurrentUser\My' `
    -KeyExportPolicy Exportable -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 `
    -NotAfter (Get-Date).AddYears(3) `
    -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
  try {
    $secure = ConvertTo-SecureString -String $plain -Force -AsPlainText
    Export-PfxCertificate -Cert $cert -FilePath $pfxPath -Password $secure | Out-Null
    Export-Certificate -Cert $cert -FilePath (Join-Path $keys 'MusicMaker6.cer') | Out-Null
    Set-Content -NoNewline -Encoding ASCII -Path (Join-Path $keys 'password.txt') -Value $plain
  } finally {
    # Only the files are kept; the personal store stays as it was.
    Remove-Item -Path "Cert:\CurrentUser\My\$($cert.Thumbprint)"
  }
  Write-Host "Made a test certificate in $keys"
}

if ($NewTestCertificate) { New-TestCertificate }

$makeappx = Find-SdkTool 'makeappx.exe'
$makepri = Find-SdkTool 'makepri.exe'
$signtool = if ($NoSign) { $null } else { Find-SdkTool 'signtool.exe' }

# Version a.b.c of pubspec.yaml becomes a.b.c.0 (the Store keeps the last part).
$version = (Select-String -Path (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*(\d+\.\d+\.\d+)').Matches[0].Groups[1].Value
$packageVersion = "$version.0"

if (-not $SkipBuild) {
  Push-Location $root
  try {
    & flutter build windows --release
    if ($LASTEXITCODE -ne 0) { throw 'The build failed.' }
  } finally { Pop-Location }
}
if (-not (Test-Path (Join-Path $release 'edner_records_6.exe'))) { throw "There is no release build in $release." }
if (-not (Test-Path (Join-Path $assets 'StoreLogo.scale-100.png'))) { throw 'Run python tool\make_msix_assets.py first.' }

# The layout of the package.
if (Test-Path $layout) { Remove-Item -Recurse -Force $layout }
New-Item -ItemType Directory -Force $layout | Out-Null
Copy-Item -Recurse (Join-Path $release '*') $layout
Get-ChildItem $layout -File | Where-Object { $_.Extension -in '.pdb', '.lib', '.exp', '.ilk' } | Remove-Item
$runtime = Find-Runtime
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item (Join-Path $runtime $dll) $layout
}
Copy-Item -Recurse $assets (Join-Path $layout 'Assets')
$manifest = (Get-Content -Raw -Encoding UTF8 $manifestSource).Replace('__VERSION__', $packageVersion)
[IO.File]::WriteAllText((Join-Path $layout 'AppxManifest.xml'), $manifest, (New-Object Text.UTF8Encoding $false))

# resources.pri: picks the right size of each picture, and names the languages.
$priConfig = Join-Path $out 'priconfig.xml'
& $makepri createconfig /cf $priConfig /dq 'en-US_fa-IR' /pv 10.0.0 /o | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'MakePri createconfig failed.' }
# One package, not a bundle: keep every size in one resources.pri.
$config = [xml] (Get-Content -Raw $priConfig)
foreach ($node in @($config.resources.packaging)) { if ($node) { [void] $node.ParentNode.RemoveChild($node) } }
$config.Save($priConfig)
& $makepri new /pr $layout /cf $priConfig /mn (Join-Path $layout 'AppxManifest.xml') /of (Join-Path $layout 'resources.pri') /o | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'MakePri failed.' }

$package = Join-Path $out "EdnerRecords6-$packageVersion-x64.msix"
& $makeappx pack /d $layout /p $package /o
if ($LASTEXITCODE -ne 0) { throw 'MakeAppx failed.' }

if (-not $NoSign) {
  if (-not $Pfx) { $Pfx = if ($env:MM6_SIGN_PFX) { $env:MM6_SIGN_PFX } else { Join-Path $keys 'MusicMaker6.pfx' } }
  $password = if ($PasswordFile) { (Get-Content -Raw $PasswordFile).Trim() }
    elseif ($env:MM6_SIGN_PASSWORD) { $env:MM6_SIGN_PASSWORD }
    elseif (Test-Path (Join-Path $keys 'password.txt')) { (Get-Content -Raw (Join-Path $keys 'password.txt')).Trim() }
    else { $null }
  if (-not (Test-Path $Pfx)) { throw "No certificate at $Pfx. Use -NewTestCertificate, -Pfx, or -NoSign." }
  $subject = (New-Object Security.Cryptography.X509Certificates.X509Certificate2($Pfx, $password)).Subject
  if ($subject -ne $publisher) { throw "The certificate is for '$subject', the manifest needs '$publisher'." }
  & $signtool sign /q /fd SHA256 /f $Pfx /p $password $package
  if ($LASTEXITCODE -ne 0) { throw 'SignTool failed.' }
}

$file = Get-Item $package
Write-Host ''
Write-Host ("{0}  ({1:N1} MB)" -f $file.FullName, ($file.Length / 1MB))
Write-Host "SHA-256 $((Get-FileHash -Algorithm SHA256 $file).Hash.ToLower())"
