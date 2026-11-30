param(
    [string]$Hotkey,
    [string]$OutputHotkey,
    [string]$InputHotkey,
    [string]$MuteInputHotkey,
    [switch]$ListDevices,
    [switch]$NoTray
)

$ErrorActionPreference = "Stop"

if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
    throw "AudioSwitcher muss im STA-Modus (Single-Threaded Apartment) gestartet werden. Starten Sie PowerShell ohne -MTA, oder verwenden Sie: powershell.exe -STA -File AudioSwitcher.ps1"
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

try {
    [System.Windows.Forms.Application]::SetHighDpiMode([System.Windows.Forms.HighDpiMode]::PerMonitorV2) | Out-Null
}
catch {
}

function Resolve-WindowsFormsReferences {
    $references = [System.Collections.Generic.List[string]]::new()
    $references.Add("System.Windows.Forms.dll")

    try {
        $primitives = [System.Reflection.Assembly]::Load("System.Windows.Forms.Primitives")
        if ($primitives.Location) {
            $references.Add($primitives.Location)
        }
    }
    catch {
    }

    # System.Management.Automation wird fuer WildcardPattern benoetigt.
    # Location kann je nach Host leer sein, daher Fallback auf den Assembly-Namen.
    $smaLocation = [System.Management.Automation.WildcardPattern].Assembly.Location
    if ($smaLocation) {
        $references.Add($smaLocation)
    }
    else {
        $references.Add("System.Management.Automation.dll")
    }

    $references | Select-Object -Unique | ForEach-Object { [string]$_ }
}

$nativeTypePath = Join-Path $PSScriptRoot "AudioSwitcher.Native.cs"
if (-not (Test-Path -LiteralPath $nativeTypePath)) {
    throw "AudioSwitcher.Native.cs wurde nicht gefunden: $nativeTypePath"
}

Add-Type -ReferencedAssemblies (Resolve-WindowsFormsReferences) -Path $nativeTypePath

function Get-AudioSwitcherConfig {
    $defaults = [pscustomobject]@{
        OutputHotkey = "Ctrl+Alt+A"
        InputHotkey = "Ctrl+Alt+M"
        MuteInputHotkey = ""
        ShowTray = $true
        ShowBalloonTip = $false
        UnmuteOnSwitch = $true
        SwitchCommunicationsRole = $true
        NotificationDurationMs = 1800
        NotificationPosition = "BottomRight"
        ExcludedOutputDeviceNamePatterns = @()
        ExcludedInputDeviceNamePatterns = @()
        # Legacy setting kept so older config.json files still work.
        ExcludedDeviceNamePatterns = @()
    }

    $configPath = Join-Path $PSScriptRoot "config.json"
    if (-not (Test-Path -LiteralPath $configPath)) {
        return $defaults
    }

    try {
        $fileConfig = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    }
    catch {
        throw "config.json konnte nicht gelesen werden: $($_.Exception.Message)"
    }

    foreach ($property in $defaults.PSObject.Properties.Name) {
        if ($null -ne $fileConfig.$property) {
            $defaults.$property = $fileConfig.$property
        }
    }

    if ($null -eq $fileConfig.OutputHotkey -and $null -ne $fileConfig.Hotkey) {
        $defaults.OutputHotkey = $fileConfig.Hotkey
    }

    if (($null -eq $fileConfig.ExcludedOutputDeviceNamePatterns) -and ($null -ne $fileConfig.ExcludedDeviceNamePatterns)) {
        $defaults.ExcludedOutputDeviceNamePatterns = $fileConfig.ExcludedDeviceNamePatterns
    }

    $defaults
}

function ConvertTo-HotkeyParts {
    param([string]$HotkeyText)

    $parts = $HotkeyText -split "\+" | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    if ($parts.Count -lt 1) {
        throw "Hotkey ist leer. Beispiel: Ctrl+Alt+A"
    }

    $modifiers = [uint32]0
    $keyName = $null

    foreach ($part in $parts) {
        switch -Regex ($part) {
            # 0x0002 is the Win32 MOD_CONTROL flag used by RegisterHotKey.
            "^(Ctrl|Control|Strg)$" { $modifiers = $modifiers -bor 0x0002; continue }
            # 0x0001 is MOD_ALT.
            "^(Alt)$" { $modifiers = $modifiers -bor 0x0001; continue }
            # 0x0004 is MOD_SHIFT.
            "^(Shift|Umschalt)$" { $modifiers = $modifiers -bor 0x0004; continue }
            # 0x0008 is MOD_WIN, the Windows logo key.
            "^(Win|Windows|Meta)$" { $modifiers = $modifiers -bor 0x0008; continue }
            default {
                if ($keyName) {
                    throw "Bitte genau eine normale Taste im Hotkey verwenden. Beispiel: Ctrl+Alt+A"
                }
                if ($part -match '^[0-9]$') {
                    $keyName = "D$part"
                }
                else {
                    $keyName = $part
                }
            }
        }
    }

    if (-not $keyName) {
        throw "Bitte eine normale Taste im Hotkey angeben. Beispiel: Ctrl+Alt+A"
    }

    try {
        $key = [System.Windows.Forms.Keys]::$keyName
    }
    catch {
        throw "Taste '$keyName' wurde nicht erkannt. Beispiele: A, F8, MediaNextTrack"
    }

    if ([int]$key -eq 0) {
        throw "Taste '$keyName' wurde nicht erkannt. Beispiele: A, F8, MediaNextTrack"
    }

    [pscustomobject]@{
        Modifiers = $modifiers
        Key = [uint32][int]$key
    }
}

