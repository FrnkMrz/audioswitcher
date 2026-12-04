# Audio Switcher for Windows 11

[![Test](https://github.com/FrnkMrz/audioswitcher/actions/workflows/test.yml/badge.svg)](https://github.com/FrnkMrz/audioswitcher/actions/workflows/test.yml)

A small portable PowerShell tool that switches to the next active Windows audio output device or microphone through global hotkeys. It is useful for setups with speakers, headsets, monitor audio, docking stations, Bluetooth headphones, or multiple microphones.

German documentation: [README.md](README.md)

Comprehensive project documentation (German): [DOKUMENTATION.md](DOKUMENTATION.md)

Changelog: [CHANGELOG.md](CHANGELOG.md)

## Quick Start

Download the release ZIP from GitHub Releases (or GitHub Actions) or clone the repository on Windows 11:

```powershell
git clone https://github.com/FrnkMrz/audioswitcher.git
cd audioswitcher
.\Start-AudioSwitcher.bat
```

`Start-AudioSwitcher.bat` launches silently in the background (`-WindowStyle Hidden`) without leaving a console window open.

Default hotkeys:

```text
Ctrl+Alt+A = switch audio output
Ctrl+Alt+M = switch microphone
(optional in config.json: MuteInputHotkey, e.g. Ctrl+Alt+S = toggle microphone mute)
```

Every key press selects the next active device and displays a modern Windows 11 on-screen notification (without stealing focus) showing the active device and its current volume.
Left-clicking the tray icon switches audio output immediately; right-clicking opens the tray menu with direct output/microphone device selection, microphone mute toggle, opening/reloading `config.json` live, and quitting.

Recommended folder for permanent use:

- `%LocalAppData%\Programs\AudioSwitcher`
- alternatively `%UserProfile%\Tools\AudioSwitcher`

The portable installer sets up startup by default. The shortcut always points to the final installation folder.

Install into the recommended target folder and enable startup:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Portable.ps1
```

Skip startup during installation:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Portable.ps1 -NoAutostart
```

An existing `config.json` in the target folder is preserved by default. Use `-ReplaceConfig` if you explicitly want to overwrite it.

Running the same command against an existing target folder keeps the installation updated cleanly. Managed files are replaced, no longer needed managed files are removed, and the existing `config.json` is preserved by default.

Remove the portable installation again:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Uninstall-Portable.ps1
```

## Features

- no administrator rights required (runs entirely in user context)
- no installation and no external tools
- configurable global hotkeys for output switching, microphone switching, and optional microphone mute toggling
- cycles deterministically (alphabetical order) through all active audio output devices and microphones
- direct device selection via dynamic tray submenus (with a checkmark on the current default device) plus left-click tray switching
- sets the default device for console, multimedia, and optionally communication roles (`SwitchCommunicationsRole`)
- optionally unmutes the output device automatically on switch (`UnmuteOnSwitch`)
- modern Windows 11 overlay with native rounded corners, volume percentage readout, and non-activating display (`ShowWithoutActivation`, never steals focus)
- open and live-reload `config.json` directly from the tray menu without restarting
- skip output and input devices using wildcard name patterns
- single-instance guard prevents accidental duplicate launches
- uses a fixed Audio Switcher icon for both tray and startup shortcut
- list active output and input devices with `-ListDevices`
- launches silently via `Start-AudioSwitcher.bat` and Windows startup without a visible console window
- CI runs Windows smoke tests before building and publishing the portable release ZIP

## Run Directly With PowerShell

```powershell
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\AudioSwitcher.ps1
```

Use custom hotkeys:

```powershell
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\AudioSwitcher.ps1 -OutputHotkey "Ctrl+Alt+F8" -InputHotkey "Ctrl+Alt+F9" -MuteInputHotkey "Ctrl+Alt+F10"
```

Run without tray icon:

```powershell
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\AudioSwitcher.ps1 -NoTray
```

List active output and input devices:

```powershell
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\AudioSwitcher.ps1 -ListDevices
```

## Configuration

Default settings are stored in `config.json`:

```json
{
  "OutputHotkey": "Ctrl+Alt+A",
  "InputHotkey": "Ctrl+Alt+M",
  "MuteInputHotkey": "",
  "ShowTray": true,
  "ShowBalloonTip": false,
  "UnmuteOnSwitch": true,
  "SwitchCommunicationsRole": true,
  "NotificationDurationMs": 3200,
  "NotificationPosition": "BottomRight",
  "ExcludedOutputDeviceNamePatterns": [],
  "ExcludedInputDeviceNamePatterns": []
}
```

| Field | Default | Description |
| --- | --- | --- |
| `OutputHotkey` | `"Ctrl+Alt+A"` | Global hotkey for switching audio output |
| `InputHotkey` | `"Ctrl+Alt+M"` | Global hotkey for switching microphone |
| `MuteInputHotkey` | `""` | Optional global hotkey to mute/unmute the default microphone (empty = disabled) |
| `ShowTray` | `true` | Show tray icon and context menu |
| `ShowBalloonTip` | `false` | Show additional Windows tray balloon notifications alongside the overlay |
| `UnmuteOnSwitch` | `true` | Automatically unmute the output device when switching |
| `SwitchCommunicationsRole` | `true` | Also switch the Windows communications role (`eCommunications`, e.g. for calls) |
| `NotificationDurationMs` | `3200` | On-screen overlay duration in milliseconds (minimum: `500`) |
| `NotificationPosition` | `"BottomRight"` | Overlay corner: `BottomRight`, `BottomLeft`, `TopRight`, or `TopLeft` |
| `ExcludedOutputDeviceNamePatterns` | `[]` | Wildcard exclusion patterns for output devices |
| `ExcludedInputDeviceNamePatterns` | `[]` | Wildcard exclusion patterns for microphones |

Output and input devices can be excluded from their rotations with wildcard patterns (`*` matches any number of characters, `?` matches exactly one character):

```json
"ExcludedOutputDeviceNamePatterns": [
  "*Monitor*",
  "DELL*"
],
"ExcludedInputDeviceNamePatterns": [
  "*Webcam*"
]
```

Command-line options such as `-OutputHotkey`, `-InputHotkey`, `-MuteInputHotkey`, and `-NoTray` override the config for the current launch only. Old configs with `Hotkey` or `ExcludedDeviceNamePatterns` remain supported.

Changes to `config.json` can be applied live without restarting via right-click on the tray icon -> `Konfiguration neu laden`.

At startup and on reload the tool validates the config: hotkeys must not be empty or semantically identical (aliases like `Ctrl+Alt+A` vs. `Alt+Strg+A` are detected), `NotificationPosition` must be supported, and `NotificationDurationMs` must be at least `500`.

## Hotkeys

Modifiers are combined with `+`. Single digits (`0`–`9`) are automatically mapped to `D0`–`D9`.

| Modifier | Alternatives |
| --- | --- |
| `Ctrl` | `Control`, `Strg` |
| `Alt` | - |
| `Shift` | `Umschalt` |
| `Win` | `Windows`, `Meta` |

Defaults and examples:

```text
Ctrl+Alt+A   = output
Ctrl+Alt+M   = microphone
Ctrl+Alt+S   = toggle microphone mute (example for MuteInputHotkey)
Ctrl+Alt+F8  = custom output hotkey
Ctrl+Alt+1   = digit key hotkey
```

If the hotkey is already used by Windows or another app, the tool shows a clear startup error:

```text
Der Audioausgabe-Hotkey Ctrl+Alt+A ist bereits belegt. Bitte waehlen Sie eine andere Kombination.
```

Choose another hotkey in `config.json` or pass one through `-OutputHotkey`, `-InputHotkey`, or `-MuteInputHotkey`.

## Startup

The portable installer enables startup by default. To create or restore the shortcut manually:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Autostart.ps1
```

Use `-NoAutostart` during installation to skip or remove the shortcut.

Remove it again:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Uninstall-Autostart.ps1
```

## Release ZIP

The normal GitHub Actions test pipeline builds a portable `AudioSwitcher.zip` after the smoke test and uploads it as an artifact.

The ZIP file is not stored directly in the repository. Open GitHub, go to `Actions`, select the latest successful `Test` run, and download the `AudioSwitcher` artifact. That artifact contains the portable `AudioSwitcher.zip`.

Visible downloads under `Releases` are handled by `.github/workflows/release.yml`.

- Every push to `main` updates a `latest` pre-release with the current ZIP.
- You can still create versioned releases with tags like `v1.0.0`.

```powershell
git tag v1.0.0
git push origin v1.0.0
```

## Troubleshooting

### Hotkey Already Used

If startup says that a hotkey is already used, Windows or another app has reserved that key combination. Choose different values for `OutputHotkey` or `InputHotkey` in `config.json`, for example `Ctrl+Alt+F8` and `Ctrl+Alt+F9`.

### PowerShell Blocks Startup

Prefer launching `Start-AudioSwitcher.bat`, because it already starts PowerShell with `ExecutionPolicy Bypass` and in STA mode (required for Windows Forms). If Windows blocks downloaded files, open PowerShell in the extracted folder and run:

```powershell
Get-ChildItem -File | Unblock-File
```

### Microphone Does Not Appear

Only active recording devices are included. Check Windows `Settings` -> `System` -> `Sound` -> `Input` and make sure the microphone is enabled and connected. Use `-ListDevices` to see which microphones the tool currently detects, and check `ExcludedInputDeviceNamePatterns` in `config.json` if needed.

### Find The ZIP In GitHub Actions

The ZIP is not stored directly in the repository. Open GitHub `Actions`, select the latest successful `Test` run, and download the `AudioSwitcher` entry under `Artifacts`. That download contains the portable `AudioSwitcher.zip`.

Alternatively, check `Releases` for the visible `latest` entry with the attached ZIP.

### Check Startup

Startup uses a shortcut in the Windows Startup folder. `Install-Autostart.ps1` creates it, and `Uninstall-Autostart.ps1` removes it. To inspect it manually, press `Win+R`, enter `shell:startup`, and check whether `Audio Switcher.lnk` exists.

For a clean portable setup, keep the whole folder in a stable location such as `%LocalAppData%\Programs\AudioSwitcher`. Avoid `Downloads`, temporary extraction folders, or frequently moving cloud-sync work directories if startup should keep working.

## How It Works

The tool uses Windows CoreAudio and Win32 APIs:

1. enumerate active render or capture devices
2. read the current default device
3. choose the next device in the filtered list
4. set it as default for all relevant Windows audio roles
5. wrap back to the first device at the end of the list

Windows does not provide an official PowerShell cmdlet for changing the default audio output device. This tool therefore calls Windows COM/CoreAudio APIs directly from PowerShell and C#.

Developer note: switching uses `IPolicyConfig`, an undocumented Windows COM interface. It is stable on Windows 10 and 11 today, but it is the most likely breaking point if a future Windows version changes the internal audio policy API.

## Tests

The GitHub Actions pipeline runs on `windows-latest` and performs a smoke test (both in `test.yml` and before every release in `release.yml`):

- parses all PowerShell scripts
- statically checks `config.json`, startup scripts, workflows, and documentation
- tests valid and invalid hotkey parsing (including digits, alias collisions, and tooltip truncation)
- compiles the native C# code and verifies device enumeration
- tests portable install, update, config preservation, same-path guard, and uninstall
- builds a portable ZIP artifact including `VERSION.txt` and `CHANGELOG.md`

The test does not keep the background program running and does not change the runner's audio device.

You can run the same test runner locally:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Test-AudioSwitcher.ps1
```

That runner executes the Pester suite from `Tests/AudioSwitcher.Tests.ps1`.

## Files

| File | Purpose |
| --- | --- |
| `AudioSwitcher.ps1` | Main script with hotkey listener, tray menu, live reload, and overlay UI |
| `AudioSwitcher.Native.cs` | Native Windows hotkey, DWM, and CoreAudio interop code |
| `Start-AudioSwitcher.bat` | Hidden double-click launcher for Windows (STA, no console window) |
| `Install-Portable.ps1` | Copies the tool into a stable target folder for daily use |
| `Uninstall-Portable.ps1` | Removes the portable installation and clears its matching startup shortcut |
| `config.json` | Default configuration |
| `Install-Autostart.ps1` | Creates a Windows startup shortcut |
| `Uninstall-Autostart.ps1` | Removes the startup shortcut |
| `Assets/AudioSwitcher.ico` | Fixed icon used for tray and startup shortcut |
| `README.md` | German documentation with quick guide |
| `README.en.md` | English documentation |
| `DOKUMENTATION.md` | Comprehensive project and operations documentation (German) |
| `CHANGELOG.md` | Version history and release notes |
| `VERSION.txt` | Version note for the portable ZIP |
| `Tests/Test-AudioSwitcher.ps1` | CI-compatible test runner (invokes Pester) |
| `Tests/AudioSwitcher.Tests.ps1` | Pester suite with smoke and lifecycle checks |
| `.github/workflows/test.yml` | Tests the tool and builds a portable ZIP |
| `.github/workflows/release.yml` | Tests, builds, and publishes release ZIPs |

## Notes

Only active output and input devices are included. Disabled, disconnected, or mismatched devices are ignored.
