[CmdletBinding()]
param(
    [string]$SdkPath,
    [string]$DeveloperKey
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot

if (-not $SdkPath) {
    $sdkConfig = Join-Path $env:APPDATA 'Garmin\ConnectIQ\current-sdk.cfg'
    if (Test-Path -LiteralPath $sdkConfig) {
        $SdkPath = (Get-Content -Raw -LiteralPath $sdkConfig).Trim()
    }
}

$monkeyc = $null
if ($SdkPath) {
    $sdkCompiler = Join-Path $SdkPath 'bin\monkeyc.bat'
    if (Test-Path -LiteralPath $sdkCompiler) {
        $monkeyc = $sdkCompiler
    }
}
if (-not $monkeyc) {
    $compilerCommand = Get-Command monkeyc.bat -ErrorAction SilentlyContinue
    if ($compilerCommand) {
        $monkeyc = $compilerCommand.Source
    }
}
if (-not $monkeyc) {
    throw 'Connect IQ SDK compiler not found. Install the SDK or pass -SdkPath.'
}

if (-not $DeveloperKey) {
    $DeveloperKey = Join-Path $env:APPDATA 'Garmin\ConnectIQ\developer_key'
}
if (-not (Test-Path -LiteralPath $DeveloperKey -PathType Leaf)) {
    throw 'Developer signing key not found. Pass its path with -DeveloperKey.'
}

$java = Get-Command java -ErrorAction SilentlyContinue
if (-not $java -and $env:JAVA_HOME) {
    $javaFromHome = Join-Path $env:JAVA_HOME 'bin\java.exe'
    if (Test-Path -LiteralPath $javaFromHome) {
        $env:Path = (Join-Path $env:JAVA_HOME 'bin') + ';' + $env:Path
        $java = Get-Command java -ErrorAction SilentlyContinue
    }
}
if (-not $java) {
    throw 'Java was not found. Install a JDK supported by your Connect IQ SDK and add java.exe to PATH or set JAVA_HOME.'
}

$outputDirectory = Join-Path $projectRoot 'bin'
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$outputFile = Join-Path $outputDirectory 'HuntFace.iq'

Push-Location $projectRoot
try {
    & $monkeyc -e -r -f 'monkey.jungle' -o $outputFile -y $DeveloperKey
    if ($LASTEXITCODE -ne 0) {
        throw "Connect IQ packaging failed with exit code $LASTEXITCODE."
    }
} finally {
    Pop-Location
}

if (-not (Test-Path -LiteralPath $outputFile -PathType Leaf)) {
    throw 'Connect IQ compiler completed without creating the expected .iq package.'
}

Write-Output "Store package created: $outputFile"