function Assert-AudioSwitcherConfig {
    $validPositions = @("BottomRight", "BottomLeft", "TopRight", "TopLeft")
    if ($validPositions -notcontains $script:config.NotificationPosition) {
        throw "NotificationPosition '$($script:config.NotificationPosition)' ist ungueltig. Erlaubt sind: $($validPositions -join ', ')."
    }

    if ([int]$script:config.NotificationDurationMs -lt 500) {
        throw "NotificationDurationMs muss mindestens 500 sein."
    }

    if ([string]::IsNullOrWhiteSpace($script:config.OutputHotkey)) {
        throw "OutputHotkey darf nicht leer sein."
    }

    if ([string]::IsNullOrWhiteSpace($script:config.InputHotkey)) {
        throw "InputHotkey darf nicht leer sein."
    }

    $outputParts = ConvertTo-HotkeyParts -HotkeyText $script:config.OutputHotkey
    $inputParts = ConvertTo-HotkeyParts -HotkeyText $script:config.InputHotkey

    if (($outputParts.Modifiers -eq $inputParts.Modifiers) -and ($outputParts.Key -eq $inputParts.Key)) {
        throw "OutputHotkey und InputHotkey duerfen nicht identisch sein. Bitte waehlen Sie zwei unterschiedliche Kombinationen."
    }

    if (-not [string]::IsNullOrWhiteSpace($script:config.MuteInputHotkey)) {
        $muteParts = ConvertTo-HotkeyParts -HotkeyText $script:config.MuteInputHotkey
        if ((($muteParts.Modifiers -eq $outputParts.Modifiers) -and ($muteParts.Key -eq $outputParts.Key)) -or
            (($muteParts.Modifiers -eq $inputParts.Modifiers) -and ($muteParts.Key -eq $inputParts.Key))) {
            throw "MuteInputHotkey darf nicht mit OutputHotkey oder InputHotkey identisch sein. Bitte waehlen Sie eine andere Kombination."
        }
    }
}

function Format-TrayTooltipText {
    param(
        [string]$Text,
        [int]$MaxLength = 63
    )

    if ([string]::IsNullOrEmpty($Text) -or $Text.Length -le $MaxLength) {
        return $Text
    }

    if ($MaxLength -le 3) {
        return $Text.Substring(0, $MaxLength)
    }

    return $Text.Substring(0, $MaxLength - 3) + "..."
}

function Write-AudioSwitcherDeviceList {
    $outputs = @([PortableAudioSwitcher.AudioSwitcher]::ListOutputDevices())
    $inputs = @([PortableAudioSwitcher.AudioSwitcher]::ListInputDevices())

    Write-Host "Ausgaben:"
    if ($outputs.Count -eq 0) {
        Write-Host "- keine aktiven Ausgabegeraete gefunden"
    }
    else {
        foreach ($device in $outputs) {
            Write-Host "- $device"
        }
    }

    Write-Host ""
    Write-Host "Mikrofone:"
    if ($inputs.Count -eq 0) {
        Write-Host "- keine aktiven Mikrofone gefunden"
    }
    else {
        foreach ($device in $inputs) {
            Write-Host "- $device"
        }
    }
}

function Get-AudioSwitcherIconPath {
    $iconPath = Join-Path $PSScriptRoot "Assets\AudioSwitcher.ico"
    if (Test-Path -LiteralPath $iconPath) {
        return $iconPath
    }

    $null
}

function New-AudioSwitcherTrayIcon {
    $iconPath = Get-AudioSwitcherIconPath
    if ($iconPath) {
        return [System.Drawing.Icon]::new($iconPath)
    }

    $bitmap = $null
    $graphics = $null
    $backgroundBrush = $null
    $speakerBrush = $null
    $outerRingPen = $null
    $waveInnerPen = $null
    $waveOuterPen = $null
    $tempIcon = $null
    $iconHandle = [IntPtr]::Zero

    try {
        $bitmap = [System.Drawing.Bitmap]::new(32, 32, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $graphics.Clear([System.Drawing.Color]::Transparent)

        $backgroundBrush = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
            [System.Drawing.Rectangle]::new(2, 2, 28, 28),
            [System.Drawing.Color]::FromArgb(255, 20, 111, 140),
            [System.Drawing.Color]::FromArgb(255, 36, 185, 173),
            45.0)
        $graphics.FillEllipse($backgroundBrush, 2, 2, 28, 28)

        $outerRingPen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(220, 236, 246, 248), 1.4)
        $graphics.DrawEllipse($outerRingPen, 2, 2, 27, 27)

        $speakerBrush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(248, 250, 252))
        $graphics.FillRectangle($speakerBrush, 8, 12, 4, 8)
        $graphics.FillPolygon($speakerBrush, @(
                [System.Drawing.Point]::new(11, 12),
                [System.Drawing.Point]::new(18, 8),
                [System.Drawing.Point]::new(18, 24),
                [System.Drawing.Point]::new(11, 20)
            ))

        $waveInnerPen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(255, 255, 205, 96), 2.2)
        $waveInnerPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $waveInnerPen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
        $graphics.DrawArc($waveInnerPen, 14, 11, 6, 10, -45, 90)

        $waveOuterPen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(255, 255, 171, 66), 2.2)
        $waveOuterPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $waveOuterPen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
        $graphics.DrawArc($waveOuterPen, 14, 8, 10, 16, -50, 100)

        $iconHandle = $bitmap.GetHicon()
        $tempIcon = [System.Drawing.Icon]::FromHandle($iconHandle)
        return $tempIcon.Clone()
    }
    finally {
        if ($tempIcon) {
            $tempIcon.Dispose()
        }
        if ($iconHandle -ne [IntPtr]::Zero) {
            [PortableAudioSwitcher.NativeMethods]::DestroyIcon($iconHandle) | Out-Null
        }
        if ($waveOuterPen) {
            $waveOuterPen.Dispose()
        }
        if ($waveInnerPen) {
            $waveInnerPen.Dispose()
        }
        if ($outerRingPen) {
            $outerRingPen.Dispose()
        }
        if ($speakerBrush) {
            $speakerBrush.Dispose()
        }
        if ($backgroundBrush) {
            $backgroundBrush.Dispose()
        }
        if ($graphics) {
            $graphics.Dispose()
        }
        if ($bitmap) {
            $bitmap.Dispose()
        }
    }
}

