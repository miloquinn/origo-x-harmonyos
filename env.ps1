param(
    [string]$DevEcoHome = $env:DEVECO_HOME
)

# Dot-source this script to configure only the current PowerShell session.
# Usage: . .\env.ps1 -DevEcoHome 'D:\Tools\DevEco Studio'
if (-not $DevEcoHome) {
    $candidates = @(
        (Join-Path $env:ProgramFiles 'Huawei\DevEco Studio'),
        (Join-Path $env:ProgramFiles 'DevEco Studio')
    )
    $DevEcoHome = $candidates | Where-Object {
        Test-Path (Join-Path $_ 'tools\hvigor\bin')
    } | Select-Object -First 1
}

if (-not $DevEcoHome) {
    throw 'DevEco Studio was not found. Pass -DevEcoHome with its installation directory.'
}

$required = @('sdk', 'jbr', 'tools\hvigor\bin', 'tools\ohpm\bin', 'tools\node')
foreach ($relativePath in $required) {
    if (-not (Test-Path (Join-Path $DevEcoHome $relativePath))) {
        throw "DevEco Studio is missing $relativePath in $DevEcoHome. Install the matching SDK/tools first."
    }
}

$env:DEVECO_HOME = (Resolve-Path $DevEcoHome).Path
$env:DEVECO_SDK_HOME = Join-Path $env:DEVECO_HOME 'sdk'
$env:JAVA_HOME = Join-Path $env:DEVECO_HOME 'jbr'
$toolPaths = @(
    (Join-Path $env:DEVECO_HOME 'tools\hvigor\bin'),
    (Join-Path $env:DEVECO_HOME 'tools\ohpm\bin'),
    (Join-Path $env:DEVECO_HOME 'tools\node'),
    (Join-Path $env:DEVECO_HOME 'jbr\bin'),
    (Join-Path $env:DEVECO_SDK_HOME 'default\openharmony\toolchains')
)
$env:Path = ($toolPaths + ($env:Path -split ';') | Select-Object -Unique) -join ';'
Write-Host "DevEco environment ready: $env:DEVECO_HOME"
