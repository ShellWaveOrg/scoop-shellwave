# Install, upgrade and uninstall the package with a real Scoop in a throwaway folder.
# HKCU is redirected for this process, so your PATH, Scoop and ShellWave stay untouched.
# Run in a fresh process with Windows PowerShell 5.1 or PowerShell 7. Needs git and internet access.
[CmdletBinding()]
param(
    [string]$ScoopRef = 'v0.6.0',
    # An older release to upgrade from.
    [string]$OldVersion = '0.4.0',
    [string]$OldHash = 'aab4db7d06df0006d5fd3c5a1bbeac80fd45f2d247dbfb02a1aca51a6528605c',
    # Start with a copy from the shellwave.org install command, as existing users do.
    [switch]$WithInstaller
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$manifestFile = "$repo\bucket\shellwave-cli.json"
$text = [IO.File]::ReadAllText($manifestFile)
$manifest = $text | ConvertFrom-Json
$version = $manifest.version
$newHash = $manifest.architecture.'64bit'.hash

$id = [guid]::NewGuid().ToString('N')
$work = Join-Path ([IO.Path]::GetTempPath()) "sw scoop $id"
$failures = 0
$saved = @{}
foreach ($name in 'Path','SCOOP','SCOOP_GLOBAL','SCOOP_CACHE','XDG_CONFIG_HOME','APPDATA','LOCALAPPDATA',
    'GIT_CONFIG_GLOBAL','SHELLWAVE_PS','PSExecutionPolicyPreference','PSModulePath') {
    $saved[$name] = [Environment]::GetEnvironmentVariable($name)
}

function Assert-Sw {
    param([bool]$Condition, [string]$Name)
    if ($Condition) { "ok    $Name" } else { $script:failures++; "FAIL  $Name" }
}

function Invoke-SwGit {
    & git.exe @args
    if ($LASTEXITCODE) { throw "git $($args -join ' ') failed." }
}

function Invoke-SwScoop {
    # Scoop writes with Write-Host. Collect every stream as text.
    $ErrorActionPreference = 'Continue'
    (& "$env:SCOOP\apps\scoop\current\bin\scoop.ps1" @args *>&1 | ForEach-Object { "$_" }) -join "`n"
}

function Invoke-SwCommand {
    # Windows PowerShell 5.1 turns redirected stderr into errors, which Stop would throw.
    param([string]$Command, [string[]]$Arguments)
    $ErrorActionPreference = 'Continue'
    $null = & $Command @Arguments 2>&1
    $LASTEXITCODE
}

function Get-SwNewWindowCommand {
    # The launcher a new window would find first, using only the saved user PATH.
    foreach ($part in [Environment]::ExpandEnvironmentVariables((Get-SwUserPath)) -split ';') {
        if ($part -and [IO.File]::Exists("$part\shellwave.cmd")) { return "$part\shellwave.cmd" }
    }
}

function Get-SwUserPath {
    $environment = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
    if ($environment) {
        try { "$($environment.GetValue('Path', '', 'DoNotExpandEnvironmentNames'))" } finally { $environment.Dispose() }
    }
}

Add-Type -Namespace SwScoop -Name Native -MemberDefinition '[DllImport("advapi32.dll")] public static extern int RegOverridePredefKey(IntPtr key, IntPtr replacement);'
$hkcu = [IntPtr]::new(-2147483647)
$realPath = Get-SwUserPath
$subKey = "Software\sw-scoop-$id"
$key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($subKey)
# Every Windows account starts with this entry. Scoop 0.6.0 fails when Path is missing.
$environment = $key.CreateSubKey('Environment')
$environment.SetValue('Path', '%USERPROFILE%\AppData\Local\Microsoft\WindowsApps;', 'ExpandString')
$environment.Dispose()

try {
    $null = New-Item -ItemType Directory $work
    $env:SCOOP = "$work\scoop"
    $env:SCOOP_GLOBAL = "$work\global"
    $env:SCOOP_CACHE = $null
    $env:XDG_CONFIG_HOME = "$work\config"
    $env:APPDATA = "$work\roaming"
    $env:LOCALAPPDATA = "$work\local"
    $env:GIT_CONFIG_GLOBAL = "$work\gitconfig"
    $env:SHELLWAVE_PS = $null
    # Scoop asks for RemoteSigned. Applies to this process and its children only.
    $env:PSExecutionPolicyPreference = 'RemoteSigned'
    $env:Path = @($env:Path -split ';' | Where-Object { $_ -notlike '*ShellWaveCLI*' -and $_ -notlike '*\scoop\shims*' }) -join ';'
    if ([SwScoop.Native]::RegOverridePredefKey($hkcu, $key.Handle.DangerousGetHandle())) { throw 'Could not isolate HKCU.' }

    "Scoop $ScoopRef, PowerShell $($PSVersionTable.PSVersion)"
    Invoke-SwGit config --global user.name test
    Invoke-SwGit config --global user.email test@example.invalid
    Invoke-SwGit config --global advice.detachedHead false
    Invoke-SwGit config --global core.autocrlf false
    Invoke-SwGit clone -q --depth 1 --branch $ScoopRef https://github.com/ScoopInstaller/Scoop.git "$env:SCOOP\apps\scoop\current"

    $null = New-Item -ItemType Directory "$env:SCOOP\shims"

    $installed = "$env:LOCALAPPDATA\Programs\ShellWaveCLI\shellwave.cmd"
    if ($WithInstaller) {
        $installer = Invoke-RestMethod https://shellwave.org/install.ps1 -UseBasicParsing
        $null = Invoke-Expression $installer
        Assert-Sw ((Get-SwNewWindowCommand) -eq $installed) 'install command works first'
    }

    # Stay on this Scoop version. Otherwise the first install updates it.
    $null = Invoke-SwScoop config last_update ([DateTime]::Now.ToString('o'))

    # A local bucket whose first commit offers the older release.
    $source = "$work\source"
    $null = New-Item -ItemType Directory "$source\bucket"
    $old = $text.Replace($newHash, $OldHash).Replace($version, $OldVersion)
    [IO.File]::WriteAllText("$source\bucket\shellwave-cli.json", $old)
    Invoke-SwGit init -q -b main $source
    Invoke-SwGit -C $source add .
    Invoke-SwGit -C $source commit -q -m old
    $url = ([uri]$source).AbsoluteUri

    $out = Invoke-SwScoop bucket add shellwave $url
    Assert-Sw ($out -match 'added successfully') 'bucket add'
    $out = Invoke-SwScoop search shellwave
    Assert-Sw ($out -match 'shellwave-cli') 'search finds the package'

    $out = Invoke-SwScoop install shellwave/shellwave-cli
    if ($VerbosePreference -ne 'SilentlyContinue') { $out }
    Assert-Sw ($out -match 'was installed successfully') "install $OldVersion"
    Assert-Sw ($out -match "Run 'shellwave' to open the dashboard") 'install shows the notes'
    $command = "$env:SCOOP\shims\shellwave.cmd"
    Assert-Sw ((Get-Command shellwave).Source -eq $command) 'command works in the same window'
    Assert-Sw ((Get-SwNewWindowCommand) -eq $command) 'command works in new windows'
    Assert-Sw ("$(& shellwave version)" -eq "ShellWave CLI $OldVersion") "version is $OldVersion"

    # Settings live outside the app folder, so upgrades must keep them.
    Assert-Sw ((Invoke-SwCommand shellwave config,set,ascii,true) -eq 0) 'saves a setting'
    $configFile = Get-ChildItem $work -Recurse -Filter config.json | Where-Object FullName -like '*ShellWave\cli*' | Select-Object -First 1
    $configText = if ($configFile) { [IO.File]::ReadAllText($configFile.FullName) }

    [IO.File]::WriteAllText("$source\bucket\shellwave-cli.json", $text)
    Invoke-SwGit -C $source commit -q -a -m new
    Invoke-SwGit -C "$env:SCOOP\buckets\shellwave" pull -q
    $out = Invoke-SwScoop status --local
    Assert-Sw ($out -match "shellwave-cli.*$([regex]::Escape($version))") 'status offers the new version'
    $out = Invoke-SwScoop update shellwave-cli
    if ($VerbosePreference -ne 'SilentlyContinue') { $out }
    Assert-Sw ("$(& shellwave version)" -eq "ShellWave CLI $version") "update installs $version"
    if ($configText) {
        Assert-Sw ([IO.File]::ReadAllText($configFile.FullName) -ceq $configText) 'settings survive the update'
    } else { Assert-Sw $false 'settings file was created' }

    # Behavior through Scoop's wrapper.
    $json = & shellwave version --json | ConvertFrom-Json
    Assert-Sw ($LASTEXITCODE -eq 0 -and $json.exitCode -eq 0) 'JSON output'
    $viaScoop = Invoke-SwCommand shellwave not-a-command
    $direct = Invoke-SwCommand "$env:SCOOP\apps\shellwave-cli\current\shellwave.cmd" not-a-command
    Assert-Sw ($viaScoop -ne 0 -and $viaScoop -eq $direct) "error exit code $viaScoop passes through"
    foreach ($shell in "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe", $null) {
        $env:SHELLWAVE_PS = $shell
        Assert-Sw ((Invoke-SwCommand shellwave doctor) -eq 0) "doctor with $(if ($shell) { 'Windows PowerShell 5.1' } else { 'the default PowerShell' })"
    }
    Assert-Sw ("$(& cmd.exe /d /c 'shellwave version')" -eq "ShellWave CLI $version") 'command works in cmd.exe'

    if ($WithInstaller) {
        $null = Invoke-Expression $installer
        Assert-Sw ((Get-SwNewWindowCommand) -eq $command) 'Scoop copy still wins after running the install command again'
    }

    $out = Invoke-SwScoop uninstall shellwave-cli
    if ($VerbosePreference -ne 'SilentlyContinue') { $out }
    Assert-Sw (![IO.File]::Exists($command) -and ![IO.Directory]::Exists("$env:SCOOP\apps\shellwave-cli")) 'uninstall removes the command and files'
    if ($configFile) { Assert-Sw ([IO.File]::Exists($configFile.FullName)) 'uninstall keeps settings' }
    if ($WithInstaller) {
        Assert-Sw ((Get-SwNewWindowCommand) -eq $installed -and "$(& $installed version)" -like 'ShellWave CLI *') 'the other copy still works after Scoop uninstall'
    }
} finally {
    $null = [SwScoop.Native]::RegOverridePredefKey($hkcu, [IntPtr]::Zero)
    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
    $key.Dispose()
    [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($subKey)
    if ([IO.Directory]::Exists($work)) {
        # Remove Scoop's junctions first so the cleanup cannot follow them.
        Get-ChildItem -LiteralPath "$work\scoop\apps" -Directory -ErrorAction Ignore | ForEach-Object {
            $current = Get-Item -LiteralPath "$($_.FullName)\current" -Force -ErrorAction Ignore
            if ($current -and $current.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                $current.Attributes = 'Directory'
                [IO.Directory]::Delete($current.FullName)
            }
        }
        Remove-Item -LiteralPath $work -Recurse -Force
    }
    Assert-Sw ((Get-SwUserPath) -ceq $realPath) 'your PATH is unchanged'
}
"$failures failed"
exit [int]($failures -gt 0)
