# Windows launcher. Lab tools run in Docker Desktop's Linux containers.
$ErrorActionPreference = 'Stop'

if ($args.Count -eq 0 -or $args[0] -in @('help', '--help', '-h')) {
    Write-Output 'Usage: .\lab.ps1 {init|verify|dashboard [stop] [--firmware]|baseline [run-id]|analyze <run-id>|firmware-config|firmware}'
    Write-Output 'Windows: install and start Docker Desktop with Linux containers, then run .\lab.ps1 init.'
    exit 0
}

if ($args[0] -eq 'firmware' -and $args.Count -gt 1 -and $args[1] -eq 'flash') {
    throw 'Windows COM ports cannot be passed to this Linux container. Use Arduino IDE on Windows to upload firmware/mqtt_sensor/mqtt_sensor.ino; see README section 4.'
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw 'Docker CLI not found. Install Docker Desktop for Windows, then reopen PowerShell.'
}
$engine = docker info --format '{{.OSType}}'
if ($LASTEXITCODE -ne 0) {
    throw 'Docker Desktop is unavailable. Start Docker Desktop, wait for the engine, then retry. Check docker context ls if necessary.'
}
if (($engine | Out-String).Trim() -ne 'linux') {
    throw 'This lab requires Linux containers. In Docker Desktop, switch to Linux containers, then retry from PowerShell.'
}
docker compose version | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Docker Compose v2 or newer is required. Update Docker Desktop.' }

$previousProjectDir = $env:HOST_PROJECT_DIR
Push-Location $PSScriptRoot
try {
    # Use the daemon's Windows-drive path for both the tools mount and nested Compose.
    # /c/... is a Git Bash path and is not a reliable bind source inside Docker Desktop.
    $projectPath = $PSScriptRoot.Replace('\', '/')
    if ($projectPath -notmatch '^([A-Za-z]):/(.*)$') {
        throw 'Keep the Windows checkout on a local drive (for example C:\Projects\mqtt-lab), not a UNC share.'
    }
    $env:HOST_PROJECT_DIR = '/run/desktop/mnt/host/' + $Matches[1].ToLowerInvariant() + '/' + $Matches[2]
    $composeArgs = @('compose', '-f', 'compose.tools.yaml')
    if ($args[0] -eq 'firmware') {
        New-Item -ItemType Directory -Force firmware/build | Out-Null
        docker @composeArgs run --rm --build firmware
    } else {
        docker @composeArgs run --rm --build tools scripts/lab.py @args
    }
    $result = $LASTEXITCODE
} finally {
    $env:HOST_PROJECT_DIR = $previousProjectDir
    Pop-Location
}
exit $result
