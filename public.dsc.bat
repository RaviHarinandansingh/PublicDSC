@echo off
setlocal EnableExtensions

title Microsoft DSC Deployment

echo ============================================================
echo  Microsoft DSC Deployment
echo ============================================================
echo.

:: ------------------------------------------------------------
:: Configuration
:: ------------------------------------------------------------

set "WORKDIR=%TEMP%\DSCDeployment"
set "DSCDIR=%WORKDIR%\DSC"
set "DSCZIP=%WORKDIR%\DSC.zip"
set "CONFIG=%WORKDIR%\public.dsc.config.yaml"
set "LOCALCONFIG=%~dp0public.dsc.config.yaml"

:: DSC configuration on GitHub
set "CONFIGURL=https://raw.githubusercontent.com/RaviHarinandansingh/PublicDSC/refs/heads/main/public.dsc.config.yaml"


:: ------------------------------------------------------------
:: Check Administrator
:: ------------------------------------------------------------

echo [1/6] Checking Administrator privileges...

net session >nul 2>&1

if not "%errorlevel%"=="0" (
    echo.
    echo [ERROR] This script must be run as Administrator.
    echo.
    pause
    exit /b 1
)

echo       Running as Administrator.
echo.


:: ------------------------------------------------------------
:: Prepare working directory
:: ------------------------------------------------------------

echo [2/6] Preparing working directory...

if exist "%WORKDIR%" (
    rd /s /q "%WORKDIR%"
)

mkdir "%WORKDIR%" >nul 2>&1
mkdir "%DSCDIR%" >nul 2>&1

if not exist "%WORKDIR%" (
    echo.
    echo [ERROR] Unable to create working directory:
    echo         %WORKDIR%
    echo.
    pause
    exit /b 1
)

echo       Working directory:
echo       %WORKDIR%
echo.


:: ------------------------------------------------------------
:: Find latest stable Microsoft DSC release
:: ------------------------------------------------------------

echo [3/6] Detecting latest Microsoft DSC release...
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
    "$ErrorActionPreference = 'Stop';" ^
    "$ProgressPreference = 'SilentlyContinue';" ^
    "try {" ^
    "  $headers = @{ 'User-Agent' = 'DSC-Bootstrap' };" ^
    "  $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/PowerShell/DSC/releases/latest' -Headers $headers;" ^
    "  Write-Host ('      Latest stable DSC: ' + $release.tag_name);" ^
    "  $asset = $release.assets | Where-Object { $_.name -match 'x86_64-pc-windows-msvc\.zip$' } | Select-Object -First 1;" ^
    "  if (-not $asset) { throw 'Windows x64 DSC ZIP was not found in the latest release.' };" ^
    "  Write-Host ('      Package: ' + $asset.name);" ^
    "  Write-Host '';" ^
    "  Write-Host '      Downloading DSC...';" ^
    "  Invoke-WebRequest -Uri $asset.browser_download_url -OutFile '%DSCZIP%' -Headers $headers -UseBasicParsing;" ^
    "} catch {" ^
    "  Write-Host ''; Write-Host ('[ERROR] ' + $_.Exception.Message); exit 1;" ^
    "}"

if not "%errorlevel%"=="0" (
    echo.
    echo [ERROR] Unable to download Microsoft DSC.
    echo.
    pause
    exit /b 1
)

if not exist "%DSCZIP%" (
    echo.
    echo [ERROR] DSC ZIP was not downloaded.
    echo.
    pause
    exit /b 1
)

echo       DSC download completed.
echo.


:: ------------------------------------------------------------
:: Extract DSC
:: ------------------------------------------------------------

echo [4/6] Extracting Microsoft DSC...

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
    "$ErrorActionPreference = 'Stop'; Add-Type -AssemblyName System.IO.Compression.FileSystem; [System.IO.Compression.ZipFile]::ExtractToDirectory($env:DSCZIP, $env:DSCDIR)"

if not "%errorlevel%"=="0" (
    echo.
    echo [ERROR] Failed to extract Microsoft DSC.
    echo.
    pause
    exit /b 1
)

if not exist "%DSCDIR%\dsc.exe" (
    echo.
    echo [ERROR] dsc.exe was not found after extraction.
    echo.
    echo Directory:
    echo %DSCDIR%
    echo.
    pause
    exit /b 1
)

echo       DSC extracted successfully.
echo.

echo       Installed DSC version:
"%DSCDIR%\dsc.exe" --version
echo.


:: ------------------------------------------------------------
:: Prepare DSC configuration
:: ------------------------------------------------------------

