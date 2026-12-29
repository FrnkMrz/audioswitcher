# Changelog

Alle relevanten Aenderungen an **Audio Switcher fuer Windows 11** werden in dieser Datei dokumentiert.
Das Format orientiert sich an [Keep a Changelog](https://keepachangelog.com/de/1.1.0/) und [Semantic Versioning](https://semver.org/lang/de/).

## [Unreleased]

### Geaendert
- Das Benachrichtigungs-Overlay bleibt 3,2 Sekunden sichtbar. Es zeigt beim ersten Wechsel sofort den Geraetenamen, umbricht lange Namen und aktualisiert dasselbe Fenster bei schnellen Wechseln.
- Der portable Installer richtet den Windows-Autostart standardmaessig ein. Mit `-NoAutostart` laesst sich die Verknuepfung auslassen oder entfernen.

## [0.4.0] - 2026-11-30

### Hinzugefuegt
- **Direkte Geraeteauswahl im Tray-Menue**: Dynamische Untermenues `Ausgabegeraet waehlen` und `Mikrofon waehlen` mit Haekchen beim aktuell aktiven Standardgeraet.
- **Linksklick auf Tray-Symbol**: Ein einfacher Linksklick auf das Tray-Icon wechselt direkt zum naechsten aktiven Ausgabegeraet.
- **Mikrofon-Mute-Toggle**: Optionaler globaler Hotkey `MuteInputHotkey` (Standard leer / Opt-in) sowie Tray-Menuepunkt `Mikrofon stummschalten` mit Overlay-Status (`Stummgeschaltet` / `Aktiv`).
- **Windows-11-Overlay-Design & Lautstaerkeanzeige**: Native abgerundete Ecken ueber `DwmSetWindowAttribute` (`DWMWCP_ROUND`, sicherer Fallback auf Windows 10) sowie Anzeige der aktuellen Lautstaerke in Prozent bzw. `(Stumm)` beim Geraetewechsel.
- **Live-Konfiguration ohne Neustart**: Neue Tray-Menuepunkte `Konfiguration oeffnen` (oeffnet `config.json` im Standard-Editor) und `Konfiguration neu laden` (laedt Einstellungen, Ausschluesse und Hotkeys im laufenden Betrieb neu; bei Fehlern bleibt die laufende Konfiguration aktiv).
- **Konfigurierbares Umschaltverhalten**: Neue Optionen in `config.json`:
  - `ShowBalloonTip` (Standard: `false`, verhindert doppelte Benachrichtigungen im Windows-Info-Center)
  - `UnmuteOnSwitch` (Standard: `true`)
  - `SwitchCommunicationsRole` (Standard: `true`)
- **Single-Instance-Guard**: Benannter `Mutex` (`Local\PortableAudioSwitcher_SingleInstance`) verhindert versehentliches Doppelstarten (`-ListDevices` bleibt parallel nutzbar).
- **Zifferntasten-Unterstuetzung**: Hotkeys wie `Ctrl+Alt+1` werden automatisch auf `D1` abgebildet.
- **CI-Test-Gate im Release-Workflow**: `.github/workflows/release.yml` fuehrt vor dem Bauen und Veroeffentlichen des Release-ZIPs jetzt ebenfalls Pester 5+ und `Tests/Test-AudioSwitcher.ps1` aus.

### Geaendert
- **Kein Fokus-Klau mehr**: Das Overlay nutzt nun `NotificationForm` (`ShowWithoutActivation = true`, `WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW`) und stiehlt beim Umschalten keinen Fokus mehr aus Spielen, Editoren oder Calls.
- **Versteckter Start per Doppelklick**: `Start-AudioSwitcher.bat` startet PowerShell abgekoppelt mit `-WindowStyle Hidden` und reicht optionale Parameter (`%*`) weiter.
- **Deterministische Geraetereihenfolge**: Aktive Ausgaben und Mikrofone werden alphabetisch sortiert, sodass `-ListDevices`, Tray-Untermenues und Hotkey-Rotation konsistent sind.
- **Schnellerer Start**: `DestroyIcon` wurde in `AudioSwitcher.Native.cs` verschoben, sodass beim Start nur noch ein C#-Kompiliervorgang stattfindet.

### Behoben
- **Autostart-Entfernung bei Deinstallation**: `Uninstall-Portable.ps1` erkennt und entfernt nun wieder die aktuelle PowerShell-Autostart-Verknuepfung (`WorkingDirectory` / `Arguments`) zusaetzlich zum bisherigen `Start-AudioSwitcher.bat`-Check.
- **Selbstschutz beim portablen Installieren**: `Install-Portable.ps1` verhindert identische Quell- und Zielordner.
- **Tray-Tooltip-Absturz**: `NotifyIcon.Text` wird ueber `Format-TrayTooltipText` sicher auf maximal 63 Zeichen gekuerzt.
- **Semantische Hotkey-Duplikatpruefung**: Erkennt jetzt auch aequivalente Kombinationen wie `Ctrl+Alt+A` vs. `Alt+Strg+A` sowie Kollisionen mit `MuteInputHotkey`.
- **CoreAudio-Robustheit**: Fehlender Standard-Endpoint (`COMException` in `GetDefaultAudioEndpoint`) und fehlende `IAudioEndpointVolume`-Unterstuetzung bei virtuellen Treibern fuehren nicht mehr zu Abbruechen; `PROPVARIANT.p2` nutzt nun `IntPtr`.
- **GDI- und COM-Ressourcen-Cleanup**: Notification-Fonts werden gecacht und wie `ContextMenuStrip`, Timer und `WScript.Shell`-COM-Objekte sauber freigegeben.
- **Fehler-Titel im Overlay**: Mikrofon-Fehlermeldungen zeigen nun den korrekten Titel statt „Aktuelle Audioausgabe“.
- **Pester-Negativtests**: Drei bisherige False-Positive-Tests fuer `ConvertTo-HotkeyParts` in `Tests/AudioSwitcher.Tests.ps1` wurden korrigiert und die Suite erweitert.

## [0.3.0]

### Hinzugefuegt
- Portable Installation und Deinstallation (`Install-Portable.ps1`, `Uninstall-Portable.ps1`) mit Install-Manifest (`.audioswitcher-install.json`) und Erhalt vorhandener `config.json`.
- Pester-5+-Testsuite (`Tests/AudioSwitcher.Tests.ps1`, `Tests/Test-AudioSwitcher.ps1`) und automatisierte GitHub-Actions-Pipelines (`test.yml`, `release.yml`).
- Ausfuehrliche deutschsprachige Projektdokumentation (`DOKUMENTATION.md`) sowie englische Dokumentation (`README.en.md`).
- Automatisches Entstummen der Audioausgabe beim Geraetewechsel.
- Versteckter PowerShell-Autostart (`Install-Autostart.ps1` mit `-STA -WindowStyle Hidden`).
- Dynamische Overlay-Groessenberechnung mit 600-px-Breitenbegrenzung und `PerMonitorV2`-DPI-Skalierung.
- Explizite STA-Pruefung beim Start sowie Wildcard-Ausschlusslisten ueber `WildcardPattern`.
