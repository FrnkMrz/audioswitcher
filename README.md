# Audio Switcher fuer Windows 11

[![Test](https://github.com/FrnkMrz/audioswitcher/actions/workflows/test.yml/badge.svg)](https://github.com/FrnkMrz/audioswitcher/actions/workflows/test.yml)

Ein kleines, portables PowerShell-Tool, das per globalem Hotkey sofort zum naechsten aktiven Windows-Ausgabegeraet oder Mikrofon wechselt. Praktisch fuer Setups mit Lautsprechern, Headset, Monitor-Audio, Dockingstation, Bluetooth-Kopfhoerern oder mehreren Mikrofonen.

English documentation: [README.en.md](README.en.md)

Ausfuehrliche Projektdokumentation: [DOKUMENTATION.md](DOKUMENTATION.md)

Aenderungshistorie: [CHANGELOG.md](CHANGELOG.md)

## Deutscher Quickguide

1. ZIP aus GitHub Releases oder GitHub Actions herunterladen oder Repository klonen.
2. Ordner auf dem Windows-11-Laptop entpacken bzw. oeffnen.
3. `Start-AudioSwitcher.bat` doppelklicken (startet lautlos im Hintergrund ohne offenes Konsolenfenster).
4. Mit `Ctrl+Alt+A` (oder per Linksklick aufs Tray-Symbol) zum naechsten aktiven Ausgabegeraet wechseln.
5. Mit `Ctrl+Alt+M` zum naechsten aktiven Mikrofon wechseln.
6. Optional `MuteInputHotkey` in `config.json` setzen, um das Standard-Mikrofon per Hotkey stummzuschalten.
7. Nach jedem Wechsel zeigt eine moderne Windows-11-Einblendung (ohne Fokus-Klau) das neue Geraet samt Lautstaerke.
8. Rechtsklick auf das Tray-Symbol fuer `Ausgabe wechseln`, `Mikrofon wechseln`, `Mikrofon stummschalten`, direkte Geraeteauswahl (`Ausgabegeraet waehlen` / `Mikrofon waehlen`), `Konfiguration oeffnen`, `Konfiguration neu laden` oder `Beenden`.

Empfohlener Ablageort fuer den dauerhaften Einsatz:

- `%LocalAppData%\Programs\AudioSwitcher`
- alternativ `%UserProfile%\Tools\AudioSwitcher`

Der portable Installer richtet den Autostart standardmaessig ein. Die Verknuepfung zeigt immer auf den finalen Installationsordner.

In den empfohlenen Zielordner installieren und Autostart einrichten:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Portable.ps1
```

Autostart bei der Installation auslassen:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Portable.ps1 -NoAutostart
```

Eine vorhandene `config.json` im Zielordner bleibt dabei standardmaessig erhalten. Mit `-ReplaceConfig` kann sie bewusst ersetzt werden.

Eine bestehende Installation im Zielordner wird mit demselben Befehl sauber aktualisiert. Verwaltete Dateien werden ersetzt, nicht mehr benoetigte verwaltete Dateien entfernt und die vorhandene `config.json` standardmaessig beibehalten.

Portable Installation wieder entfernen:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Uninstall-Portable.ps1
```

Der portable Installer richtet den Autostart standardmaessig ein. Zum manuellen Einrichten oder erneuten Anlegen der Verknuepfung:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Autostart.ps1
```

Mit `-NoAutostart` laesst sich die Verknuepfung bei der Installation auslassen oder entfernen.

Autostart entfernen:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Uninstall-Autostart.ps1
```

## Highlights

- kein Administratorrecht notwendig (laeuft vollstaendig im Benutzerkontext)
- keine Installation, keine externen Tools
- globale, frei waehlbare Hotkeys fuer Ausgabe, Mikrofon und optionales Mikrofon-Mute
- zyklischer Wechsel durch alle aktiven Ausgabegeraete und Mikrofone in deterministischer Reihenfolge
- direkte Geraeteauswahl ueber dynamische Tray-Untermenues (mit Haekchen beim aktiven Geraet) sowie Linksklick-Wechsel aufs Tray-Symbol
- setzt Standardgeraet fuer Konsole, Multimedia und optional Kommunikation (`SwitchCommunicationsRole`)
- entstummt die Audioausgabe beim Wechsel optional automatisch (`UnmuteOnSwitch`)
- modernes Windows-11-Overlay mit nativen abgerundeten Ecken, Lautstaerkeanzeige und ohne Fokus-Klau (`ShowWithoutActivation`)
- `config.json` direkt aus dem Tray oeffnen und ohne Neustart live neu laden
- kann bestimmte Ausgabe- und Eingabegeraete per Wildcard-Namensmuster auslassen
- Single-Instance-Schutz (verhindert versehentliches Doppelstarten)
- nutzt ein festes Audio-Switcher-Icon fuer Tray und Autostart-Verknuepfung
- kann aktive Ausgabe- und Eingabegeraete mit `-ListDevices` anzeigen
- startet per `Start-AudioSwitcher.bat` und Autostart lautlos ohne offenes Konsolenfenster
- Release-ZIP wird nach bestandenen Windows-Smoke-Tests durch GitHub Actions gebaut

## Schnellstart

Repository herunterladen oder klonen und auf Windows 11 starten:

```powershell
git clone https://github.com/FrnkMrz/audioswitcher.git
cd audioswitcher
.\Start-AudioSwitcher.bat
```

Standard-Hotkeys:

```text
Ctrl+Alt+A = Audioausgabe wechseln
Ctrl+Alt+M = Mikrofon wechseln
(optional in config.json: MuteInputHotkey, z. B. Ctrl+Alt+S = Mikrofon stummschalten)
```

Nach jedem Tastendruck wird das naechste aktive Geraet als Standard gesetzt und kurz unten rechts eingeblendet (inkl. Lautstaerke in Prozent).

## Direkt per PowerShell starten

```powershell
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\AudioSwitcher.ps1
```

Mit eigenen Hotkeys:

```powershell
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\AudioSwitcher.ps1 -OutputHotkey "Ctrl+Alt+F8" -InputHotkey "Ctrl+Alt+F9" -MuteInputHotkey "Ctrl+Alt+F10"
```

Ohne Tray-Symbol:

```powershell
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\AudioSwitcher.ps1 -NoTray
```

Aktive Ausgabe- und Eingabegeraete anzeigen:

```powershell
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\AudioSwitcher.ps1 -ListDevices
```

## Konfiguration

Die Datei `config.json` steuert die Standardwerte:

```json
{
  "OutputHotkey": "Ctrl+Alt+A",
  "InputHotkey": "Ctrl+Alt+M",
  "MuteInputHotkey": "",
  "ShowTray": true,
  "ShowBalloonTip": false,
  "UnmuteOnSwitch": true,
  "SwitchCommunicationsRole": true,
  "NotificationDurationMs": 1800,
  "NotificationPosition": "BottomRight",
  "ExcludedOutputDeviceNamePatterns": [],
  "ExcludedInputDeviceNamePatterns": []
}
```

| Feld | Standard | Bedeutung |
| --- | --- | --- |
| `OutputHotkey` | `"Ctrl+Alt+A"` | Globaler Hotkey fuer Ausgabegeraet-Wechsel |
| `InputHotkey` | `"Ctrl+Alt+M"` | Globaler Hotkey fuer Mikrofon-Wechsel |
| `MuteInputHotkey` | `""` | Optionaler Hotkey zum Stummschalten/Aktivieren des Standard-Mikrofons (leer = deaktiviert) |
| `ShowTray` | `true` | Tray-Symbol und Kontextmenue anzeigen |
| `ShowBalloonTip` | `false` | Zusaetzliche Windows-Tray-Balloon-Benachrichtigung neben dem Overlay |
| `UnmuteOnSwitch` | `true` | Ausgabegeraet nach dem Wechsel automatisch entstummen |
| `SwitchCommunicationsRole` | `true` | Auch die Kommunikationsrolle (`eCommunications`, z. B. fuer Calls) mit umschalten |
| `NotificationDurationMs` | `1800` | Anzeigedauer des Overlays in Millisekunden (Minimum: `500`) |
| `NotificationPosition` | `"BottomRight"` | Position: `BottomRight`, `BottomLeft`, `TopRight` oder `TopLeft` |
| `ExcludedOutputDeviceNamePatterns` | `[]` | Wildcard-Ausschlussmuster fuer Ausgabegeraete |
| `ExcludedInputDeviceNamePatterns` | `[]` | Wildcard-Ausschlussmuster fuer Mikrofone |

Geraete koennen getrennt fuer Ausgabe und Eingabe mit Wildcards aus der Rotation genommen werden (`*` steht fuer beliebig viele Zeichen, `?` fuer genau ein Zeichen):

```json
"ExcludedOutputDeviceNamePatterns": [
  "*Monitor*",
  "DELL*"
],
"ExcludedInputDeviceNamePatterns": [
  "*Webcam*"
]
```

Kommandozeilenwerte wie `-OutputHotkey`, `-InputHotkey`, `-MuteInputHotkey` und `-NoTray` ueberschreiben die Config fuer diesen Start. Alte Configs mit `Hotkey` oder `ExcludedDeviceNamePatterns` funktionieren weiter.

Aenderungen an `config.json` koennen im laufenden Betrieb ueber Rechtsklick auf das Tray-Symbol -> `Konfiguration neu laden` uebernommen werden.

Beim Start und beim Neuladen prueft das Tool die Config: Hotkeys duerfen nicht leer oder semantisch identisch sein (auch Aliase wie `Ctrl+Alt+A` vs. `Alt+Strg+A` werden erkannt), `NotificationPosition` muss gueltig sein und `NotificationDurationMs` muss mindestens `500` betragen.

## Hotkeys

Modifier werden mit `+` kombiniert. Ziffern (`0`–`9`) werden automatisch auf `D0`–`D9` abgebildet.

| Modifier | Alternativen |
| --- | --- |
| `Ctrl` | `Control`, `Strg` |
| `Alt` | - |
| `Shift` | `Umschalt` |
| `Win` | `Windows`, `Meta` |

Standard und Beispiele:

```text
Ctrl+Alt+A   = Ausgabe wechseln
Ctrl+Alt+M   = Mikrofon wechseln
Ctrl+Alt+S   = Mikrofon stummschalten (Beispiel fuer MuteInputHotkey)
Ctrl+Alt+F8  = eigener Ausgabe-Hotkey
Ctrl+Alt+1   = Zifferntaste als Hotkey
```

Wenn ein Hotkey schon von Windows oder einem anderen Programm belegt ist, meldet das Skript beim Start:

```text
Der Audioausgabe-Hotkey Ctrl+Alt+A ist bereits belegt. Bitte waehlen Sie eine andere Kombination.
```

Waehle dann in `config.json` oder per `-OutputHotkey`, `-InputHotkey` bzw. `-MuteInputHotkey` eine andere Kombination.

## Autostart

Wenn der Audio Switcher automatisch mit Windows starten soll:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Autostart.ps1
```

Autostart wieder entfernen:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Uninstall-Autostart.ps1
```

## Release-ZIP

Die normale GitHub-Actions-Pipeline baut nach dem Smoke-Test ein portables `AudioSwitcher.zip` und laedt es als Artifact hoch.

Die ZIP-Datei liegt nicht direkt im Repository. Du findest sie in GitHub unter `Actions` -> letzter erfolgreicher `Test`-Lauf -> `Artifacts` -> `AudioSwitcher`. Dort laedst du ein GitHub-Artifact herunter, in dem die portable `AudioSwitcher.zip` enthalten ist.

Fuer sichtbare Downloads unter `Releases` gibt es zusaetzlich den Workflow `.github/workflows/release.yml`.

- Bei jedem Push auf `main` wird ein `latest`-Pre-Release mit aktueller ZIP aktualisiert.
- Optional kannst du weiterhin ein versionsgebundenes Release ueber Tags wie `v1.0.0` erzeugen.

```powershell
git tag v1.0.0
git push origin v1.0.0
```

## Troubleshooting

### Hotkey belegt

Wenn beim Start die Meldung erscheint, dass ein Hotkey bereits belegt ist, nutzt Windows oder ein anderes Programm diese Tastenkombination schon. Waehle in `config.json` andere Werte fuer `OutputHotkey` oder `InputHotkey`, zum Beispiel `Ctrl+Alt+F8` und `Ctrl+Alt+F9`.

### PowerShell blockiert Start

Starte am einfachsten `Start-AudioSwitcher.bat`, weil die Datei PowerShell bereits mit `ExecutionPolicy Bypass` aufruft. Wenn Windows heruntergeladene Dateien blockiert, oeffne PowerShell im entpackten Ordner und fuehre aus:

```powershell
Get-ChildItem -File | Unblock-File
```

### Mikrofon erscheint nicht

Es werden nur aktive Aufnahmegeraete beruecksichtigt. Pruefe in Windows unter `Einstellungen` -> `System` -> `Sound` -> `Eingabe`, ob das Mikrofon aktiviert und verbunden ist. Mit `-ListDevices` kannst du sehen, welche Mikrofone das Tool aktuell findet; pruefe bei Bedarf auch `ExcludedInputDeviceNamePatterns` in `config.json`.

### ZIP in GitHub Actions finden

Die ZIP liegt nicht direkt im Repository. Oeffne in GitHub `Actions`, waehle den letzten erfolgreichen `Test`-Lauf und lade unten bei `Artifacts` den Eintrag `AudioSwitcher` herunter. Darin liegt die portable `AudioSwitcher.zip`.

Alternativ findest du unter `Releases` immer einen sichtbaren `latest`-Eintrag mit ZIP-Anhang.

### Autostart pruefen

Der Autostart nutzt eine Verknuepfung im Windows-Startup-Ordner. Mit `Install-Autostart.ps1` wird sie angelegt, mit `Uninstall-Autostart.ps1` entfernt. Zum Kontrollieren kannst du `shell:startup` in `Win+R` eingeben und pruefen, ob dort `Audio Switcher.lnk` liegt.

Fuer eine saubere portable Installation sollte der komplette Ordner dauerhaft an einem stabilen Ort liegen, zum Beispiel unter `%LocalAppData%\Programs\AudioSwitcher`. Vermeide `Downloads`, temporaere ZIP-Ordner oder wechselnde OneDrive-Arbeitsverzeichnisse, wenn der Autostart dauerhaft funktionieren soll.

## Beenden

Rechtsklick auf das Tray-Symbol und `Beenden` waehlen.

Im Tray-Menue stehen ausserdem `Ausgabe wechseln`, `Mikrofon wechseln`, `Mikrofon stummschalten`, die direkten Geraetelisten (`Ausgabegeraet waehlen` / `Mikrofon waehlen`) sowie `Konfiguration oeffnen` und `Konfiguration neu laden` bereit. Ein Linksklick auf das Tray-Symbol wechselt direkt die Audioausgabe.

## Wie es funktioniert

Das Skript verwendet lokale Windows-CoreAudio-Schnittstellen:

1. aktive Wiedergabe- oder Aufnahmegeraete abrufen und alphabetisch sortieren
2. aktuelles Standardgeraet erkennen
3. naechstes Geraet in der gefilterten Liste bestimmen (oder direkt im Tray ausgewaehltes Geraet uebernehmen)
4. neues Standardgeraet fuer alle relevanten Audio-Rollen setzen und optional entstummen
5. am Listenende wieder beim ersten Geraet anfangen

Windows stellt fuer das Setzen des Standard-Audiogeraets keine offizielle PowerShell-Cmdlet-Schnittstelle bereit. Deshalb nutzt das Skript die vorhandene Windows-COM/CoreAudio-API direkt aus PowerShell heraus. Das funktioniert vollstaendig unter normalen Benutzerrechten (ohne Administratorrechte).

Hinweis fuer Entwickler: Das Umschalten nutzt `IPolicyConfig`, eine undokumentierte Windows-COM-Schnittstelle. Sie funktioniert unter Windows 10 und 11 stabil, kann aber bei zukuenftigen Windows-Versionen ein Breaking-Point sein.

## Tests

Die GitHub-Actions-Pipeline laeuft auf `windows-latest` und fuehrt einen Smoke-Test aus (sowohl in `test.yml` als auch vor jedem Release in `release.yml`):

- PowerShell-Syntax aller Skripte wird geparst
- `config.json`, Autostart-Skripte, Workflows und Dokumentation werden statisch geprueft
- Hotkey-Parsing (inkl. Ziffern und Alias-Kollisionen) und Tooltip-Kuerzung werden getestet
- der native C#-Code wird kompiliert und die Geraete-Enumeration geprueft
- portable Installation, Update, Config-Erhalt, Same-Path-Schutz und Deinstallation werden getestet
- danach wird ein portables ZIP-Artefakt gebaut (inkl. `VERSION.txt` und `CHANGELOG.md`)

Der Test startet das Hintergrundprogramm nicht dauerhaft und aendert kein Audiogeraet auf dem Runner.

Lokal kannst du denselben Test-Runner wie in CI starten:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Test-AudioSwitcher.ps1
```

Der Runner startet eine Pester-Suite aus `Tests/AudioSwitcher.Tests.ps1`.

## Dateien

| Datei | Zweck |
| --- | --- |
| `AudioSwitcher.ps1` | Hauptskript mit Hotkey-Listener, Tray-Menue, Live-Reload und Overlay |
| `AudioSwitcher.Native.cs` | Native Windows-Hotkey-, DWM- und CoreAudio-Typen |
| `Start-AudioSwitcher.bat` | Versteckter Doppelklick-Starter fuer Windows (STA, ohne Konsolenfenster) |
| `Install-Portable.ps1` | Kopiert das Tool in einen stabilen Zielordner fuer den Dauerbetrieb |
| `Uninstall-Portable.ps1` | Entfernt die portable Installation und bereinigt den zugehoerigen Autostart |
| `config.json` | Standard-Konfiguration fuer Hotkeys, Anzeige, Rollen und Ausschluesse |
| `Install-Autostart.ps1` | Erstellt eine Windows-Autostart-Verknuepfung |
| `Uninstall-Autostart.ps1` | Entfernt die Windows-Autostart-Verknuepfung |
| `Assets/AudioSwitcher.ico` | Festes Icon fuer Tray und Autostart-Verknuepfung |
| `README.md` | Deutsche Dokumentation mit Quickguide |
| `README.en.md` | Englische Dokumentation |
| `DOKUMENTATION.md` | Ausfuehrliche technische und Betriebs-Dokumentation |
| `CHANGELOG.md` | Aenderungshistorie pro Version |
| `VERSION.txt` | Versionshinweis fuer das portable ZIP |
| `Tests/Test-AudioSwitcher.ps1` | CI-kompatibler Test-Runner (startet Pester) |
| `Tests/AudioSwitcher.Tests.ps1` | Pester-Suite mit Smoke- und Lifecycle-Tests |
| `.github/workflows/test.yml` | Testet das Tool und baut ein portables ZIP |
| `.github/workflows/release.yml` | Testet, baut und veroeffentlicht ein Release-ZIP |

## Hinweise

Nur aktive Ausgabe- und Eingabegeraete werden beruecksichtigt. Deaktivierte, getrennte oder jeweils unpassende Geraete werden nicht in die Rotation aufgenommen.
