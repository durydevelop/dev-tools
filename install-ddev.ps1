[CmdletBinding()]
param(
    [Alias('p')]
    [string]$Path,
    [Alias('h')]
    [switch]$Help
)

$Version = '1.0.2'
$DefaultDdevRootPath = Join-Path -Path $HOME -ChildPath 'Dev'

$RepoDevTools = 'git@github.com:durydevelop/dev-tools.git'
$RepoDpplib = 'git@gitlab.com:durydevelop/cpp/lib/dpplib.git'
$RepoDpplibMcu = 'git@gitlab.com:durydevelop/cpp/lib-mcu/dpplibmcu.git'
$RepoDwebsocket = 'git@gitlab.com:durydevelop/cpp/lib/dwebsocket.git'
$RepoRaywui = 'git@gitlab.com:durydevelop/cpp/lib-mcu/raywui.git'
$RepoQtAds = 'https://github.com/githubuser0xFFFF/Qt-Advanced-Docking-System.git'

function Show-Usage {
    Write-Host "Install Dury Develop Framework repositories and configure user environment."
    Write-Host "Usage: .\install-ddev.ps1 [-Path <path>] [-Help]"
    Write-Host "Options:"
    Write-Host "  -Path, -p <path>  Install in the specified folder."
    Write-Host "  -Help, -h          Print this help."
    Write-Host "The script checks access to every repository before creating folders or changing environment variables."
    Write-Host "Linux apt packages from install-ddev.sh are not installed by this Windows-native script."
}

function Get-FullPath {
    param([Parameter(Mandatory)][string]$Value)
    $expanded = [Environment]::ExpandEnvironmentVariables($Value)
    return [IO.Path]::GetFullPath($expanded)
}

function Ensure-Directory {
    param([Parameter(Mandatory)][string]$DirectoryPath)
    try {
        $null = [IO.Directory]::CreateDirectory($DirectoryPath)
        return $true
    }
    catch {
        Write-Host "Cannot create folder: $DirectoryPath. $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Test-GitRepositoryAccess {
    param([Parameter(Mandatory)][string]$RepositoryUrl)

    $output = & git ls-remote --exit-code $RepositoryUrl HEAD 2>&1
    $status = $LASTEXITCODE
    if ($status -eq 0) {
        Write-Host "Accessible $RepositoryUrl" -ForegroundColor Green
        return 0
    }

    $message = ($output | Out-String).Trim()
    if ($message -match '(?i)permission denied|authentication failed|access denied|could not resolve host|connection timed out|network is unreachable|host key verification failed') {
        Write-Host "Inaccessible (network or credentials): $RepositoryUrl" -ForegroundColor Red
        return 1
    }
    if ($message -match '(?i)repository not found|project not found|remote repository does not exist') {
        if ($message -match '(?i)or you don.t have permission|no permission|not have permission') {
            Write-Host "Not found or inaccessible; server does not distinguish the two: $RepositoryUrl" -ForegroundColor Yellow
            return 2
        }
        Write-Host "Not found (may be hidden from this account): $RepositoryUrl" -ForegroundColor Red
        return 1
    }

    Write-Host "Could not determine repository status for $RepositoryUrl" -ForegroundColor Yellow
    Write-Host $message
    return 2
}

function Ensure-GitRepository {
    param(
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][string]$RepositoryUrl
    )

    $null = & git -C $Destination rev-parse --is-inside-work-tree 2>$null
    if ($LASTEXITCODE -eq 0) {
        $remote = & git -C $Destination remote get-url origin 2>$null
        if ($LASTEXITCODE -ne 0) {
            Write-Host "Repository has no origin remote: $Destination" -ForegroundColor Red
            return $false
        }
        $actualRemote = ($remote | Out-String).Trim()
        if ($actualRemote -cne $RepositoryUrl) {
            Write-Host "Wrong origin in $Destination. Expected $RepositoryUrl; found $actualRemote" -ForegroundColor Red
            return $false
        }
        $null = & git -C $Destination rev-parse --verify HEAD 2>$null
        if ($LASTEXITCODE -ne 0) {
            Write-Host "Repository has no valid HEAD commit: $Destination" -ForegroundColor Red
            return $false
        }
        Write-Host "OK (correct origin) $Destination" -ForegroundColor Green
        return $true
    }

    if (Test-Path -LiteralPath $Destination) {
        $items = @(Get-ChildItem -LiteralPath $Destination -Force -ErrorAction SilentlyContinue)
        if ($items.Count -gt 0) {
            Write-Host "Destination exists but is not an empty directory or Git repository: $Destination" -ForegroundColor Red
            return $false
        }
    }

    Write-Host "Cloning $RepositoryUrl" -ForegroundColor Yellow
    & git clone $RepositoryUrl $Destination | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Clone failed: $RepositoryUrl" -ForegroundColor Red
        return $false
    }

    $remote = & git -C $Destination remote get-url origin 2>$null
    $actualRemote = ($remote | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $actualRemote -cne $RepositoryUrl) {
        Write-Host "Clone verification failed: $Destination" -ForegroundColor Red
        return $false
    }
    $null = & git -C $Destination rev-parse --verify HEAD 2>$null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Clone has no valid HEAD commit: $Destination" -ForegroundColor Red
        return $false
    }
    Write-Host "Cloned OK $Destination" -ForegroundColor Green
    return $true
}