echo [5/6] Preparing DSC configuration...
echo.

if exist "%LOCALCONFIG%" (
    copy /y "%LOCALCONFIG%" "%CONFIG%" >nul
    if not "%errorlevel%"=="0" (
        echo.
        echo [ERROR] Unable to copy local DSC configuration.
        echo.
        pause
        exit /b 1
    )

    echo       Configuration copied from local file:
    echo       %LOCALCONFIG%
) else (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
        "$ErrorActionPreference = 'Stop';" ^
        "$ProgressPreference = 'SilentlyContinue';" ^
        "try {" ^
        "  Invoke-WebRequest -Uri '%CONFIGURL%' -OutFile '%CONFIG%' -UseBasicParsing;" ^
        "} catch {" ^
        "  Write-Host ('[ERROR] ' + $_.Exception.Message); exit 1;" ^
        "}"

    if not "%errorlevel%"=="0" (
        echo.
        echo [ERROR] Unable to download DSC configuration.
        echo.
        pause
        exit /b 1
    )

    echo       Configuration downloaded from GitHub:
    echo       %CONFIGURL%
)

if not exist "%CONFIG%" (
    echo.
    echo [ERROR] Configuration file is not available.
    echo.
    pause
    exit /b 1
)

echo       Active configuration:
echo       %CONFIG%
echo.


:: ------------------------------------------------------------
:: Ensure WinGet processor prerequisites
:: ------------------------------------------------------------

echo [6/7] Ensuring WinGet prerequisites are available...
echo.

setlocal
set "PSModulePath="

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
    "$ErrorActionPreference = 'Stop';" ^
    "$hasWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue);" ^
    "$hasWingetModule = [bool](Get-Module -ListAvailable -Name Microsoft.Winget.Client);" ^
    "if (-not ($hasWinget -or $hasWingetModule)) {" ^
    "  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12;" ^
    "  Import-Module PowerShellGet -ErrorAction SilentlyContinue;" ^
    "  $installModuleCmd = Get-Command Install-Module -ErrorAction SilentlyContinue;" ^
    "  if ($installModuleCmd) {" ^
    "    Write-Output 'Install PackageProvider';" ^
    "    Install-PackageProvider -Name NuGet -RequiredVersion 2.8.5.201 -Force -ErrorAction Stop;" ^
    "    Write-Output 'Install PowerShellGet';" ^
    "    Install-Module -Name PowerShellGet -AllowClobber -Force -Scope CurrentUser -ErrorAction Stop;" ^
    "    $installModuleCmd = Get-Command Install-Module -ErrorAction SilentlyContinue;" ^
    "    $supportsAcceptLicense = $installModuleCmd -and $installModuleCmd.Parameters.ContainsKey('AcceptLicense');" ^
    "    Write-Output 'Install Microsoft.Winget.Client';" ^
    "    if ($supportsAcceptLicense) {" ^
    "      Install-Module -Name Microsoft.Winget.Client -Scope CurrentUser -Force -AcceptLicense -ErrorAction Stop;" ^
    "    } else {" ^
    "      Install-Module -Name Microsoft.Winget.Client -Scope CurrentUser -Force -ErrorAction Stop;" ^
    "    }" ^
    "  } elseif (Get-Command Install-PSResource -ErrorAction SilentlyContinue) {" ^
    "    Write-Output 'Install Microsoft.Winget.Client';" ^
    "    Install-PSResource -Name Microsoft.Winget.Client -Scope CurrentUser -TrustRepository -AcceptLicense -ErrorAction Stop;" ^
    "  } else {" ^
    "    throw 'Install-Module (PowerShellGet) is not available.';" ^
    "  }" ^
    "}" ^
    "Import-Module Microsoft.Winget.Client -ErrorAction SilentlyContinue;" ^
    "if (Get-Command Repair-WinGetPackageManager -ErrorAction SilentlyContinue) {" ^
    "  Repair-WinGetPackageManager;" ^
    "}" ^
    "$dscClassBase = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\Modules\PSDesiredStateConfiguration\DSCClassResources\WindowsPackageCab';" ^
    "$culture = [System.Globalization.CultureInfo]::CurrentUICulture.Name;" ^
    "$targetDir = Join-Path $dscClassBase $culture;" ^
    "$targetFile = Join-Path $targetDir 'WindowsPackageCab.Strings.psd1';" ^
    "if (-not (Test-Path $targetFile)) {" ^
    "  $fallback = @((Join-Path $dscClassBase 'en-US\WindowsPackageCab.Strings.psd1'), (Join-Path $dscClassBase 'en\WindowsPackageCab.Strings.psd1')) | Where-Object { Test-Path $_ } | Select-Object -First 1;" ^
    "  if ($fallback) { New-Item -ItemType Directory -Path $targetDir -Force | Out-Null; Copy-Item -Path $fallback -Destination $targetFile -Force; }" ^
    "}"

