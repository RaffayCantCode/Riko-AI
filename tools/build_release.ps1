<#
.SYNOPSIS
    Repeatable one-command release builder for Riko AI (builds Riko.exe + brain_server.exe).
.EXAMPLE
    .\tools\build_release.ps1
#>
param(
    [switch]$IncludeOllama, # Compatibility with v1.0 build commands
    [string]$OutDir = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not $OutDir) {
    $OutDir = Join-Path $RepoRoot "dist\Riko-AI"
}
$Version = & "$RepoRoot\.venv\Scripts\python.exe" -c "import sys; sys.path.insert(0, sys.argv[1]); from brain.version import APP_VERSION; print(APP_VERSION)" $RepoRoot
if (!$Version) { throw "Cannot determine release version" }
$Archive = Join-Path (Split-Path -Parent ([IO.Path]::GetFullPath($OutDir))) "Riko-AI-v$Version-win64.zip"
$OutDir = [IO.Path]::GetFullPath($OutDir)
$OllamaSrc = "$env:LOCALAPPDATA\Programs\Ollama"
$ModelsSrc = "$env:USERPROFILE\.ollama\models"
$Model = & "$RepoRoot\.venv\Scripts\python.exe" -c "import sys; sys.path.insert(0, sys.argv[1]); from brain.version import BUNDLED_MODEL; print(BUNDLED_MODEL)" $RepoRoot
if (!($Model -match '^([a-zA-Z0-9._-]+):([a-zA-Z0-9._-]+)$')) { throw "Invalid default model tag" }
$Manifest = "manifests\registry.ollama.ai\library\$($Matches[1])\$($Matches[2])"
$ManifestPath = Join-Path $ModelsSrc $Manifest
if (!(Test-Path $ManifestPath)) { throw "Run ollama pull $Model on the build machine." }
$Image = Get-Content $ManifestPath -Raw | ConvertFrom-Json
# Stage only explicitly selected release files, even on repeated builds.
$Destination = $OutDir
# Save a previous bundled runtime outside the app so obsolete weights cannot load.
$PreviousRuntime = Join-Path $Destination "ollama"

$OutDir = Join-Path $RepoRoot ("build\release-" + [guid]::NewGuid())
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