function Normalize-PathEntry {
    param([string]$Entry)
    $candidate = [Environment]::ExpandEnvironmentVariables($Entry.Trim().Trim('"'))
    try {
        return [IO.Path]::GetFullPath($candidate).TrimEnd('\')
    }
    catch {
        return $candidate.TrimEnd('\')
    }
}

if ($Help) {
    Show-Usage
    exit 0
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Error "Git is required but was not found in PATH."
    exit 1
}

$currentRoot = [Environment]::GetEnvironmentVariable('DDEV_ROOT', 'User')
if ([string]::IsNullOrWhiteSpace($currentRoot)) {
    $currentRoot = $env:DDEV_ROOT
}

if (-not [string]::IsNullOrWhiteSpace($Path)) {
    try {
        $DdevRootPath = Get-FullPath -Value $Path
    }
    catch {
        Write-Error "Invalid install path '$Path': $($_.Exception.Message)"
        exit 2
    }
    if (-not [string]::IsNullOrWhiteSpace($currentRoot)) {
        try { $normalizedCurrentRoot = Get-FullPath -Value $currentRoot } catch { $normalizedCurrentRoot = $currentRoot }
        if ($normalizedCurrentRoot -ine $DdevRootPath) {
            $answer = Read-Host "DDEV_ROOT is currently '$normalizedCurrentRoot'. Use '$DdevRootPath' instead? [Y/n]"
            if ($answer -match '^(?i:n)$') { exit 1 }
        }
    }
}
elseif (-not [string]::IsNullOrWhiteSpace($currentRoot)) {
    try { $DdevRootPath = Get-FullPath -Value $currentRoot }
    catch {
        Write-Error "Invalid DDEV_ROOT '$currentRoot': $($_.Exception.Message)"
        exit 2
    }
}
else {
    $answer = Read-Host "Use '$DefaultDdevRootPath' as DDEV_ROOT? [Y/n]"
    if ($answer -match '^(?i:n)$') {
        $enteredPath = Read-Host 'Install path'
        if ([string]::IsNullOrWhiteSpace($enteredPath)) { exit 1 }
        try { $DdevRootPath = Get-FullPath -Value $enteredPath }
        catch {
            Write-Error "Invalid install path '$enteredPath': $($_.Exception.Message)"
            exit 2
        }
    }
    else {
        $DdevRootPath = Get-FullPath -Value $DefaultDdevRootPath
    }
}

$DdevToolsPath = Join-Path -Path $DdevRootPath -ChildPath 'dev-tools'
$repositories = @(
    @{ Destination = $DdevToolsPath; Url = $RepoDevTools },
    @{ Destination = (Join-Path $DdevRootPath 'cpp/lib/dpplib'); Url = $RepoDpplib },
    @{ Destination = (Join-Path $DdevRootPath 'cpp/lib/dwebsocket'); Url = $RepoDwebsocket },
    @{ Destination = (Join-Path $DdevRootPath 'cpp/lib/Qt-Advanced-Docking-System'); Url = $RepoQtAds },
    @{ Destination = (Join-Path $DdevRootPath 'cpp/lib-mcu/dpplibmcu'); Url = $RepoDpplibMcu },
    @{ Destination = (Join-Path $DdevRootPath 'cpp/lib-mcu/raywui'); Url = $RepoRaywui }
)

Write-Host 'Checking access to required repositories...'
$repositoryCheckFailed = $false
$repositoryCheckUnknown = $false
foreach ($repository in $repositories) {
    $status = Test-GitRepositoryAccess -RepositoryUrl $repository.Url
    if ($status -eq 1) { $repositoryCheckFailed = $true }
    elseif ($status -eq 2) { $repositoryCheckUnknown = $true }
}
if ($repositoryCheckFailed -or $repositoryCheckUnknown) {
    Write-Error 'Repository check failed or was ambiguous. No folders, clones, or environment variables were changed.'
    exit 1
}

$directories = @(
    (Join-Path $DdevRootPath 'cpp'),
    (Join-Path $DdevRootPath 'cpp/lib'),
    (Join-Path $DdevRootPath 'cpp/src'),
    (Join-Path $DdevRootPath 'cpp/lib-mcu'),
    (Join-Path $DdevRootPath 'cpp/src-mcu')
)
foreach ($directory in $directories) {
    if (-not (Ensure-Directory -DirectoryPath $directory)) { exit 1 }
}

foreach ($repository in $repositories) {
    if (-not (Ensure-GitRepository -Destination $repository.Destination -RepositoryUrl $repository.Url)) { exit 1 }
}

$ddevGsoapTemplates = Join-Path $DdevToolsPath 'gsoap/templates'
$userVariables = [ordered]@{
    DDEV_ROOT = $DdevRootPath
    DDEV_TOOLS = $DdevToolsPath
    DDEV_GSOAP_TEMPLATES = $ddevGsoapTemplates
}
foreach ($name in $userVariables.Keys) {
    [Environment]::SetEnvironmentVariable($name, $userVariables[$name], 'User')
    Set-Item -Path "Env:$name" -Value $userVariables[$name]
}

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$pathEntries = @()
if (-not [string]::IsNullOrWhiteSpace($userPath)) {
    $pathEntries = @($userPath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
}
$normalizedToolsPath = Normalize-PathEntry -Entry $DdevToolsPath
$toolsPathPresent = $false
foreach ($entry in $pathEntries) {
    if ((Normalize-PathEntry -Entry $entry) -ieq $normalizedToolsPath) {
        $toolsPathPresent = $true
        break
    }
}
if (-not $toolsPathPresent) {
    $pathEntries = @($DdevToolsPath) + $pathEntries
    [Environment]::SetEnvironmentVariable('Path', ($pathEntries -join ';'), 'User')
}
if (-not (($env:Path -split ';' | ForEach-Object { Normalize-PathEntry -Entry $_ }) -contains $normalizedToolsPath)) {
    $env:Path = "$DdevToolsPath;$env:Path"
}

Write-Host "DDEV_ROOT=$DdevRootPath"
Write-Host "DDEV_TOOLS=$DdevToolsPath"
Write-Host "DDEV_GSOAP_TEMPLATES=$ddevGsoapTemplates"
Write-Host 'User environment variables and PATH are configured. Open a new terminal to inherit persistent changes.'
Write-Host 'Linux development packages from the Bash installer still need to be installed in the target Linux environment.'