if not "%errorlevel%"=="0" (
    endlocal
    echo.
    echo [ERROR] Unable to prepare WinGet prerequisites.
    echo.
    pause
    exit /b 1
)

endlocal

echo       WinGet prerequisites are ready.
echo.


:: ------------------------------------------------------------
:: Apply DSC configuration
:: ------------------------------------------------------------

echo [7/7] Applying DSC configuration...
echo.

set "DSCLOG=%WORKDIR%\dsc-run.log"
set "RESLOG=%WORKDIR%\dsc-resources.log"
set "CONFIG_FALLBACK=%WORKDIR%\public.dsc.config.fallback.yaml"
set "DSCEXE=%DSCDIR%\dsc.exe"

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
    "$ErrorActionPreference = 'Stop';" ^
    "$dscExe = $env:DSCEXE;" ^
    "$config = $env:CONFIG;" ^
    "$configFallback = $env:CONFIG_FALLBACK;" ^
    "$resLog = $env:RESLOG;" ^
    "$runLog = $env:DSCLOG;" ^
    "& $dscExe resource list *> $resLog;" ^
    "$resText = if (Test-Path $resLog) { Get-Content -LiteralPath $resLog -Raw } else { '' };" ^
    "$hasPrimary = ($resText -match 'Microsoft\\.WinGet/Package') -or ($resText -match 'Microsoft\\.Winget/Package');" ^
    "$hasAlt = $resText -match 'Microsoft\\.WinGet\\.DSC/WinGetPackage';" ^
    "$configToApply = $config;" ^
    "if (-not $hasPrimary -and $hasAlt) {" ^
    "  Write-Host '      Microsoft.WinGet/Package not found in this runtime.';" ^
    "  Write-Host '      Using fallback resource type: Microsoft.WinGet.DSC/WinGetPackage';" ^
    "  $content = Get-Content -LiteralPath $config -Raw;" ^
    "  $content = $content -replace 'Microsoft\\.Winget/Package','Microsoft.WinGet.DSC/WinGetPackage';" ^
    "  $content = $content -replace 'Microsoft\\.WinGet/Package','Microsoft.WinGet.DSC/WinGetPackage';" ^
    "  Set-Content -LiteralPath $configFallback -Value $content -Encoding UTF8;" ^
    "  $configToApply = $configFallback;" ^
    "}" ^
    "$ErrorActionPreference = 'Continue';" ^
    "& $dscExe config set --file $configToApply --output-format yaml 2> $runLog;" ^
    "$dscExit = $LASTEXITCODE;" ^
    "$ErrorActionPreference = 'Stop';" ^
    "$runText = if (Test-Path $runLog) { Get-Content -LiteralPath $runLog -Raw } else { '' };" ^
    "if ($runText) { $runText }" ^
    "if ($dscExit -ne 0 -and ($runText -match 'Resource not found: Microsoft\\.Winget/Package' -or $runText -match 'Resource not found: Microsoft\\.WinGet/Package')) {" ^
    "  Write-Host '';" ^
    "  Write-Host '      Detected missing WinGet package resource in dsc.exe runtime.';" ^
    "  Write-Host '      Falling back to winget configure...';" ^
    "  Write-Host '';" ^
    "  if (Get-Command winget -ErrorAction SilentlyContinue) {" ^
    "    & winget configure --file $config *> $runLog;" ^
    "    $wgExit = $LASTEXITCODE;" ^
    "    if (Test-Path $runLog) { Get-Content -LiteralPath $runLog };" ^
    "    exit $wgExit;" ^
    "  } else {" ^
    "    Write-Host '[ERROR] winget is not available for fallback.';" ^
    "    exit $dscExit;" ^
    "  }" ^
    "}" ^
    "exit $dscExit"

set "DSCEXITCODE=%errorlevel%"

echo.
echo ============================================================

if "%DSCEXITCODE%"=="0" (
    echo  DSC configuration completed successfully.
) else (
    echo  DSC configuration FAILED.
    echo  Exit code: %DSCEXITCODE%
)

echo ============================================================
echo.

pause
exit /b %DSCEXITCODE%