function Show-SwitchNotification {
    param([string]$Message)

    if ($script:notificationTimer) {
        $script:notificationTimer.Stop()
        $script:notificationTimer.Dispose()
        $script:notificationTimer = $null
    }

    if ($script:notificationForm) {
        $script:notificationForm.Close()
        $script:notificationForm.Dispose()
        $script:notificationForm = $null
    }

    if (-not $script:notificationTitleFont) {
        $script:notificationTitleFont = [System.Drawing.Font]::new("Segoe UI", 9, [System.Drawing.FontStyle]::Regular)
    }
    if (-not $script:notificationMessageFont) {
        $script:notificationMessageFont = [System.Drawing.Font]::new("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
    }

    $form = [PortableAudioSwitcher.NotificationForm]::new()
    $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
    $form.ShowInTaskbar = $false
    $form.TopMost = $true
    $form.BackColor = [System.Drawing.Color]::FromArgb(32, 36, 42)
    $form.Opacity = 0.95

    $title = "Aktuelle Audioausgabe"
    $displayMessage = $Message
    if ($Message -match '^Mikrofon:\s*(.+)$') {
        $title = "Aktuelles Mikrofon"
        $displayMessage = $Matches[1]
    }
    elseif ($Message -match '^Audioausgabe:\s*(.+)$') {
        $displayMessage = $Matches[1]
    }
    elseif ($Message -match '^Mikrofon-Status:\s*(.+)$') {
        $title = "Mikrofon-Status"
        $displayMessage = $Matches[1]
    }
    elseif ($Message -match '^Mikrofon-Stummschaltung fehlgeschlagen:\s*(.+)$') {
        $title = "Mikrofon-Stummschaltung fehlgeschlagen"
        $displayMessage = $Matches[1]
    }
    elseif ($Message -match '^Konfiguration:\s*(.+)$') {
        $title = "Konfiguration"
        $displayMessage = $Matches[1]
    }
    elseif ($Message -match '^Mikrofon-Wechsel fehlgeschlagen:\s*(.+)$') {
        $title = "Mikrofon-Wechsel fehlgeschlagen"
        $displayMessage = $Matches[1]
    }
    elseif ($Message -match '^Audioausgabe-Wechsel fehlgeschlagen:\s*(.+)$') {
        $title = "Audioausgabe-Wechsel fehlgeschlagen"
        $displayMessage = $Matches[1]
    }

    $titleLabel = [System.Windows.Forms.Label]::new()
    $titleLabel.Text = $title
    $titleLabel.ForeColor = [System.Drawing.Color]::FromArgb(180, 190, 205)
    $titleLabel.Font = $script:notificationTitleFont
    # AutoSize muss deaktiviert sein, damit wir eine feste Breite vergeben koennen.
    # Nur mit fester Breite koennen lange Texte sauber abgeschnitten/ellipsiert dargestellt werden.
    $titleLabel.AutoSize = $false

    $messageLabel = [System.Windows.Forms.Label]::new()
    $messageLabel.Text = $displayMessage
    $messageLabel.ForeColor = [System.Drawing.Color]::White
    $messageLabel.Font = $script:notificationMessageFont
    # AutoSize muss ebenfalls deaktiviert sein, damit die explizit gesetzte Breite wirksam ist.
    $messageLabel.AutoSize = $false
    # AutoEllipsis greift nur dann sichtbar, wenn das Label eine feste (begrenzte) Breite hat.
    $messageLabel.AutoEllipsis = $true

    # Die Formgroesse wird dynamisch berechnet.
    # SetHighDpiMode(PerMonitorV2) ist bereits vor dem Erstellen der Form aktiv,
    # damit die Pixelmasse auf skalierten Displays korrekt bleiben.

    # Diese Abstaende definieren den Innenabstand und den vertikalen Aufbau der Notification.
    $sideMargin = 18
    $topMargin = 12
    $labelGap = 4
    $bottomMargin = 12

    # Wir messen die benoetigte Textgroesse fuer beide Labels anhand ihrer Schriftarten.
    # Diese Werte sind die Grundlage fuer eine dynamische Groesse der Notification.
    $titleSize = [System.Windows.Forms.TextRenderer]::MeasureText($title, $titleLabel.Font)
    $messageSize = [System.Windows.Forms.TextRenderer]::MeasureText($displayMessage, $messageLabel.Font)

    # Die Breite orientiert sich am laengeren Text (Titel oder Nachricht)
    # plus horizontalem Innenabstand auf beiden Seiten.
    $formWidth = [Math]::Max($titleSize.Width, $messageSize.Width) + $sideMargin * 2 + 4

    # Mindestbreite verhindert ein zu schmales, unruhiges Layout bei kurzen Texten.
    $formWidth = [Math]::Max($formWidth, 280)

    # Obergrenze: Die Form darf maximal 600 Pixel breit werden.
    $formWidth = [Math]::Min($formWidth, 600)

    # Innenbreite der Labels: gesamte Formbreite minus Seitenabstand links und rechts.
    # Diese exakte Breite wird gleich per Size-Objekt auf beide Labels gesetzt.
    $labelWidth = $formWidth - ($sideMargin * 2)

    # Vertikale Position des zweiten Labels direkt unter dem Titel mit definiertem Abstand.
    $messageLabelTop = $topMargin + $titleSize.Height + $labelGap

    # Beide Labels erhalten eine feste Groesse (Breite = labelWidth),
    # damit AutoEllipsis bei langen Texten zuverlässig greift.
    $titleLabel.Size = [System.Drawing.Size]::new($labelWidth, $titleSize.Height)
    $messageLabel.Size = [System.Drawing.Size]::new($labelWidth, $messageSize.Height)

    # Die Formhoehe ergibt sich aus oberem Rand + beide Labelhoehen + Zwischenabstand + unterem Rand.
    $formHeight = $messageLabelTop + $messageSize.Height + $bottomMargin

    # Positionierung der Labels innerhalb der Form anhand der zuvor berechneten Abstaende.
    $titleLabel.Location = [System.Drawing.Point]::new($sideMargin, $topMargin)
    $messageLabel.Location = [System.Drawing.Point]::new($sideMargin, $messageLabelTop)

    # ClientSize setzt exakt die nutzbare Innenflaeche der Notification.
    $form.ClientSize = [System.Drawing.Size]::new($formWidth, $formHeight)

    $form.Controls.Add($titleLabel)
    $form.Controls.Add($messageLabel)

    $workingArea = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $marginX = 24
    $marginY = 32
    switch ($script:config.NotificationPosition) {
        "BottomLeft" {
            $form.Location = [System.Drawing.Point]::new($workingArea.Left + $marginX, $workingArea.Bottom - $form.Height - $marginY)
        }
        "TopLeft" {
            $form.Location = [System.Drawing.Point]::new($workingArea.Left + $marginX, $workingArea.Top + $marginY)
        }
        "TopRight" {
            $form.Location = [System.Drawing.Point]::new($workingArea.Right - $form.Width - $marginX, $workingArea.Top + $marginY)
        }
        default {
            $form.Location = [System.Drawing.Point]::new($workingArea.Right - $form.Width - $marginX, $workingArea.Bottom - $form.Height - $marginY)
        }
    }

    $timer = [System.Windows.Forms.Timer]::new()
    $timer.Interval = [Math]::Max(500, [int]$script:config.NotificationDurationMs)
    $timer.add_Tick({
        if ($script:notificationTimer) {
            $script:notificationTimer.Stop()
            $script:notificationTimer.Dispose()
            $script:notificationTimer = $null
        }

        if ($script:notificationForm) {
            $script:notificationForm.Close()
            $script:notificationForm.Dispose()
            $script:notificationForm = $null
        }
    })

    $script:notificationForm = $form
    $script:notificationTimer = $timer

    $form.Show()
    $timer.Start()
}

function Publish-SwitchMessage {
    param([string]$Message)

    Write-Host $Message
    Show-SwitchNotification -Message $Message
    if ($script:tray -and $script:config.ShowBalloonTip) {
        $script:tray.BalloonTipTitle = "Audio Switcher"
        $script:tray.BalloonTipText = $Message
        $script:tray.ShowBalloonTip(1200)
    }
}

function Invoke-AudioSwitcherSwitch {
    param([PortableAudioSwitcher.AudioDeviceKind]$DeviceKind)

    try {
        if ($DeviceKind -eq [PortableAudioSwitcher.AudioDeviceKind]::InputMuteToggle) {
            Publish-SwitchMessage -Message ([PortableAudioSwitcher.AudioSwitcher]::ToggleInputMute())
        }
        elseif ($DeviceKind -eq [PortableAudioSwitcher.AudioDeviceKind]::Input) {
            Publish-SwitchMessage -Message ([PortableAudioSwitcher.AudioSwitcher]::SwitchInputToNext([PortableAudioSwitcher.AudioSwitcherSettings]::ExcludedInputDeviceNamePatterns))
        }
        else {
            Publish-SwitchMessage -Message ([PortableAudioSwitcher.AudioSwitcher]::SwitchOutputToNext([PortableAudioSwitcher.AudioSwitcherSettings]::ExcludedOutputDeviceNamePatterns))
        }
    }
    catch {
        $prefix = if ($DeviceKind -eq [PortableAudioSwitcher.AudioDeviceKind]::InputMuteToggle) {
            "Mikrofon-Stummschaltung fehlgeschlagen: "
        }
        elseif ($DeviceKind -eq [PortableAudioSwitcher.AudioDeviceKind]::Input) {
            "Mikrofon-Wechsel fehlgeschlagen: "
        }
        else {
            "Audioausgabe-Wechsel fehlgeschlagen: "
        }
        Publish-SwitchMessage -Message ($prefix + $_.Exception.Message)
    }
}

function Invoke-AudioSwitcherSelectDevice {
    param(
        [PortableAudioSwitcher.AudioDeviceKind]$DeviceKind,
        [string]$DeviceId
    )

    try {
        if ($DeviceKind -eq [PortableAudioSwitcher.AudioDeviceKind]::Input) {
            Publish-SwitchMessage -Message ([PortableAudioSwitcher.AudioSwitcher]::SelectInputDevice($DeviceId))
        }
        else {
            Publish-SwitchMessage -Message ([PortableAudioSwitcher.AudioSwitcher]::SelectOutputDevice($DeviceId))
        }
    }
    catch {
        $prefix = if ($DeviceKind -eq [PortableAudioSwitcher.AudioDeviceKind]::Input) { "Mikrofon-Wechsel fehlgeschlagen: " } else { "Audioausgabe-Wechsel fehlgeschlagen: " }
        Publish-SwitchMessage -Message ($prefix + $_.Exception.Message)
    }
}

function New-AudioSwitcherHotkeyWindow {
    param(
        [string]$Label,
        [string]$HotkeyText,
        [int]$Id,
        [PortableAudioSwitcher.AudioDeviceKind]$DeviceKind
    )

    $hotkeyParts = ConvertTo-HotkeyParts -HotkeyText $HotkeyText
    try {
        [PortableAudioSwitcher.HotkeyWindow]::new($Id, $hotkeyParts.Modifiers, $hotkeyParts.Key, $DeviceKind)
    }
    catch [System.Management.Automation.MethodInvocationException] {
        if ($_.Exception.InnerException -and $_.Exception.InnerException.Message -like "Hotkey konnte nicht registriert werden*") {
            throw "Der $Label-Hotkey $HotkeyText ist bereits belegt. Bitte waehlen Sie eine andere Kombination."
        }

        throw
    }
    catch [System.InvalidOperationException] {
        if ($_.Exception.Message -like "Hotkey konnte nicht registriert werden*") {
            throw "Der $Label-Hotkey $HotkeyText ist bereits belegt. Bitte waehlen Sie eine andere Kombination."
        }

        throw
    }
}

function Apply-AudioSwitcherNativeSettings {
    $excludedOutputPatterns = @($script:config.ExcludedOutputDeviceNamePatterns)
    if ($excludedOutputPatterns.Count -eq 0 -and $script:config.ExcludedDeviceNamePatterns) {
        $excludedOutputPatterns = @($script:config.ExcludedDeviceNamePatterns)
    }

    [PortableAudioSwitcher.AudioSwitcherSettings]::ExcludedOutputDeviceNamePatterns = $excludedOutputPatterns
    [PortableAudioSwitcher.AudioSwitcherSettings]::ExcludedInputDeviceNamePatterns = @($script:config.ExcludedInputDeviceNamePatterns)
    [PortableAudioSwitcher.AudioSwitcherSettings]::UnmuteOnSwitch = [bool]$script:config.UnmuteOnSwitch
    [PortableAudioSwitcher.AudioSwitcherSettings]::SwitchCommunicationsRole = [bool]$script:config.SwitchCommunicationsRole
}

function Update-TrayMenuLabels {
    $outKey = $script:config.OutputHotkey
    $inKey = $script:config.InputHotkey
    $muteKey = $script:config.MuteInputHotkey

    if ($script:tray) {
        $tooltipSummary = if ([string]::IsNullOrWhiteSpace($muteKey)) {
            "Audio Switcher ($outKey / $inKey)"
        }
        else {
            "Audio Switcher ($outKey / $inKey / $muteKey)"
        }
        $script:tray.Text = Format-TrayTooltipText -Text $tooltipSummary
    }

    if ($script:menuHotkeys) {
        $script:menuHotkeys.Text = if ([string]::IsNullOrWhiteSpace($muteKey)) {
            "$outKey  |  $inKey"
        }
        else {
            "$outKey  |  $inKey  |  $muteKey"
        }
    }

    if ($script:switchOutputItem) {
        $script:switchOutputItem.Text = "Ausgabe wechseln    $outKey"
    }

    if ($script:switchInputItem) {
        $script:switchInputItem.Text = "Mikrofon wechseln    $inKey"
    }

    if ($script:muteInputItem) {
        $script:muteInputItem.Text = if ([string]::IsNullOrWhiteSpace($muteKey)) {
            "Mikrofon stummschalten"
        }
        else {
            "Mikrofon stummschalten    $muteKey"
        }
    }
}

function Update-TrayDeviceSubMenu {
    param(
        [System.Windows.Forms.ToolStripMenuItem]$ParentItem,
        [PortableAudioSwitcher.AudioDeviceKind]$DeviceKind
    )

    foreach ($existingItem in @($ParentItem.DropDownItems)) {
        $ParentItem.DropDownItems.Remove($existingItem)
        $existingItem.Dispose()
    }

    $bgColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
    $fgColor = [System.Drawing.Color]::FromArgb(238, 244, 247)
    $mutedColor = [System.Drawing.Color]::FromArgb(162, 186, 198)

    try {
        $devices = if ($DeviceKind -eq [PortableAudioSwitcher.AudioDeviceKind]::Input) {
            @([PortableAudioSwitcher.AudioSwitcher]::GetInputDevices([PortableAudioSwitcher.AudioSwitcherSettings]::ExcludedInputDeviceNamePatterns))
        }
        else {
            @([PortableAudioSwitcher.AudioSwitcher]::GetOutputDevices([PortableAudioSwitcher.AudioSwitcherSettings]::ExcludedOutputDeviceNamePatterns))
        }
    }
    catch {
        $errorItem = [System.Windows.Forms.ToolStripMenuItem]::new("Geraete konnten nicht geladen werden")
        $errorItem.Enabled = $false
        $errorItem.BackColor = $bgColor
        $errorItem.ForeColor = $mutedColor
        [void]$ParentItem.DropDownItems.Add($errorItem)
        return
    }

    if ($devices.Count -eq 0) {
        $emptyItem = [System.Windows.Forms.ToolStripMenuItem]::new("Keine aktiven Geraete gefunden")
        $emptyItem.Enabled = $false
        $emptyItem.BackColor = $bgColor
        $emptyItem.ForeColor = $mutedColor
        [void]$ParentItem.DropDownItems.Add($emptyItem)
        return
    }

    foreach ($device in $devices) {
        $item = [System.Windows.Forms.ToolStripMenuItem]::new($device.Name)
        $item.Checked = [bool]$device.IsDefault
        $item.BackColor = $bgColor
        $item.ForeColor = $fgColor
        $item.Padding = [System.Windows.Forms.Padding]::new(8, 4, 14, 4)
        $item.Tag = [pscustomobject]@{
            DeviceId = $device.Id
            DeviceKind = $DeviceKind
        }
        $item.add_Click({
            param($sender, $eventArgs)
            if ($sender -and $sender.Tag) {
                Invoke-AudioSwitcherSelectDevice -DeviceKind $sender.Tag.DeviceKind -DeviceId $sender.Tag.DeviceId
            }
        })
        [void]$ParentItem.DropDownItems.Add($item)
    }
}

function Invoke-AudioSwitcherReloadConfig {
    $previousConfig = $script:config
    $hotkeysCleared = $false
    try {
        $newConfig = Get-AudioSwitcherConfig
        if ($script:cliOutputHotkey) {
            $newConfig.OutputHotkey = $script:cliOutputHotkey
        }
        if ($script:cliInputHotkey) {
            $newConfig.InputHotkey = $script:cliInputHotkey
        }
        if ($script:cliMuteInputHotkey) {
            $newConfig.MuteInputHotkey = $script:cliMuteInputHotkey
        }
        if ($NoTray) {
            $newConfig.ShowTray = $false
        }

        $script:config = $newConfig
        Assert-AudioSwitcherConfig

        if ($script:outputWindow) {
            $script:outputWindow.Dispose()
            $script:outputWindow = $null
        }
        if ($script:inputWindow) {
            $script:inputWindow.Dispose()
            $script:inputWindow = $null
        }
        if ($script:muteInputWindow) {
            $script:muteInputWindow.Dispose()
            $script:muteInputWindow = $null
        }
        $hotkeysCleared = $true

        $script:outputWindow = New-AudioSwitcherHotkeyWindow -Label "Audioausgabe" -HotkeyText $script:config.OutputHotkey -Id 41011 -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::Output)
        $script:outputWindow.add_Switched($script:switchHandler)

        $script:inputWindow = New-AudioSwitcherHotkeyWindow -Label "Mikrofon" -HotkeyText $script:config.InputHotkey -Id 41012 -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::Input)
        $script:inputWindow.add_Switched($script:switchHandler)

        if (-not [string]::IsNullOrWhiteSpace($script:config.MuteInputHotkey)) {
            $script:muteInputWindow = New-AudioSwitcherHotkeyWindow -Label "Mikrofon-Mute" -HotkeyText $script:config.MuteInputHotkey -Id 41013 -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::InputMuteToggle)
            $script:muteInputWindow.add_Switched($script:switchHandler)
        }

        Apply-AudioSwitcherNativeSettings
        Update-TrayMenuLabels
        Publish-SwitchMessage -Message "Konfiguration: Neu geladen"
    }
    catch {
        $reloadError = $_.Exception.Message
        $script:config = $previousConfig
        Apply-AudioSwitcherNativeSettings

        if ($hotkeysCleared) {
            if ($script:outputWindow) {
                $script:outputWindow.Dispose()
                $script:outputWindow = $null
            }
            if ($script:inputWindow) {
                $script:inputWindow.Dispose()
                $script:inputWindow = $null
            }
            if ($script:muteInputWindow) {
                $script:muteInputWindow.Dispose()
                $script:muteInputWindow = $null
            }

            try {
                $script:outputWindow = New-AudioSwitcherHotkeyWindow -Label "Audioausgabe" -HotkeyText $script:config.OutputHotkey -Id 41011 -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::Output)
                $script:outputWindow.add_Switched($script:switchHandler)
            }
            catch {
            }

            try {
                $script:inputWindow = New-AudioSwitcherHotkeyWindow -Label "Mikrofon" -HotkeyText $script:config.InputHotkey -Id 41012 -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::Input)
                $script:inputWindow.add_Switched($script:switchHandler)
            }
            catch {
            }

            if (-not [string]::IsNullOrWhiteSpace($script:config.MuteInputHotkey)) {
                try {
                    $script:muteInputWindow = New-AudioSwitcherHotkeyWindow -Label "Mikrofon-Mute" -HotkeyText $script:config.MuteInputHotkey -Id 41013 -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::InputMuteToggle)
                    $script:muteInputWindow.add_Switched($script:switchHandler)
                }
                catch {
                }
            }
        }

        Update-TrayMenuLabels
        Publish-SwitchMessage -Message ("Konfiguration: Fehler beim Laden - " + $reloadError)
    }
}

