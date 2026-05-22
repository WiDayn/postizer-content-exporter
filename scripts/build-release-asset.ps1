param(
  [string]$Version = $env:POSTIZER_PACK_VERSION,
  [string]$OutDir = $(if ($env:POSTIZER_PACK_DIST_DIR) { $env:POSTIZER_PACK_DIST_DIR } else { "dist/release" }),
  [string]$BuildDir = $(if ($env:POSTIZER_PACK_BUILD_DIR) { $env:POSTIZER_PACK_BUILD_DIR } else { "dist/build" }),
  [string]$SDKDir = $env:POSTIZER_SDK_DIR
)

$ErrorActionPreference = "Stop"

if (-not $Version) {
  $Version = $env:GITHUB_REF_NAME
}
if (-not ($Version -match '^v[0-9]+\.[0-9]+\.[0-9]+$')) {
  throw "POSTIZER_PACK_VERSION must match vX.X.X; got: $Version"
}

$packageVersion = $Version.Substring(1)
$assetName = "content-exporter-$Version.zip"

if ($SDKDir) {
  go mod edit "-replace=postizer=$SDKDir"
}

go test ./...
if ($LASTEXITCODE -ne 0) {
  throw "go test failed"
}

Remove-Item -LiteralPath $BuildDir, $OutDir -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $BuildDir, $OutDir | Out-Null

function Build-Platform {
  param([string]$GOOS, [string]$GOArch)

  $suffix = "$GOOS-$GOArch"
  $binDir = Join-Path $BuildDir "bin"
  New-Item -ItemType Directory -Force $binDir | Out-Null
  $output = Join-Path $binDir "content-exporter-$suffix"
  if ($GOOS -eq "windows") {
    $output = "$output.exe"
  }

  Write-Host "Building $suffix..."
  $env:CGO_ENABLED = "0"
  $env:GOOS = $GOOS
  $env:GOARCH = $GOArch
  go build -trimpath -ldflags="-s -w -X main.pluginVersion=$packageVersion" -o $output ./cmd/postizer-content-exporter
  if ($LASTEXITCODE -ne 0) {
    throw "go build failed for $suffix"
  }
}

Build-Platform linux amd64
Build-Platform linux arm64
Build-Platform darwin amd64
Build-Platform darwin arm64
Build-Platform windows amd64

Remove-Item Env:\GOOS -ErrorAction SilentlyContinue
Remove-Item Env:\GOARCH -ErrorAction SilentlyContinue
Remove-Item Env:\CGO_ENABLED -ErrorAction SilentlyContinue

$packDir = Join-Path $BuildDir "content-exporter"
$pluginDir = Join-Path $packDir "plugins/content-exporter"
$pluginBinDir = Join-Path $pluginDir "bin"
$pluginUIDir = Join-Path $pluginDir "ui"
New-Item -ItemType Directory -Force $pluginBinDir, $pluginUIDir | Out-Null

$bundleManifest = Get-Content -Raw -LiteralPath "manifest.json" | ConvertFrom-Json
$bundleManifest.version = $packageVersion
$bundleManifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $packDir "manifest.json") -Encoding UTF8

$pluginManifest = Get-Content -Raw -LiteralPath "plugins/content-exporter/manifest.json" | ConvertFrom-Json
$pluginManifest.version = $packageVersion
$pluginManifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $pluginDir "manifest.json") -Encoding UTF8

Copy-Item -LiteralPath "plugins/content-exporter/ui/export.json" -Destination (Join-Path $pluginUIDir "export.json")
Get-ChildItem -LiteralPath (Join-Path $BuildDir "bin") -Filter "content-exporter-*" -File |
  Copy-Item -Destination $pluginBinDir

$assetPath = Join-Path $OutDir $assetName
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path -LiteralPath $assetPath) {
  Remove-Item -LiteralPath $assetPath -Force
}

$fixedTime = [DateTimeOffset]::new([DateTime]::SpecifyKind([DateTime]"2026-01-01T00:00:00", [DateTimeKind]::Utc))
$zip = [System.IO.Compression.ZipFile]::Open($assetPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
  $packRoot = (Resolve-Path $packDir).Path.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
  $files = Get-ChildItem -LiteralPath $packDir -Recurse -File | Sort-Object FullName
  foreach ($file in $files) {
    $relative = $file.FullName.Substring($packRoot.Length).Replace('\', '/')
    $entry = $zip.CreateEntry($relative, [System.IO.Compression.CompressionLevel]::Optimal)
    $entry.LastWriteTime = $fixedTime
    $inputStream = [System.IO.File]::OpenRead($file.FullName)
    try {
      $outputStream = $entry.Open()
      try {
        $inputStream.CopyTo($outputStream)
      } finally {
        $outputStream.Dispose()
      }
    } finally {
      $inputStream.Dispose()
    }
  }
} finally {
  $zip.Dispose()
}

$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $assetPath).Hash.ToLowerInvariant()
Set-Content -LiteralPath (Join-Path $OutDir "SHA256SUMS") -Value "$hash  $assetName" -Encoding ASCII
Write-Host "Release asset written to $assetPath"
