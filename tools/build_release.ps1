<#
.SYNOPSIS
    Repeatable one-command release builder for Riko AI (builds Riko.exe + brain_server.exe).
.EXAMPLE
    .\tools\build_release.ps1
    .\tools\build_release.ps1 -IncludeOllama
#>
param(
    [switch]$IncludeOllama,
    [string]$OutDir = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not $OutDir) {
    $OutDir = Join-Path $RepoRoot "dist\Riko-AI"
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# Locate Godot 4 console executable
function Find-GodotConsole {
    if ($env:GODOT_PATH -and (Test-Path $env:GODOT_PATH)) { return $env:GODOT_PATH }
    $roots = @("$env:USERPROFILE\Downloads", "C:\Godot", "C:\Program Files\Godot", "C:\Program Files")
    foreach ($r in $roots) {
        if (Test-Path $r) {
            $found = Get-ChildItem -Path $r -Depth 2 -Filter "*godot*console*.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) { return $found.FullName }
            $foundGui = Get-ChildItem -Path $r -Depth 2 -Filter "*godot*.exe" -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch 'console' } | Select-Object -First 1
            if ($foundGui) { return $foundGui.FullName }
        }
    }
    throw "Could not find Godot 4 executable. Set GODOT_PATH environment variable."
}

$GodotExe = Find-GodotConsole
$GodotVerRaw = (& $GodotExe --version).Trim()
# e.g. "4.8.stable.official.6b1d9928d" -> "4.8.stable"
$Parts = $GodotVerRaw.Split(".")
$TemplateVer = "$($Parts[0]).$($Parts[1]).$($Parts[2])"
$ReleaseTag = "$($Parts[0]).$($Parts[1])-$($Parts[2])"
Write-Host "Using Godot $TemplateVer ($GodotExe)"

# 1. Build standalone brain_server.exe with PyInstaller
Write-Host "`n[1/3] Compiling brain_server.exe..."
$PyInstaller = Join-Path $RepoRoot ".venv\Scripts\pyinstaller.exe"
if (-not (Test-Path $PyInstaller)) {
    & (Join-Path $RepoRoot ".venv\Scripts\python.exe") -m pip install --quiet pyinstaller
}
$BuildWork = Join-Path $RepoRoot "build\pyinstaller"
& $PyInstaller `
    --noconfirm `
    --clean `
    --onefile `
    --noconsole `
    --name brain_server `
    --distpath $OutDir `
    --workpath $BuildWork `
    --specpath $BuildWork `
    --paths $RepoRoot `
    --hidden-import uvicorn.logging `
    --hidden-import uvicorn.loops.auto `
    --hidden-import uvicorn.protocols.http.auto `
    --hidden-import uvicorn.protocols.http.h11_impl `
    --hidden-import uvicorn.lifespan.on `
    --hidden-import brain.server `
    --hidden-import brain.updater `
    --hidden-import brain.version `
    (Join-Path $RepoRoot "brain\run_silent.py")
if ($LASTEXITCODE -ne 0) { throw "PyInstaller build failed." }

# 2. Ensure Windows export template exists for Godot
$TplDir = Join-Path $env:APPDATA "Godot\export_templates\$TemplateVer"
$WinReleaseTpl = Join-Path $TplDir "windows_release_x86_64.exe"
if (-not (Test-Path $WinReleaseTpl)) {
    Write-Host "`n[2/3] Godot Windows export template missing at $TplDir - downloading..."
    New-Item -ItemType Directory -Force -Path $TplDir | Out-Null
    $TpzUrl = "https://github.com/godotengine/godot/releases/download/$ReleaseTag/Godot_v$($ReleaseTag)_export_templates.tpz"
    $TpzPath = Join-Path $env:TEMP "godot_$($ReleaseTag)_templates.zip"
    curl.exe -L --fail --progress-bar -o $TpzPath $TpzUrl
    if ($LASTEXITCODE -ne 0) { throw "Failed to download Godot export templates from $TpzUrl" }

    Write-Host "Extracting Windows x86_64 export templates..."
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $Zip = [System.IO.Compression.ZipFile]::OpenRead($TpzPath)
    try {
        foreach ($Entry in $Zip.Entries) {
            if ($Entry.Name -like "windows_*_x86_64*.exe" -or $Entry.Name -eq "version.txt") {
                $Dest = Join-Path $TplDir $Entry.Name
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($Entry, $Dest, $true)
            }
        }
    } finally {
        $Zip.Dispose()
    }
    Remove-Item $TpzPath -Force -ErrorAction SilentlyContinue
} else {
    Write-Host "`n[2/3] Godot Windows export template already installed."
}

# 3. Export standalone Riko.exe from Godot 4
Write-Host "`n[3/3] Exporting Riko.exe..."
$GameDir = Join-Path $RepoRoot "game"
$RikoExe = Join-Path $OutDir "Riko.exe"
& $GodotExe --headless --path $GameDir --export-release "Windows Desktop" $RikoExe
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $RikoExe)) {
    throw "Godot export failed."
}

# Optional: bundle portable Ollama + pre-pulled models for zero-setup friend zip!
if ($IncludeOllama) {
    Write-Host "`n[Bonus] Bundling portable Ollama + local models..."
    $OllamaSrc = "$env:LOCALAPPDATA\Programs\Ollama"
    $OllamaDest = Join-Path $OutDir "ollama"
    New-Item -ItemType Directory -Force -Path $OllamaDest | Out-Null
    Copy-Item (Join-Path $OllamaSrc "ollama.exe") $OllamaDest -Force
    if (Test-Path (Join-Path $OllamaSrc "lib")) {
        Copy-Item (Join-Path $OllamaSrc "lib") (Join-Path $OllamaDest "lib") -Recurse -Force
    }
    $ModelsSrc = "$env:USERPROFILE\.ollama\models"
    if (Test-Path $ModelsSrc) {
        Copy-Item $ModelsSrc (Join-Path $OllamaDest "models") -Recurse -Force
    }
}

Write-Host "`n=== Build Complete! ==="
Get-ChildItem $OutDir | Select-Object Name, @{N='MB';E={[math]::Round($_.Length/1MB,1)}}
