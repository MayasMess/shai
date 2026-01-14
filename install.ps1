#Requires -Version 5.1
<#
.SYNOPSIS
    Install script for shai on Windows.

.DESCRIPTION
    Downloads and installs the latest shai release from GitHub.
    Similar to install.sh for Linux/macOS.

.PARAMETER InstallDir
    Installation directory. Defaults to $env:LOCALAPPDATA\shai\bin

.EXAMPLE
    # Install latest version
    irm https://raw.githubusercontent.com/ovh/shai/main/install.ps1 | iex

    # Install specific version
    $env:SHAI_RELEASE = "unstable"; irm https://raw.githubusercontent.com/ovh/shai/main/install.ps1 | iex

    # Install to custom directory
    .\install.ps1 -InstallDir "C:\Tools\shai"
#>

[CmdletBinding()]
param(
    [string]$InstallDir = "$env:LOCALAPPDATA\shai\bin"
)

# Configuration
$ProgName = "shai"
$Repo = "ovh/shai"
$BinaryName = "shai.exe"

# Stop on first error
$ErrorActionPreference = "Stop"

function Write-Info {
    param([string]$Message)
    Write-Host "[INFO] " -ForegroundColor Blue -NoNewline
    Write-Host $Message
}

function Write-Success {
    param([string]$Message)
    Write-Host "[SUCCESS] " -ForegroundColor Green -NoNewline
    Write-Host $Message
}

function Write-Warn {
    param([string]$Message)
    Write-Host "[WARN] " -ForegroundColor Yellow -NoNewline
    Write-Host $Message
}

function Write-Error2 {
    param([string]$Message)
    Write-Host "[ERROR] " -ForegroundColor Red -NoNewline
    Write-Host $Message
}

function Get-Platform {
    $arch = $env:PROCESSOR_ARCHITECTURE

    switch ($arch) {
        "AMD64" { return "windows-x86_64" }
        "x86" {
            Write-Error2 "32-bit Windows is not supported"
            exit 1
        }
        "ARM64" {
            Write-Error2 "ARM64 Windows is not yet supported"
            exit 1
        }
        default {
            Write-Error2 "Unsupported architecture: $arch"
            exit 1
        }
    }
}

function Get-DownloadBinaryName {
    param(
        [string]$Platform,
        [string]$ReleaseTag
    )

    # Releases tagged with an actual version number (e.g. v0.1.3) do not embed the tag in the download binary name
    if ($ReleaseTag -and $ReleaseTag -notmatch '^v?[0-9]*\.?([0-9])*\.?([0-9])*$') {
        return "$ProgName-$ReleaseTag-$Platform.exe"
    } else {
        return "$ProgName-$Platform.exe"
    }
}

function Get-LatestRelease {
    $apiUrl = "https://api.github.com/repos/$Repo/releases/latest"

    Write-Info "Fetching latest release information..."

    try {
        $response = Invoke-RestMethod -Uri $apiUrl -Headers @{ "User-Agent" = "shai-installer" }
        return $response
    } catch {
        Write-Error2 "Failed to fetch latest release: $_"
        exit 1
    }
}

function Get-ReleaseForTag {
    param([string]$Tag)

    $apiUrl = "https://api.github.com/repos/$Repo/releases/tags/$Tag"

    Write-Info "Fetching release information for tag $Tag..."

    try {
        $response = Invoke-RestMethod -Uri $apiUrl -Headers @{ "User-Agent" = "shai-installer" }
        return $response
    } catch {
        Write-Error2 "Failed to fetch release for tag $Tag`: $_"
        exit 1
    }
}

function Get-DownloadUrl {
    param(
        $Release,
        [string]$BinaryFileName
    )

    foreach ($asset in $Release.assets) {
        if ($asset.name -eq $BinaryFileName) {
            return $asset.browser_download_url
        }
    }

    Write-Error2 "Could not find download URL for: $BinaryFileName"
    Write-Error2 "Available assets:"
    foreach ($asset in $Release.assets) {
        Write-Host "  - $($asset.name)"
    }
    exit 1
}

function Install-Binary {
    param(
        [string]$DownloadUrl,
        [string]$InstallPath
    )

    $tempFile = Join-Path $env:TEMP "$BinaryName"

    Write-Info "Downloading $BinaryName from $DownloadUrl"

    try {
        # Use TLS 1.2 for GitHub
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $DownloadUrl -OutFile $tempFile -UseBasicParsing
    } catch {
        Write-Error2 "Failed to download binary: $_"
        exit 1
    }

    # Create install directory if it doesn't exist
    if (-not (Test-Path $InstallDir)) {
        Write-Info "Creating install directory: $InstallDir"
        New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    }

    # Move binary to install location
    $finalPath = Join-Path $InstallDir $BinaryName
    Move-Item -Path $tempFile -Destination $finalPath -Force

    Write-Success "$BinaryName installed to $finalPath"

    return $finalPath
}

function Update-Path {
    param([string]$Directory)

    # Get current user PATH from registry
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")

    if ($userPath -split ";" -contains $Directory) {
        Write-Info "$Directory is already in PATH"
        return
    }

    # Add to user PATH
    $newPath = if ($userPath) { "$userPath;$Directory" } else { $Directory }

    try {
        [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
        Write-Success "Added $Directory to user PATH"
        Write-Warn "Please restart your terminal for PATH changes to take effect"
    } catch {
        Write-Warn "Could not automatically add to PATH. Please add $Directory to your PATH manually"
    }

    # Also update current session PATH
    $env:Path = "$env:Path;$Directory"
}

function Main {
    Write-Info "Installing $BinaryName..."

    # Detect platform
    $platform = Get-Platform
    Write-Info "Detected platform: $platform"

    # Get release info
    $releaseTag = $env:SHAI_RELEASE
    if ($releaseTag -and $releaseTag -ne "latest") {
        $release = Get-ReleaseForTag -Tag $releaseTag
        $downloadBinaryName = Get-DownloadBinaryName -Platform $platform -ReleaseTag $releaseTag
    } else {
        $release = Get-LatestRelease
        $downloadBinaryName = Get-DownloadBinaryName -Platform $platform
    }

    Write-Info "Installing version: $($release.tag_name)"

    # Get download URL
    $downloadUrl = Get-DownloadUrl -Release $release -BinaryFileName $downloadBinaryName

    # Download and install
    $installedPath = Install-Binary -DownloadUrl $downloadUrl -InstallPath $InstallDir

    # Update PATH
    Update-Path -Directory $InstallDir

    # Verify installation
    if (Get-Command $ProgName -ErrorAction SilentlyContinue) {
        Write-Success "Installation completed! You can now run '$ProgName'"
    } else {
        Write-Success "Installation completed! You can run '$installedPath' or restart your terminal to use '$ProgName'"
    }
}

# Run main function
Main
