# ShellWave for Scoop

Install and update [ShellWave CLI](https://shellwave.org/cli) with [Scoop](https://scoop.sh). Launch coding agents, switch between projects and reconnect to running sessions from your Windows terminal.

ShellWave CLI is an **unsigned preview** for x64 Windows. It needs Windows PowerShell 5.1 or PowerShell 7.4 and an execution policy that allows local scripts.

## Install

You need Scoop, plus Git to add the bucket. If you don't have Git, run `scoop install git` first.

```powershell
scoop bucket add shellwave https://github.com/ShellWaveOrg/scoop-shellwave
scoop install shellwave/shellwave-cli
```

Run `shellwave version` to check it, then `shellwave` to open the dashboard.

## Update

Quit ShellWave first.

```powershell
scoop update
scoop update shellwave-cli
```

Use Scoop for updates. `shellwave self-update` installs a separate copy outside Scoop.

## Uninstall

```powershell
scoop uninstall shellwave-cli
```

Your settings stay in `%APPDATA%\ShellWave\cli`.

## Already used the shellwave.org install command?

New windows use the Scoop copy, and the older one stays on your PC. To remove the older copy, quit ShellWave and delete `%LOCALAPPDATA%\Programs\ShellWaveCLI`.

## Get help

See [CLI help](https://shellwave.org/support#cli) or [report a problem](https://github.com/ShellWaveOrg/ShellWave-CLI/issues).

## Maintain this bucket

[Test-Bucket.ps1](test/Test-Bucket.ps1) installs, upgrades and uninstalls the package with a real Scoop in a temporary folder. It leaves your own Scoop, PATH and ShellWave alone. Run it in Windows PowerShell 5.1 and PowerShell 7. Add `-WithInstaller` to test beside the shellwave.org install.

After a ShellWave CLI release, run Scoop's `bin\checkver.ps1 -App shellwave-cli -Dir <this repo>\bucket -Update`. Compare the new hash with the release notes, then run the tests.

ShellWave CLI and this bucket are open source under [Apache-2.0](LICENSE).