# 1. Build instant-boot standalone brain/server/brain_server.exe (--onedir avoids 14s onefile unpack!)
Write-Host "`n[1/3] Compiling brain/server/brain_server.exe..."
$BrainDir = Join-Path $OutDir "brain"
New-Item -ItemType Directory -Force -Path $BrainDir | Out-Null
$PyInstaller = Join-Path $RepoRoot ".venv\Scripts\pyinstaller.exe"
if (-not (Test-Path $PyInstaller)) {
    & (Join-Path $RepoRoot ".venv\Scripts\python.exe") -m pip install --quiet pyinstaller
}
$BuildWork = Join-Path $RepoRoot "build\pyinstaller"
& $PyInstaller `
    --noconfirm `
    --clean `
    --onedir `
    --noconsole `
    --name brain_server `
    --distpath $BrainDir `
    --workpath $BuildWork `
    --specpath $BuildWork `
    --paths $RepoRoot `
    --exclude-module numpy `
    --exclude-module scipy `
    --exclude-module matplotlib `
    --exclude-module tkinter `
    --hidden-import uvicorn.logging `
    --hidden-import uvicorn.loops.auto `
    --hidden-import uvicorn.protocols.http.auto `
    --hidden-import uvicorn.protocols.http.h11_impl `
    --hidden-import uvicorn.lifespan.on `
    --hidden-import brain.server `
    --hidden-import brain.launcher `
    --hidden-import brain.download_config `
    --hidden-import brain.model_verify `
    --hidden-import brain.doc_extractor `
    --hidden-import brain.vision_pipeline `
    --hidden-import brain.book_watcher `
    --hidden-import brain.mood_engine `
    --hidden-import brain.updater `
    --hidden-import brain.version `
    (Join-Path $RepoRoot "brain\run_silent.py")
if ($LASTEXITCODE -ne 0) { throw "PyInstaller build failed." }
Move-Item -Path (Join-Path $BrainDir "brain_server") -Destination (Join-Path $BrainDir "server") -Force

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


$Runtime = Join-Path $BrainDir "ollama"
$Models = Join-Path $Runtime "models"
New-Item -ItemType Directory -Force -Path "$Models\blobs", (Split-Path "$Models\$Manifest"), "$Runtime\lib\ollama" | Out-Null
Copy-Item "$OllamaSrc\ollama.exe" $Runtime
# Ship CPU variants + tiny Vulkan GPU backend (9.8 MB) for fast NVIDIA/AMD/Intel GPU acceleration!
Get-ChildItem "$OllamaSrc\lib\ollama" -File |
    Where-Object Name -NotMatch 'quantize' |
    Copy-Item -Destination "$Runtime\lib\ollama"
if (Test-Path "$OllamaSrc\lib\ollama\vulkan") {
    Copy-Item "$OllamaSrc\lib\ollama\vulkan" "$Runtime\lib\ollama\vulkan" -Recurse -Force
}
Copy-Item $ManifestPath "$Models\$Manifest"
# Ship the small template, tag and license files. Publish the GGUF separately.
$WeightsName = & "$RepoRoot\.venv\Scripts\python.exe" -c "import sys; sys.path.insert(0,sys.argv[1]); from brain.model_setup import MODEL_ASSET; print(MODEL_ASSET)" $RepoRoot
if (!$WeightsName) { throw "Cannot determine model asset name" }
$WeightAsset = Join-Path (Split-Path $Archive) $WeightsName
New-Item -ItemType Directory -Force -Path (Split-Path $Archive) | Out-Null
foreach ($Layer in @($Image.config) + $Image.layers) {
    if ($Layer.digest -notmatch '^sha256:[a-f0-9]{64}$') { throw "Invalid model digest" }
    $Blob = Join-Path $ModelsSrc ("blobs\" + $Layer.digest.Replace(':','-'))
    if ((Get-FileHash $Blob).Hash -ne $Layer.digest.Substring(7)) { throw "Corrupt blob $Blob" }
    if ($Layer.mediaType -eq 'application/vnd.ollama.image.model') {
        Copy-Item -LiteralPath $Blob -Destination $WeightAsset -Force
        continue
    }
    Copy-Item $Blob "$Models\blobs"
    if ($Layer.mediaType -eq 'application/vnd.ollama.image.license') {
        Copy-Item $Blob "$Runtime\license-$($Layer.digest.Substring(7,8)).txt"
    }
}
curl.exe -fsSL https://raw.githubusercontent.com/ollama/ollama/main/LICENSE -o "$Runtime\Ollama-LICENSE.txt"
if ($LASTEXITCODE) { throw "Missing Ollama license" }
@"
Built with Llama
Llama 3.2 is licensed under the Llama 3.2 Community License, Copyright $([char]169) Meta Platforms, Inc. All Rights Reserved.
"@ | Set-Content "$BrainDir\Notice.txt" -Encoding UTF8

New-Item -ItemType Directory -Force -Path $Destination | Out-Null
& "$RepoRoot\.venv\Scripts\python.exe" "$PSScriptRoot\pack_windows.py" "$OutDir" "$Archive"
if ($LASTEXITCODE) { throw "ZIP creation failed" }
if ((Get-Item $Archive).Length -ge 2GB) { throw "ZIP exceeds GitHub asset limit." }
if (Test-Path "$PreviousRuntime\ollama.exe") {
    [IO.Directory]::Move($PreviousRuntime, (Join-Path $RepoRoot ("build\previous-ollama-" + [guid]::NewGuid())))
}
Get-ChildItem $OutDir -Recurse -File | ForEach-Object {
    $Target = Join-Path $Destination $_.FullName.Substring($OutDir.Length + 1)
    New-Item -ItemType Directory -Force -Path (Split-Path $Target) | Out-Null
    Move-Item -LiteralPath $_.FullName -Destination $Target -Force
}
Write-Host "Built $Archive, $WeightAsset and $Destination"
