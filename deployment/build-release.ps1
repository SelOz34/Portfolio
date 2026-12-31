param(
    [string]$ProjectRoot = (Get-Location).Path,
    [string]$OutputName = 'portfolio-release.zip'
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $ProjectRoot

if (-not (Test-Path 'package.json')) { throw 'package.json fehlt. Projektordner pruefen.' }
if (-not (Test-Path 'src/app/sections/portfolio/portfolio.ts')) { throw 'Portfolio-Projekt nicht erkannt.' }

Write-Host 'TypeScript pruefen ...'
& npx tsc --noEmit -p tsconfig.app.json
if ($LASTEXITCODE -ne 0) { throw 'TypeScript fehlgeschlagen.' }
Write-Host 'ESLint pruefen ...'
& npx eslint .
if ($LASTEXITCODE -ne 0) { throw 'ESLint fehlgeschlagen.' }
Write-Host 'Produktions-Build erstellen ...'
& npm run build
if ($LASTEXITCODE -ne 0) { throw 'Angular-Build fehlgeschlagen.' }

$source = (Resolve-Path 'dist/portfolio/browser').Path
if (-not (Test-Path (Join-Path $source 'index.html'))) { throw 'index.html fehlt.' }
$zipPath = Join-Path (Get-Location).Path $OutputName
$rootFiles = @(
    Get-ChildItem -LiteralPath $source -File -Force |
        Where-Object { $_.Name -match '^(main|chunk)-.+\.js$|^styles-.+\.css$' } |
        ForEach-Object { $_.Name } | Sort-Object
)
if (-not ($rootFiles | Where-Object { $_ -match '^main-.+\.js$' })) { throw 'Keine main-*.js gefunden.' }
if (-not ($rootFiles | Where-Object { $_ -match '^styles-.+\.css$' })) { throw 'Keine styles-*.css gefunden.' }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
$archive = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    Get-ChildItem -LiteralPath $source -Recurse -File -Force | ForEach-Object {
        $rel = $_.FullName.Substring($source.Length + 1).Replace('\', '/')
        if ($rel -eq '.htaccess' -or $rel -eq 'contact.php') { return }
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $_.FullName, $rel) | Out-Null
    }
    $entry = $archive.CreateEntry('_deploy-root-files.txt')
    $writer = [System.IO.StreamWriter]::new($entry.Open(), [System.Text.UTF8Encoding]::new($false))
    $writer.NewLine = "`n"
    try { foreach ($name in $rootFiles) { $writer.WriteLine($name) } } finally { $writer.Dispose() }
} finally { $archive.Dispose() }

$check = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
try {
    $names = @($check.Entries | ForEach-Object FullName)
    if ('index.html' -notin $names -or '_deploy-root-files.txt' -notin $names) { throw 'ZIP-Pruefung fehlgeschlagen.' }
    if ('.htaccess' -in $names -or 'contact.php' -in $names) { throw 'Geschuetzte Dateien im ZIP.' }
} finally { $check.Dispose() }
Write-Host "Fertig: $zipPath" -ForegroundColor Green
Write-Host "Build-Dateien: $($rootFiles.Count) gehashte JS/CSS-Dateien"
Write-Host 'Die ZIP enthaelt keine contact.php und keine .htaccess.'
