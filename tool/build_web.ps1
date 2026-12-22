<#
.SYNOPSIS
  Builds the browser version: build\web, and build\EdnerRecords6-<version>-web.zip
  to upload to a web server.

.DESCRIPTION
  1. The audio engine for the browser (WebAssembly with threads) with
     wasm-pack, into web\pkg. Needs the Rust nightly toolchain with rust-src
     and the wasm32-unknown-unknown target, and wasm-pack. Leave it out with
     -SkipEngine when native\mm6_engine did not change.
  2. flutter build web, with every file served from the site itself (no
     CDN): the page is cross-origin isolated, which most CDNs do not allow.
  3. Zips build\web.

  The server must send two headers with every file:
      Cross-Origin-Opener-Policy: same-origin
      Cross-Origin-Embedder-Policy: require-corp
  .htaccess (Apache, cPanel), _headers (Netlify, Cloudflare Pages) and
  web.config (IIS) in the zip do that. Without them the page installs a
  service worker that adds them, which needs HTTPS. See docs\WEB.md.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tool\build_web.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tool\build_web.ps1 -BaseHref /studio/
  For a site where the app lives in a folder: https://example.com/studio/
#>
[CmdletBinding()]
param(
  [string] $BaseHref = '/',
  [switch] $SkipEngine
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$crate = Join-Path $root 'native\mm6_engine'
$pkg = Join-Path $root 'web\pkg'
$out = Join-Path $root 'build\web'

if (-not $BaseHref.StartsWith('/') -or -not $BaseHref.EndsWith('/')) {
  throw "BaseHref must start and end with '/' (got '$BaseHref')."
}

if (-not $SkipEngine) {
  Write-Host '== Engine (WebAssembly)'
  # Threads in a browser: shared memory, imported so that every worker uses
  # the same one, and the symbols wasm-bindgen needs to start a thread.
  # 2 GiB at most; the browser reserves it only as it is used.
  $env:RUSTUP_TOOLCHAIN = 'nightly'
  $env:RUSTFLAGS = @(
    '-C target-feature=+atomics,+bulk-memory,+mutable-globals'
    '-C link-arg=--shared-memory'
    '-C link-arg=--max-memory=2147483648'
    '-C link-arg=--import-memory'
    '-C link-arg=--export=__wasm_init_tls'
    '-C link-arg=--export=__tls_size'
    '-C link-arg=--export=__tls_align'
    '-C link-arg=--export=__tls_base'
    '-C link-arg=--export=__heap_base'
  ) -join ' '
  try {
    & wasm-pack build -t no-modules -d $pkg --no-typescript --out-name mm6_engine --release $crate -- -Z build-std=std,panic_abort
    if ($LASTEXITCODE -ne 0) { throw "wasm-pack failed ($LASTEXITCODE)" }
  } finally {
    Remove-Item Env:RUSTUP_TOOLCHAIN, Env:RUSTFLAGS -ErrorAction SilentlyContinue
  }
}
if (-not (Test-Path (Join-Path $pkg 'mm6_engine_bg.wasm'))) {
  throw 'web\pkg has no engine: run without -SkipEngine.'
}

Write-Host '== App'
Push-Location $root
try {
  & flutter build web --release --no-web-resources-cdn --no-wasm-dry-run --base-href $BaseHref
  if ($LASTEXITCODE -ne 0) { throw "flutter build web failed ($LASTEXITCODE)" }
} finally {
  Pop-Location
}
# wasm-pack's own notes are not for the site.
Remove-Item (Join-Path $out 'pkg\.gitignore'), (Join-Path $out 'pkg\package.json') -ErrorAction SilentlyContinue
# Flutter's service worker would compete with mm6_isolation.js; the page never
# registers it.
Remove-Item (Join-Path $out 'flutter_service_worker.js'), (Join-Path $out '.last_build_id') -ErrorAction SilentlyContinue
foreach ($f in '.htaccess', '_headers', 'web.config') {
  Copy-Item (Join-Path $root "web\hosting\$f") (Join-Path $out $f) -Force
}
Remove-Item (Join-Path $out 'hosting') -Recurse -ErrorAction SilentlyContinue

$version = (Select-String -Path (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value
$zip = Join-Path $root "build\EdnerRecords6-$version-web.zip"
Remove-Item $zip -ErrorAction SilentlyContinue
# Compress-Archive leaves out files whose names start with a dot.
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($out, $zip, [System.IO.Compression.CompressionLevel]::Optimal, $false)
$mb = '{0:N1}' -f ((Get-Item $zip).Length / 1MB)
Write-Host "== Done: $zip ($mb MB)"
Write-Host '   Upload what is inside it to the web server; see docs\WEB.md.'