$script:notificationForm = $null
$script:notificationTimer = $null
$script:notificationTitleFont = $null
$script:notificationMessageFont = $null
$script:outputWindow = $null
$script:inputWindow = $null
$script:muteInputWindow = $null
$script:menuHotkeys = $null
$script:switchOutputItem = $null
$script:switchInputItem = $null
$script:muteInputItem = $null

$script:config = Get-AudioSwitcherConfig
if ($Hotkey -and -not $OutputHotkey) {
    $OutputHotkey = $Hotkey
}
$script:cliOutputHotkey = $OutputHotkey
$script:cliInputHotkey = $InputHotkey
$script:cliMuteInputHotkey = $MuteInputHotkey

if ($OutputHotkey) {
    $script:config.OutputHotkey = $OutputHotkey
}
if ($InputHotkey) {
    $script:config.InputHotkey = $InputHotkey
}
if ($MuteInputHotkey) {
    $script:config.MuteInputHotkey = $MuteInputHotkey
}
if ($NoTray) {
    $script:config.ShowTray = $false
}

Assert-AudioSwitcherConfig

$OutputHotkey = $script:config.OutputHotkey
$InputHotkey = $script:config.InputHotkey
$MuteInputHotkey = $script:config.MuteInputHotkey

Apply-AudioSwitcherNativeSettings

if ($ListDevices) {
    Write-AudioSwitcherDeviceList
    return
}

$createdNewInstance = $false
$instanceMutex = [System.Threading.Mutex]::new($true, "Local\PortableAudioSwitcher_SingleInstance", [ref]$createdNewInstance)
if (-not $createdNewInstance) {
    $instanceMutex.Dispose()
    Write-Host "Audio Switcher laeuft bereits im Hintergrund."
    return
}

$tray = $null
$trayIcon = $null
$menu = $null
$menuTitleFont = $null
$menuHotkeysFont = $null
$script:tray = $null

$script:switchHandler = {
    param($source, $switchEvent)
    Publish-SwitchMessage -Message $switchEvent.Message
}

try {
    $script:outputWindow = New-AudioSwitcherHotkeyWindow -Label "Audioausgabe" -HotkeyText $OutputHotkey -Id 41011 -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::Output)
    $script:outputWindow.add_Switched($script:switchHandler)

    $script:inputWindow = New-AudioSwitcherHotkeyWindow -Label "Mikrofon" -HotkeyText $InputHotkey -Id 41012 -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::Input)
    $script:inputWindow.add_Switched($script:switchHandler)

    if (-not [string]::IsNullOrWhiteSpace($MuteInputHotkey)) {
        $script:muteInputWindow = New-AudioSwitcherHotkeyWindow -Label "Mikrofon-Mute" -HotkeyText $MuteInputHotkey -Id 41013 -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::InputMuteToggle)
        $script:muteInputWindow.add_Switched($script:switchHandler)
    }

    if ($script:config.ShowTray) {
        $tray = [System.Windows.Forms.NotifyIcon]::new()
        try {
            $trayIcon = New-AudioSwitcherTrayIcon
        }
        catch {
            $trayIcon = $null
        }

        if ($trayIcon) {
            $tray.Icon = $trayIcon
        }
        else {
            $tray.Icon = [System.Drawing.SystemIcons]::Application
        }
        $tray.Text = Format-TrayTooltipText -Text "Audio Switcher ($OutputHotkey / $InputHotkey)"
        $tray.Visible = $true
        $script:tray = $tray

        $tray.add_MouseClick({
            param($sender, $eventArgs)
            if ($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
                Invoke-AudioSwitcherSwitch -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::Output)
            }
        })

        $menu = [System.Windows.Forms.ContextMenuStrip]::new()
        $menu.ShowImageMargin = $false
        $menu.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $menu.ForeColor = [System.Drawing.Color]::FromArgb(238, 244, 247)

        $menuTitleFont = [System.Drawing.Font]::new("Segoe UI Semibold", 9.5, [System.Drawing.FontStyle]::Bold)
        $menuTitle = [System.Windows.Forms.ToolStripMenuItem]::new("Audio Switcher")
        $menuTitle.Enabled = $false
        $menuTitle.Font = $menuTitleFont
        $menuTitle.ForeColor = [System.Drawing.Color]::FromArgb(238, 244, 247)
        $menuTitle.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $menuTitle.Padding = [System.Windows.Forms.Padding]::new(14, 8, 14, 2)
        [void]$menu.Items.Add($menuTitle)

        $menuHotkeysFont = [System.Drawing.Font]::new("Segoe UI", 8.5, [System.Drawing.FontStyle]::Regular)
        $menuHotkeys = [System.Windows.Forms.ToolStripMenuItem]::new("$OutputHotkey  |  $InputHotkey")
        $menuHotkeys.Enabled = $false
        $menuHotkeys.Font = $menuHotkeysFont
        $menuHotkeys.ForeColor = [System.Drawing.Color]::FromArgb(162, 186, 198)
        $menuHotkeys.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $menuHotkeys.Padding = [System.Windows.Forms.Padding]::new(14, 0, 14, 8)
        $script:menuHotkeys = $menuHotkeys
        [void]$menu.Items.Add($menuHotkeys)
        [void]$menu.Items.Add([System.Windows.Forms.ToolStripSeparator]::new())

        $switchOutputItem = [System.Windows.Forms.ToolStripMenuItem]::new("Ausgabe wechseln    $OutputHotkey")
        $switchOutputItem.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $switchOutputItem.ForeColor = [System.Drawing.Color]::FromArgb(238, 244, 247)
        $switchOutputItem.Padding = [System.Windows.Forms.Padding]::new(14, 6, 14, 6)
        $switchOutputItem.add_Click({
            Invoke-AudioSwitcherSwitch -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::Output)
        })
        $script:switchOutputItem = $switchOutputItem
        [void]$menu.Items.Add($switchOutputItem)

        $switchInputItem = [System.Windows.Forms.ToolStripMenuItem]::new("Mikrofon wechseln    $InputHotkey")
        $switchInputItem.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $switchInputItem.ForeColor = [System.Drawing.Color]::FromArgb(238, 244, 247)
        $switchInputItem.Padding = [System.Windows.Forms.Padding]::new(14, 6, 14, 6)
        $switchInputItem.add_Click({
            Invoke-AudioSwitcherSwitch -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::Input)
        })
        $script:switchInputItem = $switchInputItem
        [void]$menu.Items.Add($switchInputItem)

        $muteInputItem = [System.Windows.Forms.ToolStripMenuItem]::new("Mikrofon stummschalten")
        $muteInputItem.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $muteInputItem.ForeColor = [System.Drawing.Color]::FromArgb(238, 244, 247)
        $muteInputItem.Padding = [System.Windows.Forms.Padding]::new(14, 6, 14, 6)
        $muteInputItem.add_Click({
            Invoke-AudioSwitcherSwitch -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::InputMuteToggle)
        })
        $script:muteInputItem = $muteInputItem
        [void]$menu.Items.Add($muteInputItem)
        [void]$menu.Items.Add([System.Windows.Forms.ToolStripSeparator]::new())

        $selectOutputMenu = [System.Windows.Forms.ToolStripMenuItem]::new("Ausgabegeraet waehlen")
        $selectOutputMenu.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $selectOutputMenu.ForeColor = [System.Drawing.Color]::FromArgb(238, 244, 247)
        $selectOutputMenu.Padding = [System.Windows.Forms.Padding]::new(14, 6, 14, 6)
        $selectOutputMenu.DropDown.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $selectOutputMenu.DropDown.ForeColor = [System.Drawing.Color]::FromArgb(238, 244, 247)
        [void]$menu.Items.Add($selectOutputMenu)

        $selectInputMenu = [System.Windows.Forms.ToolStripMenuItem]::new("Mikrofon waehlen")
        $selectInputMenu.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $selectInputMenu.ForeColor = [System.Drawing.Color]::FromArgb(238, 244, 247)
        $selectInputMenu.Padding = [System.Windows.Forms.Padding]::new(14, 6, 14, 6)
        $selectInputMenu.DropDown.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $selectInputMenu.DropDown.ForeColor = [System.Drawing.Color]::FromArgb(238, 244, 247)
        [void]$menu.Items.Add($selectInputMenu)
        [void]$menu.Items.Add([System.Windows.Forms.ToolStripSeparator]::new())

        $openConfigItem = [System.Windows.Forms.ToolStripMenuItem]::new("Konfiguration oeffnen")
        $openConfigItem.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $openConfigItem.ForeColor = [System.Drawing.Color]::FromArgb(238, 244, 247)
        $openConfigItem.Padding = [System.Windows.Forms.Padding]::new(14, 6, 14, 6)
        $openConfigItem.add_Click({
            $configFilePath = Join-Path $PSScriptRoot "config.json"
            if (Test-Path -LiteralPath $configFilePath) {
                Start-Process -FilePath $configFilePath
            }
            else {
                Publish-SwitchMessage -Message "Konfiguration: config.json nicht gefunden"
            }
        })
        [void]$menu.Items.Add($openConfigItem)

        $reloadConfigItem = [System.Windows.Forms.ToolStripMenuItem]::new("Konfiguration neu laden")
        $reloadConfigItem.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $reloadConfigItem.ForeColor = [System.Drawing.Color]::FromArgb(238, 244, 247)
        $reloadConfigItem.Padding = [System.Windows.Forms.Padding]::new(14, 6, 14, 6)
        $reloadConfigItem.add_Click({
            Invoke-AudioSwitcherReloadConfig
        })
        [void]$menu.Items.Add($reloadConfigItem)
        [void]$menu.Items.Add([System.Windows.Forms.ToolStripSeparator]::new())

        $quitItem = [System.Windows.Forms.ToolStripMenuItem]::new("Beenden")
        $quitItem.BackColor = [System.Drawing.Color]::FromArgb(18, 27, 38)
        $quitItem.ForeColor = [System.Drawing.Color]::FromArgb(255, 186, 178)
        $quitItem.Padding = [System.Windows.Forms.Padding]::new(14, 6, 14, 6)
        $quitItem.add_Click({
            [System.Windows.Forms.Application]::Exit()
        })
        [void]$menu.Items.Add($quitItem)

        $script:selectOutputMenu = $selectOutputMenu
        $script:selectInputMenu = $selectInputMenu
        $menu.add_Opening({
            Update-TrayDeviceSubMenu -ParentItem $script:selectOutputMenu -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::Output)
            Update-TrayDeviceSubMenu -ParentItem $script:selectInputMenu -DeviceKind ([PortableAudioSwitcher.AudioDeviceKind]::Input)
        })

        Update-TrayMenuLabels
        $tray.ContextMenuStrip = $menu
    }

    Write-Host "Audio Switcher laeuft. Ausgabe-Hotkey: $OutputHotkey | Mikrofon-Hotkey: $InputHotkey"
    Write-Host "Zum Beenden das Tray-Menue verwenden oder dieses Fenster schliessen."
    [System.Windows.Forms.Application]::Run()
}
finally {
    if ($tray) {
        $tray.Visible = $false
        $tray.Dispose()
        $script:tray = $null
    }
    if ($menu) {
        $menu.Dispose()
    }
    if ($menuTitleFont) {
        $menuTitleFont.Dispose()
    }
    if ($menuHotkeysFont) {
        $menuHotkeysFont.Dispose()
    }
    if ($trayIcon) {
        $trayIcon.Dispose()
    }
    if ($script:notificationTimer) {
        $script:notificationTimer.Stop()
        $script:notificationTimer.Dispose()
        $script:notificationTimer = $null
    }
    if ($script:notificationForm) {
        $script:notificationForm.Close()
        $script:notificationForm.Dispose()
        $script:notificationForm = $null
    }
    if ($script:notificationTitleFont) {
        $script:notificationTitleFont.Dispose()
        $script:notificationTitleFont = $null
    }
    if ($script:notificationMessageFont) {
        $script:notificationMessageFont.Dispose()
        $script:notificationMessageFont = $null
    }
    if ($script:outputWindow) {
        $script:outputWindow.Dispose()
        $script:outputWindow = $null
    }
    if ($script:inputWindow) {
        $script:inputWindow.Dispose()
        $script:inputWindow = $null
    }
    if ($script:muteInputWindow) {
        $script:muteInputWindow.Dispose()
        $script:muteInputWindow = $null
    }
    if ($instanceMutex) {
        try {
            $instanceMutex.ReleaseMutex()
        }
        catch {
        }
        $instanceMutex.Dispose()
    }
}
