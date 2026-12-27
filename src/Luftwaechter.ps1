# Luftwächter / Airguard – indoor air quality, ventilation advice, weather and room devices (Windows widget)
# Copyright (c) 2026 Dan Stasiak. Licensed under the MIT License (see LICENSE). SPDX-License-Identifier: MIT
# Source: https://github.com/DanStasiak/airguard-widget
param([switch]$Install, [switch]$Uninstall, [switch]$SmokeTest, [switch]$ShowVersion)

$appName = 'Luftwaechter'
$appVersion = '5.36.2'
$appDate = '27.12.2026'
$version = 'v' + $appVersion + ' · ' + $appDate
if ($ShowVersion) { Write-Output ('Luftwaechter ' + $appVersion + ' (' + $appDate + ')'); exit 0 }
$script:startedAt = Get-Date
$repoOwner = 'DanStasiak'
$repoName = 'airguard-widget'
$repoUrl = 'https://github.com/' + $repoOwner + '/' + $repoName
$copyright = '© 2026 Dan Stasiak · MIT'
$installDir = Join-Path $env:LOCALAPPDATA $appName
$stateDir = Join-Path $env:APPDATA $appName
if ($SmokeTest) { $stateDir = Join-Path $env:TEMP ('luft-smoke-' + [guid]::NewGuid().ToString('N')) }
$startupLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Luftwaechter.lnk'

# ---------- Home Assistant: Verbindung (Adresse in config.json, Token verschlüsselt per Windows-Konto) ----------
function Normalize-HaUrl([string]$u) {
    $u = ([string]$u).Trim().TrimEnd('/')
    if ($u -and $u -notmatch '^https?://') { $u = 'http://' + $u }
    return $u
}
function Get-HaTokenFile { return (Join-Path $stateDir 'ha-token.bin') }
function Save-HaToken([string]$t) {
    Add-Type -AssemblyName System.Security
    New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
    $b = [System.Security.Cryptography.ProtectedData]::Protect([System.Text.Encoding]::UTF8.GetBytes($t), $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
    [System.IO.File]::WriteAllBytes((Get-HaTokenFile), $b)
}
function Get-HaToken {
    try {
        $f = Get-HaTokenFile
        if (-not (Test-Path $f)) { return '' }
        Add-Type -AssemblyName System.Security
        $p = [System.Security.Cryptography.ProtectedData]::Unprotect([System.IO.File]::ReadAllBytes($f), $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [System.Text.Encoding]::UTF8.GetString($p)
    } catch { return '' }
}
function Invoke-Ha([string]$base, [string]$tok, [string]$method, [string]$path, [string]$body) {
    $req = [System.Net.HttpWebRequest]::Create($base + $path)
    $req.Method = $method; $req.Timeout = 15000; $req.ReadWriteTimeout = 15000
    $req.UserAgent = 'Luftwaechter/4'
    $req.Headers.Add('Authorization', 'Bearer ' + $tok)
    if ($body) {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
        $req.ContentType = 'application/json; charset=utf-8'; $req.ContentLength = $bytes.Length
        $st = $req.GetRequestStream(); $st.Write($bytes, 0, $bytes.Length); $st.Close()
    }
    $resp = $req.GetResponse()
    try {
        $sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
        $txt = $sr.ReadToEnd(); $sr.Close()
    } finally { $resp.Close() }
    return $txt
}
function Test-Ha([string]$base, [string]$tok) {
    try {
        $t = Invoke-Ha $base $tok 'GET' '/api/' ''
        if ($t -match 'API running') { return 'ok' }
        return 'net'
    } catch [System.Net.WebException] {
        try { if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401) { return 'auth' } } catch {}
        return 'net'
    } catch { return 'net' }
}
function Save-HaUrl([string]$cfgPath, [string]$u) {
    $c = $null
    try { if (Test-Path $cfgPath) { $c = Get-Content $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json } } catch {}
    if (-not $c) { $c = [pscustomobject]@{ url = ''; switchUrl = ''; defaultRoom = ''; refreshSeconds = 10 } }
    $c | Add-Member -NotePropertyName haUrl -NotePropertyValue $u -Force
    ($c | ConvertTo-Json -Depth 6) | Set-Content -Path $cfgPath -Encoding UTF8
}
function Test-HaHost([string]$base) {
    try {
        $req = [System.Net.HttpWebRequest]::Create($base + '/manifest.json')
        $req.Timeout = 3000; $req.ReadWriteTimeout = 3000; $req.UserAgent = 'Luftwaechter/4'
        $resp = $req.GetResponse()
        try { $sr = New-Object System.IO.StreamReader($resp.GetResponseStream()); $txt = $sr.ReadToEnd(); $sr.Close() } finally { $resp.Close() }
        return ($txt -match 'Home Assistant')
    } catch {
        try { if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401) { return $true } } catch {}
        return $false
    }
}
function Find-Ha {
    $found = @()
    foreach ($h in 'homeassistant.local', 'homeassistant') {
        try {
            $c = New-Object System.Net.Sockets.TcpClient
            $ar = $c.BeginConnect($h, 8123, $null, $null)
            if ($ar.AsyncWaitHandle.WaitOne(1500) -and $c.Connected) { $u = 'http://' + $h + ':8123'; if ((Test-HaHost $u) -and ($found -notcontains $u)) { $found += $u } }
            $c.Close()
        } catch {}
    }
    $nets = @()
    try {
        foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($ni.OperationalStatus -ne 'Up' -or $ni.NetworkInterfaceType -eq 'Loopback') { continue }
            foreach ($ua in $ni.GetIPProperties().UnicastAddresses) {
                if ($ua.Address.AddressFamily -eq 'InterNetwork') {
                    $o = $ua.Address.GetAddressBytes()
                    if ($o[0] -eq 169) { continue }
                    $pre = ([string]$o[0] + '.' + [string]$o[1] + '.' + [string]$o[2] + '.')
                    if ($nets -notcontains $pre) { $nets += $pre }
                }
            }
        }
    } catch {}
    foreach ($pre in $nets) {
        $cl = @(); $ars = @()
        for ($n = 1; $n -le 254; $n++) {
            $c = New-Object System.Net.Sockets.TcpClient
            $cl += $c; $ars += $c.BeginConnect(($pre + [string]$n), 8123, $null, $null)
        }
        Start-Sleep -Milliseconds 1500
        for ($n = 0; $n -lt 254; $n++) {
            try {
                if ($ars[$n].IsCompleted -and $cl[$n].Connected) {
                    $u = 'http://' + $pre + [string]($n + 1) + ':8123'
                    if ((Test-HaHost $u) -and ($found -notcontains $u)) { $found += $u }
                }
            } catch {}
            try { $cl[$n].Close() } catch {}
        }
    }
    return $found
}
function Install-AskHa([string]$cfgPath) {
    Write-Host ''
    Write-Host '=== Home Assistant verbinden / Connect to Home Assistant ==='
    Write-Host 'Adresse z. B. http://homeassistant.local:8123 - leer lassen = spaeter im Widget (Rechtsklick).'
    Write-Host 'Address e.g. http://homeassistant.local:8123 - leave empty = set up later in the widget (right-click).'
    Write-Host 'Suche Home Assistant im Netzwerk ... / Searching the network for Home Assistant ...'
    $cands = @(Find-Ha)
    $pick = ''
    if ($cands.Count -eq 1) {
        Write-Host ('Gefunden / Found: ' + $cands[0])
        $a = Read-Host 'Diese Adresse verwenden? / Use this address? [J/y = Ja/Yes, n = andere / other]'
        if ($a -notmatch '^[nN]') { $pick = $cands[0] }
    } elseif ($cands.Count -gt 1) {
        for ($k = 0; $k -lt $cands.Count; $k++) { Write-Host ('  ' + [string]($k + 1) + ') ' + $cands[$k]) }
        $a = Read-Host 'Nummer waehlen oder Enter fuer manuell / Pick a number or Enter for manual'
        $ix = 0
        if ([int]::TryParse($a, [ref]$ix) -and $ix -ge 1 -and $ix -le $cands.Count) { $pick = $cands[$ix - 1] }
    } else {
        Write-Host 'Nichts gefunden - bitte Adresse eingeben. / Nothing found - please enter the address.'
    }
    for ($try = 1; $try -le 3; $try++) {
        if ($pick) { $u = $pick; $pick = '' } else { $u = Normalize-HaUrl (Read-Host 'Adresse / Address') }
        if (-not $u) { return }
        Write-Host 'Token: Home Assistant > Profil > Sicherheit > Langlebige Zugangstoken > Token erstellen.'
        Write-Host 'Token: Home Assistant > Profile > Security > Long-lived access tokens > Create token.'
        $sec = Read-Host 'Token' -AsSecureString
        $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        $tok = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        $tok = $tok.Trim()
        $r = Test-Ha $u $tok
        if ($r -eq 'ok') {
            Save-HaUrl $cfgPath $u; Save-HaToken $tok
            Write-Host 'Verbindung OK - Token verschluesselt gespeichert. / Connection OK - token stored encrypted.'
            return
        }
        if ($r -eq 'auth') { Write-Host 'Token abgelehnt. / Token rejected.' } else { Write-Host 'Keine Verbindung (Adresse/Netzwerk?). / No connection (address/network?).' }
    }
    Write-Host 'Nicht eingerichtet - das geht spaeter im Widget per Rechtsklick. / Not set up - you can do it later in the widget via right-click.'
}

function Show-InstallWizard([string]$cfgPath) {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    $script:wzDe = ((Get-Culture).TwoLetterISOLanguageName -eq 'de')
    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Luftwächter" Width="540" SizeToContent="Height" WindowStartupLocation="CenterScreen" Topmost="True" ResizeMode="NoResize" Background="#FF1A1931" FontFamily="Segoe UI">
  <StackPanel Margin="26">
    <DockPanel><Button x:Name="WLang" DockPanel.Dock="Right" Padding="10,2" VerticalAlignment="Top"/><TextBlock Text="Luftwächter" Foreground="White" FontSize="30" FontWeight="Bold"/></DockPanel>
    <TextBlock x:Name="WIntro" Foreground="#FFC8C5E6" FontSize="13" TextWrapping="Wrap" Margin="0,4,0,18"/>
    <TextBlock x:Name="WStep1" Foreground="White" FontSize="14" FontWeight="SemiBold"/>
    <DockPanel Margin="0,6,0,0"><Button x:Name="WFind" DockPanel.Dock="Right" Padding="12,4" Margin="8,0,0,0"/><TextBox x:Name="WUrl" Padding="6,5" FontSize="13"/></DockPanel>
    <ComboBox x:Name="WFound" Margin="0,6,0,0" Padding="6,4" FontSize="13" Visibility="Collapsed"/>
    <TextBlock x:Name="WStep2" Foreground="White" FontSize="14" FontWeight="SemiBold" Margin="0,16,0,0"/>
    <PasswordBox x:Name="WTok" Padding="6,5" FontSize="13" Margin="0,6,0,4"/>
    <TextBlock x:Name="WOpen" Foreground="#FFD9D0FF" FontSize="12" Cursor="Hand"/>
    <TextBlock x:Name="WStep3" Foreground="White" FontSize="14" FontWeight="SemiBold" Margin="0,16,0,0"/>
    <CheckBox x:Name="WAuto" Foreground="#FFECEAF8" FontSize="13" Margin="0,6,0,0" IsChecked="True"/>
    <CheckBox x:Name="WMenu" Foreground="#FFECEAF8" FontSize="13" Margin="0,4,0,0" IsChecked="True"/>
    <TextBlock x:Name="WMsg" Foreground="#FFFFD27A" FontSize="13" TextWrapping="Wrap" Margin="0,16,0,0" MinHeight="20"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0"><Button x:Name="WSkip" Padding="16,7" Margin="0,0,8,0"/><Button x:Name="WGo" Padding="22,7" IsDefault="True" FontWeight="SemiBold"/></StackPanel>
  </StackPanel>
</Window>
"@
    $d = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$x)))
    $script:wzWin = $d
    $script:wzCfg = $cfgPath
    $script:wzRes = $null
    foreach ($nm in 'WLang', 'WIntro', 'WStep1', 'WFind', 'WUrl', 'WFound', 'WStep2', 'WTok', 'WOpen', 'WStep3', 'WAuto', 'WMenu', 'WMsg', 'WSkip', 'WGo') { Set-Variable -Scope Script -Name ('wz' + $nm) -Value ($d.FindName($nm)) }
    $script:wzApply = {
        $de = $script:wzDe
        $script:wzWLang.Content = $(if ($de) { 'DE | EN' } else { 'EN | DE' })
        $script:wzWIntro.Text = $(if ($de) { 'Willkommen! Hier verbindest du das Widget mit deinem Home Assistant. Räume, Sensoren und Geräte werden danach automatisch gefunden.' } else { 'Welcome! Connect the widget to your Home Assistant here. Rooms, sensors and devices are found automatically afterwards.' })
        $script:wzWStep1.Text = $(if ($de) { '1  Adresse von Home Assistant' } else { '1  Home Assistant address' })
        $script:wzWFind.Content = $(if ($de) { 'Im Netzwerk suchen' } else { 'Search network' })
        $script:wzWStep2.Text = $(if ($de) { '2  Langlebiger Zugangstoken' } else { '2  Long-lived access token' })
        $script:wzWOpen.Text = $(if ($de) { 'Token-Seite in Home Assistant öffnen (Profil → Sicherheit → Token erstellen)' } else { 'Open the token page in Home Assistant (Profile → Security → Create token)' })
        $script:wzWStep3.Text = $(if ($de) { '3  Optionen' } else { '3  Options' })
        $script:wzWAuto.Content = $(if ($de) { 'Mit Windows starten' } else { 'Start with Windows' })
        $script:wzWMenu.Content = $(if ($de) { 'Eintrag im Startmenü anlegen' } else { 'Add a Start menu entry' })
        $script:wzWSkip.Content = $(if ($de) { 'Später einrichten' } else { 'Set up later' })
        $script:wzWGo.Content = $(if ($de) { 'Verbinden und installieren' } else { 'Connect and install' })
    }
    & $script:wzApply
    $script:wzWUrl.Text = 'http://homeassistant.local:8123'
    $script:wzWLang.Add_Click({ $script:wzDe = -not $script:wzDe; & $script:wzApply })
    $script:wzWOpen.Add_MouseLeftButtonDown({ try { $u0 = Normalize-HaUrl $script:wzWUrl.Text; if ($u0) { Start-Process ($u0 + '/profile/security') } } catch {} })
    $script:wzWFound.Add_SelectionChanged({ if ($script:wzWFound.SelectedItem) { $script:wzWUrl.Text = [string]$script:wzWFound.SelectedItem } })
    $script:wzWFind.Add_Click({
        $script:wzWMsg.Text = $(if ($script:wzDe) { 'Suche Home Assistant im Netzwerk …' } else { 'Searching the network for Home Assistant …' })
        $script:wzWin.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Render)
        $f = @(Find-Ha)
        $script:wzWFound.Items.Clear(); $script:wzWFound.Visibility = 'Collapsed'
        if ($f.Count -eq 0) { $script:wzWMsg.Text = $(if ($script:wzDe) { 'Nichts gefunden. Bitte die Adresse selbst eintragen.' } else { 'Nothing found. Please type the address yourself.' }); return }
        $script:wzWUrl.Text = $f[0]
        if ($f.Count -gt 1) { foreach ($u in $f) { [void]$script:wzWFound.Items.Add($u) }; $script:wzWFound.Visibility = 'Visible' }
        $script:wzWMsg.Text = $(if ($script:wzDe) { 'Gefunden: ' + $f[0] } else { 'Found: ' + $f[0] })
    })
    $script:wzWSkip.Add_Click({ $script:wzRes = [pscustomobject]@{ ok = $false; auto = [bool]$script:wzWAuto.IsChecked; menu = [bool]$script:wzWMenu.IsChecked }; $script:wzWin.DialogResult = $false })
    $script:wzWGo.Add_Click({
        $de = $script:wzDe
        $u1 = Normalize-HaUrl $script:wzWUrl.Text; $t1 = ([string]$script:wzWTok.Password).Trim()
        if (-not $u1 -or -not $t1) { $script:wzWMsg.Text = $(if ($de) { 'Bitte Adresse und Token eintragen, oder „Später einrichten“ wählen.' } else { 'Please enter the address and the token, or choose "Set up later".' }); return }
        $script:wzWMsg.Text = $(if ($de) { 'Teste die Verbindung …' } else { 'Testing the connection …' })
        $script:wzWin.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Render)
        $r1 = Test-Ha $u1 $t1
        if ($r1 -eq 'auth') { $script:wzWMsg.Text = $(if ($de) { 'Der Token wurde abgelehnt. Bitte einen neuen erstellen.' } else { 'The token was rejected. Please create a new one.' }); return }
        if ($r1 -ne 'ok') { $script:wzWMsg.Text = $(if ($de) { 'Keine Verbindung. Stimmen Adresse und Netzwerk?' } else { 'No connection. Are the address and network correct?' }); return }
        Save-HaUrl $script:wzCfg $u1; Save-HaToken $t1
        $n = ''
        try {
            $tpl = '{% set ns = namespace(n=0) %}{% for a in areas() %}{% set ok = namespace(v=false) %}{% for e in area_entities(a) %}{% if state_attr(e, "device_class") in ["carbon_dioxide", "pm25"] and states[e] is not none %}{% set ok.v = true %}{% endif %}{% endfor %}{% if ok.v %}{% set ns.n = ns.n + 1 %}{% endif %}{% endfor %}{{ ns.n }}'
            $n = (Invoke-Ha $u1 $t1 'POST' '/api/template' (@{ template = $tpl } | ConvertTo-Json -Compress)).Trim()
        } catch {}
        $script:wzRes = [pscustomobject]@{ ok = $true; auto = [bool]$script:wzWAuto.IsChecked; menu = [bool]$script:wzWMenu.IsChecked; rooms = $n }
        if ($n -match '^\d+$') { $script:wzWMsg.Text = $(if ($de) { 'Verbunden. ' + $n + ' Räume mit Luftsensor gefunden.' } else { 'Connected. Found ' + $n + ' rooms with an air sensor.' }) } else { $script:wzWMsg.Text = $(if ($de) { 'Verbunden.' } else { 'Connected.' }) }
        $script:wzWin.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Render)
        Start-Sleep -Milliseconds 1400
        $script:wzWin.DialogResult = $true
    })
    [void]$d.ShowDialog()
    return $script:wzRes
}
$startMenuLnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'Luftwächter.lnk'
function New-StartMenuShortcut {
    try {
        $sh = New-Object -ComObject WScript.Shell
        $l = $sh.CreateShortcut($startMenuLnk)
        $l.TargetPath = 'wscript.exe'
        $l.Arguments = '"' + (Join-Path $installDir 'Start.vbs') + '"'
        $l.WorkingDirectory = $installDir
        $l.Description = 'Luftwächter / Airguard'
        $l.Save()
    } catch {}
}

if ($Install) {
    $src = Split-Path -Parent $MyInvocation.MyCommand.Path
    New-Item -ItemType Directory -Force -Path $installDir | Out-Null
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*Luftwaechter.ps1*' -and $_.ProcessId -ne $PID } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
    foreach ($f in 'Luftwaechter.ps1', 'Start.vbs', 'Installieren.bat', 'Deinstallieren.bat', 'config.example.json', 'Schriften-Lizenz.txt', 'LICENSE', 'README.md', 'CHANGELOG.md', 'VERSION') {
        $sf = Join-Path $src $f
        if (Test-Path $sf) { Copy-Item -Force $sf $installDir }
    }
    $sc = Join-Path $src 'config.json'; $dc = Join-Path $installDir 'config.json'
    $haOld = ''
    try { $haOld = [string]((Get-Content $dc -Raw -Encoding UTF8 | ConvertFrom-Json).haUrl) } catch {}
    if (Test-Path $sc) { Copy-Item -Force $sc $dc } elseif (-not (Test-Path $dc)) { Copy-Item -Force (Join-Path $src 'config.example.json') $dc }
    if ($haOld) { try { $nc = Get-Content $dc -Raw -Encoding UTF8 | ConvertFrom-Json; if (-not $nc.haUrl) { Save-HaUrl $dc $haOld } } catch {} }
    $haCur = ''
    try { $haCur = [string]((Get-Content $dc -Raw -Encoding UTF8 | ConvertFrom-Json).haUrl) } catch {}
    $wiz = [pscustomobject]@{ ok = $false; auto = $true; menu = $true }
    if (-not ($haCur -and (Test-Path (Get-HaTokenFile)))) {
        try { $w0 = Show-InstallWizard $dc; if ($w0) { $wiz = $w0 } }
        catch { Write-Host ('Fenster nicht verfügbar, Text-Einrichtung: ' + $_.Exception.Message); Install-AskHa $dc }
    }
    if ($wiz.auto) {
        $sh = New-Object -ComObject WScript.Shell
        $lnk = $sh.CreateShortcut($startupLnk)
        $lnk.TargetPath = 'wscript.exe'
        $lnk.Arguments = '"' + (Join-Path $installDir 'Start.vbs') + '"'
        $lnk.WorkingDirectory = $installDir
        $lnk.Save()
    } else { Remove-Item -Force $startupLnk -ErrorAction SilentlyContinue }
    if ($wiz.menu) { New-StartMenuShortcut }
    Start-Process 'wscript.exe' -ArgumentList ('"' + (Join-Path $installDir 'Start.vbs') + '"')
    exit 0
}
if ($Uninstall) {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*Luftwaechter.ps1*' -and $_.ProcessId -ne $PID } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
    Remove-Item -Force $startupLnk, $startMenuLnk -ErrorAction SilentlyContinue
    exit 0
}

# nur eine Instanz
$created = $false
$mutex = New-Object System.Threading.Mutex($true, $(if ($SmokeTest) { 'Local\LuftwaechterSmoke' } else { 'Local\LuftwaechterWidget' }), [ref]$created)
if (-not $created) { if ($SmokeTest) { exit 3 }; exit 0 }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
try { Add-Type -AssemblyName System.Windows.Forms, System.Drawing; Add-Type -Namespace LW -Name Native -MemberDefinition '[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool DestroyIcon(System.IntPtr h);' } catch {}
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$inv = [Globalization.CultureInfo]::InvariantCulture

$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$cfgFile = Join-Path $dir 'config.json'
$cfg = $null
try { if (Test-Path $cfgFile) { $cfg = Get-Content $cfgFile -Raw -Encoding UTF8 | ConvertFrom-Json } } catch { try { Copy-Item $cfgFile ($cfgFile + '.bad') -Force } catch {} }
if (-not $cfg) { $cfg = [pscustomobject]@{ url = ''; switchUrl = ''; defaultRoom = ''; refreshSeconds = 10 } }
$place = [string]$cfg.place
$footerCfg = [string]$cfg.footer
$url = [string]$cfg.url
$switchUrl = [string]$cfg.switchUrl
$script:haUrl = Normalize-HaUrl ([string]$cfg.haUrl)
$script:haTok = Get-HaToken
$script:haMode = [bool]($script:haUrl -and $script:haTok)
$script:canSwitch = [bool]($script:haMode -or $switchUrl)
$script:haDevs = @{}
$interval = 10
$updMinutes = 60
if ($cfg.updateCheckMinutes) { $updMinutes = [Math]::Max(15, [Math]::Min([int]$cfg.updateCheckMinutes, 1440)) }
if ($cfg.refreshSeconds) { $interval = [Math]::Max(2, [Math]::Min([int]$cfg.refreshSeconds, 10)) }

# ---------- gespeicherter Zustand ----------
New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
$stateFile = Join-Path $stateDir 'state.json'
$logFile = Join-Path $stateDir 'protokoll.txt'
function Write-Log([string]$m) {
    try {
        if ((Test-Path $logFile) -and ((Get-Item $logFile).Length -gt 100000)) { Move-Item -Force $logFile ($logFile + '.old') }
        Add-Content -Path $logFile -Value ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '  ' + $m) -Encoding UTF8
    } catch {}
}
function Backup-BadFile([string]$path) {
    # a damaged settings file is kept as <name>.bad so the widget can start fresh and nothing is lost
    try {
        Move-Item -Force $path ($path + '.bad')
        Write-Log ((Split-Path $path -Leaf) + ' war beschädigt und wurde als .bad aufgehoben')
        return $true
    } catch { return $false }
}
$state = @{ quietOn = $true; quietFrom = 22; quietTo = 7; alerts = @(); left = $null; top = $null; topmost = $false; topmostSet = $false; popup = $true; tray = $true; room = [string]$cfg.defaultRoom; size = 'M'; weatherOpen = $false; drawerOpen = $false; sound = $true; sparkHours = 3; metric = 0; hidden = @(); lang = 'de'; hist = @{}; hist7 = @{}; sensors = @{}; simple = $true; tourDone = $false; demo = $false; theme = 'auto'; seenVer = ''; opacity = 1.0; locked = $false; taskbar = $true; hoverFull = $true; snap = $true; startHidden = $false; symbols = $false; reduceMotion = $false; emojiFaces = $false }
try { if ((Get-Culture).TwoLetterISOLanguageName -ne 'de') { $state.lang = 'en' } } catch {}
if (Test-Path $stateFile) {
    try {
        $s = Get-Content $stateFile -Raw | ConvertFrom-Json
        if ($null -ne $s.left) { $state.left = [double]$s.left }
        if ($null -ne $s.top) { $state.top = [double]$s.top }
        if ($s.topmostSet -and $null -ne $s.topmost) { $state.topmost = [bool]$s.topmost; $state.topmostSet = $true }
        if ($null -ne $s.popup) { $state.popup = [bool]$s.popup }
        if ($null -ne $s.tray) { $state.tray = [bool]$s.tray }
        if ($s.room) { $state.room = [string]$s.room }
        if ($s.size) { $state.size = [string]$s.size }
        if ($null -ne $s.weatherOpen) { $state.weatherOpen = [bool]$s.weatherOpen }
        if ($null -ne $s.drawerOpen) { $state.drawerOpen = [bool]$s.drawerOpen }
        if ($null -ne $s.sound) { $state.sound = [bool]$s.sound }
        if ($s.sparkHours -eq 24 -or $s.sparkHours -eq 168) { $state.sparkHours = [int]$s.sparkHours }
        if ($s.seenVer) { $state.seenVer = [string]$s.seenVer }
        if ($null -ne $s.opacity -and [double]$s.opacity -ge 0.5 -and [double]$s.opacity -le 1.0) { $state.opacity = [double]$s.opacity }
        if ($null -ne $s.locked) { $state.locked = [bool]$s.locked }
        if ($null -ne $s.taskbar) { $state.taskbar = [bool]$s.taskbar }
        if ($null -ne $s.hoverFull) { $state.hoverFull = [bool]$s.hoverFull }
        if ($null -ne $s.quietOn) { $state.quietOn = [bool]$s.quietOn }
        if ($null -ne $s.quietFrom -and [int]$s.quietFrom -ge 0 -and [int]$s.quietFrom -le 23) { $state.quietFrom = [int]$s.quietFrom }
        if ($null -ne $s.quietTo -and [int]$s.quietTo -ge 0 -and [int]$s.quietTo -le 23) { $state.quietTo = [int]$s.quietTo }
        if ($s.alerts) { $state.alerts = @(@($s.alerts) | ForEach-Object { [string]$_ } | Select-Object -First 15) }
        if ($null -ne $s.snap) { $state.snap = [bool]$s.snap }
        if ($null -ne $s.startHidden) { $state.startHidden = [bool]$s.startHidden }
        if ($null -ne $s.symbols) { $state.symbols = [bool]$s.symbols }
        if ($null -ne $s.reduceMotion) { $state.reduceMotion = [bool]$s.reduceMotion }
        if ($null -ne $s.emojiFaces) { $state.emojiFaces = [bool]$s.emojiFaces }
        if ($s.snooze) { $state.snooze = [string]$s.snooze }
        if ($s.theme) { $state.theme = [string]$s.theme }
        if ($null -ne $s.demo) { $state.demo = [bool]$s.demo }
        if ($null -ne $s.tourDone) { $state.tourDone = [bool]$s.tourDone }
        if ($null -ne $s.simple) { $state.simple = [bool]$s.simple }
        if ($s.hist7) { foreach ($p in $s.hist7.PSObject.Properties) { $state.hist7[$p.Name] = @($p.Value) } }
        if ($s.hidden) { $state.hidden = @($s.hidden | ForEach-Object { [string]$_ }) }
        if ($null -ne $s.metric -and [int]$s.metric -ge 0 -and [int]$s.metric -le 3) { $state.metric = [int]$s.metric }
        if ($s.lang -eq 'en' -or $s.lang -eq 'de') { $state.lang = [string]$s.lang }
        if ($s.sensors) { foreach ($p in $s.sensors.PSObject.Properties) { $h0 = @{}; foreach ($q in $p.Value.PSObject.Properties) { if ($q.Value) { $h0[$q.Name] = [string]$q.Value } }; $state.sensors[$p.Name] = $h0 } }
        if ($s.hist) { foreach ($p in $s.hist.PSObject.Properties) { $state.hist[$p.Name] = @($p.Value) } }
    } catch { [void](Backup-BadFile $stateFile) }
}

# ---------- Oberfläche ----------
$chipXaml = ''
for ($i = 1; $i -le 4; $i++) {
    $r = [Math]::Floor(($i - 1) / 2); $c = ($i - 1) % 2
    $chipXaml += @"
<Border x:Name="C$i" Cursor="Hand" Grid.Row="$r" Grid.Column="$c" CornerRadius="12" Background="#FF29264C" Margin="3" Padding="9,5">
  <DockPanel>
    <Ellipse x:Name="D$i" Width="9" Height="9" Fill="#FF8C97A4" DockPanel.Dock="Left" Margin="0,0,8,0"/>
    <StackPanel><TextBlock x:Name="V$i" Foreground="White" FontSize="19" FontWeight="Bold"/><TextBlock x:Name="K$i" Foreground="#FFC8C5E6" FontSize="11"/></StackPanel>
  </DockPanel>
</Border>
"@
}
$tileXaml = ''
for ($i = 1; $i -le 4; $i++) {
    $r = [Math]::Floor(($i - 1) / 2); $c = ($i - 1) % 2
    $tileXaml += @"
<Border Grid.Row="$r" Grid.Column="$c" CornerRadius="10" Background="#33000000" Margin="3" Padding="9,4">
  <StackPanel><TextBlock x:Name="WK$i" Foreground="#FFC8C5E6" FontSize="11"/><TextBlock x:Name="WV$i" Foreground="White" FontSize="14" FontWeight="SemiBold"/></StackPanel>
</Border>
"@
}

$script:Strings = @{
    fam_good = @('Alles gut', 'All is well')
    fam_fair = @('Im Auge behalten', 'Keep an eye on it')
    fam_poor = @('Braucht dich jetzt', 'Needs you now')
    fam_none = @('Noch nichts zu beurteilen', 'Nothing to judge yet')
    fam_open = @('Klick öffnet ihn', 'click to open')
    m_blatt = @('Blattwächter öffnen (Pflanzen)', 'Open Blattwächter (plants)')
    m_wasser = @('Wasserwächter öffnen (Gießen)', 'Open Wasserwächter (watering)')
    sz_c = @('kompakt', 'compact')
    sz_p = @('Pille', 'Pill')
    more = @('▾ Mehr', '▾ More')
    less = @('▴ Weniger', '▴ Less')
    outside = @('DRAUSSEN', 'OUTSIDE')
    now = @('jetzt', 'now')
    spark = @('{0} Std · Linie = 1000 ppm', '{0} h · line = 1000 ppm')
    spark_dust = @('Feinstaub · {0} Std · Linie 20', 'Fine dust · {0} h · line 20')
    spark_temp = @('Temperatur · {0} Std', 'Temperature · {0} h')
    spark_hum = @('Feuchte · {0} Std · 30–60 %', 'Humidity · {0} h · 30–60 %')
    spark_co2 = @('CO₂ · {0} Std · Linie 1000', 'CO₂ · {0} h · line 1000')
    spark_wait = @('Der Verlauf wird ab jetzt gesammelt …', 'History is being collected from now on …')
    dev_hide = @('Ausblenden', 'Hide')
    dev_unhide = @('{0} ausgeblendet · alle anzeigen', '{0} hidden · show all')
    mm = @('Heute: Min {0} · Max {1} {2}', 'Today: min {0} · max {1} {2}')
    chip_tip_1 = @('CO₂: gut unter 1000 ppm, mittel bis 1500, darüber schlecht. Tippen: Kurve. Rechtsklick: Erklärung.', 'CO₂: good below 1000 ppm, fair up to 1500, poor above. Tap: curve. Right-click: explanation.')
    chip_tip_2 = @('Feinstaub: gut unter 20 µg/m³, mittel bis 50, darüber schlecht. Tippen: Kurve. Rechtsklick: Erklärung.', 'Fine dust: good below 20 µg/m³, fair up to 50, poor above. Tap: curve. Right-click: explanation.')
    chip_tip_3 = @('Temperatur: gut 17 bis 23 °C, mittel 13 bis 25 °C, sonst schlecht. Tippen: Kurve. Rechtsklick: Erklärung.', 'Temperature: good 17 to 23 °C, fair 13 to 25 °C, otherwise poor. Tap: curve. Right-click: explanation.')
    chip_tip_4 = @('Luftfeuchte: gut 30 bis 60 %, mittel 25 bis 70 %, sonst schlecht. Tippen: Kurve. Rechtsklick: Erklärung.', 'Humidity: good 30 to 60 %, fair 25 to 70 %, otherwise poor. Tap: curve. Right-click: explanation.')
    mm2 = @('Heute: Min {0} {2} um {3} · Max {1} {2} um {4}', 'Today: min {0} {2} at {3} · max {1} {2} at {4}')
    tray_worst = @('⚠ Schlechter: {0}', '⚠ Worse: {0}')
    chip_tip = @('Tippen: Verlauf dieses Werts anzeigen', 'Tap: show the history of this value')
    spark_tip = @('Tippen: 3 Std / 24 Std / 7 Tage', 'Tap: 3 h / 24 h / 7 days')
    pill_tip = @('Doppelklick: wieder groß', 'Double-click: expand')
    help_tip = @('Hilfe', 'Help')
    lang_tip = @('Sprache / Language', 'Language / Sprache')
    tr_up = @('steigt seit {0} Min', 'rising for {0} min')
    tr_dn = @('sinkt seit {0} Min', 'falling for {0} min')
    tr_flat = @('stabil', 'steady')
    fc_good = @('Luft wieder gut in ca. {0} Min', 'Air good again in about {0} min')
    fc_over = @('Über 1000 ppm in ca. {0} Min', 'Above 1000 ppm in about {0} min')
    peak = @('Heute: Höchstwert {0} ppm um {1}', 'Today: peak {0} ppm at {1}')
    avg = @('Ø {0} ppm · {1} % der Zeit unter 1000 ppm', 'Avg {0} ppm · {1} % of the time below 1000 ppm')
    grp_Licht = @('Licht', 'Light')
    grp_Strom = @('Strom', 'Power')
    grp_Heizung = @('Heizung', 'Heating')
    grp_Rollo = @('Rollo', 'Blinds')
    no_dev = @('Für diesen Raum sind keine Geräte freigegeben.', 'No devices are enabled for this room.')
    no_switch = @('Schalten ist noch nicht eingerichtet (nur Anzeige).', 'Switching is not set up yet (display only).')
    aired = @('Gelüftet: {0} → {1} ppm', 'Ventilated: {0} → {1} ppm')
    dev_title = @('Geräte · ', 'Devices · ')
    lv_good = @('Gut', 'Good')
    lv_mid = @('Mittel', 'Fair')
    lv_bad = @('Schlecht', 'Poor')
    no_vals = @('Keine Werte', 'No data')
    pill_no = @('keine Werte', 'no data')
    rem = @('Noch ca. {0} Minuten.', 'About {0} more minutes.')
    vent_ok = @('Lange genug gelüftet. Fenster kann jetzt zu.', 'Ventilated long enough. You can close the window now.')
    vent_run = @('Lüften läuft', 'Ventilating')
    vent_left = @('Noch ca. {0} Min. Tippen zum Abbrechen.', 'About {0} min left. Tap to cancel.')
    vent_close = @('Fenster jetzt schließen', 'Close the window now')
    vent_over = @('Die Lüftungszeit ist um.', 'Ventilation time is over.')
    tap_timer = @(' Tippen startet den Timer.', ' Tap to start the timer.')
    k_pm = @('Staub', 'Dust')
    k_t = @('Temp.', 'Temp.')
    k_h = @('Feuchte', 'Humidity')
    w_hum = @('Feuchte', 'Humidity')
    w_cl = @('Wolken', 'Clouds')
    w_pr = @('Druck', 'Pressure')
    w_na = @('Wetter gerade nicht verfügbar', 'Weather currently unavailable')
    footer = @('Daten: Home Assistant', 'Data: Home Assistant')
    offline = @('Offline', 'Offline')
    no_conn = @('Keine Verbindung', 'No connection')
    start_h = @('Home Assistant startet gerade', 'Home Assistant is starting')
    start_d = @('Gleich geht es weiter. Die Werte sind von {0}.', 'Back in a moment. The values are from {0}.')
    start_d0 = @('Gleich geht es weiter. Das dauert meist ein paar Minuten.', 'Back in a moment. This usually takes a few minutes.')
    start_tip = @('Luftwächter · Home Assistant startet', 'Luftwächter · Home Assistant is starting')
    stale = @('Die Werte können veraltet sein. Es wird weiter versucht.', 'Values may be outdated. Still trying.')
    no_air = @('Die Luftwerte können gerade nicht geladen werden. Es wird weiter versucht.', 'The air readings cannot be loaded right now. Still trying.')
    asof = @('Stand ', 'As of ')
    rooms_loading = @('Räume werden geladen …', 'Loading rooms …')
    m_refresh = @('Jetzt aktualisieren', 'Refresh now')
    m_tray = @('Symbol im Infobereich (neben der Uhr)', 'Icon in the notification area (next to the clock)')
    tray_open = @('Luftwächter öffnen', 'Open Luftwächter')
    tray_none = @('Keine Daten', 'No data')
    h15 = @('Infobereich-Symbol (neben der Uhr)', 'Tray icon (next to the clock)')
    b15 = @('Neben der Uhr zeigt ein farbiger Punkt die Luft im Raum: grün gut, gelb mittel, rot schlecht. Fahr mit der Maus darüber für CO₂ und Rat. Ein Klick holt das Widget nach vorn, auch wenn es hinter anderen Fenstern oder minimiert ist. Wenn gelüftet werden soll, erscheint dort zusätzlich eine kleine Windows-Meldung (7–22 Uhr, höchstens alle 30 Minuten). Abschaltbar per Rechtsklick: "Symbol im Infobereich".', 'Next to the clock a colored dot shows the room air: green good, yellow fair, red poor. Hover for CO₂ and advice. One click brings the widget to the front, even when it is behind other windows or minimized. When ventilation is needed a small Windows notification appears as well (07:00-22:00, at most every 30 minutes). Switch it off via right-click: "Icon in the notification area".')
    m_pop = @('Beim Lüften kurz nach vorn holen', 'Bring to front briefly when ventilation is needed')
    m_top = @('Immer im Vordergrund', 'Always on top')
    m_sound = @('Hinweiston beim Lüften', 'Sound when ventilating')
    m_reset = @('Fenster zurücksetzen (oben rechts)', 'Reset window (top right)')
    m_log = @('Protokoll öffnen (bei Problemen)', 'Open log (for problems)')
    m_help = @('Hilfe', 'Help')
    m_exit = @('Beenden', 'Quit')
    no_errors = @('Keine Fehler protokolliert.', 'No errors logged.')
    setup = @('Noch nicht eingerichtet', 'Not set up yet')
    setup_d = @('Rechtsklick, dann "Mit Home Assistant verbinden…" – oder zum Ausprobieren "Demo ausprobieren". Siehe Hilfe.', 'Right-click, then "Connect to Home Assistant…" – or "Try the demo" to look around. See Help.')
    ha_norooms = @('Keine Räume gefunden', 'No rooms found')
    ha_norooms_d = @('In Home Assistant braucht ein Bereich (Area) einen CO₂- oder Feinstaub-Sensor (Geräteklasse carbon_dioxide oder pm25). Siehe Hilfe.', 'In Home Assistant an area needs a CO₂ or fine-dust sensor (device class carbon_dioxide or pm25). See Help.')
    m_sens = @('Sensoren für diesen Raum wählen…', 'Choose sensors for this room…')
    sens_title = @('Sensoren · {0}', 'Sensors · {0}')
    sens_intro = @('Woher kommen die vier Messwerte? „Automatisch“ bildet den Mittelwert aller passenden Sensoren im Raum (Taupunkt, Geräte-Temperatur und veraltete Sensoren werden ausgelassen).', 'Where do the four readings come from? "Automatic" averages all suitable sensors in the room (dew point, device temperature and stale sensors are skipped).')
    sens_co2 = @('CO₂', 'CO₂')
    sens_pm = @('Feinstaub', 'Fine dust')
    sens_t = @('Temperatur', 'Temperature')
    sens_h = @('Luftfeuchte', 'Humidity')
    sens_none = @('keine Sensoren', 'no sensors')
    sens_save = @('Speichern', 'Save')
    m_mode_full = @('Alle Details anzeigen', 'Show all details')
    m_mode_simple = @('Einfache Ansicht', 'Simple view')
    tour_h = @('Willkommen bei Luftwächter', 'Welcome to Luftwächter')
    tour_t = @('Das Gesicht zeigt, wie die Luft in deinem Raum ist. Der große Satz sagt dir, was zu tun ist, zum Beispiel „Bitte Fenster öffnen“. Mit „Details“ oben links siehst du alle Messwerte.', 'The face shows how the air in your room is. The big sentence tells you what to do, for example "Please open the window". With "Details" at the top left you can see all the readings.')
    tour_ok = @('Verstanden', 'Got it')
    mode_more = @('Details', 'Details')
    mode_simple = @('Einfach', 'Simple')
    mode_tip = @('Zwischen einfacher Ansicht und allen Details wechseln', 'Switch between the simple view and all details')
    tab_lbl = @('Lampen & Steckdosen', 'Lamps & plugs')
    m_ha = @('Mit Home Assistant verbinden…', 'Connect to Home Assistant…')
    ha_title = @('Mit Home Assistant verbinden', 'Connect to Home Assistant')
    ha_intro = @('Trage die Adresse deines Home Assistant und einen langlebigen Zugangstoken ein. Den Token erstellst du in Home Assistant unter Profil → Sicherheit → Langlebige Zugangstoken. Er wird verschlüsselt auf diesem PC gespeichert (nur für dein Windows-Konto).', 'Enter the address of your Home Assistant and a long-lived access token. Create the token in Home Assistant under Profile → Security → Long-lived access tokens. It is stored encrypted on this PC (only for your Windows account).')
    ha_url = @('Adresse (z. B. http://homeassistant.local:8123)', 'Address (e.g. http://homeassistant.local:8123)')
    ha_tok = @('Zugangstoken', 'Access token')
    ha_open = @('Token-Seite in Home Assistant öffnen', 'Open the token page in Home Assistant')
    ha_find = @('Suchen', 'Find')
    ha_go = @('Verbinden', 'Connect')
    ha_cancel = @('Abbrechen', 'Cancel')
    ha_searching = @('Suche im Netzwerk … (ca. 5 Sekunden)', 'Searching the network … (about 5 seconds)')
    ha_found = @('Gefunden: {0}', 'Found: {0}')
    ha_nofind = @('Nichts gefunden. Bitte die Adresse selbst eintragen.', 'Nothing found. Please enter the address yourself.')
    ha_empty = @('Bitte Adresse und Token eingeben.', 'Please enter the address and the token.')
    ha_testing = @('Prüfe die Verbindung …', 'Checking the connection …')
    ha_auth = @('Der Token wurde abgelehnt. Bitte neu erstellen und einfügen.', 'The token was rejected. Please create a new one and paste it.')
    ha_net = @('Keine Verbindung. Adresse und Netzwerk prüfen.', 'No connection. Check the address and the network.')
    h17 = @('♥ Dank an Home Assistant', '♥ Thanks to Home Assistant')
    b17 = @('Luftwächter funktioniert dank Home Assistant, der freien, lokalen Smart-Home-Software, die dein Zuhause steuert. Wenn dir Home Assistant gefällt, kannst du das Projekt unterstützen: Besuche home-assistant.io (Rechtsklick → „Home Assistant unterstützen“), spende an die Open Home Foundation oder abonniere Home Assistant Cloud. Luftwächter ist ein unabhängiges Projekt und steht in keiner Verbindung zu Home Assistant oder zur Open Home Foundation und wird von ihnen nicht empfohlen oder unterstützt. „Home Assistant“ ist eine Marke der jeweiligen Inhaber.', 'Luftwächter works thanks to Home Assistant, the free, local smart-home software that runs your home. If you like Home Assistant, you can support the project: visit home-assistant.io (right-click → "Support Home Assistant"), donate to the Open Home Foundation or subscribe to Home Assistant Cloud. Luftwächter is an independent project and is not affiliated with, endorsed by or sponsored by Home Assistant or the Open Home Foundation. "Home Assistant" is a trademark of its respective owners.')
    m_ha_support = @('♥ Home Assistant unterstützen', '♥ Support Home Assistant')
    h16 = @('Home Assistant direkt', 'Home Assistant direct')
    b16 = @('Das Widget spricht direkt mit deinem Home Assistant. Jeder Bereich (Area) mit einem CO₂- oder Feinstaub-Sensor wird ein Raum. Messwerte, Fensterkontakte (Geräteklasse "window" oder "opening"; Türkontakte, wenn der Name Fenster enthält), Lichter, Steckdosen, Heizungen und Rollos des Bereichs werden automatisch gefunden. Das Wetter kommt aus der ersten Wetter-Entität. Stört ein Gerät: Rechtsklick auf die Zeile, Ausblenden (unten bringt "ausgeblendet · alle anzeigen" sie zurück). Typische Einstellungs-Schalter (Kindersicherung, Internetzugang, Kalibrierung) blendet das Widget selbst aus. Nur bestimmte Geräte anzeigen: In Home Assistant das Label "airguard" an diese Entitäten hängen. Verbindung ändern: Rechtsklick, "Mit Home Assistant verbinden…".', 'The widget talks directly to your Home Assistant. Every area with a CO₂ or fine-dust sensor becomes a room. Readings, window contacts (device class "window" or "opening"; door contacts when the name says window), lights, plugs, heaters and blinds of the area are found automatically. Weather comes from the first weather entity. If a device is in the way: right-click its row and choose Hide ("{0} hidden · show all" at the bottom brings them back). Typical setting switches (child lock, internet access, calibration) are hidden automatically. To show only certain devices: give those entities the label "airguard" in Home Assistant. Change the connection: right-click, "Connect to Home Assistant…".')
    m_cfg = @('Konfiguration öffnen', 'Open configuration')
    m_upd = @('Nach Updates suchen', 'Check for updates')
    day_good = @('Heute: {0} % der Zeit gute Luft', 'Today: good air {0} % of the time')
    day_ok = @('Heute: {0} % der Zeit gute Luft', 'Today: good air {0} % of the time')
    day_low = @('Heute: nur {0} % gute Luft – lüfte öfter', 'Today: only {0} % good air – ventilate more often')
    m_demo = @('Demo ausprobieren', 'Try the demo')
    m_ha_open = @('Home Assistant im Browser öffnen', 'Open Home Assistant in the browser')
    m_ha_panel = @('Luftwächter-Ansicht in Home Assistant öffnen', 'Open the Luftwächter panel in Home Assistant')
    m_news = @('Was ist neu? (Versionshinweise)', 'What''s new? (release notes)')
    m_bug = @('Problem melden oder Idee vorschlagen (GitHub)', 'Report a problem or suggest an idea (GitHub)')
    m_data = @('Datenordner öffnen', 'Open the data folder')
    tray_ha = @('Home Assistant öffnen', 'Open Home Assistant')
    m_pic_save = @('Bild vom Widget speichern (PNG)', 'Save a picture of the widget (PNG)')
    m_pic_copy = @('Bild vom Widget kopieren', 'Copy a picture of the widget')
    m_about = @('Über Luftwächter…', 'About Luftwächter…')
    about_t = @('Luftwächter {0}\nEin kleines Widget, das zeigt, wie gut die Luft in deinen Räumen ist.\n\nKostenlos und quelloffen (MIT-Lizenz) · © 2026 Dan Stasiak\nhttps://github.com/DanStasiak/airguard-widget\n\n☕ Gefällt dir Luftwächter? Ein Kaffee für den Entwickler (freiwillig): https://buymeacoffee.com/dstasiak\n\nLuftwächter ist ein unabhängiges Community-Projekt und nicht mit Home Assistant, Nabu Casa oder der Open Home Foundation verbunden.\n\nDatenschutz: Das Widget spricht nur mit deinem Home Assistant und prüft bei GitHub auf neue Versionen. Es gibt keine Telemetrie.', 'Luftwächter {0}\nA small widget that shows how good the air is in your rooms.\n\nFree and open source (MIT licence) · © 2026 Dan Stasiak\nhttps://github.com/DanStasiak/airguard-widget\n\n☕ Like Luftwächter? Buy the developer a coffee (optional): https://buymeacoffee.com/dstasiak\n\nLuftwächter is an independent community project and is not affiliated with Home Assistant, Nabu Casa or the Open Home Foundation.\n\nPrivacy: the widget only talks to your Home Assistant and checks GitHub for new versions. There is no telemetry.')
    pic_saved = @('Bild gespeichert: {0}', 'Picture saved: {0}')
    offline_hint = @('Keine Verbindung. Prüfe, ob Home Assistant läuft und der PC im Heimnetz ist. Bleibt es so: Rechtsklick → Erweitert → „Diagnose kopieren“.', 'No connection. Check that Home Assistant is running and this PC is on your home network. If it stays like this: right-click → More → “Copy diagnostics”.')
    m_lock = @('Position sperren', 'Lock position')
    m_opacity = @('Durchsichtigkeit: {0} %', 'Transparency: {0} %')
    m_taskbar = @('In der Taskleiste anzeigen', 'Show in the taskbar')
    m_snap = @('An Bildschirmrändern einrasten', 'Snap to screen edges')
    m_starthid = @('Beim Start im Infobereich bleiben', 'Start hidden in the tray')
    m_quiet_h = @('Ruhezeit: {0}', 'Quiet hours: {0}')
    m_quiet_off = @('aus', 'off')
    m_alerts = @('Letzte Hinweise…', 'Last alerts…')
    m_alerts_clear = @('Hinweisliste leeren', 'Clear the alert list')
    m_symbols = @('Formen neben den Farben (✓ ! ✕)', 'Shapes next to the colours (✓ ! ✕)')
    m_motion = @('Weniger Bewegung (keine Überblendung, kein Atmen)', 'Reduce motion (no fades, no breathing)')
    m_faces = @('Emoji statt Maskottchen (M)', 'Emoji faces instead of the mascot (M)')
    face_alt = @('Luftwächter-Maskottchen: {0}', 'Luftwächter mascot: {0}')
    m_reset2 = @('Einstellungen zurücksetzen…', 'Reset settings…')
    reset_ask = @('Alle Einstellungen (Aussehen, Ruhezeit, Hinweise, Fenster) auf die Standardwerte setzen? Zuvor wird eine Sicherung als settings-before-reset.json im Datenordner angelegt. Verbindung, Räume und Verlauf bleiben erhalten.', 'Reset all settings (look, quiet hours, alerts, window) to the defaults? A backup is saved first as settings-before-reset.json in the data folder. Your connection, rooms and history are kept.')
    m_test_alert = @('Testhinweis senden', 'Send a test alert')
    alerts_title = @('Letzte Hinweise', 'Last alerts')
    alerts_none = @('Noch keine Hinweise seit dem Start.', 'No alerts yet.')
    test_title = @('Luftwächter Test', 'Luftwächter test')
    test_body = @('So klingt und sieht ein Hinweis aus.', 'This is what an alert sounds and looks like.')
    m_coffee = @('☕ Kaffee spendieren (freiwillig)', '☕ Buy me a coffee (optional)')
    m_report = @('Problem melden…', 'Report a problem…')
    m_hover = @('Bei Mausberührung voll deckend', 'Fully opaque on hover')
    m_bk_save = @('Einstellungen sichern…', 'Back up settings…')
    m_bk_load = @('Einstellungen wiederherstellen…', 'Restore settings…')
    m_auto = @('Mit Windows starten', 'Start with Windows')
    m_diag = @('Diagnose kopieren (für Support)', 'Copy diagnostics (for support)')
    m_demo_off = @('Demo beenden', 'Stop the demo')
    demo_tag = @('Demo', 'Demo')
    m_theme_auto = @('Design: Automatisch (Tag/Nacht)', 'Theme: Automatic (day/night)')
    m_theme_day = @('Design: Tag', 'Theme: Day')
    m_theme_night = @('Design: Nacht', 'Theme: Night')
    m_snooze = @('Ruhe für 1 Stunde', 'Quiet for 1 hour')
    m_snooze_m = @('Ruhe bis morgen früh', 'Quiet until tomorrow morning')
    m_snooze_off = @('Ruhe beenden (bis {0})', 'End quiet time (until {0})')
    m_export = @('Verlauf als CSV speichern (7 Tage)', 'Save history as CSV (7 days)')
    stale2 = @('Letzte Werte von {0} (vor {1} Min). Es wird weiter versucht.', 'Last values from {0} ({1} min ago). Still trying.')
    offline_tip = @('Luftwächter · offline', 'Luftwächter · offline')
    quiet_tag = @('🔕 Ruhe bis {0}', '🔕 Quiet until {0}')
    h18 = @('Tastatur', 'Keyboard')
    b18 = @('Klicke einmal auf das Widget, dann: ← / → anderer Raum · D einfache Ansicht oder Details · + / − größer oder kleiner · F5 sofort aktualisieren · Strg+C Werte kopieren · Strg+Umschalt+C alle Räume · G Home Assistant öffnen · L Sprache · O Durchsichtigkeit · P immer im Vordergrund · W Wetter · E CSV speichern · U Updates suchen · Pos1 / Ende erster / letzter Raum · Strg+Umschalt+S Bild speichern · Strg+Umschalt+D Diagnose kopieren · 1–9 Raum wählen · Maus über die Kurve zeigt Uhrzeit und Wert · Q Ruhe an/aus · N Ruhe bis morgen früh · T Design wechseln · Y Formen neben Farben · H ins Infofeld ausblenden · R aktualisieren · A letzte Hinweise · M Maskottchen oder Emoji · F1 oder ? Hilfe · Esc schließt Hilfe und Geräte-Fenster. Beim Verschieben rastet das Widget an den Bildschirmrändern ein.', 'Click the widget once, then: ← / → other room · D simple view or details · + / − bigger or smaller · F5 refresh now · Ctrl+C copy readings · Ctrl+Shift+C all rooms · G open Home Assistant · L language · O transparency · P always on top · W weather · E save CSV · U check for updates · Home / End first / last room · Ctrl+Shift+S save picture · Ctrl+Shift+D copy diagnostics · 1–9 pick a room · hover the curve for time and value · Q quiet on/off · N quiet until tomorrow morning · T switch theme · Y shapes next to colours · H hide to the tray · R refresh · A last alerts · M mascot or emoji faces · F1 or ? help · Esc closes help and the device panel. When you move the widget it snaps to the screen edges.')
    week_tag = @(' · Woche: {0} %', ' · week: {0} %')
    sz_tip_s = @('Klein', 'Small')
    sz_tip_m = @('Normal', 'Normal')
    sz_tip_l = @('Groß (Strg + Mausrad: noch größer)', 'Large (Ctrl + mouse wheel: even larger)')
    sz_tip_c = @('Kompakt: nur Ring und Rat', 'Compact: ring and advice only')
    sz_tip_p = @('Pille: ganz klein, bleibt sichtbar', 'Pill: tiny, stays visible')
    time_tip = @('Zeit der letzten Aktualisierung · F5 aktualisiert sofort', 'Time of the last refresh · F5 refreshes now')
    drawer_close_tip = @('Geräte-Fenster schließen (Esc)', 'Close the device panel (Esc)')
    tab_tip = @('Geräte öffnen', 'Open devices')
    help_close_tip = @('Hilfe schließen (Esc)', 'Close help (Esc)')
    m_adv = @('Erweitert', 'More')
    m_copy_all = @('Alle Räume kopieren', 'Copy all rooms')
    house_bad = @('{0} von {1} Räumen schlecht', '{0} of {1} rooms poor')
    house_mid = @('{0} von {1} Räumen mittel', '{0} of {1} rooms fair')
    house_ok = @('alle {1} Räume gut', 'all {1} rooms good')
    sr_card = @('Luftwächter, {0}: {1}. {2}', 'Luftwächter, {0}: {1}. {2}')
    m_copy = @('Werte kopieren', 'Copy readings')
    news_h = @('Neu in Version {0}', 'New in version {0}')
    m_bigger = @('Größer anzeigen', 'Make bigger')
    m_smaller = @('Kleiner anzeigen', 'Make smaller')
    upd_tip = @('Zuletzt geprüft: {0} · nächste Prüfung in ca. {1} Min.', 'Last checked: {0} · next check in about {1} min')
    upd_tip_new = @('Neue Version {0} wartet · Klicken zum Ansehen', 'New version {0} is waiting · click to view')
    upd_tip_never = @('Noch nicht geprüft · Klicken zum Prüfen', 'Not checked yet · click to check')
    upd_balloon = @('Luftwächter {0} ist da. Auf „Update“ klicken.', 'Luftwächter {0} is available. Click Update.')
    upd_btn = @('⟳ Update', '⟳ Update')
    upd_new = @('⬆ {0} verfügbar', '⬆ {0} available')
    upd_title = @('Neue Version verfügbar', 'New version available')
    upd_sub = @('Installiert: {0}   ·   Neu: {1}', 'Installed: {0}   ·   New: {1}')
    upd_hist = @('Versionsverlauf', 'Version history')
    upd_cur = @('Version {0}.x · alle Änderungen', 'Version {0}.x · all changes')
    upd_prev = @('Frühere Hauptversionen', 'Earlier major versions')
    upd_close = @('Schließen', 'Close')
    upd_what = @('Das ist neu:', 'What is new:')
    upd_nonotes = @('(Keine Änderungsnotizen angegeben.)', '(No release notes provided.)')
    upd_yes = @('Jetzt aktualisieren', 'Update now')
    upd_no = @('Später', 'Later')
    upd_none = @('Du hast die neueste Version ({0}).', 'You are on the latest version ({0}).')
    upd_fail = @('Die Update-Suche hat nicht geklappt. Bitte später erneut versuchen.', 'The update check failed. Please try again later.')
    upd_dlfail = @('Das Update konnte nicht geladen oder geprüft werden. Es wurde nichts geändert.', 'The update could not be downloaded or verified. Nothing was changed.')
    upd_notinst = @('Updates funktionieren nur in der installierten Version. Bitte zuerst Installieren.bat ausführen.', 'Updates only work in the installed copy. Please run Installieren.bat first.')
    ver_tip = @('Version · Klick: alle Versionen auf GitHub', 'Version · click: all versions on GitHub')
    tagline_s = @('von Dan Stasiak', 'by Dan Stasiak')
    tagline = @('frei & quelloffen · von Dan Stasiak', 'free & open source · by Dan Stasiak')
    copy_tip = @('Freie Software (MIT) · Quellcode auf GitHub', 'Free software (MIT) · source code on GitHub')
    h12 = @('Über Luftwächter · freie Software', 'About Luftwächter · free software')
    b12 = @('Luftwächter ist freie Software unter der MIT-Lizenz: Du darfst es kostenlos nutzen, ändern und weitergeben. Der Hinweis auf den Urheber (Dan Stasiak) muss dabei erhalten bleiben. Quellcode, Änderungsliste (Changelog), Fehlermeldungen und Verbesserungsvorschläge: {0}', 'Luftwächter is free software under the MIT License: you may use, modify and share it free of charge. The notice crediting the author (Dan Stasiak) must be kept. Source code, changelog, bug reports and ideas: {0}')
    h13 = @('Updates', 'Updates')
    b13 = @('Der Knopf "⟳ Update" unten rechts fragt GitHub, ob es eine neuere Version gibt. Du siehst die Änderungen und entscheidest, ob aktualisiert wird. Danach tauscht sich das Programm selbst aus und startet neu. Deine Einstellungen und dein Zustand bleiben erhalten; die alte Version liegt als Sicherung im Programmordner. Alle paar Stunden wird still im Hintergrund geprüft, der Knopf wird dann grün.', 'The "⟳ Update" button at the bottom right asks GitHub whether a newer version exists. You see the changes and decide whether to update. The program then replaces itself and restarts. Your settings and state are kept; the old version is stored as a backup in the program folder. A silent check runs every few hours; the button then turns green.')
    h14 = @('Einrichtung (config.json)', 'Setup (config.json)')
    b14 = @('Normalerweise reicht der Assistent (Rechtsklick, "Mit Home Assistant verbinden…"). Weitere Einstellungen in config.json (Rechtsklick, "Konfiguration öffnen"): defaultRoom = Startraum, place = Ort für die Wetterzeile, footer = Quellenhinweis, roomShort = Kurznamen der Räume, weatherEntity = bestimmte Wetter-Entität. Alternativ zum Direktanschluss: url und switchUrl für einen eigenen Server. Nach dem Speichern das Programm neu starten.', 'Normally the assistant is enough (right-click, "Connect to Home Assistant…"). More settings in config.json (right-click, "Open configuration"): defaultRoom = start room, place = location for the weather row, footer = source note, roomShort = short room names, weatherEntity = a specific weather entity. As an alternative to the direct connection: url and switchUrl for your own server. Restart the program after saving.')
    help_title = @('Hilfe', 'Help')
    h1 = @('Wofür ist das?', 'What is this?')
    b1 = @('Luftwächter zeigt dir, wie gut die Luft in einem Raum ist, und sagt dir in einfachen Worten, ob du lüften sollst. Dazu kommen das Wetter draußen und die Geräte im Raum. Es zeigt alle Räume, die dein Server liefert.', 'Luftwächter shows how good the air in a room is and tells you in plain words whether you should ventilate. It also shows the weather outside and the devices in the room. It shows all rooms your server provides.')
    h2 = @('Farben und Ring', 'Colors and ring')
    b2 = @('Grün = gut, gelb = mittel, rot = schlecht. Die Farbe richtet sich nach dem schlechtesten der vier Messwerte. Der Ring zeigt den CO₂-Wert: je voller, desto besser. Grenzen: CO₂ unter 1000 ppm ist gut, bis 1500 mittel, darüber schlecht. Feinstaub unter 20 µg ist gut, bis 50 mittel. Temperatur 17–23 °C und Luftfeuchte 30–60 % sind gut. In allen Räumen gelten dieselben Grenzen. Ist Luftwächter auch in Home Assistant installiert, gelten die Grenzen, die dort eingestellt sind.', 'Green = good, yellow = fair, red = poor. The color follows the worst of the four readings. The ring shows the CO₂ value: the fuller, the better. Limits: CO₂ below 1000 ppm is good, up to 1500 fair, above that poor. Fine dust below 20 µg is good, up to 50 fair. Temperature 17–23 °C and humidity 30–60 % are good. The same limits apply in every room. If Luftwächter is also installed in Home Assistant, the limits set there count.')
    h23 = @('Blattwächter und Wasserwächter', 'Blattwächter and Wasserwächter')
    b23 = @('Luftwächter hat zwei Geschwister: Blattwächter kümmert sich um Pflanzen, Wasserwächter ums Gießen. Sind sie in deinem Home Assistant installiert, stehen oben rechts ihre kleinen Gesichter. Sie zeigen, wie es dort steht. Ein gelber oder roter Punkt heißt: Schau mal nach. Ein Klick öffnet den Wächter im Browser. Fährst du mit der Maus darüber, steht da, was los ist. Du siehst keine Gesichter? Dann ist keiner der beiden installiert, oder das Widget läuft nicht direkt mit Home Assistant.', 'Luftwächter has two siblings: Blattwächter looks after plants, Wasserwächter after watering. If they are installed in your Home Assistant, their small faces are at the top right. They show how things stand there. A yellow or red dot means: have a look. A click opens the guardian in the browser. Hover to read what is going on. You see no faces? Then neither of them is installed, or the widget is not connected directly to Home Assistant.')
    h3 = @('Der Rat: lüften oder nicht', 'The advice: ventilate or not')
    b3 = @('Oben links wechselt der Knopf „Details“ / „Einfach“ zwischen der ruhigen Ansicht (nur Gesicht, Satz und Räume) und allen Werten. Das große Feld sagt, was zu tun ist: Fenster öffnen, offen lassen, schließen oder noch warten (z. B. bei Unwetter). Ist das Fenster offen, zeigt ein Balken, wie lange noch gelüftet werden soll. In Räumen ohne Fensterkontakt tippst du auf das Feld: Dann startet ein Lüftungs-Timer, und am Ende kommt ein Ton. Nach dem Lüften steht kurz da, wie sich der CO₂-Wert verbessert hat. Nachts (22–7 Uhr) ist das Fenster abgedunkelt, und es gibt keinen Hinweiston.', 'The button at the top left ("Details" / "Simple") switches between the calm view (just the face, one sentence and the rooms) and all values. The large panel tells you what to do: open the window, keep it open, close it, or wait a bit (for example during a storm). When the window is open, a bar shows how much longer to ventilate. In rooms without a window contact, tap the panel: a ventilation timer starts and a sound plays at the end. After ventilating, the panel briefly shows how the CO₂ value improved. At night (22:00–07:00) the window is dimmed and there is no alert sound.')
    h4 = @('Kurve, Trend und Tagesbilanz', 'Curve, trend and daily summary')
    b4 = @('Die Kurve zeigt den CO₂-Verlauf der letzten 3 Stunden; die Linie markiert 1000 ppm. Ein Tipp auf die Kurve wechselt zu 24 Stunden, ein weiterer zu 7 Tagen und dann wieder zurück. Links daneben steht der Trend (steigt, sinkt, stabil) und, wenn möglich, eine Prognose, z. B. wann die Luft wieder gut ist. Die Tagesbilanz nennt Höchstwert, Durchschnitt und den Anteil der Zeit unter 1000 ppm. Die Werte werden auf deinem PC gesammelt und bleiben beim Neustart erhalten. Tippe auf einen der vier Werte (CO₂, Feinstaub, Temperatur, Luftfeuchte), dann zeigt die Kurve diesen Wert. Rechtsklick auf einen Wert öffnet seine Erklärung.', 'The curve shows the CO₂ history of the last 3 hours; the line marks 1000 ppm. Tap the curve to switch to 24 hours, again for 7 days, and once more to go back. The trend (rising, falling, steady) and, when possible, a forecast such as when the air will be good again, appear under the ring. The daily summary gives the peak, the average and the share of time below 1000 ppm. The data is collected on your PC and kept across restarts. Tap one of the four values (CO₂, fine dust, temperature, humidity) and the curve shows that value instead. Right-click a value to open its explanation.')
    h19 = @('CO₂ (Kohlendioxid)', 'CO₂ (carbon dioxide)')
    b19 = @('Was es ist: CO₂ entsteht beim Atmen. Draußen liegt es bei etwa 420 ppm. In Räumen steigt es, wenn Menschen atmen und frische Luft fehlt. In diesen Mengen ist es nicht giftig, aber ein guter Anzeiger für verbrauchte Luft: Ab etwa 1000 ppm werden viele müde und unkonzentriert, Kopfschmerzen sind möglich.
Im Widget: unter 1000 ppm gut, bis 1500 mittel, darüber schlecht.
Häufige Ursachen für schlechte Werte: mehrere Personen im Raum, geschlossene Fenster und Türen (besonders nachts im Schlafzimmer), ein kleiner Raum, Gasherd oder offene Flamme, Kerzen, Kamin oder Holzofen, zu seltenes Lüften.
Was hilft: Stoßlüften, also Fenster ganz öffnen, 5 bis 10 Minuten, am besten gegenüberliegende Fenster für Durchzug. Im Schlafzimmer nachts ein Fenster gekippt oder die Tür einen Spalt offen lassen.', 'What it is: CO₂ is produced when we breathe. Outdoors it is about 420 ppm. Indoors it rises when people breathe and fresh air is missing. At these levels it is not toxic, but it is a good indicator of stale air: from about 1000 ppm many people feel tired and unfocused, and headaches are possible.
In the widget: below 1000 ppm good, up to 1500 fair, above that poor.
Common causes of poor readings: several people in the room, closed windows and doors (especially in a bedroom at night), a small room, a gas stove or open flame, candles, a fireplace or wood stove, ventilating too rarely.
What helps: air out in bursts, meaning open the window fully for 5 to 10 minutes, ideally opposite windows for a draft. In a bedroom at night, leave a window tilted or the door slightly open.')
    h20 = @('Feinstaub (PM2.5)', 'Fine dust (PM2.5)')
    b20 = @('Was es ist: winzige Partikel in der Luft, kleiner als 2,5 Tausendstel Millimeter, gemessen in µg pro m³. Sie dringen tief in die Lunge ein und können die Atemwege reizen; bei Dauerbelastung steigt das Risiko für Herz und Lunge.
Im Widget: unter 20 µg gut, bis 50 mittel, darüber schlecht. Zum Vergleich: Die WHO empfiehlt im Tagesmittel höchstens 15 µg.
Häufige Ursachen für schlechte Werte: Kochen und Braten, Toasten, Backofen, Kerzen, Räucherstäbchen, Kamin oder Holzofen, Rauchen und Dampfen, Staubsaugen (vor allem ohne gutes Filter), Staubwischen und Bettenmachen, Reinigungs- und Haarsprays, 3D-Drucker und Laserdrucker. Auch von draußen kann Staub kommen: Verkehr, Holzfeuer in der Nachbarschaft, Silvesterfeuerwerk, Pollen oder Saharastaub.
Hinweis: Optische Sensoren können Wasserdampf (Duschen, Kochen) manchmal als Staub messen. Kurze Spitzen sind dann nicht immer echter Staub.
Was hilft: beim Kochen Dunstabzug an und Fenster auf, auf Kerzen und Räucherwerk verzichten, bei hoher Belastung draußen die Fenster zu lassen (genau das rät dir das Widget), einen Staubsauger mit HEPA-Filter nutzen, bei Bedarf ein Luftreiniger mit HEPA-Filter.', 'What it is: tiny particles in the air, smaller than 2.5 thousandths of a millimeter, measured in µg per m³. They reach deep into the lungs and can irritate the airways; with long exposure the risk to heart and lungs rises.
In the widget: below 20 µg good, up to 50 fair, above that poor. For comparison, the WHO recommends a daily average of at most 15 µg.
Common causes of poor readings: cooking and frying, toasting, the oven, candles, incense, a fireplace or wood stove, smoking and vaping, vacuuming (especially without a good filter), dusting and making beds, cleaning and hair sprays, 3D printers and laser printers. Dust can also come from outside: traffic, wood fires in the neighborhood, New Year''s fireworks, pollen or Saharan dust.
Note: optical sensors can sometimes read water vapor (showering, cooking) as dust. Short spikes are then not always real dust.
What helps: use the extractor hood and open a window when cooking, skip candles and incense, keep windows closed when the outdoor load is high (this is exactly what the widget advises), use a vacuum with a HEPA filter, and if needed an air purifier with a HEPA filter.')
    h21 = @('Temperatur', 'Temperature')
    b21 = @('Was es ist: die Lufttemperatur im Raum in °C. Sie bestimmt vor allem, wie wohl du dich fühlst, und sie beeinflusst die Luftfeuchte.
Im Widget: 17 bis 23 °C gut, 13 bis 25 °C mittel, kälter oder wärmer schlecht. Gut zu wissen: Zum Schlafen sind 16 bis 18 °C üblich, im Wohnzimmer 20 bis 22 °C. Das Widget bewertet alle Räume gleich.
Häufige Ursachen für zu warm: Sonne durch die Fenster (Südseite, Rollo offen), Computer und Elektrogeräte, viele Personen, Kochen, eine zu hoch gestellte Heizung, Dachgeschoss im Sommer.
Häufige Ursachen für zu kalt: Heizung aus oder zu niedrig, im Winter lange gekippte Fenster, schlecht gedämmte Wände und Fenster, Zugluft.
Hinweis: Steht der Sensor in der Sonne oder direkt neben einer Heizung oder einem Gerät, zeigt er zu viel an.
Was hilft: tagsüber Rollos schließen und im Sommer nachts lüften. Im Winter lieber kurz stoßlüften als lange kippen, dann kühlen Wände und Möbel weniger aus.', 'What it is: the air temperature in the room in °C. It mostly decides how comfortable you feel, and it affects humidity.
In the widget: 17 to 23 °C good, 13 to 25 °C fair, colder or warmer poor. Good to know: 16 to 18 °C is usual for sleeping, 20 to 22 °C for a living room. The widget rates all rooms the same.
Common causes of too warm: sun through the windows (south side, blinds open), computers and electronics, many people, cooking, heating set too high, an attic room in summer.
Common causes of too cold: heating off or too low, windows tilted for long in winter, poorly insulated walls and windows, drafts.
Note: if the sensor sits in the sun or right next to a heater or a device, it reads too high.
What helps: close blinds during the day and ventilate at night in summer. In winter, air out briefly in bursts instead of tilting for long, so walls and furniture cool down less.')
    h22 = @('Luftfeuchte', 'Humidity')
    b22 = @('Was es ist: die relative Luftfeuchte in %. Sie zeigt, wie viel Wasserdampf die Luft im Verhältnis zum Maximum bei der aktuellen Temperatur enthält.
Im Widget: 30 bis 60 % gut, 25 bis 70 % mittel, darüber oder darunter schlecht.
Zu trocken (unter etwa 30 %): trockene Schleimhäute, Reizhusten, gereizte Augen, statische Aufladung. Typische Ursachen: Heizen im Winter (kalte Außenluft wird beim Aufwärmen sehr trocken), Klimaanlage, langes Lüften bei Frost.
Zu feucht (dauerhaft über 60 %): Kondenswasser an Fenstern, Hausstaubmilben und Schimmel, vor allem an kalten Wänden und hinter Möbeln. Ab etwa 70 % über längere Zeit wächst die Schimmelgefahr deutlich. Typische Ursachen: Duschen und Baden, Kochen, Wäsche in der Wohnung trocknen, viele Zimmerpflanzen, viele Personen, zu seltenes Lüften, schwüles Wetter, Kellerräume.
Was hilft bei zu feucht: nach dem Duschen oder Kochen sofort stoßlüften (Tür zum Rest der Wohnung zu lassen), Möbel mit etwas Abstand zu kalten Außenwänden stellen, Wäsche wenn möglich anderswo trocknen. Bei zu trocken: regelmäßig stoßlüften, Zimmerpflanzen oder einen sauber gehaltenen Luftbefeuchter nutzen, Heizung nicht zu hoch stellen.', 'What it is: relative humidity in %. It shows how much water vapor the air holds compared to the maximum at the current temperature.
In the widget: 30 to 60 % good, 25 to 70 % fair, above or below that poor.
Too dry (below about 30 %): dry mucous membranes, irritating cough, irritated eyes, static electricity. Typical causes: heating in winter (cold outdoor air becomes very dry when warmed), air conditioning, ventilating for long in frost.
Too humid (lastingly above 60 %): condensation on windows, dust mites and mold, especially on cold walls and behind furniture. From about 70 % over a longer time the mold risk rises clearly. Typical causes: showering and bathing, cooking, drying laundry indoors, many houseplants, many people, ventilating too rarely, muggy weather, basement rooms.
What helps when too humid: air out in bursts right after showering or cooking (keep the door to the rest of the home closed), keep furniture a little away from cold outer walls, dry laundry elsewhere if possible. When too dry: air out regularly, use houseplants or a well-kept humidifier, do not set the heating too high.')
    help_expand = @('Alle aufklappen', 'Expand all')
    help_collapse = @('Alle zuklappen', 'Collapse all')
    help_now = @('jetzt {0} {1} ({2})', 'now {0} {1} ({2})')
    h5 = @('Die vier Messwerte', 'The four readings')
    b5 = @('CO₂ (ppm), Staub (Feinstaub PM2.5 in µg), Temperatur (°C) und Feuchte (%). Der Punkt vor jedem Wert zeigt seine Farbe. Was die Werte bedeuten und woher schlechte Werte kommen, steht in den vier Abschnitten direkt darunter.', 'CO₂ (ppm), dust (fine dust PM2.5 in µg), temperature (°C) and humidity (%). The dot in front of each value shows its color. What the values mean and where poor readings come from is explained in the four sections right below.')
    h6 = @('Räume wechseln', 'Switching rooms')
    b6 = @('Tippe oben auf den Raumnamen oder auf einen Raum in der Zeile darunter. Dann zeigt alles den gewählten Raum: Messwerte, Rat, Kurve und Geräte. Die Punkte in der Raumzeile zeigen auf einen Blick, wie es überall im Haus steht. Dein Raum wird beim Neustart wieder geladen.', 'Tap the room name at the top or a room in the row below. Everything then shows the chosen room: readings, advice, curve and devices. The dots in the room row show at a glance how every room in the house is doing. Your room is restored after a restart.')
    h7 = @('Wetter', 'Weather')
    b7 = @('Die blaue Zeile zeigt das Wetter draußen. Mit "Mehr" siehst du Wind, Feuchte, Wolken, Druck und einen Lüftungstipp, mit "Weniger" klappt es wieder zu.', 'The blue row shows the weather outside. "More" reveals wind, humidity, clouds, pressure and a ventilation tip; "Less" folds it back.')
    h8 = @('Geräte-Fläche', 'Device panel')
    b8 = @('Der Pfeil am rechten Rand öffnet die Geräte des Raums. Licht und schaltbare Steckdosen schaltest du per Tippen. Bei Steckdosen mit Messung wird nur der Verbrauch in Watt gezeigt. Heizung: mit − und + in 0,5-Grad-Schritten (16–24 °C). Rollo: ▲ auf, ■ stopp, ▼ zu. Welche Geräte erscheinen, legt dein Server fest (Freigabeliste).', 'The arrow on the right edge opens the devices of the room. Tap to switch lights and switchable plugs. Plugs with metering only show the power in watts. Heating: − and + in steps of 0.5 degrees (16–24 °C). Blinds: ▲ open, ■ stop, ▼ close. Which devices appear is decided by your server (allow-list).')
    h9 = @('Größen und Pille', 'Sizes and pill')
    b9 = @('S, M und L ändern die Größe, "kompakt" blendet die Details aus, und "Pille" schrumpft alles zu einem kleinen Farbpunkt mit Raum und CO₂-Wert. Doppelklick auf die Pille macht das Fenster wieder groß.', 'S, M and L change the size, "compact" hides the details, and "Pill" shrinks everything to a small color dot with room and CO₂ value. Double-click the pill to expand the window again.')
    h10 = @('Fenster und Rechtsklick', 'Window and right-click')
    b10 = @('Zum Verschieben das Fenster irgendwo anfassen und ziehen. Doppelklick aktualisiert sofort (sonst automatisch alle paar Sekunden). Rechtsklick öffnet das Menü: aktualisieren, immer im Vordergrund, Hinweiston, Fenster zurücksetzen, Protokoll, Hilfe und Beenden. Luftwächter startet mit Windows und stellt Position, Größe, Raum und Sprache wieder her. Das Fenster verhält sich wie jedes andere Fenster: Es kann hinter anderen Programmen verschwinden und ist in der Taskleiste. Wer es immer sichtbar haben will, schaltet im Menü "Immer im Vordergrund" ein. Wenn gelüftet werden soll, holt es sich kurz nach vorn (abschaltbar).', 'Grab the window anywhere and drag to move it. Double-click refreshes immediately (otherwise it refreshes automatically every few seconds). Right-click opens the menu: refresh, always on top, sound, reset window, log, help and quit. Luftwächter starts with Windows and restores position, size, room and language. The window behaves like any other window: it can go behind other programs and has a taskbar button. If you want it always visible, switch on "Always on top" in the menu. When ventilation is needed it briefly comes to the front (can be switched off).')
    h11 = @('Wenn etwas nicht klappt', 'If something does not work')
    b11 = @('Steht dort "Offline" oder "Keine Verbindung", erreicht dein PC den Server gerade nicht (Internet, VPN?). Es wird weiter versucht. Fehler werden im Protokoll gesammelt: Rechtsklick, dann "Protokoll öffnen". Die Version steht unten rechts. Die Sprache stellst du oben mit "DE | EN" um. Steht dort „Home Assistant startet gerade“, wartet das Widget, bis alles wieder da ist, und zeigt so lange die letzten Werte.', 'If it says "Offline" or "No connection", your PC cannot reach the server right now (internet, VPN?). It keeps trying. Errors are collected in the log: right-click, then "Open log". The version is shown at the bottom right. Change the language at the top with "DE | EN". If it says "Home Assistant is starting", the widget waits until everything is back and shows the last values until then.')
}
function T([string]$k, $a = $null, $b = $null, $c = $null) {
    $idx = 0; if ($state.lang -eq 'en') { $idx = 1 }
    $s = $k; if ($script:Strings.ContainsKey($k)) { $s = [string]$script:Strings[$k][$idx] }
    if ($null -ne $a) { $s = $s.Replace('{0}', [string]$a) }
    if ($null -ne $b) { $s = $s.Replace('{1}', [string]$b) }
    if ($null -ne $c) { $s = $s.Replace('{2}', [string]$c) }
    return $s
}

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Luftwächter" SizeToContent="WidthAndHeight"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="NoResize" ShowInTaskbar="True" Topmost="False" FontFamily="Segoe UI Variable Text, Segoe UI"
        UseLayoutRounding="True" SnapsToDevicePixels="True" RenderOptions.ClearTypeHint="Enabled"
        TextOptions.TextFormattingMode="Display" TextOptions.TextRenderingMode="ClearType" TextOptions.TextHintingMode="Fixed">
<Grid x:Name="Scaler" Margin="16">
<StackPanel Orientation="Horizontal" VerticalAlignment="Top">
  <Border x:Name="Pill" Visibility="Collapsed" CornerRadius="22" Background="#FF1A1931" BorderThickness="2" BorderBrush="#FF8C97A4" Padding="16,7" Cursor="Hand" ToolTip="Doppelklick: wieder groß">
    <StackPanel Orientation="Horizontal"><TextBlock x:Name="PillDot" Text="●" FontSize="20" Foreground="#FF8C97A4" VerticalAlignment="Center"/><TextBlock x:Name="PillText" Text="…" Foreground="White" FontSize="18" FontWeight="Bold" Margin="8,0,0,0" VerticalAlignment="Center"/></StackPanel>
  </Border>
  <Border x:Name="Card" Width="427" CornerRadius="24" Background="#FF1A1931" BorderThickness="2" BorderBrush="#FF8C97A4">
    <Border.Effect><DropShadowEffect x:Name="Glow" BlurRadius="24" ShadowDepth="0" Color="#FF8C97A4" Opacity="0.5"/></Border.Effect>
    <StackPanel>
      <Border x:Name="Band" CornerRadius="22,22,0,0" Background="#FF38346B" Padding="18,12,16,12"><StackPanel>
        <DockPanel>
        <StackPanel x:Name="Fam" DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Top" Margin="8,0,0,0">
          <Border x:Name="FamB" CornerRadius="12" Background="#1FFFFFFF" Padding="7,4" Cursor="Hand" Visibility="Collapsed"><Grid Width="32" Height="42"><Image x:Name="FamBI" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality"/><Ellipse x:Name="FamBD" Width="12" Height="12" Stroke="#FF38346B" StrokeThickness="2" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,-1,-3,0" Visibility="Collapsed"/></Grid></Border>
          <Border x:Name="FamW" CornerRadius="12" Background="#1FFFFFFF" Padding="7,4" Margin="6,0,0,0" Cursor="Hand" Visibility="Collapsed"><Grid Width="32" Height="42"><Image x:Name="FamWI" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality"/><Ellipse x:Name="FamWD" Width="12" Height="12" Stroke="#FF38346B" StrokeThickness="2" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,-1,-3,0" Visibility="Collapsed"/></Grid></Border>
        </StackPanel>
        <Border x:Name="TitleBox" HorizontalAlignment="Left" Background="Transparent" Padding="2,0,0,0">
          <StackPanel>
            <TextBlock x:Name="RoomName" Foreground="White" FontSize="30" FontWeight="Bold"/>
            <DockPanel Margin="1,0,0,0"><TextBlock x:Name="RoomSub" Foreground="#FFD9D0FF" FontSize="15" FontWeight="SemiBold"/><TextBlock x:Name="TitleTag" Foreground="#FFC8C5E6" FontSize="12" VerticalAlignment="Bottom" Margin="8,0,0,1" TextTrimming="CharacterEllipsis"/></DockPanel>
          </StackPanel>
        </Border>
        </DockPanel>
        <DockPanel Margin="2,8,0,0">
          <StackPanel x:Name="SzBox" DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
            <Border x:Name="SzBS" CornerRadius="9" Padding="6,2" Cursor="Hand" Background="#00000000"><TextBlock x:Name="SzS" Text="S" Foreground="#FFC0BCE0" FontSize="12"/></Border>
            <Border x:Name="SzBM" CornerRadius="9" Padding="6,2" Cursor="Hand" Background="#00000000"><TextBlock x:Name="SzM" Text="M" Foreground="#FFC0BCE0" FontSize="12"/></Border>
            <Border x:Name="SzBL" CornerRadius="9" Padding="6,2" Cursor="Hand" Background="#00000000"><TextBlock x:Name="SzL" Text="L" Foreground="#FFC0BCE0" FontSize="12"/></Border>
            <Border x:Name="SzBC" CornerRadius="9" Padding="6,2" Cursor="Hand" Background="#00000000"><TextBlock x:Name="SzC" Text="kompakt" Foreground="#FFC0BCE0" FontSize="12"/></Border>
            <Border x:Name="SzBP" CornerRadius="9" Padding="6,2" Cursor="Hand" Background="#00000000"><TextBlock x:Name="SzP" Text="Pille" Foreground="#FFC0BCE0" FontSize="12"/></Border>
          </StackPanel>
          <Border x:Name="BtnHelp" DockPanel.Dock="Left" Width="22" Height="22" CornerRadius="11" Background="#26FFFFFF" Cursor="Hand"><TextBlock Text="?" Foreground="White" FontSize="14" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
          <Border x:Name="BtnLang" DockPanel.Dock="Left" Height="22" CornerRadius="11" Background="#26FFFFFF" Padding="8,0" Margin="6,0,0,0" Cursor="Hand">
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center"><TextBlock x:Name="LangDe" Text="DE" FontSize="12" Foreground="#FFC0BCE0"/><TextBlock Text=" | " FontSize="12" Foreground="#FFC0BCE0"/><TextBlock x:Name="LangEn" Text="EN" FontSize="12" Foreground="#FFC0BCE0"/></StackPanel>
          </Border>
          <Border x:Name="BtnMode" DockPanel.Dock="Left" Height="22" CornerRadius="11" Background="#26FFFFFF" Padding="10,0" Margin="6,0,0,0" Cursor="Hand"><TextBlock x:Name="BtnModeT" Foreground="White" FontSize="12" FontWeight="SemiBold" VerticalAlignment="Center"/></Border>
          <TextBlock x:Name="Time" Foreground="#FFC8C5E6" FontSize="12" Margin="10,0,0,0" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
        </DockPanel>
      </StackPanel></Border>
      <StackPanel Margin="18,2,18,12">
      <Border x:Name="Tour" Visibility="Collapsed" CornerRadius="14" Background="#FF3B3862" Padding="14,10" Margin="0,10,0,0">
        <StackPanel>
          <TextBlock x:Name="TourH" Foreground="White" FontSize="16" FontWeight="Bold" TextWrapping="Wrap"/>
          <TextBlock x:Name="TourT" Foreground="#FFECEAF8" FontSize="14" TextWrapping="Wrap" Margin="0,4,0,8"/>
          <Border x:Name="TourOk" HorizontalAlignment="Right" CornerRadius="12" Background="#FFFF9C66" Padding="18,5" Cursor="Hand"><TextBlock x:Name="TourOkT" Foreground="#FF10281B" FontSize="14" FontWeight="SemiBold"/></Border>
        </StackPanel>
      </Border>
      <Grid Margin="0,10,0,0">
        <Grid.ColumnDefinitions><ColumnDefinition Width="140"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0" HorizontalAlignment="Center">
          <Grid Width="96" Height="96">
            <Ellipse Width="89" Height="89" Stroke="#FF3B3862" StrokeThickness="9"/>
            <Path x:Name="Arc" Stroke="#FF8C97A4" StrokeThickness="9" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Margin="6,6,0,0" HorizontalAlignment="Left" VerticalAlignment="Top"/>
            <Image x:Name="FaceImg" Width="66" Height="66" HorizontalAlignment="Center" VerticalAlignment="Center" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality" Visibility="Collapsed"/>
            <TextBlock x:Name="Face" FontFamily="Segoe UI Emoji" FontSize="32" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="White"/>
          </Grid>
          <TextBlock x:Name="Level" FontSize="24" FontWeight="Bold" HorizontalAlignment="Center" Foreground="#FF8C97A4"/>
          <TextBlock x:Name="Trend" FontSize="12" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" MaxWidth="136" Foreground="#FFC8C5E6"/>
        </StackPanel>
        <Border x:Name="Panel" Grid.Column="1" CornerRadius="16" Background="#FF29264C" Padding="12" Margin="4,0,0,0">
          <DockPanel VerticalAlignment="Center">
            <Grid Width="58" Height="58" DockPanel.Dock="Left" Margin="0,0,12,0" VerticalAlignment="Top">
              <Canvas x:Name="IcClosed" Width="58" Height="58">
                <Rectangle Canvas.Left="7" Canvas.Top="6" Width="44" Height="46" RadiusX="3" RadiusY="3" Stroke="#FF000000" StrokeThickness="4"/>
                <Path Data="M29,6 L29,52 M7,29 L51,29" Stroke="#FF000000" StrokeThickness="3"/>
                <Ellipse Canvas.Left="32.4" Canvas.Top="26.4" Width="5.2" Height="5.2" Fill="#FF000000"/>
              </Canvas>
              <Canvas x:Name="IcOpen" Width="58" Height="58" Visibility="Collapsed">
                <Rectangle Canvas.Left="7" Canvas.Top="6" Width="44" Height="46" RadiusX="3" RadiusY="3" Stroke="#FF000000" StrokeThickness="4"/>
                <Path Data="M7,6 L26,12 L26,46 L7,52 Z" Fill="#FF000000" Opacity="0.85"/>
                <Rectangle Canvas.Left="30" Canvas.Top="14" Width="17" Height="30" Fill="#FF000000" Opacity="0.25"/>
                <Path Data="M36,22 L44,22 M36,28 L44,28" Stroke="#FF000000" StrokeThickness="3" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
              </Canvas>
            </Grid>
            <StackPanel VerticalAlignment="Center">
              <TextBlock x:Name="Headline" Foreground="White" FontSize="22" FontWeight="Bold" TextWrapping="Wrap"/>
              <TextBlock x:Name="Detail" Foreground="#FFECEAF8" FontSize="13" TextWrapping="Wrap" Margin="0,3,0,0"/>
              <TextBlock x:Name="DayScore" Foreground="#FFFFFFFF" FontSize="14" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,6,0,0" Visibility="Collapsed"/>
              <Border x:Name="BarTrack" Height="7" CornerRadius="4" Background="#FF3B3862" Margin="0,8,0,0" Visibility="Collapsed"><Border x:Name="BarFill" HorizontalAlignment="Left" CornerRadius="4" Background="#FF7DBB45" Width="0"/></Border>
            </StackPanel>
          </DockPanel>
        </Border>
      </Grid>
      <StackPanel x:Name="Details">
        <Grid x:Name="GrpTiles" Margin="0,10,0,0">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <Border x:Name="SparkBox" Grid.Column="0" CornerRadius="12" Background="#26000000" Padding="8,6" Margin="0,3,6,3" Cursor="Hand" ToolTip="Tippen: 3 Std / 24 Std">
            <StackPanel>
              <Canvas x:Name="Spark" Height="62" ClipToBounds="True"/>
              <DockPanel><TextBlock x:Name="SparkR" DockPanel.Dock="Right" Text="jetzt" Foreground="#FFC0BCE0" FontSize="11"/><TextBlock x:Name="SparkLabel" Text="3 Std · Linie = 1000 ppm" Foreground="#FFC0BCE0" FontSize="11"/></DockPanel>
            </StackPanel>
          </Border>
          <Grid Grid.Column="1" Width="206"><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions><Grid.RowDefinitions><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
            $chipXaml
          </Grid>
        </Grid>
        <TextBlock x:Name="Peak" Foreground="#FFC8C5E6" FontSize="12" Margin="2,2,0,0"/>
        <WrapPanel x:Name="RoomStrip" Margin="0,8,0,0"/>
        <Border x:Name="WLine" CornerRadius="14" Background="#FF232145" BorderBrush="#FF3B3862" BorderThickness="1" Padding="12,8" Margin="0,10,0,0" Cursor="Hand">
          <DockPanel>
            <Border x:Name="WMore" DockPanel.Dock="Right" CornerRadius="10" Background="#FF3B3862" Padding="10,4" Margin="8,0,0,0"><TextBlock x:Name="WMoreT" Text="▾ Mehr" Foreground="White" FontSize="12" FontWeight="SemiBold"/></Border>
            <TextBlock x:Name="WLineText" Foreground="#FFECEAF8" FontSize="14" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
          </DockPanel>
        </Border>
        <Border x:Name="WFull" CornerRadius="16" Background="#FF232145" BorderBrush="#FF3B3862" BorderThickness="1" Padding="12,8" Margin="0,10,0,0" Visibility="Collapsed">
          <StackPanel>
            <DockPanel>
              <Border x:Name="WLess" DockPanel.Dock="Right" CornerRadius="10" Background="#FF3B3862" Padding="10,3"><TextBlock x:Name="WLessT" Text="▴ Weniger" Foreground="White" FontSize="12" FontWeight="SemiBold"/></Border>
              <TextBlock x:Name="WTitleT" Text="DRAUSSEN" Foreground="#FFC8C5E6" FontSize="11"/>
            </DockPanel>
            <Grid Margin="0,6,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="150"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <StackPanel VerticalAlignment="Center">
                <StackPanel Orientation="Horizontal"><TextBlock x:Name="WIcon" FontFamily="Segoe UI Emoji" FontSize="40" Foreground="White" Margin="0,0,8,0"/><TextBlock x:Name="WTemp" Foreground="White" FontSize="34" FontWeight="Bold" VerticalAlignment="Center"/></StackPanel>
                <TextBlock x:Name="WCond" Foreground="#FFECEAF8" FontSize="14"/>
              </StackPanel>
              <Grid Grid.Column="1"><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions><Grid.RowDefinitions><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
                $tileXaml
              </Grid>
            </Grid>
            <Border x:Name="WOutB" CornerRadius="10" Background="#33000000" Padding="4,6" Margin="3,6,3,0" Visibility="Collapsed"><UniformGrid x:Name="WOut" Columns="6"/></Border>
            <Border CornerRadius="10" Background="#33000000" Padding="10,6" Margin="3,6,3,0"><TextBlock x:Name="WTip" Foreground="White" FontSize="13" TextWrapping="Wrap"/></Border>
          </StackPanel>
        </Border>
        <DockPanel x:Name="GrpFoot" Margin="2,8,0,0"><TextBlock x:Name="Ver" Cursor="Hand" DockPanel.Dock="Right" Foreground="#FFC8C5E6" FontSize="11" FontWeight="SemiBold" Margin="8,0,0,0"/><TextBlock x:Name="Footer" Foreground="#FFC0BCE0" FontSize="11" TextTrimming="CharacterEllipsis"/></DockPanel>
        <DockPanel x:Name="GrpUpd" Margin="2,5,0,0">
          <Border x:Name="BtnUpd" DockPanel.Dock="Right" CornerRadius="9" Background="#FF3B3862" Padding="9,2" Margin="8,0,0,0" Cursor="Hand"><TextBlock x:Name="BtnUpdT" Text="⟳ Update" Foreground="White" FontSize="11" FontWeight="SemiBold"/></Border>
          <TextBlock x:Name="Copy" Foreground="#FFC0BCE0" FontSize="11" Cursor="Hand" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/>
        </DockPanel>
      </StackPanel>
      </StackPanel>
    </StackPanel>
  </Border>
  <Border x:Name="Help" Visibility="Collapsed" Width="427" CornerRadius="24" Background="#FF1A1931" BorderThickness="2" BorderBrush="#FF8C97A4">
    <StackPanel Margin="18,14,14,14">
      <DockPanel><Border x:Name="HelpClose" DockPanel.Dock="Right" Width="26" Height="26" CornerRadius="13" Background="#FF3B3862" Cursor="Hand"><TextBlock Text="✕" Foreground="White" FontSize="13" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <TextBlock x:Name="HelpTitle" Foreground="White" FontSize="24" FontWeight="Bold"/></DockPanel>
      <ScrollViewer x:Name="HelpScroll" MaxHeight="470" VerticalScrollBarVisibility="Auto" Margin="0,8,0,0"><StackPanel x:Name="HelpBody" Margin="0,0,10,0"/></ScrollViewer>
      <TextBlock x:Name="HelpVer" Foreground="#FFC0BCE0" FontSize="11" Margin="0,8,0,0"/>
    </StackPanel>
  </Border>
  <Border x:Name="Tab" Width="28" Height="120" CornerRadius="0,16,16,0" Background="#FF29264C" BorderThickness="0,2,2,2" BorderBrush="#FF8C97A4" Margin="-2,0,0,0" VerticalAlignment="Center" Cursor="Hand">
    <Grid><TextBlock x:Name="TabArr" Text="›" Foreground="White" FontSize="24" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/><TextBlock x:Name="TabLbl" Foreground="White" FontSize="13" FontWeight="SemiBold" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"><TextBlock.LayoutTransform><RotateTransform Angle="90"/></TextBlock.LayoutTransform></TextBlock></Grid>
  </Border>
  <Border x:Name="Drawer" Width="340" CornerRadius="0,24,24,0" Background="#FF1A1931" BorderThickness="0,2,2,2" BorderBrush="#FF8C97A4" Margin="-2,0,0,0" Visibility="Collapsed">
    <StackPanel Margin="16,14,16,12">
      <DockPanel><Border x:Name="DrawerClose" DockPanel.Dock="Right" CornerRadius="10" Background="#FF3B3862" Padding="10,0" Cursor="Hand"><TextBlock Text="‹" Foreground="White" FontSize="22" FontWeight="Bold"/></Border>
        <TextBlock x:Name="DrawerTitle" Foreground="White" FontSize="19" FontWeight="Bold" TextTrimming="CharacterEllipsis"/></DockPanel>
      <StackPanel x:Name="DevPanel" Margin="0,6,0,0"/>
    </StackPanel>
  </Border>
</StackPanel>
</Grid>
</Window>
"@

$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xaml)))
$conv = New-Object Windows.Media.BrushConverter
function Brush([string]$hex) { return $conv.ConvertFromString($hex) }
$names = @('Band', 'Fam', 'FamB', 'FamBI', 'FamBD', 'FamW', 'FamWI', 'FamWD', 'FaceImg', 'SzBS', 'SzBM', 'SzBL', 'SzBC', 'SzBP', 'DayScore', 'Tour', 'TourH', 'TourT', 'TourOk', 'TourOkT', 'GrpTiles', 'GrpFoot', 'GrpUpd', 'SzBox', 'BtnMode', 'BtnModeT', 'TabArr', 'TabLbl', 'Scaler', 'Card', 'Ver', 'RoomStrip', 'SparkBox', 'SparkLabel', 'Glow', 'WOut', 'WOutB', 'TitleBox', 'RoomName', 'RoomSub', 'TitleTag', 'Time', 'SzS', 'SzM', 'SzL', 'SzC', 'SzP', 'BtnHelp', 'BtnLang', 'LangDe', 'LangEn', 'WMoreT', 'WLessT', 'WTitleT', 'Help', 'HelpClose', 'HelpTitle', 'HelpScroll', 'HelpBody', 'HelpVer', 'BtnUpd', 'BtnUpdT', 'Copy', 'Pill', 'PillDot', 'PillText', 'Arc', 'Face', 'Level', 'Trend', 'Panel', 'IcClosed', 'IcOpen', 'Headline', 'Detail', 'BarTrack', 'BarFill', 'Details', 'Spark', 'SparkR', 'Peak', 'WLine', 'WMore', 'WLineText', 'WFull', 'WLess', 'WIcon', 'WTemp', 'WCond', 'WTip', 'Footer', 'Tab', 'Drawer', 'DrawerClose', 'DrawerTitle', 'DevPanel')
for ($i = 1; $i -le 4; $i++) { $names += @("C$i", "D$i", "V$i", "K$i", "WK$i", "WV$i") }
$ui = @{}
foreach ($n in $names) { $ui[$n] = $win.FindName($n) }

$grey = '#FF8C97A4'
$script:fails = 0
$script:last = $null
$script:rooms = @()
$script:openSince = $null
$script:openRoom = $null
$script:devSig = ''
$script:pulseOn = $false
$script:prevOpen = $null
$script:curCo2 = $null
$script:ventStartCo2 = $null
$script:sumText = ''
$script:sumUntil = (Get-Date).AddMinutes(-1)
$script:ventEnd = $null
$script:ventLen = 10
$script:ventDone = $false
$script:ventDoneAt = $null
$script:lastAction = $null
$script:lastChime = (Get-Date).AddHours(-2)
$script:lastPop = (Get-Date).AddHours(-2)
$popTimer = New-Object System.Windows.Threading.DispatcherTimer
$popTimer.Interval = [TimeSpan]::FromSeconds(12)
$popTimer.Add_Tick({ $popTimer.Stop(); $win.Topmost = [bool]$state.topmost })
$script:tray = $null
$script:trayIcons = @{}
$script:lastBalloon = (Get-Date).AddHours(-2)
function Exit-App {
    try { Save-State } catch {}
    Close-Tray
    try { $mutex.ReleaseMutex() } catch {}
    [Environment]::Exit(0)
}
function Show-Window {
    try {
        $win.Show()
        if ($win.WindowState -eq 'Minimized') { $win.WindowState = 'Normal' }
        $win.Topmost = $true; $win.Activate() | Out-Null; Fade-In $win 200
        $popTimer.Stop(); $popTimer.Start()
    } catch { Write-Log ('Show-Window: ' + $_.Exception.Message) }
}
$script:mascotB64 = @{
    'gut_f' = (-join @(
        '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'))
    'gut_t' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAACAAAAAgCAMAAABEpIrGAAABgFBMVEUAAADq9/ETOFHF5NeRp6/I19j////Z5+X///9IZnj///+0xckeRFZX',
        'c4SGnab///8jRVw2V2pwiZatusP29/grTWNRtz7///98lZ6jt7zO1ttf0jzd8egkWU1Al0FjfIybtLfe4+c5h0RBXnNTboF9l6C2183Gz9XX',
        '3eLl6ezr7vAvYlUwc0dTc3xMrT9GokFczDy/4dPZ3+Pf5Ofg5ejo6+0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAACoydaeAAAAgHRSTlMA/v///v0P/yr/a/3///6M////+Kv//07//db////////L///////i1sb/////////',
        '//++nr0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMJb',
        'ap0AAAFvSURBVHjatVPXcsMwDAspykvy3k6zd7rX//9aLcU9K07ct/JFdwZIADI1mfxTWY7nWeOw81m50bM3insBPs1fZTjaT7OiKN5wlPCF',
        'RbGevsQDCcsLsywsW2fNbL6eTh/JuYKz1I8kbhd0DLmcT4tZDmYKB7aJOAOASDZuHKOUFfmGhAV+Cjb/AFVnm9scCPPQ9J3EqMoNuCaRi4SZ',
        'ETyRieDAxDJYuG0h+hzkqic0EYO+uNBj8qa3UPsasTvG5YyOPSFVBB6QdiACIkUxJQ6xAoCDInCdAgBPPeEb1UwRk57tu1rHTBFKZVJgR8BL',
        '0tKIeenlnUd9+mRctRPkMCiGjfmvsqhWXxPVWy8VTq53vSPaGAQBVa3aA9tHzfVKZhF1+u0V2Iwli3KwLgJFp/7AGCNc3SxiivwXbvH0dudL',
        'yu0LzJaYOveWfZfXGq/u4+2MWibvbO/mB2fsQZz8eBdV2fibs8J0w70/H20ZDsf/AMKjE9gnZNhLAAAAAElFTkSuQmCC'))
    'blatt_gut' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAAD4AAABUCAMAAADtcHRKAAABgFBMVEUAAADc9NEPNE7+/v685KaO3DxIZ3VLuEP///9th482VmkkR1r///+Y',
        'qLL///////////93lZH///8cRVAtZ0jI1tDP6Mjl6exbdYX///+GpZdWd3uuusPF6bJjfIysyLO4w8q41rSktrfW3OErS2KFmKWZtaYudEh0',
        'uj7CzNInWklBXnOTuJYzhEfc4eVEekZ+kqA7lkZMhUQ+YGxTbYBdgXtnqEEdVEpDp0RihX9xtUCAnpeky5vA2r9Wk0N8xD6Dzj2cwZuq0p4A',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAFB67fAAAAgHRSTlMA///9/////w7///9w/y1Qjf/P////////tf//////////////////////////////',
        '////////////////////////AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAGf2',
        'xvEAAATxSURBVHja5Vhpe6JIEI7V2rG5DxFER1CjxmTMPcfO7Oz1/3/UVjVEulEE82mfZ+uDEcjbdb1VVHl19X+Qoeu5w4+CHY+hTD6GdyaM',
        'zRLwmfsxcCyAJA66uWlZluuUVy5ja8KaADZzWrFWwAoJyNShx6IbBD/eDh7BYF4bOohtwW/AvBcRhcpjSwS//DUYDG4BItYSPIfdwLvcr5jF',
        'Zmj2nwMpZH0L3GUA37b75/02xAOWbAVwNyjlDkSb8w67h+21lGc8YGZASMjRD/qAeRt8yOZwd10KGQC3CHwsP3lr5gMbAJF7gn9H9AhxP+Bx',
        '0E37lRcDPF/vYUT4baHcDLuGDp03CDqS+L30/AW+DorErSattGFo/fcSPyLbb6UDZHvIrFbKWpj5kTR8dH1HyLAw/WsX24l3qH4v8dsRJn0k',
        '3cdT4L6DcmJOAjL3CAb4A16k45jEh6BTvXsYPQifCQ8l6dBymLXXW2H+hMn6Dr9J+PZlRPzJW8vtgPfYrqocKcaD4vhZK4aO62Jre8jtNRrB',
        'SZKcVXS1sBU4TY1mwhRBBvrFt0OXRM9swYKmlsiWIuEYOiMRyxjhgnnYuYZVx40MiuJJwrB8rnsstQcTz3Jd1/Lw9CihPsKO+YNWya4GfL62',
        'Z/nMXnN5xNzOV4UDkS3u6Y7N7LiOHwbUUE2Rq77blR3cLL+JGNN6VPge5fotZrqIZPZkVM6YiY03d3BUPC71RJudljjCJNrL/KG4JDt0Dg2V',
        'HLVILK3RK59ofoOP7CJrN3z+tHw4iY5Q9ytSWMv8BPtzbnOdqGay3tXBlDc+Jj/1lK9klZh87qebZepPX8szeHXEzpZ2+72eAU9a5iayRkXW',
        'UyTzp2FxBPmSlDU0XeAjDolavRZ2d7SpdySLNDFUf0QkbwsknpL4IMJjew0yzlI/4Xzqbxbvt3wwlcS7pLx3gfzExFtK2kzgl8B17R6T8ewu',
        'AicFS3sxbTRvs1oYoyyrw11Nu314lspYmxvVVll0y8ONqVZyFsLT90ccRDYeL0TlzhTSxXi8mYKo7rwpebcwdNU/l+n5dbB/UX5bikqFShsX',
        'OScuCR3XxhSXcY01mWHWEiFCHimXqE3hvIO0eVWemjDnCxW9wSlJJUat4qipKXkDSPhGpwmsDaUSAHZqvU+Q85l6uHZZZE6Bp7Vm5amZo7yA',
        'qfHmF2jPv2ikK0Kvxm6T1lmXKtZ8MmvzoYNdOuyatU9/H72lglxn/Tnp/1bv05J3HUu23zePZtshewIYdzK9/7mWNpk6rNmfKs002k3TCt3n',
        'J9YCC3mrJkuoiRKHuCD6MwVueDRM5nrHwUyWpy2wvip03zi5k5B61fsxXk59FPwrFPRJ5fR+X4FetUtB73SD+1kF7i/MhoVIduvsXMhJvjTu',
        'Q0Fcp/oRmEwXDZOtQ2XLm7jSL003WdA4iidaYdVVU8ph1zyUy/fsohFMZBdnlqEhrW1m1ADuY5fgZ+dil8ij4hUwhc1g50f6YumMToAJHcZt',
        'C4GCH/fr6Kh9l7FoZTazmmryO1x1WSc8OYqmGriPc5O56raMeGQ/fFHAWHNgPnRcZWhKwzHKWLyjf6fKibui5c8VpK90gN4RcxZc8KOLI6dz',
        '4P+gakNO8N7VJYK7wY5wPqnmq8t/sHEPy4DduDi1LHPxG75r406b6+kIzPKLYlZPYRBYV/9d+ReFplxovy3K9AAAAABJRU5ErkJggg=='))
    'wasser_gut' = (-join @(
        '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',
        'HfkP6i9JPKGIOZUAAAAASUVORK5CYII='))
    'mittel_f' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAAJAAAACQCAMAAADQmBKKAAABgFBMVEUAAAD+8NEPNE7+/v713KZUwFn///9NZnX36cr///8lRluxtq84VWmM',
        'lZF2iJD////////////l6ez///+Xp7KImqf///+5xMzKx7T447StusPO1dobRFMsTGFbdIZnfIdQuFjl3MPc4eVBXGxdcXhIp1cudFJkdnql',
        'ppXDzdPX3eE3hlSmq6HWxpvZ070oaFE9k1VTboB4g3siXFFCnFabopq5sZHHu5V/kqDizp58kJ6CjovAv6/l0J8dUFCin4YAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAABOVsdZAAAAgHRSTlMA///+//8N//8v//////9xro//zv//Tv//////////////////////////////////',
        '////////////////////AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAHSk',
        'NPQAAAiTSURBVHja7VzZYqpIEI1A2EFBWaIibolLzHZzc3O3mfn/vxp6g0YalQbRh9RTookcq05tTRU3N1/yJV/yJV/yJV9yushaIvI1INF8',
        'p98XifT9y4JxeuK+dC8Hx8+hmY82mw34QbsQZ7oEyNCbmJGAZSCKzkXwYDgDRciLnrx4CfVAY81toSjuJQBpAI77JrBkJIryRfAMUgjj94fv',
        '9/fT6e10nPw2bJ/VAI9LuDN+nN6mglmttY9nhOG8fL+lBbzkiaLfOp7tGGnn/va2AGjQNqAkS8x1iOdhessGpLUcf1yEJ7XW/Sv+YYoBtell',
        'cmIwxOfUXI+CgBHdC8jL2gTkiGKQ188DMB768RW8MW81MAIFmeCyj8RK78kv/04zbEJSgbSroCH0LwzhHrjbOyE3+EURxV67LqZQBII2eiF4',
        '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'))
    'mittel_t' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAACAAAAAgCAMAAABEpIrGAAABgFBMVEUAAAD+8NETOFD13Kb36cr///+ztq38/P1MZnXFw7EjRVv////Y0rwc',
        'Q1WWprH2+PitusPL09n///////83V2j///9QuFh3ipcxeVJleH2SmY+lppWpraLP1tze4+bl3MP34a8uTmFac4RBXnFVwVple4i6xc3FztTc',
        '4eTl6ezs7vApZVQ1gVVTboFAmVaNnqmboprX3eIpV1tfcnV+h3x/kZ1+kqC6s5e+x87DupzAv6/Z3+Pjz5/o6+0AAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAABF0qLcAAAAgHRSTlMA/////w7+/P///yr///6r+Ptpi/9R/////////9vN//////////jk/8f6//////7/',
        '1v///////9f/////vQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACV6',
        'MCEAAAF7SURBVHjatVPXloIwFDQXCCEhoRcRxd7r9vr/v7WJe1wjim87L+GcmcwtTFqt/4LFmHWHTd6wEF4z3yN0lfNuM8/zdDt+mDUJojhP',
        'V2kKi9q9MPK8KJGdLfk2T8frOLygPX9IOWwm4hAFPB+nawj0KZi9yaZL27an2YjEMXCg2VBzsOyhb8+DT1thOQ/mQSBgEGkGIhuBAtkFR5Eg',
        'sAdtD2HGM+yalVMWEyIB0HYR7Z0FXVqhP5iu45ryHJwXZeE2ugY9nAU+QajCJXaODg4uP6QF10rMYoQcx3VxKQWF+nAR0jf5DeomaTuqNiqJ',
        'qljpU0RcNVkAVQIHQJXqkEQbM97XWzQfhbZqthvUeQMu4uBR/DuAgqxj9jvk4mcyQY4CrGDK+wbtXkbSo52zf98w2pOkFpcp4FN5yXegV88Z',
        '88E90ZL3rzOfCLmFI228gs9uZDV8oe+KNorbvPTA9MkwvshgxhryzhbDuKDPXvObsyJ/FIR332wS1e1/ACgzGYXDXy/tAAAAAElFTkSuQmCC'))
    'blatt_mittel' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAAD4AAABUCAMAAADtcHRKAAABgFBMVEUAAAD+8NEPNE79/v713KaovkQlR1hMZnX///9spUpzhpE4VmnGxLL4',
        '6sr///////////+YqLP///+NlpL///////9mfInN09bl6ey5w8ssTGJbdIZsmEmxtrGuu8PW3eHk3MP447Q4ZkwdQVU0WkvCzNJShUtoeXxu',
        'ikfa1L1CXW2FmKVMdUqOpkakpZRHZ0p+kqC4spaDjYibopumrKbc4eVSbYBdcXldk0p0gX6etETWxpx8kJ6CnEbDupphfkgAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAACh1xVPAAAAgHRSTlMA///9/////xD//////3At0P+P/7RP////////////////////////////////////',
        '////////////////////AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB7s',
        's4AAAATCSURBVHja7VjZduJIDA0lU+XYxjteAgbCEraQpLP2TE/P/P9fjVQ2tstgNzzMOfPQeuFQ+JZU90oqmZub3/bb/jPTnaEdovn+8Hrs',
        '0AW0aZzQR9j9sGP76MXWS7ANkIo7Ju1OpKB3OLLRUex5kymETr4bwMRklY3AaffsgvdZPBaDj36G8EFg/s/mcOgfxksWtcNtSETlxwDXcSAl',
        '8Lhf2BJX24L3waNn5w/j8cN8wZj54UKMK5t+v4K/tMF1MPDZx9vCHpEoAIz8J+H+fF7SB2P7djhGPr4t7Ttj4h1XCDbOY/jJWOq2HT1cMTZH',
        '3Hz+IPEPGD97lq4ZP9Au+Al2K+8UPSKXjC3mFAYRiM43eCR58gPx2a6bDVzix4/4ufx+O0d4f8PZ8pATh6ux25E0IREtI/+O0CWGwStwH8mM',
        'oCvndZdkloFjCAtW1xwJYKL95AX7K04bSOnz7ClU31DGQ0iqOV3+64knjT9vNkQGixLSHCvIddpKM6TKNLisrgiZMMrN7lLyrYfgYTafFY6w',
        'mTESJlWmkSUJCTX1RgtuGikga44PMf44gbOyQRopYeOTf8HRQh93j0e4vIPTxMWoYtkTRLT3JunE2+dhR146zfGxZ+xoxQMvaeJ1F/bIEsVY',
        'mVfFIfixjBPMTdGU36eE/UxANWM0eam1Gj7ycBErY9HQfwgTiuq8JXHq7b0s/ci/Uhzgq9mS1FnqskRGMw3V0E3qDYl3VC16yT7OomP0LZpV',
        'HwKueI1046P9qgkm3cSAzqlKPjUkQkTBW5a9va6PW4lqi5Un4w56PbPR8ULqadywejWzgqNYdJZRcU+s6RmhdnsbIoqpd2Lbp6h+RTBjJpcj',
        'TLya8C7WxrrXYoPsKYiE+AqyMrhAaXlDcj7oXW4BCm/XZONM9K6CcwUu+bzcDGbW4Zhy2bXwoeL9vaJqa81OETMrrthZKyVnI/wt/yEzcn3F',
        'e43KQZCrZ74W3H+xz5rudDsUZ+e7wJoNrPeI8bcq1IWRbQex9WoWBKtpM8ScM5rBGuWKCJqiCuWuGuLVur6GOlMZEhxMm115UExTc/2uJh6l',
        '/64Mp1lx1NTKAC1J067GviVLh89qT6zq9U43o1VPSbSvCp6LUT3w1GhWatoNvsjXtoJnRZkff18rSZdTv1ZKXSV7GwS13e55Y0igsWJxacnd',
        '/31yS9G1fmHWD7Q/mn1a5p24EK3xkwFHh5fLGgaivzVkk9Ill5X8vaYJ5N0/uZwF4yrbVmmzOloSp5/MNGnDPa/6q6gi1zTzjPPcvXL6U+8S',
        '/e2cc7rfp+ykapvH1oj2c86Lbm21U56jUfP4/EjtIvl80OmaQjdaJkOHyla0qa0VoXNwWwfiUdkyz8StkeRs1f4iJe/ZbSuYDm50jMQ6TOtN',
        'pQHWnmgk9jsG4iElTx1fAxNtJrh610Bt04BV4utgQi+SbrSCH2hNdAz6r153bcDOxi3l0Pm5F9OO15jGu+CTAtZeccuL0ISf0AhUR6Pe/OMy',
        'tJzSsLPvSvAPrF0zuRRN+lH18uIAdGtE4Oo3F5sjp3MmfqBrU07w/nV/N4SwIlzwSrtM4eo/LIbly4DX+uLUGYAPCf6RMEp+8ebXxcAkvYqz',
        'poSua9/8f+1fhLBdf77ScBYAAAAASUVORK5CYII='))
    'wasser_mittel' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAAD4AAABUCAMAAADtcHRKAAABgFBMVEUAAAD+8NEPNE77/f713KY/qeBNZnRzhpAlRlv///84Vmr////36sr/',
        '///IxbP///////8rS2L///+wtrKOl5KVprL///+GmaZmfIitusO5xMvN1NgdQFn447PZ5ezl6exld3ucopvBy9LV3OFbdIbk3MOmrac4ms5C',
        'XWukpZRTboEwhrTa0707o9hdcniCi4THvZrUxZx5hH0XSWkbVXcncZoqd6J/k6G6spKh1fHjz558kJ56oLZou+d6xOqJy+2Z0vDAv68AAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAABVj614AAAAgHRSTlMA///9//////9z/w//Lf9Qjv+w////zv//////////////////////////////////',
        '//////////////////////8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAKNG',
        'BCoAAARwSURBVHjazVhpk6JIEB2zsAo55MZzRLxabbune+6ZPWb3//+pzUSBKkWbcr5sRnR0CDzy5Z3Fu3f/X7Fd+3fQIWP+/fAeGySsd7dy',
        'NgYYs3v5hywACFh4L/UhoIj76NtsBDBK8O8u+iEzYc8YB/Me+h5RnzE2I/qePvUFQMJQkP5Cm76PXt+yQiz0vq+rfACwPMKXRMPWVD5Fk08i',
        '0Hu+tvJZCZ/pqvcxaJVyUh9o5U46lpQX6hdpe7SLMec1+sc/FnJxNbLdhD9LzX93u92vWux9BvDQ/evHjM1+dUkeADR8H04AnrqSPAFM2id+',
        'OiHtkqD2SapRbACPMvwRyYcarrPgiwz/ApaG6yhw0weFuxQ4txdeL2C354cpQ+M/Vc57+oTlk9oVNZZdoeL6KZXYYpRQm3usDMeGdVLopSwy',
        'YcKuTIXlIIBaPj8+fP2M/wcYddv1evjAhAOVcpPFLLKOMNPi1rR6STCp8ne8x9+rjF2wt3ssoxdb38ZlsSzE8W3WSgwGA7HiZvFrxCZBcl4C',
        'PRZNiaUqs4SDLNMhMQkuSsClri6xlGQ8EHvLhGAvNstT+V+UQJpNMTVayZhozEKV+r5ojctRQkaKQTK+ho7Qszg50/MsT1hiyXZaoukVK7yx',
        'pofPJrkQUEZta5av4IOFjF3QM89Ox0QfqyNpRHHmeX/dKeQQxaXP+bckGi0WkTheiPEuh6EcOZdGEsROR5V+PjeVuIH54UA35tgKPXWaTvud',
        'JllH4miLyUVcPhIrgaepYB46N2TdV5jFMJXgHuZR3NEQVXsPw7bRgQtMsdp2PwOIfgOuq131PJHPjzecfi7m6ON/FVc5UTznc7EpHfiMcFcZ',
        'SifXYZbEmygeBtNhFcjoGRM4j3bxFvjxCoeVBPewMYtTpjilPouXcODlm5x+CR8q8C0MdWyniWurA7myMxdc5JOz9I2HXNTepZKR1g3avpw6',
        'J4pdVPKd81xcqmJrnNV7ihXTl8JCMpe5kuTV7w1AFp4N9F2tzFR0nfjw+v75rkOul3znxJwr9bfjPK+NeW8pcSPf4e7W1u3vX5GauqhRm26Z',
        '9Y7x4aJP0xY5bwc3DBO5e2dTQkihu0ndeKEDTsM6k7dCG3NsNX7DPmI5bdCvNAndppNLruZ1JaVXHEQbHJWHjevQVFbfr+VQ+hzlhSaM27CD',
        'o/XiDeIo1pWjkUfja/0W+iO5vWk7tlNsmNy5mizGifrwynbrUtk203eOqiljTJZeXSZ5Y+pWYPT6FerH3KEz76HZ6JPht060hffNdZPRJFj2',
        'nKU3T54jFV/zNozvQNuPfXuXlvEymNBm9taJplesPusLsLHDy8u3z0M+w0Zo9mWPlehZm5O0T+GHnQImnwezdicCn+yHuQT+uUV01vYU32NL',
        'jP/2Z4l+wcbNs/bfALxi+zNPBmBnhD+YxikSy4eO0MBfsblQ2xiz0Nb83DQhXEyqkbhva3/6KCKAK3zE9D99IAGfZbhmDzNN4nUDSNlofJfq',
        'MoSpvtU68h8Om0+RLEOi9gAAAABJRU5ErkJggg=='))
    'schlecht_f' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAAJAAAACQCAMAAADQmBKKAAABgFBMVEUAAAD+4dsPNE77/P31vrNBsGpRZnjx19L///84VWpseYYkRFt0hpT/',
        '//8uTGKKmqaup6zl6uxGW23////////Rxsj///////+Xp7K5xMywsritusPLuLkodFz///9bdIbN1dqLipLpzciRkpsaQ1Xc4uaxl5fPqaQd',
        'V1UiZljW3eI8p2c2l2RTboBoa3hocX4ximD2w7kugl99kqDFoZ6HfIOhnqRArml8kJ6ljY/Pv8CAeH/Cn5wAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAACb/A4QAAAAgHRSTlMA///+/////w3/////MP//////js//rm////////9O////////////////////////',
        '////////////////AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAO5F',
        'TyEAAAklSURBVHja7VvpdrI6FFWwDAFBUFSQOtuqtXb8xnvf/7luyMQYIKi1a133r67KsDlzTk5arRtuuOGGG2644YYbbrjhhhtu+D+jO+oP',
        'B7IsD4b90VS7NhttFHFJYDDqXpGU1o+ZzB32Z797JT5T/H5/bCqWBLHWnyeEknY98diGlILpXYmSFhmPY0p5WGNEaXRGSprWhdDKnthFypKK',
        'YQXIvs/ASJuO+km3iVy5y+VDxbPe3b+/vt7vdltGSUfG1D01oGRcmNHKuU2kL8fF794d7hie3hmnGVLbKQElScHZz+d7J/mf/jR59RD+x8J0',
        'nu4yeF8TIe3hRUPtRDrOxJ7pTPCGO/uYMF5DZqbR1Qq64v4uj6d7cvuksSEROt6HXmSiuhk4THlRctAib0c/He4K8UQU9xF9RoP4hkxnbxoS',
        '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',
        'vO4a6KNvAAAAAElFTkSuQmCC'))
    'schlecht_t' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAACAAAAAgCAMAAABEpIrGAAABgFBMVEUAAAD+4dv4+vwUOFHy2NT////UyMl3h5Wyqa0jRVtMZXhqd4WTm6St',
        'usPxvLL////Ft7gcQ1b3+PmVprH///9EXHCvmJmxsbfjzsv////9/f02U2iQi5KQk5zn7O8jZFkxiWG6xc3Q19zM1dre4+ba4eUtTGEtgF83',
        'mGRbc4WhnqQeWFZTboFBsGp8kZ3LqKXX3eLY3uLl6ewqeV09pmhAr2lgb35+kqD2wbfo6+3s8PIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAABEHC4lAAAAgHRSTlMA//3//w/5///////++v8q//+s/lH///3/aY7////////52/3Q///////////////W',
        '98b///////+92AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAND1',
        'bXwAAAGGSURBVHja1ZPndoQgEIVXBumsXde2vaf38v4PFtCcYDbJ/s89Bz16P4aBGUajfys/8M/aFUn0XXzC+GUVx1Vq/vprHs0uoCblAPFj',
        'feARXMrktnrns/l8vt9FNP3yA3RJF1OE0IJmooaH3W6+f5o5wEcHjTarO2Q13Vxf7K+uHmcidgESmoGVUCvLJFEUASCXQkkjWhA8CVkrMyGE',
        'IRmO1i7FJZ94nbAdJCT2vV26LRSy9wkxD4b7D37rAC3MRBwq1jlH1kUYLkFqzzN20c/FjLVmSbh3wBtYI6xVBwhhwQm4XY4qsEmG0HbAM1ig',
        'Ee4cR2UtLUEwxt2wdJYMKhEoflQhUZRSRSVlJGxyWA5LGXM2KWSC+rNWNBznohwCQZJ5XrvpAbRgr2O+/N4OMT96fR2MdD6WMj1plwUUTH8C',
        '7U0O69M2CzSQtpjaaqs8B/2zJ9OEY9ZIKpucgQ5+adXyZXsztmp+902MgkvjZ1sS/NHuwf2hbvh17J+5EDpblWevVFqdhv8AAyoarL7/bNEA',
        'AAAASUVORK5CYII='))
    'blatt_schlecht' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAAD4AAABUCAMAAADtcHRKAAABgFBMVEUAAAD+4dsQNE79/f31vrPHqEonRllPZXf12dOqoEr///9reYc4VWr/',
        '//////9zhJPQycv///+OiEr///+Xp7L///+xp6uJiZKPmqWqmkrk6OtHXG5xdUvszMhuwu2Tk5v///+vu8TJuLksS2FbdIbL09lXZUvW3OGu',
        'srm5w8tHWUwdQVr2wriolplkbUtocX7c4eUyZoZTboFNkrd/kqA9U0yinqTOq6ZUm8J9gUpgrdXPv8AhP00uYH5EhKh8kJ5ouOKAfEyEf4iW',
        'k0q7oJ/Zwb8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAACZPG0ZAAAAgHRSTlMA///8////////D///bs///43/Kv9O/////////////7f/////////////////////',
        '////////////////////////////AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMRA',
        'BJgAAASDSURBVHja7VfXQutIDCWS8Zi4O4l7SG+ES+DCctv28v+/tJJLmHHiJDztPqAHyHh8VI6ksebq6kM+5EM+5L+T7sC27UG3Xtn+eDz2',
        '9+szWHuMuFqk6Ax42aMVrrwF/XXssxq6Pi5iASR6H8fdro3Yt6BYzz1E/7SCnpMW2EKsR3Rwre/XIBbo9E7ZxsmWXrvLg3zJBlf4mf4tg+T6',
        'JshZj4s4aEc7G347uWFJHgBmM9KVXFcSkILZBu02B2zUQQ9uanlgh5c312+S04M+tkTQRRegRCdBfrcP+adlHiRJoSYhB0wXnWNwP2VjjOXA',
        '4a6wTnpq8oIKDxM86noMQHEHbDAnL5Y15joJgj/yvLBPuzriQf66Y1yQRTL+FzHNAeRluq8VSehR2k+b+K7DtuHuW1LxFlDsRb3kMpo9W7gg',
        'munzmbaaqG/5kkP8jK6gInpQmZ94AFu0FfQAJ5yS/lvJgR4ji8k+BZz75OHngjbWjL6aMiL9N3477c9nDJ6vsZK40lbVcVpEtBqrrlswY6w7',
        'F7Q9E+bL+rHGP7rbugnWuCA1GcBGyfwY6YnsedlisVdp2PTjuD9Z4GLOjWNwnGrKVwVzujCjOFzHkZnVTbZXgV7ZuVGnM4MXJXNjch50c9qR',
        'ZDoSVblxLCUjVLEebQmYY082brJPnQPxXs2ZHI85LB6bkMmJd6jezE6LGOvXyBSZiEKvfjSiurWlpJNxo3O5jCjxtpQ2HcQ70J1Ise5T2kZN',
        'l8NjPytxwZLhVHKNVwxh7aPx9CYvJsEHinUVPrXkPBiW8BpwueVs1XkjzPRY9SUCEUr6BDVjTzkho8qsu8sgGx2kwYgsEKY7rOFy2Qyo5txy',
        '43UXhS0pNMJIVGWZ0Xkvw4VSNVNLVxNhUJnJ0ZM1qeZ7VDaZtKuDqXIVAqzlwmh0HPblqqN+nItQLROILakTADy538dU81MZLi/LIgUJ/qlx',
        'WDXKjjpAV/gjc9K+YSpFV1K/kzmOG+x7o9KbHxlt3OsK8cyde1nLCUqw8eXgK8Uf5vA82oNn+OfebJ7TRd1d0LLuL7dPmdb0nc/5lwu8N+Dr',
        '7XeIGmkrUpcetvyBhNvb29snnXj3Dz7OopEskuF6FE+lh+YTwZ+ZuO7BYLFpmh9WR725VyB+Jfj3I8ZL80r0VOfR2hiGJug/6hOotH5onL/v',
        'K/WwFvV541llMw+1CJ5//2ptjxivTutpO+v3mqbtOJgNHp0snRQO2dsToRUS8mBoH59HuW1Fu2kWGvuOD2UFe/T5jY+AK9OaRux62DoUF99Z',
        'rxWsmez6iZEWiX192ALW6JQQR1l/Y3+j4I3h/RuaaLPQOTnP2zxg7fGGBNb+pnEsdc5cJyS8AmbPtws8exmxcU34aQNcoFfYO38T8jn98EkB',
        'a38WN4veJTcpn/2HnYymfOuPl6GLKY3moWwP/kIrK70Uzfnj7tWrACLueXS6l98ie+V0nk3JtFVcX/z33ULH6DEuYtNidaJS2wPol4dV//TV',
        'r/02mtIdcJ629PclDEw27+KsmULHsa/+v/Ivf6NWmEyO+foAAAAASUVORK5CYII='))
    'wasser_schlecht' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAAD4AAABUCAMAAADtcHRKAAABgFBMVEUAAAD+4dv6/f4QNE71vrP019ImRVs4VWvviW3///9zhZRse4n///9P',
        'Znn///+NmaQrS2P////////MyMuWprL///9FXG7///+HiZLqzcitqK2tusOssrm5xMzM1Nnl6uxvw+7IuLnU3OIeQFnb4+n1w7lbdIaxmJmR',
        'kppTboEkO1Bnb3ugnaQxZoZIia5pcX6HYV6wcWTQqqXxqZZPTFZOkrdVncN/k6Fpu+WEf4fagmp8kJ5grdWjbGKhj5PMfGjappnwlHvwnYYA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAABkMPZyAAAAgHRSTlMA//3///////9z//8P/y3//1CO//+w/87/////////////////////////////////',
        '////////////////////////AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAALh1',
        'ybwAAASfSURBVHjazVhnk+I4EF3UtgzOOYDBpAkwuxN2Nt1evv//o67bYCMZewZxX66rqMLhqZ/6tVotf/jw/zXbtf8LOmEsvB4+YV7MJlc7',
        'Z3OAObuWf8J8AJ8l11K3AM28jr7NZgCzGH9X0U8Yhx1jDvBr6AdEfcvYlugH6tQjgJihIf1ImX6IUU9ZbQZGP1R17gGsD/A10bAVnW9wykcz',
        'MXqhsvNtA9+qug9RtNY5ufeVciebC85r91F2OdpFzR0mmINcXIVs5wfNG4uV2IesVa3VTiH2yQJfF60CWFye+NlCjJz++voXwjOFxQZwpx/A',
        'xd/j8fgF2SQKoTPgeTx+vdFv/hmTPYOhEDoSbv9z3NrPvSicO0mGF7A7CZOM4eT5Cc5RiMxuqbFqgIobZiRTNIuxVuxfDuCXPRWso8MgYyWH',
        'BRvYFdaeD63tv/z+5/MX/OOh6rYbTPCFhQOUFH0zZqVxwHHDMTbtKP6iFXG+w+vbip2xtyesooGN7/NG8sg8jGbcmp7nmbcOr69mbOHH3SUw',
        'YeWGWMq2jR0QbWMRE/9sCbhU1QWWgs09c2dw8HfmdH1c/mdLIKs2mBoX2ZxobBOZ+q5eZOtZTJM0vXg+hC4xsrhzZt0sj1lsiPM0zL4hbvGB',
        'Ti93dnLThEa1lDdDOF4kYiN6x9FHHGMsb0mzTf32qhjVFpV5E3Pne1zOoqg0DzdyfJqCJSrn0pYE9/pItsh74pJuwPOIHlApDOTdFFajPtOn',
        '1mEuPLXum1dySXjaFXg0esOKlcTsHjYCPMA8uh8pmOx9grJNzxz2/j2YiSl2mntYncF1E1q6K/A6cEuGn3mPUvFGTlrLcDHyRF50UFidSE47',
        'qjoId6VNKW908nIDeDcFcC7g5B9LvYHfCvAAC7PZ0PJTc6UP6X/kKGddwPBaIv/QyaGpk4tDojehX6C6ngpPU0gNicAKwBLHpyUjtBvUfQk8',
        'MZBWKacJRML4RWe9Z7hiIhHeETKn5S8JUSWdDf2jSB6gS14Ijm51SiWFXpibPhg6nQS6MSTdKHbYu12yViwkqSOXUm7UqEyX76N1+ATFTX5W',
        'p6mLfHoffm8s/QeNI/egs0uYnWj1mv+4/AZ3dMDpaWe899Ar+LFcGgaWmrCnH/HP3OtRJN7LPy2Xy0faCd2+k4vsXs/rrd44JYTziPDf0HnS',
        '2w5tRFeRAak5nVpGWyt0h7x/hbinQbWpnzHFdcOPSnrHjNK1HL7++Ob392gBbV9CUTzNWq//FZqmPdFsyt7u2M6wYKaDCXOjkaFo1kB369Ky',
        'Nd8Ca5gxnGWDzaTTU+8RXBzBmkMZM9jYZ3TmPdusisa1Zr19oq2jz4t+3hoGHutz9ubJcybjBTCFDbsf++1eWsSLYELz6r0TzaRufQo5Yg16',
        '/f55KGRYCPkKwaJr7Q+8ub3kJB2S/HAngSnm/vayE0FI84cHEY2l168uPcVP2Br1T1vwZ+xtnOrybwBB3f3xuwP6F+TyK1M4ReLyoSM0pJ/R',
        'NXWac5bYip+bFoTLyTUSD23lTx+1AtjCl0z90wcSCFmFbbZVKRI/FYCMzeZXuW4kzNRnrWL/Am7gUlOfQlR8AAAAAElFTkSuQmCC'))
    'unknown_f' = (-join @(
        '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',
        'YII='))
    'unknown_t' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAACAAAAAgCAMAAABEpIrGAAABgFBMVEUAAADc4+nK1NyYqbXU3OLx9Pa5xc7///9yiJiHmqipuML////l6u7C',
        'zNT3+Pmjsrz////+/v5JZXlTbYFje43///8qS2JcdYg3VmzM1doYPFV9kaCgr7rc4ub19vhBXnPY3uPo7O4fQVl6j6B8kZ+2wskAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAACTLobJAAAAgHRSTlMA/v7//vr+Dv///Cr8963+aYz///9R////1P//99fO/822////1gAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAKO2',
        'LdwAAAFLSURBVHjatVPZkoMgEAwzMHKKeEdz7vH/v7ioWysxMW87L1TRTdMzNIfDf1VmTPYGbc5M8Xwfv8iepDzv4t8dAULv9gjBo6sI4LI5',
        'V4Q8D010xiXWBEoWD3CuVdlX1Zc/B3f9BEDkaRdG1BKsEJbGsu9kK6vWVYlCJkoQQrhIiSQAYMypLiQCiCBbO1QkLZ9JrEZK5lDYkthUJGHw',
        'qrS9Yqw9roRjx/6KA2k+k9c2MxrZc9WrQgb+PeFwql4QUpP3aSPOBierPq7RBB8SQmj51LlSOhIwrpNL3iRtev50g8Rk1IbLLc7VMX2r/LpI',
        '6FjzyDjSw2MaoRfCr1GATj9G8v5B6TBB2mYTF0uwwkDDbZsz48sFnnB/Es+Zb8QIy3HgnTYvsloo5SYYsBTmZZob0WLE9cmZnbybG5e6rvP9',
        'P5cFHEXx9s82YSv/AzDuD0hfxj4fAAAAAElFTkSuQmCC'))
    'blatt_unknown' = (-join @(
        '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'))
    'wasser_unknown' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAAD4AAABUCAMAAADtcHRKAAABgFBMVEUAAADc4+n2+PoQNU/L1d3T2+K5xc6rucOWp7NxiJjl6u6Fmab/////',
        '//////9IZXg5WG3///////9bdYf///8qS2L////BzNQjRVxje4yjsr0eQVl+kqFSbYF7kJ9BX3Sgr7oAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAC87jOgAAAAgHRSTlMA//3///////////9zDy3//1CO/7D/zv////////////8AAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACKs',
        'tFIAAAQISURBVHjazVjZtqI6EO1UZSIREkAGUfve///KriAeExQl9kvXA57FYVPTTg38+vXvSlmVf4M+AjTfww9AcvhaOSjrJHxr/9EgYgfH',
        'b00/ERztd+aXQHBrC3L/G/Mp6mZijBljvjC/Bi1YkOl8hTrfdI6oAryg32zzG+iwm9UL+iOXPCUwf1POmPpP5EavWeJ2E5PJ3RKkYQ+R7pSl',
        'vgG8m75Ez+Rwp9eI/AGnJOh+P7oCh21kPGvbAaoMthstY3gI3iEn7iwVITJif2S2SNGIcj/x+wFRrOBDn6GdtMVwhciOGaEbzyqxXhUZoatA',
        'JrHjjGrGT+Kqw3H7AFeH5tjT06x4eO89g778XH6rJiC50nIYsVvc544ica8YdXiAZKMrMKVDfUQXLq1WbGCUhomyXlb1IRSwYpQv4RWAJJQn',
        'nL/o8DOGdyiwCu4ir3Ptfba+JJ+CSi+luD0qpJxtsNeTtVrY1qOjF44WZKfXRyDwnGyWkIj43WE7e+Pnq3UT3S3wvFJfATvjScEL4ZfWuVa5',
        'k/2f3+4EFqVHoA+l0cAeUYqPbUrCuSHx2WHNgbeF5lvoiWoH0ahPWwrdlBwoSaiNDFcYinsQY6H/+ZmFqXZbeCwM9dRRM+k7KnWWXjJA/AYz',
        'Uce7OsGKroW0JRnKSUdF9UFV7XA0xqGjPMuQThVYwMIDLbo4c8QY0FjwVY3hUzjp2IaGRWSZPVtKr4/73hEGw9bgpcbbVofzjlR/2qVrMt3G',
        'Xb8k1Sf2TgbFt0tnDcRHliMJ/EBpszloSkrke0Npk38DB5Nl+4XOTB2PfwPPgavf8YnN9j2ErooiP2KRg6bTkcD9h7yvhBpwNC9UoHRW5Dui',
        'cDRuQNxSbXGTnz6jlxs6GhdUn9Qa3d7V8zPe5GdA8MsNH3E4mTSbvNCL1bQQYtfuRxcXnhTqCux+uBhCKUsGNXgaR7aFE+NNs55mYCdtObdn',
        't5qxK+Aed+EFFwzMukX2BnfxVnAeqnzzanHZhZah21fP478b0kfvbImOA6E5tegXy1WYOdJiK9Ui8hE1ksD36tXixP31g+EkzNiXm11N1MHp',
        'E1qJeMiK1c89+j2Y4jYOG9Nt9Ry9NZrIgaJ/szAb9QbM5Yh6e7DvgRrqtAkmvpl3Gy2tX5gsMQmYa2dWU8VT9GU6S4sITVOJ+7DQHUDxiD0R',
        'mNM2OYpPG00I36XjT2Dyezjzz/tQE0aJUa3AXF/DcFPv2YNourQpmF/oOO9cphqg3UHoGE0BJb/r/d9bFM3GP2BmtDf7vwHUEI4PLnh91rBx',
        'Trb40xMBTkyEF4SBGuBYZn5u4sGDC02QtJVAU2Z/+gBqPXghGkD+pw8yoAHq4x3kGv4oAD3N7l+pvqewz/c6R/4AVwkyHCp9ReUAAAAASUVO',
        'RK5CYII='))
    'neutral_f' = (-join @(
        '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'))
    'neutral_t' = (-join @(
        'iVBORw0KGgoAAAANSUhEUgAAACAAAAAgCAMAAABEpIrGAAABgFBMVEUAAADo9fzU5/ITOFGSprS/4vX///9GZHnI2eP///9ZdYiqu8X///8d',
        'RFe0xdE2V2xviJn///8iRVwqTGOFnKv29/g6mF7L1Np7laX///9SboJDrWHO1tswglpifY+22Ove4+fc8PskVlonalZBXnOZtMWhsLrGz9XX',
        '3eLl6ezr7vAfVVUtellRcX58kp6MrsG90dzf5Ofg5ejo6+0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAABJj0qkAAAAgHRSTlMA/v///v8P//8q//pr//3//4z///6r//r/Tv//1v///8v///////ri1sb/////////',
        'vp69AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAPIE',
        'zeMAAAF2SURBVHjatVPJdsMgDAwIGwzG4H1P0uxJ9/b//63gtPWSuLfqgh8zjEaytFj8U7ie77vzsPde0OjZn8X9BLZtK8PZ90RmWVbDLOED',
        'smxbZ2qSwvXDNA1L46zZtE91vSHeCE4FjyRUS3IKc9nW2WOMhlV4qNLBBSEU6B1VCqR8IXyQwkVcIJwzZOOCc5wjAnE49K0V2KBJ3pEIBQLp',
        'oHAtdcAwDvbJkpoA4AzJdU9ooqt6F5gZrjnjprdw4BboKdh+R6eeICqENVVVcDWgqPE8SnFUCDHMBE8MrhPWKcC5J3yCFaY8YFaf8C7jsIpQ',
        '2icJRPZ4A7CpSFUOylQETYOTQau9JJ7iGJrhv0ojYW+tB2Q7/oAJ9cczQi2BEZ0UBBt8FTXjkUyjbxfWJnac5bKcjEsAwW8fHYfA+mYQBbAf',
        '2HkFcTvzJYltcgM7exDevWEvYmFhp7iPG42D1CtnReOjN7cQZ66KuEjnd84NxS73/1zaMpzKfwFIFxSkEJbqQQAAAABJRU5ErkJggg=='))
    'blatt_neutral' = (-join @(
        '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',
        'YII='))
    'wasser_neutral' = (-join @(
        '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',
        'sLS32kb+BW69QrNUPN4KAAAAAElFTkSuQmCC'))
}
$script:mascotCache = @{}
function Get-Mascot([string]$lv, [string]$sz = 'f') {
    $k = $lv + '_' + $sz
    if (-not $script:mascotB64.ContainsKey($k)) { $k = 'unknown_' + $sz }
    if ($script:mascotCache.ContainsKey($k)) { return $script:mascotCache[$k] }
    $ms = New-Object System.IO.MemoryStream (, [Convert]::FromBase64String([string]$script:mascotB64[$k]))
    $bi = New-Object System.Windows.Media.Imaging.BitmapImage
    $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.StreamSource = $ms; $bi.EndInit(); $bi.Freeze()
    $script:mascotCache[$k] = $bi
    return $bi
}
# Schriften der Wächter-Familie: Figtree und Gabarito (SIL Open Font License 1.1, siehe Schriften-Lizenz.txt), auf lateinische Zeichen gekürzt
$script:fontB64 = @{
    'Figtree-Regular.ttf' = (-join @(
        'AAEAAAAOAIAAAwBgR0RFRgt9C6gAAEGwAAAArEdQT1NdrmFpAABCXAAADW5HU1VCuPq49AAAT8wAAAAqT1MvMl+u/UkAAAFoAAAAYGNtYXAh',
        'dEafAAAFYAAAAnxnYXNwAAAAEAAAQagAAAAIZ2x5ZmuLeMQAAAmsAAA12GhlYWQum1+GAAAA7AAAADZoaGVhB1gGfgAAASQAAAAkaG10eM19',
        'K1UAAAHIAAADmGxvY2HwW+MBAAAH3AAAAc5tYXhwAPYAmwAAAUgAAAAgbmFtZS9uUuoAAD+EAAACAnBvc3T/nwAyAABBiAAAACAAAQAAAAIA',
        'gwL/9v5fDzz1CAMD6AAAAADcjTVoAAAAAOdW5f//U/8kBEwDlQAAAAYAAgAAAAAAAAABAAADtv8GAAAEbf9T/j0ETAPoAAAAAAAAAAAAAAAA',
        'AAAA5gABAAAA5gBVAAYARAAGAAEAAAAAAAAAAAAAAAAAAwABAAQCCgGQAAUAAAKKAlgAAABLAooCWAAAAV4AMgEsAAAAAAAAAAAAAAAAgAAA',
        'ZwAAAGoAAAAAAAAAAE5PTkUAwAANIhUDtv8GAAAD0wDeAAAAAQAAAAAB9AK8AAAAIAADAsQAZAKlAAkCpQAJAqUACQKlAAkCpQAJAqUACQKl',
        'AAkD6QAJAmMAXQLRAC4C0QAuArAAXQLvAEkCUABdAlAAXQJQAF0CUABdAlAAXQIfAF0C+AAuAu8AXQEPAF0BDwBEAQ//3AETABcBDwASAgMA',
        'BwJiAF0CCABdA04AXQMGAF0DBgBdAwgALgMIAC4DCAAuAwgALgMIAC4DEAApAwgALgRtAC4CQwBdAkcAXwMMAC4CcgBdAmYAMwIoAAsCwwBT',
        'AsMAUwLDAFMCwwBTAsMAUwK1AAkDwAAJAmYACgJcAAkCXAAJAoEALwH+ACkB/QApAf0AKQH9ACkB/QApAf0AKQH9ACkDbgApAkoARgIdACkC',
        'HQApAkoAKQJIACkCIgApAiMAKQIjACkCIwApAiMAKQFxABwCSwApAi4ARgDoAEIA6ABLAOgAMADo/8gA6AABAOj//gEN/8sB5QBGANwARgNT',
        'AEYCLgBGAi4ARgJEACkCRAApAkQAKQJEACkCRAApAkMAHAJEACkD2gApAk8ASwJKAEYCQgApAVIARgHSACkCNABGAXoAEgIuADkCLgA5Ai4A',
        'OQIuADkCLgA5AggACQMQAAoB2wAKAg4ACQIOAAkCDgAJAesALQFLABwBbQAcAoEALgGdADwCLwAcAiAAOwJtACsCPwA7AjYALQIZACoCZgA3',
        'AjYAHgEZACoBaQAUAWIAKQGIAB4A2v9TA1wAKgM8ACoDhQApARkAKgFpABQBYgApAPcAAAD3AAACWAAAANAAMADiACgA/QBGAQMAKgJlADAB',
        'KgBdASYAXQH4ACABzwAQAP4ARwHpAIwB4QBBAnUACgGFAA8BhQAPAaEAOgImAAAETAAAAbYAEwFgADkBYAAvAYEAOgGBADoBRABdAUQASQDU',
        'ACgBOQARAUoAEQFKABIAtQARALUAEgInADECJwA5AWcAMQFnADoBQAA8AMgAPAPdAC4ChAA3AiIAGgI6AFgDLwAuAm8AKQNZAAgBcQAvAQEA',
        'XQEPAGQCGAApAisATQIzADMClgASAkAAMAIfAAkCbwAiAm8AVQJvAHkCbwB2Am8AdQJvAHACbwCRAm8AiAJvAFUCbwCCAjcAOgInAE4CLgA5',
        'AxIALwK8AFoCvABaAAD/9AAAAAAAAACAAAAA5wAAAAIAAAAwAAAAbQAA//0AAACsAbcAMADdAAAA3QABAWoACgFJAEoBWAAKASz//QDWAAoA',
        'AAACAAAAAwAAABQAAwABAAAAFAAEAmgAAAA4ACAABAAYAA0ALwA5AH4ArAD/ATEBUwLGAtoC3AMBAwQDCCAUIBogHiAiICYgOiBEIKwhIiGR',
        'IZMiEiIV//8AAAANACAAMAA6AKAArgExAVICxgLaAtwDAAMDAwggEyAYIBwgIiAmIDkgRCCsISIhkSGTIhIiFf//AIIAAABIAAAAAAAA/x8A',
        'AP4b/gj+B/3X/dj9zeCNAAAAAOB44G7geOBC4Bbfmd9C30Hetd6wAAEAAAA2AAAAUgDaAPIAAAGSAAAAAAAAAAAAAAAAAAABhgGKAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAACNAJUAswCcAMEA0gC2ALQAowCkAJsAxgCRAJ8AkACdAJIAkwDMAMoAywCXALUAAQAJAAoADAAOABMAFAAVABYA',
        'GwAcAB0AHgAfACEAKQArACwALQAuAC8ANAA1ADYANwA5AKcAngCoANAAogDfADoAQgBDAEUARwBMAE0ATgBPAFUAVgBXAFgAWQBbAGMAZQBm',
        'AGcAaQBqAG8AcABxAHIAdQClAL0ApgDPAI4AlgC/AMMAwADEAL4AuADeALkAdgCvAM4AugDkALwAzQCLAIwA4ADRALcAmQDlAIoAdwCwAIgA',
        'hwCJAJgABQACAAMABwAEAAYACAALABIADwAQABEAGgAXABgAGQANACAAJQAiACMAJwAkAMgAJgAzADAAMQAyADgAKgBoAD4AOwA8AEAAPQA/',
        'AEEARABLAEgASQBKAFQAUQBSAFMARgBaAF8AXABdAGEAXgDJAGAAbgBrAGwAbQBzAGQAdAAoAGIArQCuAKkAqwCsAKoAAAAAABoAOwBHAFMA',
        'XwBrAHcAmgDNAQEBDAExAV4BdAGSAZ4BqgG2AcoCAQIYAiQCNwJDAm8CewKeArkCyALhAvcDAwM1A24DegOGA5IDzAPYBBsEPgRiBKQE0AUT',
        'BSQFSAVzBX8FiwWXBasFxwXiBfgGBAYaBlYGYQZsBncGggaNBpgG/wc1B2QHbwenB/IIJwgyCD0ISQhUCHgIwwjnCPII/gkKCRUJQQlNCXcJ',
        'jgmaCdEJ9QoACjIKPQpIClQKXwqYCqMKrwrlCxsLUgtpC6oL5QwKDC4MOQxEDE8MWgxsDIgMoAzGDNEM3AzyDSkNUw2FDZ0N1Q4bDjYOaw6y',
        'DsQPEw9aD3UPrQ/0EBIQIBAwEEAQUBBYEGAQaBBoEGgQaBB+EIsQsRDOEN4Q+xEZEVERihGTEa8R2RH+Eg0SGxIoEjQSQBJMEmsSiRLCEvwT',
        'DRMdEyUTOBNLE14TaxN0E4ATmBOoE7cTwhPPFEEUmBTBFToVmxXuFhIWPhZLFl8WlBbcFyUXZxeWF78XzRfhF+4YBhgyGEUYVxhqGIUYlxjF',
        'GNsZCBliGYAZnxnFGdsZ6Rn2GgwaMhpaGmcajBqUGpwapRqtGtMa2xrjGuwAAAACAAkAAAKbArwABwAKAABzATMBIychBxMhAwkBHVgBHVlR',
        '/sNRbgECgQK8/UTHxwETAT8AAwAJAAACmwNhAAcACgAOAABzATMBIychBxMhAyc3MwcJAR1YAR1ZUf7DUW4BAoFEdmaAArz9RMfHARMBP5R7',
        'ewD//wAJAAACmwN3BiYAAQAAAAcA2QCkAK///wAJAAACmwN7BiYAAQAAAAcA1QCzAK///wAJAAACmwNsBiYAAQAAAAcA1wBdAK///wAJAAAC',
        'mwOVBiYAAQAAAAcA2gDCAK///wAJAAACmwNtBiYAAQAAAAcA2wBYAK8AAgAJAAADlgK8AA8AEwAAcwEhFSEVIRUhFSEVITUhBxMzESMJAasB',
        '4f63ASz+1AFK/mH+63ml6RUCvE3iTPRNx8cBEwFcAAMAXQAAAjUCvAAQABkAIgAAcxEzMhYWFRQGBxYWFRQGBiMnMzI2NTQmIyM1MzI2NTQm',
        'IyNd3UhmOC4qNDk2Y0WmokJLVk2MnjpCTUaHArwsVT0zTRgZVDo9VS1MPzc7Q0k+Nzk9AAEALv/0Aq0CyAAhAABFIiYmNTQ2NjMyFhYXBy4C',
        'IyIGBhUUFhYzMjY2NxcOAgGEZJpYV5ljP3RcGUkURlYvSXRBQnVKMFZFFEoaW3UMXaNqaqNdLVE1JSo+I0mAVFSCSSdELCU3VjD//wAu/y4C',
        'rQLIBiYACgAAAAYA3VkAAAIAXQAAAoICvAAKABcAAHMRMzIWFhUUBgYjJzMyPgI1NC4CIyNd1WOXVlaXY4CANVpFJydFWjWAArxZnmdmnlpO',
        'KUxjODhjTCkAAwBJAAACwQK8AAMADgAbAABTNSEVAxEzMhYWFRQGBiMnMzI+AjU0LgIjI0kBP+vVYpdWVpdigYE0W0UmJkVbNIEBOkZG/sYC',
        'vFmeZ2aeWk4pTGM4OGNMKQAAAQBdAAAB/QK8AAsAAHMRIRUhFSEVIRUhFV0Bnv63ASz+1AFLArxN4kz0TQACAF0AAAH9A2EACwAPAABzESEV',
        'IRUhFSEVIRUBNzMHXQGe/rcBLP7UAUv+73ZngQK8TeJM9E0C5nt7AP//AF0AAAH9A3cGJgAOAAAABwDZAIMAr///AF0AAAH9A3sGJgAOAAAA',
        'BwDVAJEAr///AF0AAAH9A2wGJgAOAAAABwDXADsArwABAF0AAAH9ArwACQAAcxEhFSEVIRUhEV0BoP61AST+3AK8Te9N/s0AAQAu//QC1ALI',
        'ACQAAEUiJiY1NDY2MzIWFhcHLgIjIgYGFRQWFjMyNjY3IzUzFRQGBgGaa6RdXaRrOGpYG0MURFEpUX5IR39RQ2k8Aaz9UY4MXaNpa6NdJUAp',
        'LiAzHEmAVVKBSjhkQElCW4hMAAABAF0AAAKSArwACwAAcxEzESERMxEjESERXVUBjFRU/nQCvP7TAS39RAFC/r4AAQBdAAAAsgK8AAMAAHMR',
        'MxFdVQK8/UQAAgBEAAABIANhAAMABwAAcxEzEQM3MwddVW51Z4ECvP1EAuZ7e////9wAAAExA3cGJgAWAAAABwDZ/9oArwADABcAAAD9A3sA',
        'CwAXABsAAFMiJjU0NjMyFhUUBiMiJjU0NjMyFhUUBhMRMxHNEx0dExQcHJoUHBwUFBwcAlUDGx0TFBwcFBMdHBQUHBwUFBz85QK8/UT//wAS',
        'AAAA8ANsBiYAFgAAAAcA1/+SAK8AAQAH//QBrwK8ABQAAFciLgInNxYWMzI2NjURMxEUDgLFJD0wIgtAFT0tJEUsVCdDVAwVIy0YJSUwIlBB',
        'Acj+FzdUOBwAAAEAXQAAAlwCvAALAABzETMRATMBASMBBxFdUQE3av7TATpn/vY9Arz+vQFD/sX+fwFIQP74AAEAXQAAAfwCvAAFAABzETMR',
        'IRVdVQFKArz9kU0AAAEAXQAAAvACvAALAABzETMTEzMRIxEDAxFdWPLyV1T19QK8/poBZv1EAjT+kwFr/c4AAQBdAAACqQK8AAkAAHMRMwER',
        'MxEjARFdVgGhVVX+XgK8/c4CMv1EAjX9y///AF0AAAKpA2oGJgAfAAAABwDbAIMArAACAC7/9ALaAsgADwAfAABFIiYmNTQ2NjMyFhYVFAYG',
        'JzI2NjU0JiYjIgYGFRQWFgGHZZxYV5plZZtWVplkS3JBQnNMS3RCQnYMXKRqa6NcXaNqaqRcTUmAVFOBSUmBU1SASQAAAwAu//QC2gNhAA8A',
        'HwAjAABFIiYmNTQ2NjMyFhYVFAYGJzI2NjU0JiYjIgYGFRQWFhM3MwcBh2WcWFeaZWWbVlaZZEtyQUJzTEt0QkJ2AntrhgxcpGpro1xdo2pq',
        'pFxNSYBUU4FJSYFTVIBJAqV7ewD//wAu//QC2gN3BiYAIQAAAAcA2QDWAK///wAu//QC2gN7BiYAIQAAAAcA1QDlAK///wAu//QC2gNsBiYA',
        'IQAAAAcA1wCPAK8AAwAp//QC5wLIAAMAEwAjAABzATMBBSImJjU0NjYzMhYWFRQGBicyNjY1NCYmIyIGBhUUFhYpAmJc/ZwBB2WbWViaZGWb',
        'V1eZZEtyQkNzTEp1QkN2Arz9RAxcpGpro1xdo2pqpFxNSYBUU4FJSYFTVIBJAP//AC7/9ALaA20GJgAhAAAABwDbAIkArwADAC7/8QQZAssA',
        'DwAfACsAAEUiJiY1NDY2MzIWFhUUBgYnMjY2NTQmJiMiBgYVFBYWBREhFSEVIRUhFSEVAYdlnFhXmmVdkFFRjlxIbT4/b0hKdEJCdQE/AZ7+',
        'tgEt/tMBSw9dpGxrpV1Wo3N0pFZNQ4FcXIBESoJUVIJKPgK8TeJM9E0AAAIAXQAAAikCvAAMABUAAHMRMzIWFhUUBgYjIxERMzI2NTQmIyNd',
        '5ERpOzZePqWlN0dUQY4CvDhkQkBkOf7/AU5RP0FQAAACAF8AAQIsAr0ADgAXAAB3ETMVMzIWFhUUBgYjIxU1MzI2NTQmIyNfVY9Eajs2Xz2m',
        'pDhHVEGOAQK8djhlQUBlOYrYUEBBUAACAC7/2QLbAsgAFQAqAABFJwYGIyImJjU0PgIzMhYWFRQGBxclMjY3JzcXNjY1NCYmIyIGBhUUFhYC',
        'pVgpZDllnFgyW35LZZtWLChV/qwoRh1nOGgcHkJzTEt0QkJ2J1keIFykalCFYDVdo2pKgC5WMRcWaDVqJl45U4FJSYFTVIBJAAACAF0AAAJF',
        'ArwAEQAbAABzETMyFhYVFAYHEyMDBiIjIxERMzI2NjU0JiMjXeREaTtPQKtdoQcOB3mbJjwlU0KNArw2YD5FZxj+3AEUAf7tAWEjPSc8SwAA',
        'AQAz//QCMwLIACwAAEUiLgInNxYWMzI2NTQmJycuAjU0NjMyFhYXByYmIyIGFRQWFxcWFhUUBgYBPTpaQioKUQ9bQlFcUkNNL08ve3RFZD8N',
        'UBNaQENPPjJNZm04bQwZLTcfHCxBQDUxPREUDC9JM19rLUUoHDI5QTgwMwwTGG9AN1s1AAABAAsAAAIdArwABwAAcxEjNSEVIxHq3wIS3wJv',
        'TU39kQAAAQBT//ECcAK8ABUAAEUiJiY1ETMRFBYWMzI2NjURMxEUBgYBX095RFUvVDY3VS9URHwPQ3dOAcP+PTdVLy9VNwHD/j1Od0MAAgBT',
        '//ECcANpABUAGQAARSImJjURMxEUFhYzMjY2NREzERQGBgM3MwcBX095RFUvVDY3VS9URHySdWeAD0N3TgHD/j03VS8vVTcBw/49TndDAviA',
        'gP//AFP/8QJwA3cGJgAvAAAABwDZALQAr///AFP/8QJwA3sGJgAvAAAABwDVAMMAr///AFP/8QJwA2wGJgAvAAAABwDXAG0ArwABAAkAAAKr',
        'ArwABgAAYQEzExMzAQEr/t5Z+PhZ/t4CvP2kAlz9RAAAAQAJAAADtgK8AAwAAHMDMxMTMxMTMwMjAwPf1lWvqVSmsVXZW6KnArz9xQI7/ccC',
        'Of1EAjP9zQABAAoAAAJcArwACwAAcxMDMxMTMwMTIwMDCvr5ZcTCZfj5ZsLEAWMBWf7rARX+p/6dAR/+4QABAAkAAAJTArwACAAAYREDMxMT',
        'MwMRAQT7YsPEYfsBJQGX/r8BQf5p/tsA//8ACQAAAlMDZgYmADcAAAAHANgAAwCqAAEALwAAAlICvAAJAABzNQEhNSEVASEVLwG5/koCIP5H',
        'AbZOAiBOTv3gTgAAAgAp//QBxgIAABsAJwAAVyImNTQ2MzMmJiMiBgcnPgIzMhYWBwMjJwYGJzI2NjU1IyIGFRQW5FhjZVuLBTw8KTsTSBM2',
        'SC5GWy4BAUoEFkouK0Aje0Y7OgxRSExRR0chJBwjMxs3a0/+8UMmKUYlRDAULisnLQD//wAp//QBxgK8BiYAOgAAAAYA2NEA//8AKf/0AcYC',
        'yAYmADoAAAAGANlOAP//ACn/9AHGAswGJgA6AAAABgDVXQD//wAp//QBxgK9BiYAOgAAAAYA1wcA//8AKf/0AcYC5gYmADoAAAAGANprAP//',
        'ACn/9AHGAr4GJgA6AAAABgDbAQAABAAp//QDTgIAABAAJgA+AEcAAGUnLgIjIgYHJzY2MzIWFRUHIiY1NDYzMxUjIgYVFBYzMjY1NxQGISIm',
        'JjU0NjYzMhYWFSEWFjMyNjcXDgIDIS4CIyIGBgF8BwYYNS8sPhRIImJDZWTaV2NjV7ajQjs6NEJLRHABJElwPz9vSEZmOP53BV5INUkURRM/',
        'VdUBLQMnPicmRi6xVztPKCMjHTc4enhdvVFIS1A/MCspLmNQA3KHQ3ZNTXZDRXxUUlwyKSMnOiABOis+IiE/AAACAEb/9AIhArwAEgAiAABF',
        'IiYnByMRMxE2NjMyFhYVFAYGJzI2NjU0JiYjIgYGFRQWFgE/N1YcBExQHFY3Q2Y5OWZVL0krKUovLEUnJ0QMNC1VArz+5C0zQnZOTXdCSTBW',
        'NzdWMDBWNzdWMAABACn/9AH+AgAAHQAARSImJjU0NjYzMhYXByYmIyIGBhUUFhYzMjY3FwYGASVKckA/cklIch5JFEwxMUsrK00xMU0USR5y',
        'DEN2TU12Q0I8ISgtMFU3N1UwMi0hQEj//wAp/y4B/gIABiYAQwAAAAYA3foAAAIAKf/0AgQCvAASACMAAEUiJiY1NDY2MzIWFxEzESMnBgYn',
        'MjY2NzUuAiMiBgYVFBYWAQtDZjk5ZkM3VxtQTAQbVyUsQycBASdELC9KKSpKDEJ3TU52QjMtARz9RFUtNEkvVTUHNlUvMFY3N1YwAAACACn/',
        '9AIVAuAAIAAwAABFIiYmNTQ2NjMyFyYmJwcnNyYnNxYWFzcXBx4CFRQGBicyNjY1NCYmIyIGBhUUFhYBIEhwPz1uRlo8DSgbSB44PlwQQGco',
        'RBw3KjQXPm9IMUkqKksxMEoqK0sMQXRLTHNCQihCGy8uIygVSQ0sICstIytwhEtNdUJJL1I2NlMvL1M2NlIvAAACACn/9AIDAgAAFwAgAABF',
        'IiYmNTQ2NjMyFhYVIRYWMzI2NxcOAgMhLgIjIgYGASFJcD8/b0hGZjj+dwVeSDVJFEUTP1XVAS0DJz4nJkYuDEN2TU12Q0V8VFJcMikjJzog',
        'ATorPiIhPwD//wAp//QCAwK8BiYARwAAAAYA2PUA//8AKf/0AgMCyAYmAEcAAAAGANlyAP//ACn/9AIDAswGJgBHAAAABwDVAIAAAP//ACn/',
        '9AIDAr0GJgBHAAAABgDXKgAAAQAcAAABbgLKABcAAHMRIzUzNTQ2MzIWFwcmJiMiBhUVMxUjEXhcXElLFDIcHhcgCyMjkZEBr0U5Tk8ODT8J',
        'Ci0vM0X+UQAAAgAp/ywCBQIAACIAMgAARSImJic3HgIzMjY2NTUGBiMiJiY1NDY2MzIWFzUzERQGBgMyNjY1NCYmIyIGBhUUFhYBDjBPNwwe',
        'DTBBJTBNKxtYN0NmOTlmQzdYG1BAcDcsRCYnQy0vSSkqSdQTFwhBBxUPJ1NBNS0zQHNKTHNAMi5U/jxWdDoBHTBTNzVTLy9TNTdTMAAAAQBG',
        'AAAB9wK8ABUAAHMRMxE2NjMyFhYHESMRNCYmIyIGFRFGUBlQNTpYMQFQIzwmQkkCvP7vKSwvZlP+6AEASk4dXVX+/QD//wBCAAAApgLMBiYA',
        'UAAAAAYA1kIAAAEASwAAAJsB9AADAABzETMRS1AB9P4M//8AMAAAAQwCvAYmAFAAAAAHANj/SQAA////yAAAAR0CyAYmAFAAAAAGANnGAAAD',
        'AAEAAADnAswACwAXABsAAFMiJjU0NjMyFhUUBiMiJjU0NjMyFhUUBhMRMxG3Ex0dExQcHJoTHR0TFBwcBlACbB0TFBwcFBMdHBQUHBwUFBz9',
        'lAH0/gz////+AAAA3AK9BiYAUAAAAAcA1/9+AAAAAv/L/ykAywLOAAsAGQAAUyImNTQ2MzIWFRQGAyInNxYWMzI1ETMRFAaYFB4eFBUeHoQl',
        'OR4YIQpEUEwCaR4UFh0dFhQe/MAaQwkKVwIq/dROUQAAAQBGAAAB5AK8AAsAAHMRMxE3MwcTIycHFUZQ1WW6zmOgSwK8/lbiyP7U8k+jAAEA',
        'RgAAAJYCvAADAABzETMRRlACvP1EAAEARgAAAxsCAAAkAABzETMXNjYzMhYXNjYzMhYHESMRNCYmIyIGFREjETQmJiMiBhURRksEF0gwPFUT',
        'FVE4VGEBUB80IjtCUB81IjpCAfRGKCo4OTc6cHL+4gEASk4dXVX+/QEASk4dXVX+/QAAAQBGAAAB9gIAABUAAHMRMxc2NjMyFhYHESMRNCYm',
        'IyIGFRFGSwQZUDU7VzEBUCI8JkJJAfRLKi0vZlP+6AEASk4dXVX+/QD//wBGAAAB9gK+BiYAWQAAAAYA2xsAAAIAKf/0AhsCAAAPAB8AAEUi',
        'JiY1NDY2MzIWFhUUBgYnMjY2NTQmJiMiBgYVFBYWASNJcUA/cUhKcT8/cEkySisrTDIxSysrTQxDdk1NdkNDdk1NdkNKMFQ4OFQwMFQ4N1Uw',
        'AP//ACn/9AIbArwGJgBbAAAABgDY9gD//wAp//QCGwLIBiYAWwAAAAYA2XMA//8AKf/0AhsCzAYmAFsAAAAHANUAggAA//8AKf/0AhsCvQYm',
        'AFsAAAAGANcsAAADABz/9AInAgAAAwATACMAAHMBMwEXIiYmNTQ2NjMyFhYVFAYGJzI2NjU0JiYjIgYGFRQWFhwBtFf+S7BKcUA/cUlJcT8/',
        'cEgxSyorTDExTCssTAH0/gwMQ3ZNTXZDQ3ZNTXZDSjBUODhUMDBUODdVMP//ACn/9AIbAr4GJgBbAAAABgDbJgD//wAp//QDuwIABCYAWwAA',
        'AAcARwG4AAAAAgBL/zgCJgIAABIAIgAAVxEzFzY2MzIWFhUUBgYjIiYnERMyNjY1NCYmIyIGBhUUFhZLSwQcVzdDZjk5ZkM3VhyXL0krKUov',
        'LEUnJ0TIArxVLTRCdk5Nd0IzLf7kAQUwVjc3VjAwVjc3VjAAAgBG/zgCIQK8ABIAIgAAVxEzETY2MzIWFhUUBgYjIiYnERMyNjY1NCYmIyIG',
        'BhUUFhZGUBxWN0NmOTlmQzdWHJcvSSspSi8sRScnRMgDhP7kLTNCdk5Nd0IzLf7kAQUwVjc3VjAwVjc3VjAAAgAp/zgCBAIAABIAIgAARREG',
        'BiMiJiY1NDY2MzIWFzczEQMyNjY1NCYmIyIGBhUUFhYBtBtXN0NmOTlmQzdXGwRM5yxEJydELS9JKipKyAEcLTNCd01OdkI0LVX9RAEFMFY3',
        'N1YwMFY3N1YwAAABAEYAAAFHAfYADAAAcxEzFTY2MxUiBgYVEUZQHl80LFE0AfRZLyxLHUI5/u0AAQAp//QBrAIAACsAAFciJiYnNxYWMzI2',
        'NTQmJycmJjU0NjMyFhYXByYmIyIGFRQWFxceAhUUBgb1N1I3DEYRRCkvQC8uMERMXVwsSDQMRg08Ky40KyoyMUIiMFIMITYgHSIqJSIfJgwN',
        'EkkuR08aLyAfIh4nIxQjCw0MLzwiLUIjAAEARgAAAgYCyAAqAABzETQ2NjMyFhYVFAYHFhYVFAYGIyM1MzI2NTQmIyM1MzI2NjU0JiMiBhUR',
        'RjdhPz9fNiwpNDY1YkUyLkNKSkAtBjxFHEk5OkoCAD1aMTBYOzhSFxdWPTtSLUw9NDpAVh02JjZCRjj+AAABABL/9AFcApAAFwAARSImNREj',
        'NTM1MxUzFSMRFBYzMjY3FwYGAQJJUFdXUJaWKSUMFxMfGioMTEUBKEecnEf+4CYpBw5BEQ0AAAEAOf/0AegB9AAVAABXIiYmNREzERQWFjMy',
        'NjURMxEjJwYG+zpXMVAiPSZBSVBLBBlQDC9nUgEY/wBKTh1eVAED/gxLKi0A//8AOf/0AegCvAYmAGoAAAAGANjsAP//ADn/9AHoAsgGJgBq',
        'AAAABgDZaQD//wA5//QB6ALMBiYAagAAAAYA1XcA//8AOf/0AegCvQYmAGoAAAAGANchAAABAAkAAAH/AfQABgAAcwMzExMzA9rRU6inVNEB',
        '9P5pAZf+DAABAAoAAAMGAfQADAAAcwMzExMzExMzAyMDA7SqUYKEUIKCUapQg4QB9P58AYT+fwGB/gwBh/55AAEACgAAAdEB9AALAABzEycz',
        'FzczBxMjJwcKuaxfeXdfqbVggoQBA/GwsPL+/sLCAAEACf8sAgYB9AAUAABXIiYnNxYWMzI2NzcDMxMTMwMOAnMTMhweFyMKGyMMItdVqqhW',
        '8BMpOtQPDEMKCh0bVAHy/msBlf3GLEAiAP//AAn/LAIGArwGJgByAAAABgDY3AD//wAJ/ywCBgLMBiYAcgAAAAYA1WcAAAEALQAAAb4B9AAJ',
        'AABzNQEhNSEVASEVLQEn/tkBj/7YASpAAW5GPv6QRgAAAgAcAYkBJALDABAAJQAAUycuAiMiBgcnNjYzMhYVFQciJjU0NjMzFSMiFRQWMzI2',
        'NTcUBuQFAQsdGxcdCj8UPytDRZg1Ozs1ZE5AHBkhJiA8AZCaHykXExAWIiVLRKQHMSstMC8uEhUrIgU/SAACABwBiQFRAsMADgAaAABTIiYm',
        'NTQ2NjMyFhUUBgYnMjY1NCYjIgYVFBa3LUYoKEYsRVYoRS0lLS4lJC4vAYkoRy4uRyhYRS5HKEA0KSk0NCkpNAACAC7/9AJTAsgADwAfAABF',
        'IiYmNTQ2NjMyFhYVFAYGJzI2NjU0JiYjIgYGFRQWFgFAUHxGRntRUXtHRnxROFcxMVc4OFYxMVcMXaNqaqNdXaNqaqNdTEqAVFSBSUmBVFSA',
        'SgAAAQA8AAABLAK8AAsAAHMRBgYnNRY2NjczEdkmTygVOj4XTAJNHycBTQEeMBr9RAAAAQAcAAAB9ALIACQAAHM1NDY2Nzc+AjU0JiYjIgYG',
        'Byc+AjMyFhYVFAYHBwYGByEVORszJZEaJxYiPiopPigJVgw/YjxGZjk8OYkoKwMBXkYhQUAcbRIvMxgjOSIfMx0RLU4wNVs6N2IuaB5CJEsA',
        'AAEAO//0AfECyAAwAABFIiYmJzceAjMyNjU0JiYjIzUzMjY1NCYmIyIGBgcnPgIzMhYWFRQGBxYWFRQGBgENM1M7EUYLITQmRFIxXEATE1Zl',
        'ID0oGy8nEEITO0wtPWE4PDQ8RT1oDB8yHCcOIxhOOy0+IEg7Nx4zHw8dFiYfLhowUzQ1TRcaW0E+XTMAAgArAAACTwK8AAoADQAAYTUhNQEz',
        'ETMVIxUlMxEBbv69AT9Wj4/+zOKqQQHR/jlLqvUBTAAAAQA7//QCEAK8ACEAAEUiJiYnNxYWMzI2NTQmIyIGBycTIRUhBzY2MzIWFhUUBgYB',
        'IipXTRlEI1IsRVdURCVIFEwiAXX+1hUcRCNAZDo9awwZNCknLChVRURWIRgSAXJM3xEUOGRBRGc6AAIALf/0AhgCyAAfAC8AAEUiLgI1ND4C',
        'MzIWFwcmJiMiBhcnNjYzMhYWFRQGBicyNjY1NCYmIyIGBhUUFhYBKkhiOhklRmQ/NGcoLyBKImZqBhIYakhDaTs8a0ctRScnRS0sRigoRgw3',
        'XntFWo5jNCEdPBYZrK8SPUc6Z0JBZzlKJ0UtLUUmJkUtLUUnAAABACoAAAH7ArwABgAAcwEhNSEVAVIBTP6MAdH+tAJvTUb9igADADf/9AIv',
        'AsgAGwApADUAAEUiJiY1NDY3JiY1NDY2MzIWFhUUBgcWFhUUBgYnMjY1NCYjIgYGFRQWFhMyNjU0JiMiBhUUFgEyS3I+RDsvNjhmQ0VlOTYv',
        'O0Q/cU1KXl5KMEsrK0swQFBQQD5QUAwxVzo+XxgXUjY4VjAwVjg2UhcYXz46VzFKRzk6SSE7JyY6IAFSPzM4RUU4Mz8AAAIAHv/0AgkCyAAf',
        'AC8AAEEyHgIVFA4CIyImJzcWFjMyNicXBgYjIiYmNTQ2NhciBgYVFBYWMzI2NjU0JiYBC0pgOxkmRmM/NGcpLyBLImZrBxIYakhEaDs8a0Ys',
        'RicnRiwuRScnRQLIN157RVqOYzQhHTwWGayuET1IO2ZDQmU6SidFLS1FJydFLS1FJwACACoBGADKArwABAAMAABTETczEQM1MjY3FwYGhAc/',
        'oBQ2Fy4kRgEYAX0n/lwBJ0EkGC4mLAACABQBGAE/AsMAHgAjAABTJzQ2Njc3NjY1NCYjIgYHJz4CMzIWFRQGBwcOAgc1NzMVbEgUJRhGFCAl',
        'IR4mB0oGKD4oQ08pJEUOGxFKN+QBRwgSKSkSMw8oFBsjIxYOHTEfRzgmOhwyChwdOzcKQQAAAgApAREBQgLDABgAMQAAUyImJzcWFjMyNjU0',
        'JiYjIzUzMhYWFRQGBic1MzI2NTQmIyIGByc+AjMyFhYVFAYGI7U3SQxCCx8bIScVLCIWEzFQLydAXBYsLyMeEyMMQAonNh4nPCQuTSwBETAk',
        'FhEaJh0UHhEzHjgoJjcd0DIdHBchExYWGiUTHTMhJTIaAAMAHgEYAXMCvAADAAgADQAAUycTFwM1NyEVBxEnMxFTNbws6CsBKpIHTAGMHgES',
        'Kf7dOgU/WAF7Kf5cAAH/UwAAAYYCvAADAABjATMBrQHhUv4fArz9RP//ACoAAAMyArwEJgCCAAAAJwCGARkAAAAHAIMB8/7o//8AKgAAAycC',
        'vAQmAIIAAAAnAIYBGQAAAAcAhQG0/uj//wApAAADcALDBCYAhAAAACcAhgFiAAAABwCFAf3+6P//ACoBfADKAyAGBgCCAGT//wAUAXwBPwMn',
        'BgYAgwBk//8AKQF1AUIDJwYGAIQAZAABADD/8gCfAGEACwAAVyImNTQ2MzIWFRQGaBchIRcXICAOIRYXISEXFiEAAAEAKP+NALsAYAADAABX',
        'NzMHKDlaTnPT0wAAAgBG//4AtwH2AAsAFwAAUyImNTQ2MzIWFRQGAyImNTQ2MzIWFRQGfhchIRcWISEVFyAgFxchIQGHIBcXISEXFyD+dyEX',
        'FyAgFxchAAIAKv+NALwB9QALAA8AAFMiJjU0NjMyFhUUBgM3Mwd6FiEhFhchIWc5WU0BhiEWFyEhFxYh/gfT0///ADD/8gI0AGEEJgCQAAAA',
        'JwCQAMsAAAAHAJABlQAAAAIAXf/yAMwCvAADAA8AAHcDMwMHIiY1NDYzMhYVFAZsA1cCKRchIRcXICDLAfH+D9kgFxchIRcXIAACAF3/NgDM',
        'AgAAAwAPAABTEyMTNzIWFRQGIyImNTQ2vgJXAykXICAXFyEhASf+DwHx2SEXFiEhFhchAAACACD/8gHKAsgAGAAkAAB3Jzc2NjU0JiMiBgcn',
        'NjYzMhYWFRQGBgcVByImNTQ2MzIWFRQGrwE0QlRPPy5FDEsUaU1CZDozWjwpGCAgGBgfH7yyAgFJPzlLKyAXOEc1Xjw5WDUFcsogFxggIBgX',
        'IAAAAgAQ/ysBuwIBABgAJAAAQRcHBgYVFBYzMjY3FwYGIyImJjU0NjY/AjIWFRQGIyImNTQ2ASsBNEJUUD4uRQxME2tNQWU6M1s7ASkXICAX',
        'GCAgATezAQFJPzpKKyAYOEY1Xjw6VzUEc8ogGBcgIBcYIAD//wBHAQ4AtgF9BAcAkAAXARwAAQCMALIBXQGDAA8AAHciJiY1NDY2MzIWFhUU',
        'Bgb0HS8cHC8dHTAcHDCyHS8dHS8cHC8dHS8dAAAFAEEBfgGgAswAAwAHAAsADwATAABBJzcXByc3FwcnNxcHJzMHByc3FwE9XyxszjptLB+n',
        'FqIjCUYIEw+iFQGBkR+HLCqHIAkuQz4ara0aMz1CAAAEAAoAAAJrArwAAwAHAAsADwAAYRMzAyU3IQcFEzMDAzchBwFUbkFu/nUIAjII/jdu',
        'QG6DCQIyCQK8/UTDODjDArz9RAG8ODgAAAEAD/+sAXYC6wADAABXATMBDwEUU/7uVAM//MEAAAEAD/+sAXYC6wADAABFIwEzAXZV/u5TVAM/',
        'AAABADoBBQFmAU4AAwAAUzUhFToBLAEFSUkAAAEAAAEFAiYBTgADAABRNSEVAiYBBUlJAAEAAAEFBEwBTgADAABRNSEVBEwBBUlJAAEAE/+3',
        'AaMAAAADAABXNSEVEwGQSUlJAAEAOf+cATEDIAARAABXLgI1NDY2NzMOAhUUFhYX3y5MLCxMLlIuTCwsTC5kPY+gVlefjz1Akp1TUp6RQQAA',
        'AQAv/5wBJwMgABEAAFcjPgI1NCYmJzMeAhUUBgaBUi9LLCxLL1IvSywsS2RBkZ5SU52SQD2Pn1dWoI8AAgA6/5wBRwMgABIAJQAAUzUyNjY1',
        'ND4CMxUOAhUUBgYTIi4CNTQmJiM1MhYWFRQWFhc6KCoRDiZDMyUnEB1NxjNDJg4RKihHTR0QKCQBUysWODRWcEAaRwElXFZFTB3+SRpAcFY0',
        'OBYrHUtGVV0lAQAAAgA6/5wBRwMgABIAJQAAQSImJjU0JiYnNTIeAhUUFhYzATU+AjU0NjYzFSIGBhUUDgIBR0ZOHQ8oJTRCJg8QKyf+8yUo',
        'Dx1ORicrEA8mQgFTHUxFVlwlAUcaQHBWNDgW/h5HASVdVUZLHSsWODRWcEAaAAABAF3/nAD6AyAABwAAVxEzFSMRMxVdnU5OZAOES/0SSwAA',
        'AQBJ/5wA5gMgAAcAAFcjNTMRIzUz5p1PT51kSwLuS///ACj/jQC7AGAEBgCRAAAAAgAR/40BOABgAAMABwAAVzczByM3MwemOVlO2ThaTnPT',
        '09PTAAACABEB6AE4ArwAAwAHAABTByM3MwcjN6M5WU3aOVlNArzU1NTUAAIAEgHoATkCvAADAAcAAFM3MwcjNzMHpzlZTtk5WU4B6NTU1NQA',
        'AQARAegAowK8AAMAAFMHIzejOVlNArzU1P//ABIB6QClArwEBwCR/+oCXP//ADEAYAHuAfQEJwCxAMEAAAAGALEAAAACADkAYAH2AfQABQAL',
        'AAB3IzcnMxcXIzcnMxeaYZmZYZsmYJmZYJtgysrKysrKygABADEAYAEtAfQABQAAdyc3MwcXzJubYZmZYMrKysoAAAEAOgBgATYB9AAFAAB3',
        'IzcnMxebYZmZYZtgysrK//8APAHiAQQCzAQmALQAAAAGALR4AAABADwB4gCMAswAAwAAUyczB0QIUAgB4urqAAIALv8sA68CywBDAFIAAEUi',
        'LgI1ND4CMzIeAhUUBgYjBiYnBgYjIiYmNTQ2NjMyFhc1MxEUFjMyNjY1NC4CIyIOAhUUHgIzMjY3FwYGAzI2NzUmJiMiBgYVFBYWAgNoq31F',
        'RX2sZ16cdD4wVzczPQMcWzlBZDk5ZEE4WhtPGBMhMx01XoNNWJBqOjpqkFgnWyAkKnBOPlUICFY+L0cpKUjURH2pZmapfEREfKlmTnhFATlE',
        'LDI9bEVGaj0wK1D+ihkdNFo7V5BqOjpqkFdXkGo7FRA4FhsBK049Nj1MKkkxMEsrAAEAN//yAnoCygA8AABFIiYmNTQ2Njc3PgI1NCYjIgYV',
        'FBYXFxMjAycuAjU0NjYzMhYWFRQGBgcHDgIVFBYzMj4CNTMUBgYBAztcNSI5IlsZMSI1KSQzJBt7+mbYeBclFC1LLzJRLipHLUkWKhpFNTRa',
        'RSVRVZUOLlQ1LEY5GD4SJi8dJy4wIx4vIJT+0QEEkRwyMhstRSgnRjAnRT0fMw8lMSMxPiNCXDddklIAAAQAGv+sAcUCvAAKAA4AEgAWAABT',
        'IiYmNTQ2NjMzEQMRMxEzETMRAzUzFew+XjY2Xj43IUkxSXw9AQE5ZEBCZDj+Rf6rAxD88AMQ/PACw01NAAACAFj/pgHhAsgAKQBUAABFIiYm',
        'JzcWFjMyNjU0JicnJiY1NDYzMhYWFwcmJiMiBhUUFhcXFhYVFAYnIiYmJzceAjMyNjU0JicnJiY1NDYzMhYWFwcmJiMiBhUUFhcXFhYVFAYB',
        'JDlVNApIDEAvOUA4Lz44TGBZM0guCj4NSyktNCwkPktRYGAySy4ILwgnNiAzPDkvPThNYVk0TDELRw0/LjE3LCQ9TFBgWiI3HxkhLi4lIiwL',
        'Dw9GOkpSIjYgFiIqLychJQkPE1QyQVj6IzogFBQjFSwkIisMEA9FOkpSITUgGCIqLyYiJQgPE1UyQVgAAAMALv/1AwECyAATADMAQwAARSIu',
        'AjU0PgIzMh4CFRQOAiciJiY1NDY2MzIWFxcHJyYmIyIGFRQWMzI2NzcXBwYGBzI2NjU0JiYjIgYGFRQWFgGYTINkNzdkg0xLhGI4OGKETTZU',
        'MDBTNjFXFQ09DQ02HTNBQjMeNQ8KQAwXWC9Ug0tLg1RUhEtLhAs3Y4NMTINkNzdkg0xMg2M3ozJZOztZMjQpGxgVGR9JOjpJIxwUGBktOGJM',
        'hlZXhkxMhldWhkwABAApAKsCRgLIABMAIwAxADoAAGUiLgI1ND4CMzIeAhUUDgInMjY2NTQmJiMiBgYVFBYWJxEzMhYVFAYHFyMnIxU1MzI2',
        'NTQmIyMBNzdjSioqSmM3OWJKKipKYjk/YDY2YD8+YDY2YCdpLTofGkU7PDE3FBscFzOrKkpjNzliSioqSmI5N2NKKjg2YT9AYDc3YEA/YTZI',
        'ASQzKhwsC3RqapoZFBUZAAIACAEYAygCvAALABMAAEEnESMRMxc3MxEjEQERIzUhFSMRAlmHSU+BgU5I/aiAAUmBAYLF/tEBpL+//lwBMf7P',
        'AWJCQv6eAAIALwG6AUICywAPABsAAFMiJiY1NDY2MzIWFhUUBgYnMjY1NCYjIgYVFBa4JT8lJT8lJUAlJUAlHCgoHBsoKAG6JkAlJT0kJD0l',
        'JUAmQC0eHSkpHR4tAAABAF3/JACkAxYAAwAAVxEzEV1H3APy/A4AAAIAZP8kAKsDFgADAAcAAFMRMxEDETMRZEdHRwFeAbj+SP3GAbj+SAAC',
        'ACkAAAH+ArwAAwAhAABhETMRJyImJjU0NjYzMhYXByYmIyIGBhUUFhYzMjY3FwYGAQI8GUpyQD9ySUhyHkkUTDExSysrTTExTRRJHnICvP1E',
        'YkN2TU12Q0I8ISgtMFU3N1UwMi0hQEgABgBNAJYB3gIoAA8AEwAfACMAJwArAABlIiYmNTQ2NjMyFhYVFAYGByc3FzcyNjU0JiMiBhUUFicn',
        'NxcTJzcXJyc3FwEYME8tLU8wMU0vLk7LMVMzRSw0NCwrNDRKVjBY2EoySVEzUzGzL00vLksuLksuL00vHTFTLw43Liw0NCwuN6hVMlb+xEsw',
        'SuEvUTIAAgAz/5kCAAMMACsALwAAZSImJic3FhYXMjY1NCYnJy4CNTQ2MzIWFhcHJiYjIgYVFBYXFxYWFRQGBgcRMxEBI0VjPAxKD1A6R1FJ',
        'OkUrRylwaT1aOQtLEU84O0Q1LEZbYTJibUoXKEEkGiY4ATktKzYPEQssQy9VYShAIxsqNDkvLC0LEBZmOjJSMH4Dc/yNAAADABL/9AJyAsgA',
        'IQAlACkAAEUiJiY1NDY2MzIWFhcHLgIjIgYGFRQWFjMyNjY3Fw4CATUhFSU1IRUBflOBSUiAUjRgSxVIEDVEIzlZMjJaOyRDNQ9JFUxf/mAB',
        'tf5LAbUMXaNqaqNdLVA0JSk9I0mAVFOCSCVDKyU2Vi8BDTk5gTk5AAABADAAAAISAsgAIgAAczUzMjY1NSM1MzU0NjYzMhYWFSc0JiMiBhUV',
        'MxUjFRQHIRUwGhUeTU00XDw7WjRTQjQ1RMnJEgFUTSQZlkiYPVoxMFpCCjZCRjiYSIcsIE0ABQAJAAACFgLGAAMABwALAA8AEwAAQScTMwER',
        'MxEnNSEVJTUhFSMDMxMBOEfGX/7PVeABa/6VAWvf3V7GASYgAYD9OgFQ/rC9OztpOzsBoP6AAAEAIgAAAk4CvAADAABzATMBIgHiSv4eArz9',
        'RAACAFUARwIaAg0AAwAHAABlETMRJTUhFQEVR/75AcVHAcb+Or9HRwAAAQB5AQYB9wFNAAMAAFM1IRV5AX4BBkdHAAACAHYAaAH6AewAAwAH',
        'AABlATcBBScBFwHI/q4wAVT+rDABUjJoAVIy/q0xMQFTMgADAHUAYwH6AfAAAwAPABsAAFM1IRUHIiY1NDYzMhYVFAYDIiY1NDYzMhYVFAZ1',
        'AYXCEhwcEhMaGhMTGxsTExoaAQZHR6MbExMaGhMTGwEyGxITGxsTEhsAAgBwAKICAAGxAAMABwAAUzUhFQU1IRVwAZD+cAGQAWpHR8hHRwAB',
        'AJEAYwHoAfEABgAAdzUlJTUFFZEBAP8AAVdjTnp3T59OAAABAIgAZAHeAfIABgAAQRUFBRUlNQHe/wABAP6qAfJOendPn04AAAMAVQAFAhoC',
        'LQADAAcACwAAUzUhFQE1IRUlETMRVQHF/jsBxf77RwE8Rkb+yT8/jQGb/mUAAAIAggC+AewBbQADAAcAAFM1IRUHNTMVggFqSEgBJUhIZ6+v',
        'AAEAOgDeAf0BmwAcAABlIiYmJyYmIyIGByM+AjMyFhcWFjMyNjczDgIBehwrIA8WIBAbHgZFAyE6JSc9FQ4jEhseBkUDIjjeEBwRGhooISlE',
        'KCIdDyMoISpDKAAAAgBOAXUB2AK8AAMABwAAQQMzEyETMwMBi6JSnf52m1GeAXUBR/65AUf+uQADADn/OAHoAfQADgAUABkAAEUiJjc3FBYW',
        'MzI2NTMUBgURMxEHESUnETMRAQZOXQEtIj0mQUknXv7YUAQBGAVQDHByHkpOHV5Ud4a8Arz+WgH+68hcAZj+DAAFAC//8ALiAswAAwATAB8A',
        'LwA7AABzATMBBSImJjU0NjYzMhYWFRQGBicyNjU0JiMiBhUUFgEiJiY1NDY2MzIWFhUUBgYnMjY1NCYjIgYVFBZhAfFd/gwBiy1HJydHLS5G',
        'KChGLicwMCclMTH+qi5GKChGLi5GKChGLiYwMCYlMTECvP1EECtLMDFKKytKMTBLK0A6LCw6OiwsOgFQK0swMUorK0oxMEsrQDosLDo6LCw6',
        'AAADAFoAAAJiAsgAAwAHAAsAAEEDJwETIxEzFwcDNwGE9DYBBSRJSd838iYCf/7tLwEt/TgChuwvARRJAAADAFr/9AJiArwAAwAHAAsAAGUH',
        'ATcTESMRAQEnEwGEJf77NvNJASj+/SbyPUkBLS8BbP16Aob+Zv7SSQEUAAL/9AJsAUsCzAALABcAAEEiJjU0NjMyFhUUBiEiJjU0NjMyFhUU',
        'BgEbFBwcFBQcHP71Ex0dExQcHAJsHRMUHBwUEx0cFBQcHBQUHAABAAACaABkAswACwAAUyImNTQ2MzIWFRQGMhQeHhQVHR0CaB4UFR0dFRQe',
        'AAEAgAI7AV4CvQADAABBJzMXAQKCZngCO4KCAAABAOcCOwHDArwAAwAAUzczB+d1Z4ECO4GBAAIAAgJGAVcCyAAEAAkAAFMnNTMXITczFQf/',
        'g2J5/qt5YoMCRn8DgoIDfwAAAgAwAi0A8ALmAA8AFwAAUyImJjU0NjYzMhYWFRQGBicyNTQjIhUUkRosGxsrGxosGRksGiQkJQItGSoZGioZ',
        'GSoaGSoZNiYnJyYAAAEAbQI2AbECvgAYAABBIi4CIyIGByM+AjMyHgIzMjY3MwYGAU0dJBcUDRARBUEDGS0dHCIYFQ8REANABTICNhYcFhEV',
        'Gy8cFhwWFBIoPgAAAf/9Aj8BLwKIAAMAAEM1IRUDATICP0lJAAABAKz/LgFvAAYAFQAARSImJzcWFjMyNjU0Jic3FwcWFhUUBgEMEy4fFA8j',
        'DhIdJSceNQslHy/SChEwBw4OFhkZBkYMGg0vGic1//8AMAJsAYcCzAQGANU8AP//AAACOwDeAr0EBgDXgAD//wABAjsA3QK8BAcA2P8aAAD/',
        '/wAKAkYBXwLIBAYA2QgAAAIASgItAQoC5gAPABcAAFMiJiY1NDY2MzIWFhUUBgYnMjU0IyIVFKoaLBoaLBobKxoaKxslJSUCLRkqGRoqGRkq',
        'GhkqGTYmJycmAP//AAoCNgFOAr4EBgDbnQD////9Aj8BLwKIBAYA3AAA//8ACv8uAM0ABgQHAN3/XgAAAAAADACWAAMAAQQJAAAAqAAAAAMA',
        'AQQJAAEADgCoAAMAAQQJAAIADgC2AAMAAQQJAAMAMADEAAMAAQQJAAQAHgD0AAMAAQQJAAUAGgESAAMAAQQJAAYAHgEsAAMAAQQJABAADgCo',
        'AAMAAQQJABEADgC2AAMAAQQJAQAADAFKAAMAAQQJARYADAFWAAMAAQQJARcACgFiAEMAbwBwAHkAcgBpAGcAaAB0ACAAMgAwADIAMgAgAFQA',
        'aABlACAARgBpAGcAdAByAGUAZQAgAFAAcgBvAGoAZQBjAHQAIABBAHUAdABoAG8AcgBzACAAKABoAHQAdABwAHMAOgAvAC8AZwBpAHQAaAB1',
        'AGIALgBjAG8AbQAvAGUAcgBpAGsAZABrAGUAbgBuAGUAZAB5AC8AZgBpAGcAdAByAGUAZQApAEYAaQBnAHQAcgBlAGUAUgBlAGcAdQBsAGEA',
        'cgAyAC4AMAAwADIAOwBOAE8ATgBFADsARgBpAGcAdAByAGUAZQAtAEwAaQBnAGgAdABGAGkAZwB0AHIAZQBlACAAUgBlAGcAdQBsAGEAcgBW',
        'AGUAcgBzAGkAbwBuACAAMgAuADAAMAAyAEYAaQBnAHQAcgBlAGUALQBSAGUAZwB1AGwAYQByAFcAZQBpAGcAaAB0AEkAdABhAGwAaQBjAFIA',
        'bwBtAGEAbgAAAAMAAAAAAAD/nAAyAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAB//8ADwABAAIADgAAAAAAAACWAAIAFgABAAcAAQAKABIAAQAU',
        'ABQAAQAWAB0AAQAfACgAAQAsADMAAQA1ADUAAQA3AEEAAQBDAEUAAQBHAEsAAQBNAFcAAQBZAGIAAQBmAGcAAQBpAG4AAQBwAHAAAQByAHcA',
        'AQC/AL8AAQDVANUAAwDXANgAAwDbANwAAwDeAOAAAQDjAOMAAQABAAEAAAAIAAEABQDVANcA2ADbANwAAQAAAAoAJgBAAAJERkxUAA5sYXRu',
        'AA4ABAAAAAD//wACAAAAAQACa2VybgAObWFyawAUAAAAAQAAAAAAAQABAAIABgoEAAIACAACAAoIXAABAGQABAAAAC0AwgFIAfoCBAKyAtQC',
        '3gN4A5YESATqBZwGGgdMB0wHTAdMB0wHTAdMB0wHTAbIBzIHPAdCB0wHTAdMB0wHTAdMB0wHTAdMB1IHWAdYB1gHWAdYB14HZAf+CCAAAQAt',
        'AAEAEwAUABwAHQAhACkALAAuADQANQA2ADcAQQBCAEMARABHAEgASQBKAEsATABWAFkAWwBcAF0AXgBfAGAAYQBiAGMAZABnAG8AcAByAHMA',
        'dAB1AKMAqgCuACEACv/qABT/5wAh/+oALv/zADT/1QA1/98AN//2ADr/+QA7//kAPP/5AD7/+QA///kAQP/5AEH/+QBD//kARP/5AEX/+QBG',
        '//kAR//5AEj/+QBJ//kASv/5AEv/+QBN//kAW//5AFz/+QBd//kAXv/5AF//+QBg//kAYf/5AGL/+QBl//kALAA6//oAO//6ADz/+gA+//oA',
        'P//6AED/+gBB//oAQ//6AET/+gBF//oARv/6AEf/+gBI//oASf/6AEr/+gBL//oATf/6AFX//gBY//YAWf/2AFr/9gBb//oAXP/6AF3/+gBe',
        '//oAX//6AGD/+gBh//oAYv/6AGP/9gBl//oAZv/2AGf/9gBq//YAa//2AGz/9gBt//YAbv/2AG///gBw//4Acv/+AHP//gB0//4Adf/2AAIA',
        'Af/5ABb/7wArADr/+AA7//gAPP/4AD7/+AA///gAQP/4AEH/+ABD//gARP/4AEX/+ABG//gAR//4AEj/+ABJ//gASv/4AEv/+ABN//gAWP/+',
        'AFn//gBa//4AW//4AFz/+ABd//gAXv/4AF//+ABg//gAYf/4AGL/+ABj//4AZf/4AGb//gBn//4Aav/+AGv//gBs//4Abf/+AG7//gBv//gA',
        'cP/4AHL/+ABz//gAdP/4AHX//gAIACH/7gAu/7UAN//zAG//+wBw//sAcv/7AHP/+wB0//sAAgAVAAAAN//1ACYAOv/2ADv/9gA8//YAPv/2',
        'AD//9gBA//YAQf/2AEP/9gBE//YARf/2AEb/9gBH//YASP/2AEn/9gBK//YAS//2AE3/9gBY//wAWf/8AFr//ABb//YAXP/2AF3/9gBe//YA',
        'X//2AGD/9gBh//YAYv/2AGP//ABl//YAZv/8AGf//ABq//wAa//8AGz//ABt//wAbv/8AHX//AAHAAEAAgAu//0Ab//7AHD/+wBy//sAc//7',
        'AHT/+wAsAAH/vAA6/8IAO//CADz/wgA+/8IAP//CAED/wgBB/8IAQ//CAET/wgBF/8IARv/CAEf/wgBI/8IASf/CAEr/wgBL/8IATf/CAFj/',
        '0QBZ/9EAWv/RAFv/wgBc/8IAXf/CAF7/wgBf/8IAYP/CAGH/wgBi/8IAY//RAGX/wgBm/9EAZ//RAGr/0QBr/9EAbP/RAG3/0QBu/9EAb//0',
        'AHD/9ABy//QAc//0AHT/9AB1/9sAKAAB/9UAIf/9ADr/2AA7/9gAPP/YAD7/2AA//9gAQP/YAEH/2ABD/9gARP/YAEX/2ABG/9gAR//YAEj/',
        '2ABJ/9gASv/YAEv/2ABN/9gAWP/7AFn/+wBa//sAW//YAFz/2ABd/9gAXv/YAF//2ABg/9gAYf/YAGL/2ABj//sAZf/YAGb/+wBn//sAav/7',
        'AGv/+wBs//sAbf/7AG7/+wB1//sALAAB/98AOv/XADv/1wA8/9cAPv/XAD//1wBA/9cAQf/XAEP/1wBE/9cARf/XAEb/1wBH/9cASP/XAEn/',
        '1wBK/9cAS//XAE3/1wBY//0AWf/9AFr//QBb/9cAXP/XAF3/1wBe/9cAX//XAGD/1wBh/9cAYv/XAGP//QBl/9cAZv/9AGf//QBq//0Aa//9',
        'AGz//QBt//0Abv/9AG///wBw//8Acv//AHP//wB0//8Adf/9AB8AOv/pADv/6QA8/+kAPv/pAD//6QBA/+kAQf/pAEP/6QBE/+kARf/pAEb/',
        '6QBH/+kASP/pAEn/6QBK/+kAS//pAE3/6QBb/+kAXP/pAF3/6QBe/+kAX//pAGD/6QBh/+kAYv/pAGX/6QBv//gAcP/4AHL/+ABz//gAdP/4',
        'ACsAOv/EADv/xAA8/8QAPv/EAD//xABA/8QAQf/EAEP/xABE/8QARf/EAEb/xABH/8QASP/EAEn/xABK/8QAS//EAE3/xABY/+QAWf/kAFr/',
        '5ABb/8QAXP/EAF3/xABe/8QAX//EAGD/xABh/8QAYv/EAGP/5ABl/8QAZv/kAGf/5ABq/+QAa//kAGz/5ABt/+QAbv/kAG//9gBw//YAcv/2',
        'AHP/9gB0//YAdf/iABoAOv/9ADv//QA8//0APv/9AD///QBA//0AQf/9AEP//QBE//0ARf/9AEb//QBH//0ASP/9AEn//QBK//0AS//9AE3/',
        '/QBb//0AXP/9AF3//QBe//0AX//9AGD//QBh//0AYv/9AGX//QACAE8AAACk//4AAQCk//4AAgBNAAAApP/9AAEApP/9AAEAZwAAAAEArgAb',
        'AAEAWwAAACYAOv/9ADv//QA8//0APv/9AD///QBA//0AQf/9AEP//QBE//0ARf/9AEb//QBH//0ASP/9AEn//QBK//0AS//9AE3//QBY//4A',
        'Wf/+AFr//gBb//0AXP/9AF3//QBe//0AX//9AGD//QBh//0AYv/9AGP//gBl//0AZv/+AGf//gBq//4Aa//+AGz//gBt//4Abv/+AHX//gAI',
        'AAEAIQACACEAAwAhAAQAIQAFACEABgAhAAcAIQAIACEADABYAAAAWQAAAFoAAABjAAAAZgAAAGf/vQBqAAAAawAAAGwAAABtAAAAbgAAAHUA',
        'AAACAHwABAAAAMgBJgAJAAYAAAAAAAAAAP/z//sAAAAAAAD/9wAAAAAAAAAAAAAAAP/4AAAAAAAAAAAAAP/0AAAAAP/fAAAAAAAAAAAAAP/0',
        'AAAAAAAAAAAAAP/1AAAAAAAAAAAAAP/9AAAAAAAAAAAAAP/7AAAAAAAAAAAAAgAMAAEABwAAAAwADQAHACEAJwAJAC4ANQAQADcAOAAYADoA',
        'RAAaAEcASwAlAE4ATgAqAFYAVgArAFgAZAAsAGkAaQA5AG8AdAA6AAIADwABAAcAAwAMAA0AAQAhACcAAQAuAC4ABAAvADMAAQA0ADUABAA3',
        'ADgABAA6AEAAAgBOAE4AAgBWAFYABgBYAFoAAgBpAGkABwBvAHAABQBxAHEACAByAHQABQACABQALgAuAAMANAA1AAMANwA4AAMAOgA8AAEA',
        'PgBBAAEAQwBLAAEATQBNAAEAWwBiAAEAZQBlAAEAbwBwAAQAcQBxAAUAcgB0AAQAlQCVAAIAlwCXAAIAmwCbAAIApACkAAIApgCmAAIAqACo',
        'AAIAqwCsAAIAswC0AAIABAAAAAEACAABAAwAGgABAJAAxAABAAUA1QDXANgA2wDcAAIAEwABAAcAAAAKABIABwAUABQAEAAWAB0AEQAfACgA',
        'GQAsADMAIwA1ADUAKwA3AEEALABDAEUANwBHAEsAOgBNAFcAPwBZAGIASgBmAGcAVABpAG4AVgBwAHAAXAByAHcAXQC/AL8AYwDeAOAAZADj',
        'AOMAZwAFAAAAFgAAABwAAAAiAAAAKAAAAC4AAQCfAfQAAQD1AfQAAQErAfQAAQD7AfQAAQCWAfQAaADYANgA2ADSANgA2ADeAOQA5ADqAPAA',
        '/AD8APwA9gD8AQIBGgEaARoBCAEaAQ4BFAEaASABJgE+AT4BPgEsAT4BMgE4AT4BRAFKAVABXAFcAVwBVgFcAWIBaAFoAW4BdAGAAYABegGA',
        'AYABhgGMAZIBkgGYAZ4B7AHsAaQB7AGqAbABvAG8AbwBvAG2AbwBwgHIAc4B1AHaAeYB5gHmAeAB5gHsAfIB+AH+AgQCCgIWAhYCFgIQAhYC',
        'HAIiAiICKAIuAjQCOgJAAkYCTAJSAlgAAQFSA3sAAQFSAqMAAQFSA34AAQGBAqMAAQEzAqMAAQFyAqMAAQExA3sAAQExAqMAAQGCArwAAQCK',
        'A3sAAQGEAp4AAQExArwAAQCIAqMAAQF+AqAAAQF+A3sAAQGEA3sAAQGIAqMAAQGEA34AAQGEAqMAAQEiAqMAAQE9AqMAAQEUAqMAAQFiA3sA',
        'AQFiAqMAAQHgAp4AAQEuAp4AAQFBAqMAAQD/AfQAAQD8AswAAQD8AfQAAQD8As8AAQJqAfQAAQEjAfQAAQHaArwAAQEfAfQAAQEgAswAAQEV',
        'AfQAAQBuArwAAQB0AswAAQB0AfQAAQCYAfQAAQDzAyAAAQBuAqMAAQEWAfQAAQEWAs8AAQEhAswAAQEhAfQAAQEgAfQAAQEhAs8AAQLXAfQA',
        'AQChAfQAAQD4AfQAAQC3AfQAAQEXAswAAQEXAfQAAQGJAfQAAQEHAfQAAQEHAswAAQD0AfQAAQCfArwAAQC1ArwAAQEjAmIAAQDcAswAAQB2',
        'AfQAAQBFAfQAAQCYAs8AAAABAAAACgAmACgAAkRGTFQADmxhdG4AGAAEAAAAAP//AAAAAAAAAAAAAAAA'))
    'Figtree-SemiBold.ttf' = (-join @(
        'AAEAAAAOAIAAAwBgR0RFRgt9C6gAAEG4AAAArEdQT1NZbF0OAABCZAAADW5HU1VCuPq49AAAT9QAAAAqT1MvMmB2/RQAAAFoAAAAYGNtYXAh',
        'dEafAAAFYAAAAnxnYXNwAAAAEAAAQbAAAAAIZ2x5ZvWCYvEAAAmsAAA1wGhlYWQumF+aAAAA7AAAADZoaGVhB1UGUwAAASQAAAAkaG10eNdM',
        'JrYAAAHIAAADmGxvY2Hsy993AAAH3AAAAc5tYXhwAPYAmwAAAUgAAAAgbmFtZTS0WPcAAD9sAAACInBvc3T/nwAyAABBkAAAACAAAQAAAAIA',
        'g98IMBJfDzz1CAMD6AAAAADcjTVoAAAAAOdW5f//UP8kBEwDqQAAAAYAAgAAAAAAAAABAAADtv8GAAAEYf9Q/h4ETAPoAAAAAAAAAAAAAAAA',
        'AAAA5gABAAAA5gBVAAYARAAGAAEAAAAAAAAAAAAAAAAAAwABAAQCFQJYAAUAAAKKAlgAAABLAooCWAAAAV4AMgEsAAAAAAAAAAAAAAAAgAAA',
        'ZwAAAGoAAAAAAAAAAE5PTkUAgAANIhUDtv8GAAAD0wDeAAAAAQAAAAAB9AK8AAAAIAADAsQAZAK7AAkCuwAJArsACQK7AAkCuwAJArsACQK7',
        'AAkD8wAJAmQAUwLTACcC0wAnArcAUwLsAD8CTgBTAk4AUwJOAFMCTgBTAk4AUwImAFMC7gAnAu4AUwEaAFMBGgBAARr/0wEkAAgBGgACAhkA',
        'CAKEAFMCEgBTA1UAUwMGAFMDBgBTAw8AJwMPACcDDwAnAw8AJwMPACcDEwAjAw8AJwRhACcCUgBTAloAVwMRACcCfQBTAmIALAI8AA0CwQBJ',
        'AsEASQLBAEkCwQBJAsEASQLHAAkDzwAJAo0ACgJ2AAgCdgAIAnsAKQIMACICCAAiAggAIgIIACICCAAiAggAIgIIACIDbAAiAlAAPgIgACIC',
        'IAAiAk8AIgJBACICJwAiAikAIgIpACICKQAiAikAIgGAABoCVAAiAjUAPwD6ADsA+gBFAPoALwD6/8IA+v/zAPr/8QEa/8UCBQA+AOwAPgNg',
        'AD4CNAA+AjQAPgJFACICRQAiAkUAIgJFACICRQAiAkMAFQJFACID4QAiAlUAQwJQAD4CSgAiAWsAPgHSACICQgA+AYkAEAI0ADMCNAAzAjQA',
        'MwI0ADMCNAAzAh4ACAMvAAoCAAAKAiwABgIsAAYCLAAGAeMAJQFPABgBawAYAoUAJwGjADQCOwAaAicALwJ0ACECQgAyAj4AKAIkACQCZQAv',
        'Aj4AHgEZACQBbQASAWIAIQGKABcA3P9QA2IAJANCACQDjAAhARkAJAFtABIBYgAhAPEAAADxAAACWAAAAOgALgD1ACEBGgBGAR8AJgKfAC4B',
        'MwBTASoAUwH9ABoB0wALAQIAOwHcAHwB5QA5AnYACgGfAA8BnwAPAZsAOAImAAAETAAAAbQAEgFyADMBcgApAYcAOAGHADgBUABTAVAAPwDr',
        'ACEBcgALAX0ACwF9AA8AzAALAMwADgJYADACWAA2AYAAMAGAADgBeAA8AOMAPAPfACcChgAvAjoAEwIeAEYDIgAnAmoAIgNmAAkBdgApAQEA',
        'UwEjAGQCGwAiAkUARwIuACwCqgAQAkwALgI/AAgCdQAgAnUAVQJ1AHoCdQBwAnUAcgJ1AHICdQCJAnUAggJ1AFUCdQCCAnQAOAI5AEwCNAAz',
        'AyIALALQAFoC0ABaAAAACgAAAAAAAABkAAAA7AAAAAQAAAAuAAAAYQAA//cAAACpAdMALgD3AAAA9wABAYQACgGfAHABdQAKASz/9wDjAAoA',
        'AAACAAAAAwAAABQAAwABAAAAFAAEAmgAAAA4ACAABAAYAA0ALwA5AH4ArAD/ATEBUwLGAtoC3AMBAwQDCCAUIBogHiAiICYgOiBEIKwhIiGR',
        'IZMiEiIV//8AAAANACAAMAA6AKAArgExAVICxgLaAtwDAAMDAwggEyAYIBwgIiAmIDkgRCCsISIhkSGTIhIiFf//AIIAAABIAAAAAAAA/x8A',
        'AP4b/gj+B/3X/dj9zeCNAAAAAOB44G7geOBC4Bbfmd9C30Hetd6wAAEAAAA2AAAAUgDaAPIAAAGSAAAAAAAAAAAAAAAAAAABhgGKAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAACNAJUAswCcAMEA0gC2ALQAowCkAJsAxgCRAJ8AkACdAJIAkwDMAMoAywCXALUAAQAJAAoADAAOABMAFAAVABYA',
        'GwAcAB0AHgAfACEAKQArACwALQAuAC8ANAA1ADYANwA5AKcAngCoANAAogDfADoAQgBDAEUARwBMAE0ATgBPAFUAVgBXAFgAWQBbAGMAZQBm',
        'AGcAaQBqAG8AcABxAHIAdQClAL0ApgDPAI4AlgC/AMMAwADEAL4AuADeALkAdgCvAM4AugDkALwAzQCLAIwA4ADRALcAmQDlAIoAdwCwAIgA',
        'hwCJAJgABQACAAMABwAEAAYACAALABIADwAQABEAGgAXABgAGQANACAAJQAiACMAJwAkAMgAJgAzADAAMQAyADgAKgBoAD4AOwA8AEAAPQA/',
        'AEEARABLAEgASQBKAFQAUQBSAFMARgBaAF8AXABdAGEAXgDJAGAAbgBrAGwAbQBzAGQAdAAoAGIArQCuAKkAqwCsAKoAAAAAABoAOgBGAFIA',
        'XgBqAHYAmQDMAQABCwEwAV0BcwGRAZ0BqQG1AckCAAIXAiMCNgJCAm4CegKdArcCxgLfAvUDAQMzA2wDeAOEA5ADyQPVBBgEOgReBKAEzAUP',
        'BSAFRAVvBXsFhwWTBacFwwXdBfMF/wYVBlAGWwZmBnEGfAaHBpIG+AcuB10HaAegB+sIHwgqCDUIQAhLCG8IugjeCOkI9QkBCQwJOAlDCW0J',
        'hAmQCcgJ7An3CikKNAo/CkoKVQqOCpkKpQrbCxELSAtfC6AL2wv/DCMMLgw5DEQMTwxhDH0MlQy7DMYM0QznDR4NSA16DZINyg4QDisOYA6n',
        'DrkPCA9PD2sPow/qEAgQFhAmEDYQRhBOEFYQXhBeEF4QXhB0EIEQpxDEENQQ8REPEUcRgBGJEaURzxH0EgMSERIdEikSNRJBEmASfhK3EvET',
        'AhMSExoTLRNBE1UTYhNrE3cTjxOfE64TuhPHFDoUkBS4FTEVkhXlFgkWNRZCFlYWixbTFxwXXheNF7cXxRfZF+UX/RgpGDwYTRhfGHoYjBi6',
        'GNAY/RlXGXUZlBm6GdAZ3RnqGgAaJhpOGlsagBqIGpAamRqhGscazxrXGuAAAAACAAkAAAKzArwABwAKAABzATMBIychBxMzAwkBF3sBGHtF',
        '/tVEa91uArz9RKysARMBGAAAAwAJAAACswNpAAcACgAOAABzATMBIychBxMzAyc3MwcJARd7ARh7Rf7VRGvdbk5zgoECvP1ErKwBEwEYvoCA',
        '//8ACQAAArMDfwYmAAEAAAAHANkAnwC3//8ACQAAArMDjAYmAAEAAAAHANUAmQC3//8ACQAAArMDdAYmAAEAAAAHANcAbgC3//8ACQAAArMD',
        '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',
        'Ij4nJw4iGUEy',
        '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',
        'AABBIi4CIyIGByM+AjMyHgIzMjY3MwYGAVIfJhYUDw0RBk8EHDAhICUYFQ4QDgNPBjcCLBYcFhAWIzQcFhwWFRIyQgAAAf/3AjcBNQKYAAMA',
        'AEM1IRUJAT4CN2FhAAABAKn/LgF3AAYAFQAARSImJzcWFjMyNjU0Jic3FwcWFhUUBgEIFS8bExAfDBIaIiMdRA0kITfSDBA5BwwNEhYVBEgI',
        'HA0tGyo1//8ALgJcAaUC1QQGANUkAP//AAACNQD3Ar0EBgDXnAD//wABAjUA9wK8BAcA2P8VAAD//wAKAkEBegLIBAYA2QYAAAIAcAIhAUoC',
        '8gAPABcAAFMiJiY1NDY2MzIWFhUUBgYnMjU0IyIVFN0dMh4eMh0eMR4eMR4jIyMCIRwvHR4vHBwvHh0vHEQkJSUkAP//AAoCLAFrAsEEBgDb',
        'qQD////3AjcBNQKYBAYA3AAA//8ACv8uANgABgQHAN3/YQAAAAAADQCiAAMAAQQJAAAAqAAAAAMAAQQJAAEAIACoAAMAAQQJAAIADgDIAAMA',
        'AQQJAAMAMADWAAMAAQQJAAQAIACoAAMAAQQJAAUAGgEGAAMAAQQJAAYAIAEgAAMAAQQJABAADgFAAAMAAQQJABEAEAFOAAMAAQQJAQAADAFe',
        'AAMAAQQJAQ4AEAFOAAMAAQQJARYADAFqAAMAAQQJARcACgF2AEMAbwBwAHkAcgBpAGcAaAB0ACAAMgAwADIAMgAgAFQAaABlACAARgBpAGcA',
        'dAByAGUAZQAgAFAAcgBvAGoAZQBjAHQAIABBAHUAdABoAG8AcgBzACAAKABoAHQAdABwAHMAOgAvAC8AZwBpAHQAaAB1AGIALgBjAG8AbQAv',
        'AGUAcgBpAGsAZABrAGUAbgBuAGUAZAB5AC8AZgBpAGcAdAByAGUAZQApAEYAaQBnAHQAcgBlAGUAIABTAGUAbQBpAEIAbwBsAGQAUgBlAGcA',
        'dQBsAGEAcgAyAC4AMAAwADIAOwBOAE8ATgBFADsARgBpAGcAdAByAGUAZQAtAEwAaQBnAGgAdABWAGUAcgBzAGkAbwBuACAAMgAuADAAMAAy',
        'AEYAaQBnAHQAcgBlAGUALQBTAGUAbQBpAEIAbwBsAGQARgBpAGcAdAByAGUAZQBTAGUAbQBpAEIAbwBsAGQAVwBlAGkAZwBoAHQASQB0AGEA',
        'bABpAGMAUgBvAG0AYQBuAAAAAwAAAAAAAP+cADIAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAH//wAPAAEAAgAOAAAAAAAAAJYAAgAWAAEABwAB',
        'AAoAEgABABQAFAABABYAHQABAB8AKAABACwAMwABADUANQABADcAQQABAEMARQABAEcASwABAE0AVwABAFkAYgABAGYAZwABAGkAbgABAHAA',
        'cAABAHIAdwABAL8AvwABANUA1QADANcA2AADANsA3AADAN4A4AABAOMA4wABAAEAAQAAAAgAAQAFANUA1wDYANsA3AABAAAACgAmAEAAAkRG',
        'TFQADmxhdG4ADgAEAAAAAP//AAIAAAABAAJrZXJuAA5tYXJrABQAAAABAAAAAAABAAEAAgAGCgQAAgAIAAIACghcAAEAZAAEAAAALQDCAUgB',
        '+gIEArIC1ALeA3gDlgRIBOoFnAYaB0wHTAdMB0wHTAdMB0wHTAdMBsgHMgc8B0IHTAdMB0wHTAdMB0wHTAdMB0wHUgdYB1gHWAdYB1gHXgdk',
        'B/4IIAABAC0AAQATABQAHAAdACEAKQAsAC4ANAA1ADYANwBBAEIAQwBEAEcASABJAEoASwBMAFYAWQBbAFwAXQBeAF8AYABhAGIAYwBkAGcA',
        'bwBwAHIAcwB0AHUAowCqAK4AIQAK/+gAFP/fACH/6AAu/94ANP/AADX/ygA3/+YAOv/3ADv/9wA8//cAPv/3AD//9wBA//cAQf/3AEP/9wBE',
        '//cARf/3AEb/9wBH//cASP/3AEn/9wBK//cAS//3AE3/9wBb//cAXP/3AF3/9wBe//cAX//3AGD/9wBh//cAYv/3AGX/9wAsADr/+QA7//kA',
        'PP/5AD7/+QA///kAQP/5AEH/+QBD//kARP/5AEX/+QBG//kAR//5AEj/+QBJ//kASv/5AEv/+QBN//kAVf/8AFj/9gBZ//YAWv/2AFv/+QBc',
        '//kAXf/5AF7/+QBf//kAYP/5AGH/+QBi//kAY//2AGX/+QBm//YAZ//2AGr/9gBr//YAbP/2AG3/9gBu//YAb//8AHD//ABy//wAc//8AHT/',
        '/AB1//YAAgAB/+8AFv/1ACsAOv/rADv/6wA8/+sAPv/rAD//6wBA/+sAQf/rAEP/6wBE/+sARf/rAEb/6wBH/+sASP/rAEn/6wBK/+sAS//r',
        'AE3/6wBY//sAWf/7AFr/+wBb/+sAXP/rAF3/6wBe/+sAX//rAGD/6wBh/+sAYv/rAGP/+wBl/+sAZv/7AGf/+wBq//sAa//7AGz/+wBt//sA',
        'bv/7AG//6wBw/+sAcv/rAHP/6wB0/+sAdf/7AAgAIf/wAC7/rQA3/94Ab//zAHD/8wBy//MAc//zAHT/8wACABUAAAA3/+wAJgA6//YAO//2',
        'ADz/9gA+//YAP//2AED/9gBB//YAQ//2AET/9gBF//YARv/2AEf/9gBI//YASf/2AEr/9gBL//YATf/2AFj//QBZ//0AWv/9AFv/9gBc//YA',
        'Xf/2AF7/9gBf//YAYP/2AGH/9gBi//YAY//9AGX/9gBm//0AZ//9AGr//QBr//0AbP/9AG3//QBu//0Adf/9AAcAAQAEAC7/9wBv//MAcP/z',
        'AHL/8wBz//MAdP/zACwAAf++ADr/wAA7/8AAPP/AAD7/wAA//8AAQP/AAEH/wABD/8AARP/AAEX/wABG/8AAR//AAEj/wABJ/8AASv/AAEv/',
        'wABN/8AAWP/XAFn/1wBa/9cAW//AAFz/wABd/8AAXv/AAF//wABg/8AAYf/AAGL/wABj/9cAZf/AAGb/1wBn/9cAav/XAGv/1wBs/9cAbf/X',
        'AG7/1wBv/+IAcP/iAHL/4gBz/+IAdP/iAHX/4QAoAAH/wAAh//cAOv/YADv/2AA8/9gAPv/YAD//2ABA/9gAQf/YAEP/2ABE/9gARf/YAEb/',
        '2ABH/9gASP/YAEn/2ABK/9gAS//YAE3/2ABY//MAWf/zAFr/8wBb/9gAXP/YAF3/2ABe/9gAX//YAGD/2ABh/9gAYv/YAGP/8wBl/9gAZv/z',
        'AGf/8wBq//MAa//zAGz/8wBt//MAbv/zAHX/8wAsAAH/ygA6/9YAO//WADz/1gA+/9YAP//WAED/1gBB/9YAQ//WAET/1gBF/9YARv/WAEf/',
        '1gBI/9YASf/WAEr/1gBL/9YATf/WAFj/9wBZ//cAWv/3AFv/1gBc/9YAXf/WAF7/1gBf/9YAYP/WAGH/1gBi/9YAY//3AGX/1gBm//cAZ//3',
        'AGr/9wBr//cAbP/3AG3/9wBu//cAb//+AHD//gBy//4Ac//+AHT//gB1//cAHwA6/+MAO//jADz/4wA+/+MAP//jAED/4wBB/+MAQ//jAET/',
        '4wBF/+MARv/jAEf/4wBI/+MASf/jAEr/4wBL/+MATf/jAFv/4wBc/+MAXf/jAF7/4wBf/+MAYP/jAGH/4wBi/+MAZf/jAG//6wBw/+sAcv/r',
        'AHP/6wB0/+sAKwA6/7QAO/+0ADz/tAA+/7QAP/+0AED/tABB/7QAQ/+0AET/tABF/7QARv+0AEf/tABI/7QASf+0AEr/tABL/7QATf+0AFj/',
        '1wBZ/9cAWv/XAFv/tABc/7QAXf+0AF7/tABf/7QAYP+0AGH/tABi/7QAY//XAGX/tABm/9cAZ//XAGr/1wBr/9cAbP/XAG3/1wBu/9cAb//m',
        'AHD/5gBy/+YAc//mAHT/5gB1/9IAGgA6//cAO//3ADz/9wA+//cAP//3AED/9wBB//cAQ//3AET/9wBF//cARv/3AEf/9wBI//cASf/3AEr/',
        '9wBL//cATf/3AFv/9wBc//cAXf/3AF7/9wBf//cAYP/3AGH/9wBi//cAZf/3AAIATwAAAKT//AABAKT//AACAE0AAACk//cAAQCk//cAAQBn',
        '//8AAQCuABUAAQBbAAAAJgA6//cAO//3ADz/9wA+//cAP//3AED/9wBB//cAQ//3AET/9wBF//cARv/3AEf/9wBI//cASf/3AEr/9wBL//cA',
        'Tf/3AFj//ABZ//wAWv/8AFv/9wBc//cAXf/3AF7/9wBf//cAYP/3AGH/9wBi//cAY//8AGX/9wBm//wAZ//8AGr//ABr//wAbP/8AG3//ABu',
        '//wAdf/8AAgAAQAXAAIAFwADABcABAAXAAUAFwAGABcABwAXAAgAFwAMAFgAAABZAAAAWgAAAGMAAABmAAAAZ/+zAGoAAABrAAAAbAAAAG0A',
        'AABuAAAAdQAAAAIAfAAEAAAAyAEmAAkABgAAAAAAAAAA/+3/8wAAAAAAAP/wAAAAAAAAAAAAAAAA//UAAAAAAAAAAAAA/+IAAAAA/+kAAAAA',
        'AAAAAAAA//IAAAAAAAAAAAAA/+wAAAAAAAAAAAAA//oAAAAAAAAAAAAA//MAAAAAAAAAAAACAAwAAQAHAAAADAANAAcAIQAnAAkALgA1ABAA',
        'NwA4ABgAOgBEABoARwBLACUATgBOACoAVgBWACsAWABkACwAaQBpADkAbwB0ADoAAgAPAAEABwADAAwADQABACEAJwABAC4ALgAEAC8AMwAB',
        'ADQANQAEADcAOAAEADoAQAACAE4ATgACAFYAVgAGAFgAWgACAGkAaQAHAG8AcAAFAHEAcQAIAHIAdAAFAAIAFAAuAC4AAwA0ADUAAwA3ADgA',
        'AwA6ADwAAQA+AEEAAQBDAEsAAQBNAE0AAQBbAGIAAQBlAGUAAQBvAHAABABxAHEABQByAHQABACVAJUAAgCXAJcAAgCbAJsAAgCkAKQAAgCm',
        'AKYAAgCoAKgAAgCrAKwAAgCzALQAAgAEAAAAAQAIAAEADAAaAAEAkADEAAEABQDVANcA2ADbANwAAgATAAEABwAAAAoAEgAHABQAFAAQABYA',
        'HQARAB8AKAAZACwAMwAjADUANQArADcAQQAsAEMARQA3AEcASwA6AE0AVwA/AFkAYgBKAGYAZwBUAGkAbgBWAHAAcABcAHIAdwBdAL8AvwBj',
        'AN4A4ABkAOMA4wBnAAUAAAAWAAAAHAAAACIAAAAoAAAALgABAMUB9AABAPAB9AABAToB9AABAQEB9AABAJYB9ABoANgA2ADYANIA2ADYAN4A',
        '5ADkAOoA8AD8APwA/AD2APwBAgEOAQ4BDgEIAQ4BFAEaASABJgEsAT4BPgE+ATIBPgE+ATgBPgFEAUoBUAFcAVwBXAFWAVwBYgFoAWgBbgF0',
        'AYABgAF6AYABgAGGAYwBkgGSAZgBngGqAaoBpAGqAewBsAG8AbwBvAG8AbYBvAHCAcgBzgHUAdoB5gHmAeYB4AHmAewB8gH4Af4CBAIKAhYC',
        'FgIWAhACFgIcAiICIgIoAi4CNAI6AkACRgJMAlICWAABAV4DjQABAV4CqwABAV4DgAABAYECqwABATICqwABAWcCqwABASsDjQABASsCqwAB',
        'AYQCvAABAJIDjQABAI4CqwABAZUCngABAUICvAABAI0CqwABAYACogABAYADdwABAYgDjQABAYgDgAABAYgCqwABASYCqwABAToCqwABAR0C',
        'qwABAWEDjQABAWECqwABAecCngABATsCngABAT8CqwABAQUB9AABAPwC1gABAPwB9AABAPwCyQABAmUB9AABASYB9AABAdUCvAABASEB9AAB',
        'ASIC1gABASIB9AABAHYCvAABAH0C1gABAH0B9AABAJwB9AABAQMDIAABAHYCqwABARgB9AABARgCyQABASAC1gABASAB9AABAR4B9AABASAC',
        'yQABAtoB9AABAKkB9AABAPgB9AABAL0B9AABARkC1gABARkB9AABAZgB9AABARYB9AABARYC1gABAPEB9AABAJ4CvAABALMCvAABASYCYgAB',
        'AOkC1gABAIwB9AABAE8B9AABAKoCyQAAAAEAAAAKACYAKAACREZMVAAObGF0bgAYAAQAAAAA//8AAAAAAAAAAAAAAAA='))
    'Figtree-Bold.ttf' = (-join @(
        'AAEAAAAOAIAAAwBgR0RFRgt9C6gAAEGQAAAArEdQT1NSLFl1AABCPAAADWJHU1VCuPq49AAAT6AAAAAqT1MvMmDa/TsAAAFoAAAAYGNtYXAh',
        'dEafAAAFYAAAAnxnYXNwAAAAEAAAQYgAAAAIZ2x5Zhv/wbMAAAmsAAA1wGhlYWQull+mAAAA7AAAADZoaGVhB1IGOAAAASQAAAAkaG10eN2w',
        'I7wAAAHIAAADmGxvY2HsF97EAAAH3AAAAc5tYXhwAPYAmwAAAUgAAAAgbmFtZS7pVPIAAD9sAAAB/HBvc3T/nwAyAABBaAAAACAAAQAAAAIA',
        'g6AFifpfDzz1CAMD6AAAAADcjTVoAAAAAOdW5f//Tf8kBEwDtQABAAYAAgAAAAAAAAABAAADtv8GAAAEWv9N/goETAPoAAAAAAAAAAAAAAAA',
        'AAAA5gABAAAA5gBVAAYARAAGAAEAAAAAAAAAAAAAAAAAAwABAAQCHAK8AAUAAAKKAlgAAABLAooCWAAAAV4AMgEsAAAAAAAAAAAAAAAAgAAA',
        'ZwAAAGoAAAAAAAAAAE5PTkUAoAANIhUDtv8GAAAD0wDeAAAAAQAAAAAB9AK8AAAAIAADAsQAZALKAAgCygAIAsoACALKAAgCygAIAsoACALK',
        'AAgD+gAIAmQATALVACMC1QAjArwATALqADgCTQBMAk0ATAJNAEwCTQBMAk0ATAIqAEwC5wAjAu4ATAEhAEwBIQA+ASH/zgEw//8BIf/2AigA',
        'CAKaAEwCGQBMA1kATAMFAEwDBQBMAxMAIwMTACMDEwAjAxMAIwMTACMDFgAfAxMAIwRaACMCWwBMAmcAUgMVACMChQBMAl8AKAJIAA4CwABC',
        'AsAAQgLAAEICwABCAsAAQgLSAAgD2QAIAqcACgKHAAcChwAHAngAJgIVAB4CEAAeAhAAHgIQAB4CEAAeAhAAHgIQAB4DawAeAlQAOQIiAB4C',
        'IgAeAlMAHgI8AB4CKgAeAi0AHgItAB4CLQAeAi0AHgGJABgCWQAeAjoAOgEGADcBBgBBAQYALwEG/78BBv/qAQb/6AEj/8ICGgA5APYAOQNo',
        'ADkCOAA5AjgAOQJFAB4CRQAeAkUAHgJFAB4CRQAeAkIAEQJFAB4D5gAeAlkAPgJUADkCUAAeAXsAOQHSAB4CSwA5AZIADgI4ADACOAAwAjgA',
        'MAI4ADACOAAwAiwABwNDAAoCGAAKAkAABAJAAAQCQAAEAd0AIAFRABUBagAVAogAIwGmAC8CQwAYAiwAJwJ5ABoCRQAsAkQAJQIsACECZAAq',
        'AkQAHgEYACEBbwARAWMAGwGLABIA3v9NA2UAIQNGACEDkQAbARgAIQFvABEBYwAbAO4AAADuAAACWAAAAPgALAEBAB0BLQBGATEAIwLFACwB',
        'OABMASwATAIBABcB1gAHAQQAMgHUAHIB6AA0AncACgGwAA8BsAAPAZgANgImAAAETAAAAbIAEQF+ADABfgAmAYoANgGKADYBWABMAVgAOAD6',
        'AB0BlwAIAZ8ACAGfAA0A2wAIANsADQJ4AC8CeAAzAZAALwGQADYBnAA8APUAPAPgACMChwAqAkkADwIMADoDGQAjAmcAHgNvAAkBegAmAQAA',
        'TAEwAGQCHQAeAlYARAIqACgCtwAOAlMALAJUAAcCeAAfAngAVQJ4AHsCeABtAngAbwJ4AHQCeACEAngAfwJ4AFUCeACCApsANgJFAEoCOAAw',
        'Ay0AKQLdAFoC3QBaAAAAGAAAAAAAAABRAAAA8AAAAAYAAAAsAAAAWQAA//QAAACmAeQALAEHAAABBwABAZUACgHWAIgBiAAKASz/9ADrAAoA',
        'AAACAAAAAwAAABQAAwABAAAAFAAEAmgAAAA4ACAABAAYAA0ALwA5AH4ArAD/ATEBUwLGAtoC3AMBAwQDCCAUIBogHiAiICYgOiBEIKwhIiGR',
        'IZMiEiIV//8AAAANACAAMAA6AKAArgExAVICxgLaAtwDAAMDAwggEyAYIBwgIiAmIDkgRCCsISIhkSGTIhIiFf//AIIAAABIAAAAAAAA/x8A',
        'AP4b/gj+B/3X/dj9zeCNAAAAAOB44G7geOBC4Bbfmd9C30Hetd6wAAEAAAA2AAAAUgDaAPIAAAGSAAAAAAAAAAAAAAAAAAABhgGKAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAACNAJUAswCcAMEA0gC2ALQAowCkAJsAxgCRAJ8AkACdAJIAkwDMAMoAywCXALUAAQAJAAoADAAOABMAFAAVABYA',
        'GwAcAB0AHgAfACEAKQArACwALQAuAC8ANAA1ADYANwA5AKcAngCoANAAogDfADoAQgBDAEUARwBMAE0ATgBPAFUAVgBXAFgAWQBbAGMAZQBm',
        'AGcAaQBqAG8AcABxAHIAdQClAL0ApgDPAI4AlgC/AMMAwADEAL4AuADeALkAdgCvAM4AugDkALwAzQCLAIwA4ADRALcAmQDlAIoAdwCwAIgA',
        'hwCJAJgABQACAAMABwAEAAYACAALABIADwAQABEAGgAXABgAGQANACAAJQAiACMAJwAkAMgAJgAzADAAMQAyADgAKgBoAD4AOwA8AEAAPQA/',
        'AEEARABLAEgASQBKAFQAUQBSAFMARgBaAF8AXABdAGEAXgDJAGAAbgBrAGwAbQBzAGQAdAAoAGIArQCuAKkAqwCsAKoAAAAAABkAOQBFAFEA',
        'XQBpAHUAmADLAP8BCgEvAVwBcgGQAZwBqAG0AcgB/wIWAiICNQJBAm0CeQKcArYCxQLeAvQDAAMyA2sDdwODA48DyAPUBBcEOgReBKAEywUP',
        'BSAFRAVvBXsFhwWTBacFwwXcBfEF/QYTBk8GWgZlBnAGewaGBpEG9wctB1wHZwefB+oIHggpCDQIPwhKCG4IuQjdCOgI9AkACQsJNwlCCWwJ',
        'gwmPCcYJ6gn1CicKMgo9CkgKUwqMCpcKowrZCw8LRgtdC54L2Qv9DCEMLAw3DEIMTQxfDHsMkwy5DMQMzwzjDRoNRA12DY4Nxg4MDicOXQ6k',
        'DrYPBQ9MD2gPoA/nEAUQExAjEDMQQxBLEFMQWxBbEFsQWxBxEH4QpBDBENEQ7hEMEUQRfRGGEaIRzBHxEgASDhIaEiYSMhI+El0SexK0Eu0S',
        '/hMPExcTKhM+E1ITXxNoE3QTjBOcE6sTtxPFFDcUjRS2FS8VkBXkFggWNBZBFlUWihbSFxsXXReMF7cXxRfZF+UX/RgpGDwYTRhfGHoYjBi6',
        'GNAY/RlXGXUZlBm6GdAZ3RnqGgAaJhpOGlsagBqIGpAamRqhGscazxrXGuAAAAACAAgAAALCArwABwAKAABzATMBIychBxMzJwgBFJIBFJE8',
        '/uA8acZjArz9RJqaARP+AAMACAAAAsIDbgAHAAoADgAAcwEzASMnIQcTMycnNzMHCAEUkgEUkTz+4DxpxmNUcpSBArz9RJqaARP+2oODAP//',
        'AAgAAALCA4QGJgABAAAABwDZAJsAvP//AAgAAALCA5cGJgABAAAABwDVAIcAvP//AAgAAALCA3kGJgABAAAABwDXAHkAvP//AAgAAALCA7UG',
        'JgABAAAABwDaAMMAvP//AAgAAALCA38GJgABAAAABwDbAGEAvAACAAgAAAO4ArwADwATAABzASEVIRUhFSEVIRUhNSMHEzMRIwgBjAIg/tEB',
        'Bf77ATP+Qf5Yl78XArx9n3qpfZqaARMBLAAAAwBMAAACQQK8ABAAGQAiAABzETMyFhYVFAYHFhYVFAYGIyczMjY1NCYjIzUzMjY1NCYjI0zt',
        'SGw8KSUxNTpoRod6MTg+Nm9qLTQ6Ml8CvCxZQilFGRlTOkBaLnkxKSsxcC4qKi4AAQAj//QCvALIACEAAEUiJiY1NDY2MzIWFhcHLgIjIgYG',
        'FRQWFjMyNjY3Fw4CAYFmnlpanWZIfF0ZfxE4SCo9XzU2YD4rRzcRfxldfAxdo2pqo10zWzsvJTcfPWpGRms9ITomLj1eNP//ACP/LgK8AsgG',
        'JgAKAAAABgDdUQAAAgBMAAACmQK8AAoAFwAAcxEzMhYWFRQGBiMnMzI+AjU0LgIjI0zga6VdXaVrV1cwUj0iIj1SMFcCvFqdZ2aeWoAiPFEv',
        'L1E8IgADADgAAALHArwAAwAOABsAAFM1IRUBETMyFhYVFAYGIyczMj4CNTQuAiMjOAFJ/vnga6VdXaVrV1cwUj0iIj1SMFcBLGRk/tQCvFqd',
        'Z2aeWoAiPFEvL1E8IgABAEwAAAILArwACwAAcxEhFSEVIRUhFSEVTAG7/s4BCP74ATYCvH2feql9AAIATAAAAgsDbgALAA8AAHMRIRUhFSEV',
        'IRUhFQE3MwdMAbv+zgEI/vgBNv7JcZSBArx9n3qpfQLrg4MA//8ATAAAAgsDhAYmAA4AAAAHANkAXgC8//8ATAAAAgsDlwYmAA4AAAAHANUA',
        'SgC8//8ATAAAAgsDeQYmAA4AAAAHANcAPAC8AAEATAAAAg0CvAAJAABzESEVIRUhFSERTAHB/sgBBP78Arx9qH3+5gABACP/9ALOAsgAJAAA',
        'RSImJjU0NjYzMhYWFwcuAiMiBgYVFBYWMzI2NjcjNSEVDgIBkWulXl6la0BsUxxwETdCIUJmOjloRDNQMAOiASYCUo4MXaNqaqNdJkMrRhsq',
        'GD1qRkVsPSdGL2tVYIdHAAEATAAAAqICvQALAABzETMRIREzESMRIRFMiQFEiYn+vAK9/ugBF/1EASf+2QABAEwAAADVArwAAwAAcxEzEUyJ',
        'Arz9RAACAD4AAAFDA24AAwAHAABzETMRAzczB0yJl3GUgQK8/UQC64OD////zgAAAU8DhAYmABYAAAAHANn/yAC8AAP//wAAATEDlwALABcA',
        'GwAAUyImNTQ2MzIWFRQGIyImNTQ2MzIWFRQGAxEzEewbKiobHCkpxBwpKRwcKSkUiQMNKhscKSkcGyopHB0oKB0cKfzzArz9RP////YAAAD+',
        'A3kGJgAWAAAABwDX/6UAvAABAAj/8gHmArwAFAAAVyIuAic3FhYzMjY2NREzERQOAuczTzcgBnQQNSgeNiGIJkVdDiE0PBwsLDAcPjEBwv4W',
        'NFM6HwAAAQBMAAACkgK8AAsAAHMRMxEBMwEBIwMHFUyHAQOx/tgBM6njMwK8/uwBFP7E/oABIDbqAAEATAAAAgkCvAAFAABzETMRIRVMiQE0',
        'Arz9wX0AAAEATAAAAw0CvAALAABzETMTEzMRIxEDAxFMlczMlIjY2AK8/tIBLv1EAeb+wgE9/hsAAQBMAAACuQK8AAkAAHMRMwERMxEjARFM',
        'jwFWiIj+pAK8/ioB1v1EAd/+If//AEwAAAK5A3MGJgAfAAAABwDbAHwAsAACACP/9ALwAscADwAfAABFIiYmNTQ2NjMyFhYVFAYGJzI2NjU0',
        'JiYjIgYGFRQWFgGMaqNcXKFpaqFcW6FoQGE3OGJBP2M4OGQMXaNpa6NcXaNqaaNdfT1qRUZqPT1qRkVqPQAAAwAj//QC8ANuAA8AHwAjAABF',
        'IiYmNTQ2NjMyFhYVFAYGJzI2NjU0JiYjIgYGFRQWFgM3MwcBjGqjXFyhaWqhXFuhaEBhNzhiQT9jODhkF3SWhAxdo2lro1xdo2ppo119PWpF',
        'Rmo9PWpGRWo9AnqDgwD//wAj//QC8AOEBiYAIQAAAAcA2QDAALz//wAj//QC8AOXBiYAIQAAAAcA1QCsALz//wAj//QC8AN5BiYAIQAAAAcA',
        '1wCdALwAAwAf//QC+ALHAAMAEwAjAABzATMBFyImJjU0NjYzMhYWFRQGBicyNjY1NCYmIyIGBhUUFhYfAl57/aHyaqNcXKFpaqFcW6FoQGE3',
        'OGJBP2M4OGQCvP1EDF2jaWujXF2jammjXX09akVGaj09akZFaj3//wAj//QC8AN/BiYAIQAAAAcA2wCFALwAAwAj//IEGALJAA8AHwArAABF',
        'IiYmNTQ2NjMyFhYVFAYGJzI2NjU0JiYjIgYGFRQWFgURIRUhFSEVIRUhFQGMaqNcXKFpX5FSUpBdPF00NV49P2E3N2MBDQG6/s4BCP74ATcO',
        'XaRraqRdWaJub6RbgTlpSUhqOTxrREVqPHMCvH2feql9AAACAEwAAAJMArwADAAVAABzESEyFhYVFAYGIyMVETMyNjU0JiMjTAEESnJAPmxH',
        'hoMuO0EzeAK8O2lFRGo96AFmPTAwPAAAAgBSAAECVQK9AA4AFwAAdxEzFTMyFhYVFAYGIyMVNTMyNjU0JiMjUox7SnJAPmxHhoAuO0EzdQEC',
        'vG07aUVEajx8+T0wMD0AAgAj/9YC8ALIABUAKgAARScGBiMiJiY1ND4CMzIWFhUUBgcXJTI2Nyc3FzY2NTQmJiMiBgYVFBYWApJNJ140aqNc',
        'NWCCT2qhXCklRv6kGSoUU1hXEhM4YkE/Yzg4ZCpPGBldo2lQhWE1XaRqRXguR0YNC1NTWRxEJ0ZrPT1rRkVqPQAAAgBMAAACaAK8ABEAGwAA',
        'cxEhMhYWFRQGBxMjJyIiIyMVETMyNjY1NCYjI0wBBEpyQEo8opuPBg0HT3wfMR1BM3UCvDplQ0VpG/7v+PgBdRouHS04AAABACj/9AI2AsgA',
        'LAAARSIuAic3FhYXFjY1NCYnJy4CNTQ2MzIWFhcHJiYjIgYVFBYXFxYWFRQGBgE3NVxILweGDUIyNUM1LlszTiyDeENlRBKFDEAxMjktJ1xa',
        'ZDxyDBovOiAoIjEBATAmIS0MGA01TjRjbydIMSkiMC4qISYKFxZyRj5dNAAAAQAOAAACOgK8AAcAAHMRIzUhFSMR4NICLNECP319/cEAAAEA',
        'Qv/yAn4CvAAVAABFIiYmNREzERQWFjMyNjY1ETMRFAYGAV5XgEWJJUMtLUMliUeBDkR7VAG3/kktQyQkQy0Bt/5JVHtEAAIAQv/yAn4DcgAV',
        'ABkAAEUiJiY1ETMRFBYWMzI2NjURMxEUBgYDNzMHAV5XgEWJJUMtLUMliUeBqnGUgQ5Ee1QBt/5JLUMkJEMtAbf+SVR7RAL6hob//wBC//IC',
        'fgOEBiYALwAAAAcA2QCWALz//wBC//ICfgOXBiYALwAAAAcA1QCCALz//wBC//ICfgN5BiYALwAAAAcA1wB0ALwAAQAIAAACygK8AAYAAGEB',
        'MxMTMwEBH/7pk8/Nk/7qArz95gIa/UQAAAEACAAAA9ECvAAMAABzAzMTEzMTEzMDIwMD18+LjoeIiI6L0ZCEhgK8/hYB6v4dAeP9RAHm/hoA',
        'AQAKAAACnQK8AAsAAHMTAzMXNzMDEyMnBwr9+KOioaP4/aWkpQFmAVbo6P6r/pn29gABAAcAAAKAArwACAAAcxEDMxMTMwMR//icoKGc+AEn',
        'AZX+9AEM/mz+2P//AAcAAAKAA2YGJgA3AAAABwDY//8AqgABACYAAAJSArwACQAAczUBITUhFQEhFSYBe/6IAin+hQF4gAG8gID+RIAAAAIA',
        'Hv/0AeYCAAAbACcAAFciJjU0NjMzJiYjIgYHJz4CMzIWFgcDIycGBicyNjY1NSMiBhUUFttaY2thdgcsKSA0EnQONlc/TGUxAQN7AhNFHCA0',
        'HktBMigMUElQUS4xHB0oID0nOmlI/us6IiRuHjAaAh8cFhkA//8AHv/0AeYCvAYmADoAAAAGANi4AP//AB7/9AHmAsgGJgA6AAAABgDZMgD/',
        '/wAe//QB5gLbBiYAOgAAAAYA1R4A//8AHv/0AeYCvQYmADoAAAAGANcQAP//AB7/9AHmAvkGJgA6AAAABgDaWgD//wAe//QB5gLDBiYAOgAA',
        'AAYA2/cAAAQAHv/0A1QCAAAQACYAPgBHAABlJy4CIyIGByc2NjMyFhUVByImNTQ2MzMVIyIGFRQWMzI2NTcUBiEiJiY1NDY2MzIWFhUhFhYz',
        'MjY3Fw4CAzMuAiMiBgYBZgYEECsrIS4RdSJqS2Vr8VdiYlekdzIwKSQzO2l+ARFKckFDdUxCb0P+kgVMMCk0DnYVQ1yn2AMiLhYVMSWoVi9D',
        'JBscKDpBfW9stFBJTE5UIyEbHkY6C29+Q3ZNTXZDRYVfMjsjHC4qPSABRR8mEhEmAAIAOf/0AjYCvAASACIAAEUiJicHIxEzETY2MzIWFhUU',
        'BgYnMjY2NTQmJiMiBgYVFBYWAVQzTBoFfYQZTDJFZTg4ZWckNyAfNyQiNh4eNQwrKEcCvP70JylAdVFQdkB5JEApKUAjJD8pKUAkAAEAHv/0',
        'Ag4CAAAdAABFIiYmNTQ2NjMyFhcHJiYjIgYGFRQWFjMyNjcXBgYBKk56RER4Tkt8HHwOOyQlOCAgOiUkOw59HXsMQ3dMTXZDSkYsHSMjPikp',
        'PSQmHyxHTv//AB7/LQIOAgAGJgBDAAAABgDd+f8AAgAe//QCGgK8ABIAIwAARSImJjU0NjYzMhYXETMRIycGBicyNjY3NS4CIyIGBhUUFhYB',
        'AEVlODhlRTFNGIR9BBlOECEzHgICHjQhJDcfIDcMQHZQUXVAKSYBC/1ERicreSE8JhQmOyEjQCkpQCQAAAIAHv/0AhQC3QAgADAAAEUiJiY1',
        'NDY2MzIXJiYnByc3Jic3FhYXNxcHHgIHFAYGJzI2NjU0JiYjIgYGFRQWFgEZSXJAOmtHRDgIIBdKJDY2TxhEaihLJD4qLxIBQHFJIzIdHTQj',
        'ITMdHTQMPm1HR2w+LSE3FjI1JB4SbgssHjM1Ki50g0VKc0F3IDckIzcfHzcjJDcgAAIAHv/0AhYCAAAXACAAAEUiJiY1NDY2MzIWFhUhFhYz',
        'MjY3Fw4CAzMuAiMiBgYBG0pyQUN1TEJvQ/6SBUwwKTQOdhVDXKfYAyIuFhUxJQxDdk1NdkNFhV8yOyMcLio9IAFFHyYSESb//wAe//QCFgK8',
        'BiYARwAAAAYA2N8A//8AHv/0AhYCyAYmAEcAAAAGANlZAP//AB7/9AIWAtsGJgBHAAAABgDVRQD//wAe//QCFgK9BiYARwAAAAYA1zcAAAEA',
        'GAAAAYoCzwAXAABzESM1MzU0NjMyFhcHJiYjIgYVFTMVIxFrU1NSVB1BGzEQGgsbGnt7AYpqMlBZFA5fCAglKRxq/nYAAAIAHv8rAiACAAAi',
        'ADIAAEUiJiYnNx4CMzI2NjU1BgYjIiYmNTQ2NjMyFhc1MxEUBgYDMjY2NTQmJiMiBgYHHgIBGjlYPBM0Di5AKig9IxlQM0VlODhlRTNQGYRA',
        'dUUiMxwdMyIjNh4BAR431RAaDWoIFQ8fQTIwJy08bEpOcz8vK07+QlR5PgFSIz0nKDwiIjwoJz0jAAEAOgAAAgoCvAAVAABzETMRNjYzMhYW',
        'FREjETQmJiMmBhUROoQZSi48UyyEGCocMzcCvP74JScwZVD+5QEAMzgZAUA//voA//8ANwAAAM8C3QYmAFAAAAAGANY3AAABAEEAAADFAfQA',
        'AwAAcxEzEUGEAfT+DP//AC8AAAE1ArwGJgBQAAAABwDY/z8AAP///78AAAFAAsgGJgBQAAAABgDZuQAAA//qAAABHALbAAsAFwAbAABTIiY1',
        'NDYzMhYVFAYjIiY1NDYzMhYVFAYDETMR1xspKRscKSnEHCkpHBwpKQqEAlEqGxwpKRwbKikcHSgoHRwp/a8B9P4M////6AAAAPACvQYmAFAA',
        'AAAGANeXAAAC/8L/KQDsAt4ACwAZAABTIiY1NDYzMhYVFAYDIic3FhYzMjURMxEUBp4gLi4gIC4ujzk0NRAbCjCEXAJCLiAgLi4gIC785x9t',
        'CAk/AhH95lVcAAABADkAAAIUArwACwAAcxEzETczBxMjJwcVOYSrnb3Mm4U3Arz+frrT/t/CPIYAAQA5AAAAvQK8AAMAAHMRMxE5hAK8/UQA',
        'AQA5AAADOAIAACQAAHMRMxc2NjMyFhc2NjMyFhURIxE0JiYjJgYVESMRNCYmIyYGFRE5fAYXSCw9UxMWUDVYXIQWJhowNIQVJxowMwH0QSYn',
        'NDYzN29z/uIBADM4GQFAP/76AQAzOBkBQD/++gABADkAAAIJAgAAFQAAcxEzFzY2MzIWFgcRIxE0JiYjJgYVETl8BhhLMDtULAGEFyocMzcB',
        '9EQnKTBlUP7lAQAzOBkBQD/++v//ADkAAAIJAsMGJgBZAAAABgDbFAAAAgAe//QCJwIAAA8AHwAARSImJjU0NjYzMhYWFRQGBicyNjY1NCYm',
        'IyIGBhUUFhYBJEx3Q0J2TE12QkJ1TCU4HyA5JSQ5ICA6DEN2TU12Q0N2TU12Q3okPykpPyQkPykpPyQA//8AHv/0AicCvAYmAFsAAAAGANjb',
        'AP//AB7/9AInAsgGJgBbAAAABgDZVgD//wAe//QCJwLbBiYAWwAAAAYA1UIA//8AHv/0AicCvQYmAFsAAAAGANczAAADABH/9AIxAgAAAwAT',
        'ACMAAHMBMwEXIiYmNTQ2NjMyFhYVFAYGJzI2NjU0JiYjIgYGFRQWFhEBrXP+U51NdkNCdkxMd0JCdUwkOCAgOSUlOCAgOgH0/gwMQ3ZNTXZD',
        'Q3ZNTXZDeiQ/KSk/JCQ/KSk/JP//AB7/9AInAsMGJgBbAAAABgDbGwD//wAe//QDzwIABCYAWwAAAAcARwG5AAAAAgA+/zgCOwIAABIAIgAA',
        'VxEzFzY2MzIWFhUUBgYjIiYnERMyNjY1NCYmIyIGBhUUFhY+fAYZTTNFZTg4ZUUyTBl1JDcgHzckIjYeHjXIArxHKCtAdVFQdkAqJv70ATUk',
        'QCkpQCMkPykpQCQAAgA5/zgCNgK8ABIAIgAAVxEzETY2MzIWFhUUBgYjIiYnERMyNjY1NCYmIyIGBhUUFhY5hBlMMkVlODhlRTJMGXUkNyAf',
        'NyQiNh4eNcgDhP70JylAdVFQdkAqJv70ATUkQCkpQCMkPykpQCQAAgAe/zgCGwIAABIAIgAARREGBiMiJiY1NDY2MzIWFzczEQMyNjY1NCYm',
        'IyIGBhUUFhYBlxlMMkVlODhlRTNOGAV9+SI1Hh41IyQ2ICA3yAEMJipAdlBRdUAsJ0f9RAE1JEApKUAjI0ApKUAkAAABADkAAAFuAfYADAAA',
        'cxEzFTY2MxUiBgYVETmEH18zLlEyAfRcLy+AFjIn/vkAAQAe//QBvgIAACsAAFciJiYnNxYWMzI2NTQmJycmJjU0NjMyFhYXByYmIyIGFRQW',
        'FxceAhUUBgb0MFRAEnEPNCIhJB0ZLkhTY1svUToLbQc2GxsdHBpBMTsbNVsMHTcoNBgjExISEQYME1M2TVQcMiEyFBkXFA0RBhAMNUEfLUUm',
        'AAEAOQAAAigCyAAqAABzETQ2NjMyFhYVFAYHFhYVFAYGIyM1MzI2NTQmIyM1MzI2NjU0JiMiBhUROTxsR0VpOyMhLi04ZkQ2KTE4ODAoCSgy',
        'FzorLzkB7UhhMi9aQyxKGhhUPj5WLnkwJSgvfBYqHSkvODH+EwABAA7/9AF3ApAAFwAARSImNTUjNTM1MxUzFSMVFBYzMjY3FwYGAQdTVVFR',
        'hH19HBsKGA0uGDsMUkzycJyccNUgIQkJYxIXAAABADD/9AH/AfQAFQAAVyImJjURMxEUFhYzFjY1ETMRIycGBus8UyyEFysbNDaEfAUZSwww',
        'ZVABG/8AMjkZAUE+AQb+DEQmKv//ADD/9AH/ArwGJgBqAAAABgDY1gD//wAw//QB/wLIBiYAagAAAAYA2VAA//8AMP/0Af8C2wYmAGoAAAAG',
        'ANU8AP//ADD/9AH/Ar0GJgBqAAAABgDXLgAAAQAHAAACJQH0AAYAAHMDMxMTMwPUzYiHh4jNAfT+owFd/gwAAQAKAAADOQH0AAwAAHMDMxMT',
        'MxMTMwMjAwO0qoZoaYJnaYaqgmtsAfT+vgFC/sMBPf4MAVL+rgABAAoAAAIOAfQACwAAcxMnMxc3MwcTIycHCrqtnFpZnKy4nWRlAQPxhoby',
        '/v6XlwABAAT/LAI8AfQAFAAAVyImJzcWFjMyNjc3AzMTEzMDDgKdG0EZMREdCxUgChXikY6IkeMVLkPUFQ5rCQsXFjMB7v6nAVn94TJNKgD/',
        '/wAE/ywCPAK8BiYAcgAAAAYA2NsA//8ABP8sAjwC2wYmAHIAAAAGANVCAAABACAAAAG9AfQACQAAczUTIzUhFQMzFSD39wGc9/hgASdtX/7X',
        'bAAAAgAVAYkBMALDABAAJQAAUycuAiMiBgcnNjYzMhYVFQciJjU0NjMzFSMiFRQWMzI2NTcUBtYDAQcXGhAVClUVQjBGTaw1Ojs0XDkyExEZ',
        'HiA6AZCVGCUUDg4cJClMQKcHMCwuLjkiCw0fGglARwACABUBiQFVAsMADgAaAABTIiYmNTQ2NjMyFhUUBgYnMjY1NCYjIgYVFBa2L0kpKUgv',
        'R1kpSC4aIyMbGyIjAYkoRy4uRyhYRS5HKFkmHh4nJx4eJgACACP/9AJlAsgADwAfAABFIiYmNTQ2NjMyFhYVFAYGJzI2NjU0JiYjIgYGFRQW',
        'FgFEVYJKSoFVVYNKSoJVLUcoKEcuLUYnJ0cMXaNqaqNdXaNqaqNdfD1rRkZsPT1sRkZrPQAAAQAvAAABRgK8AAsAAHMRBgYnNRY2NjczEcMj',
        'SicZOjkXdAIQGBsCfAIdLxf9RAAAAQAYAAACFwLJACQAAHM1NDY2Nzc+AjU0JiYjIgYGByc+AjMyFhYVFAYHBwYGByEVMyRAK2oWJxkZMCMe',
        'Lx4GjQpCa0ROcD1HPl8dKgsBP2UdRkYeTA8mLRUaKhgYKBcYMlY1OGFAQWUsRRQwHXgAAAEAJ//0AgYCyAAwAABFIiYmJzceAjMyNjU0JiYj',
        'IzUzMjY1NCYmIyIGBgcnPgIzMhYWFRQGBxYWFRQGBgEZPmRDDX4HGCoiMjseQzYqKkZEGCwdEyghCnwORWAzQWg8PTM6REJsDCVFLyUMIxg3',
        'LB4uGXAwKhgmFg0dGyUxQyMxVjg3TRcbWTw/WzAAAgAaAAACWwK8AAoADQAAYTUhNQEzETMVIxUlMxEBYP66ATaRenr+xrmKbQHF/kN1iv8B',
        'DwAAAQAs//QCHwK8ACEAAEUiJiYnNxYWMzI2NTQmIyIGBycTIRUhBzY2FzIWFhUUBgYBJTBlURN9Fj0hNEE/NB80DnsqAYz+6RQbQiY5XjdA',
        'cAwgQC8lIB4/NTFCHBMbAX98qA8TATdfP0dsPQAAAgAl//QCJgLIAB8ALwAARSIuAjU0PgIzMhYXByYmIyIGFyc2NjMyFhYVFAYGJzI2NjU0',
        'JiYjIgYGFRQWFgErR2M/HSJFbEw3aSpEH0ceTVgCGxdgQkNnOz5xTCE0Hh40ISE1Hh41DDNad0VQj24+IB5kFhSIkxM3Qj5rQkFnOnQeNCIi',
        'NR8fNSIiNB4AAAEAIQAAAg4CvAAGAABzASE1IRUBXQEZ/qsB7f7nAj99Zf2pAAMAKv/0AjoCyAAbACkANQAARSImJjU0NjcmJjU0NjYzMhYW',
        'FRQGBxYWFRQGBicyNjU0JiMiBgYVFBYWEzI2NTQmIyIGFRQWATFUdj0/OzAzOWxLTGw6NDA7QD52VTdGRjckNyAgNyQwPT0wLzw8DDFXOj9f',
        'GhdRNDhWMDBWODRRFxpfPzpXMXI3Ky86GjAfHSwZATg0KCs1NSsoNAAAAgAe//MCHwLHAB8ALwAAQTIeAhUUDgIjIiYnNxYWMzI2JxcGBiMi',
        'JiY1NDY2FyIGBhUUFhYzMjY2NTQmJgEZR2M/HSJFbEw3aSpDIEcdTlkEHBdgQ0JoOj5xTCE0Hh40ISE0Hx80AsczWndEUY9tPyEdZBUViZIS',
        'N0M/akNCZTpzHjQiIjYeHjYiIjQeAAIAIQEYANUCvQAEAAwAAFMRNzMRAzUWNjcXBgZ3ClS0FzMWPydOARgBbzX+XAESWgIjGD0sLgAAAgAR',
        'ARgBUALEAB4AIwAAUyc0NjY3NzY2NTQmIyIGByc+AjMyFhUUBgcHDgIHNTczFYJhGCsbMxIiHBwVHQVmBilDK0lULyYzDhwVY0nmAVAPECss',
        'EyMMIhIUGRsSESA1Iks8KzwaIwobG0FHEFcAAAIAGwERAUgCwwAYADEAAFMiJic3FhYzMjY1NCYmIyM1MzIWFhUUBgYnNTMyNjU0JiMiBgcn',
        'PgIzMhYWFRQGBiO3PVUKXgYXGxccCx8eIR0uUDIqQmEhJB4ZFRAeB1wGLT8iJ0EmMk4pARE3MxUNHRoWDBcNQB84Jic1HMo7GRUSGBIYFSMv',
        'GB4zIygzGQADABIBGAF2ArwAAwAIAA0AAFMnExcDNTchFQcRJzMRWUe3OvE2AS6gDGoBiyUBDDf+21AEVEgBcDT+XAAB/00AAAGRArwAAwAA',
        'YwEzAbMB4WP+HwK8/UT//wAhAAADRgK9BCYAggAAACcAhgEYAAAABwCDAfb+6P//ACEAAAMxAr0EJgCCAAAAJwCGARgAAAAHAIUBu/7o//8A',
        'GwAAA3wCwwQmAIQAAAAnAIYBYwAAAAcAhQIG/uj//wAhAXwA1QMhBgYAggBk//8AEQF8AVADKAYGAIMAZP//ABsBdQFIAycGBgCEAGQAAQAs',
        '//EAzACSAAsAAFciJjU0NjMyFhUUBnwhLy8hIS8vDzAhIDAwICEwAAABAB3/jgDjAHoAAwAAVzczBx09iWJy7OwAAAIARv//AOcB9QALABcA',
        'AFMiJjU0NjMyFhUUBgMiJjU0NjMyFhUUBpYhLy8hIS8vICEvLyEhLy8BVDAhIDAwICEw/qsvISEvLyEhLwACACP/jgDpAfIACwAPAABTIiY1',
        'NDYzMhYVFAYDNzMHlSEvLyEhLy+TPYliAVIvISEvLyEhL/487Oz//wAs//ECmQCSBCYAkAAAACcAkADmAAAABwCQAc0AAAACAEz/8QDsArwA',
        'AwAPAAB3AzMDByImNTQ2MzIWFRQGXAmSCUAhLy8hIS8v5AHY/ijzLyEhLy8hIS8AAgBM/zUA7AIAAAMADwAAUxMjEzcyFhUUBiMiJjU0NtwJ',
        'kglAIS8vISEvLwEN/igB2PMvISEvLyEhLwAAAgAX//EB3gLIABgAJAAAdyc3NjY1NCYjIgYHJzY2MzIWFhUUBgYPAiImNTQ2MzIWFRQGowVK',
        'NEM+MiMzCngUcVNGbD0uVTgCPyEvLyEhLy/JsAUDNjQsOiMaIkJQOWNBNVQ0B17YLyIhLy8hIi8AAAIAB/8qAc8CAAAYACQAAEEXBwYGFRQW',
        'MzI2NxcGBiMiJiY1NDY2PwIyFhUUBiMiJjU0NgFDBEk1Qj4xJDMKeBNzU0ZrPi9VOAI/IS8vISEvLwEpsAYCNzMsOiMaIkNPOWRANlMzB1/X',
        'LyEhLy8hIS8A//8AMgEBANIBogQHAJAABgEQAAEAcgCmAWIBlAAPAAB3IiYmNTQ2NjMyFhYVFAYG6iE3ICA3ISE3ICA3piE2ISE1ICA1ISE2',
        'IQAABQA0AV8BtALMAAMABwALAA8AEwAAQSc3FwcnNxcHJzcXByczBwcnNxcBPGI3edxOeTcntR6sLA5gDxcUrB4BYZ8ojjs5jigMLFxIILq6',
        'IEBHWwAABAAKAAACbQK8AAMABwALAA8AAGETMwMlNyEHBRMzAwM3IQcBQW5hbv5oDQIyDf4ubmFuoBACMhACvP1EtV1dtQK8/UQBl11dAAAB',
        'AA//rAGhAusAAwAAVwEzAQ8BFH7+7lQDP/zBAAABAA//rAGhAusAAwAARSMBMwGhgP7uflQDPwAAAQA2APEBYgFiAAMAAHc1IRU2ASzxcXEA',
        'AQAAAPECJgFiAAMAAHU1IRUCJvFxcQAAAQAAAPEETAFiAAMAAHU1IRUETPFxcQAAAQAR/48BoQAAAAMAAFc1IRURAZBxcXEAAQAw/5wBWAMg',
        'ABEAAFcuAjU0NjY3Mw4CFRQWFhfWLkwsLEwugi5MLCxMLmQ9j6BWV5+PPUCSnVNSnpFBAAABACb/nAFOAyAAEQAAVyM+AjU0JiYnMx4CFRQG',
        'BqiCL0ssLEsvgi9LLCxLZEGRnlJTnZJAPY+fV1agjwACADb/nAFUAyAAEgAlAABTNTI2NjU0PgIzFSIGBhUUBgYTIi4CNTQmJiM1MhYWFRQW',
        'Fhc2JigQEStKOh8hDCNbyjpKKxEQKCZUWyMNIR4BUzwTMS1WcEAaaiBNSEVMHf5JGkBwVi0xEzwdS0ZHTh8BAAACADb/nAFUAyAAEgAlAABB',
        'IiYmNTQmJiM1Mh4CFRQWFjMBNT4CNTQ2NjMVIgYGFRQOAgFUVFsjDCEfOkorERAoJv7iHyEMIl1TJigQEStKAVMdTEVITSBqGkBwVi0xE/4N',
        'agEfTkdGSx08EzEtVnBAGgABAEz/nAEgAyAABwAAVxEzFSMRMxVM1GBgZAOEd/1qdwAAAQA4/5wBDAMgAAcAAEUjNTMRIzUzAQzUYGDUZHcC',
        'lncA//8AHf+OAOMAegQGAJEAAAACAAj/jgGSAHoAAwAHAABXNzMHITczB8w9iWL+2D6IYnLs7OzsAAIACAHSAZICvgADAAcAAFMHIzchByM3',
        'zj6IYgEoPohhAr7s7OzsAAACAA0B0AGXArwAAwAHAABTNzMHITczB9E9iWL+2D2JYgHQ7Ozs7AAAAQAIAdAAzgK8AAMAAFMHIzfOPohiArzs',
        '7P//AA0B0ADTArwEBwCR//ACQv//AC8AYAJFAfQEJwCxAOsAAAAGALEAAAACADMAYAJJAfQABQALAAB3IzcnMxcXIzcnMxfKl4+Pl5RXl46O',
        'l5RgysrKysrKygABAC8AYAFaAfQABQAAdyc3MwcXw5SUl4+PYMrKysoAAAEANgBgAWEB9AAFAAB3IzcnMxfNl4+Pl5RgysrK//8APAHMAWAC',
        'zAQmALQAAAAHALQApwAAAAEAPAHMALkCzAADAABTAzMDSg59DgHMAQD/AAACACP/LgO9AssAQwBSAABFIi4CNTQ+AjMyHgIVFAYGIyImJwYG',
        'IyImJjU0NjYzMhYXNTMRFBYzMjY2NTQuAiMiDgIVFB4CMzI2NxcGBgMyNjcnJiYjIgYGFRQWFgIEarCAR0aBsGpgonZBNVw8M0kKHFMzPV41',
        'NV49L04bbhgTHSwZM1t+S1WMZjg4ZoxVI1AbNipuPy4/BgEGQjAjNR8hN9JEfKllZql8RER8qWZOeEU1NiQqPWxFRmo9IyA5/pcZFS5RNVGG',
        'YzY2Y4ZRUYZiNhURTRkfAU49MSgvOyA5JiU7IQABACr/8wKLAskAPAAAVyImJjU0NjY3Nz4CNTQmIyIGFRQWFxcTIycnLgI1NDY2MzIWFhUU',
        'BgYHBw4CFRQWMzI+AjUzFAYG/j5gNhwyH4QQJR0qIB4pIBWF9Zq6jBsjEDNXNjtcNSpROkcQGxAvJSpSQyZ7XKINMFQ3JkA3FVsLHCcZHSEi',
        'GxonGqD+2N6qIzUtFzBKKytMMylFRigxCxwjFyIsGjRMMVyPUAAABAAP/6wB/QK8AAoADgASABYAAGUiJiY1NDY2MzMRAxEzETMRMxEDNTMV',
        'AQBHbD4+bEcwImAvYJVA6D1qREVpO/4s/sQDEPzwAxD88AKTfX0AAAIAOv+lAc8CyAApAFQAAEUiJiYnNxYWFzI2NTQmJycmJjU0NjMyFhYX',
        'ByYmIyIGFRQWFxcWFhUUBiciJiYnNx4CMzI2NTQmJycmJjU0NjMyFhYXByYmIyIGFRQWFxcWFhUUBgELN1k5CGUJNicrNCokRztLZ1wySzMN',
        'Xgk4JSYsJB5IRU1lXzFRNAdQByQtFCgyKiVGO0tmXTRNNQ1kCTMmKS0lHkdGTGVbJDkhIBwnASUfGyMJEhBLPExWHzcmHhslJSEZHgcTElc2',
        'SFjzJTsiGxEfEiQfGiMJExBLPExWHjclIBslJSEaHgcSEVg2SFgAAwAj//UC9gLIABMAMwBDAABFIi4CNTQ+AjMyHgIVFA4CJyImJjU0NjYz',
        'MhYXFwcnJiYjIgYVFBYzMjY3NxcHBgYHMjY2NTQmJiMiBgYVFBYWAY1NhWI2NmKFTU2EY',
        'jY2YoRNOVQtLVM5MFYXDVENDSoVKzIzKxYrDwhU',
        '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',
        'HQwtGys2//8ALAJRAbgC2wQGANUUAP//AAACMgEIAr0EBgDXrwD//wABAjIBBwK8BAcA2P8RAAD//wAKAj0BiwLIBAYA2QQAAAIAiAIaAXMC',
        '+QAPABcAAFMiJiY1NDY2MzIWFhUUBgYnMjU0IyIVFP4fNiEhNSAgNSAgNSAiIiMCGh4yHyAyHh4yIB8yHkwjJCQjAP//AAoCJQF+AsMEBgDb',
        'sQD////0AjEBOAKjBAYA3AAA//8ACv8uAOEABgQHAN3/ZAAAAAAADQCiAAMAAQQJAAAAqAAAAAMAAQQJAAEADgCoAAMAAQQJAAIACAC2AAMA',
        'AQQJAAMAMAC+AAMAAQQJAAQAGADuAAMAAQQJAAUAGgEGAAMAAQQJAAYAGAEgAAMAAQQJABAADgCoAAMAAQQJABEACAC2AAMAAQQJAQAADAE4',
        'AAMAAQQJARAACAC2AAMAAQQJARYADAFEAAMAAQQJARcACgFQAEMAbwBwAHkAcgBpAGcAaAB0ACAAMgAwADIAMgAgAFQAaABlACAARgBpAGcA',
        'dAByAGUAZQAgAFAAcgBvAGoAZQBjAHQAIABBAHUAdABoAG8AcgBzACAAKABoAHQAdABwAHMAOgAvAC8AZwBpAHQAaAB1AGIALgBjAG8AbQAv',
        'AGUAcgBpAGsAZABrAGUAbgBuAGUAZAB5AC8AZgBpAGcAdAByAGUAZQApAEYAaQBnAHQAcgBlAGUAQgBvAGwAZAAyAC4AMAAwADIAOwBOAE8A',
        'TgBFADsARgBpAGcAdAByAGUAZQAtAEwAaQBnAGgAdABGAGkAZwB0AHIAZQBlACAAQgBvAGwAZABWAGUAcgBzAGkAbwBuACAAMgAuADAAMAAy',
        'AEYAaQBnAHQAcgBlAGUALQBCAG8AbABkAFcAZQBpAGcAaAB0AEkAdABhAGwAaQBjAFIAbwBtAGEAbgADAAAAAAAA/5wAMgAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAEAAf//AA8AAQACAA4AAAAAAAAAlgACABYAAQAHAAEACgASAAEAFAAUAAEAFgAdAAEAHwAoAAEALAAzAAEANQA1AAEANwBB',
        'AAEAQwBFAAEARwBLAAEATQBXAAEAWQBiAAEAZgBnAAEAaQBuAAEAcABwAAEAcgB3AAEAvwC/AAEA1QDVAAMA1wDYAAMA2wDcAAMA3gDgAAEA',
        '4wDjAAEAAQABAAAACAABAAUA1QDXANgA2wDcAAEAAAAKACYAQAACREZMVAAObGF0bgAOAAQAAAAA//8AAgAAAAEAAmtlcm4ADm1hcmsAFAAA',
        'AAEAAAAAAAEAAQACAAYKBAACAAgAAgAKCFwAAQBkAAQAAAAtAMIBSAH6AgQCsgLUAt4DeAOWBEgE6gWcBhoHTAdMB0wHTAdMB0wHTAdMB0wG',
        'yAcyBzwHQgdMB0wHTAdMB0wHTAdMB0wHTAdSB1gHWAdYB1gHWAdeB2QH/gggAAEALQABABMAFAAcAB0AIQApACwALgA0ADUANgA3AEEAQgBD',
        'AEQARwBIAEkASgBLAEwAVgBZAFsAXABdAF4AXwBgAGEAYgBjAGQAZwBvAHAAcgBzAHQAdQCjAKoArgAhAAr/5gAU/9oAIf/mAC7/0AA0/7IA',
        'Nf+8ADf/3AA6//UAO//1ADz/9QA+//UAP//1AED/9QBB//UAQ//1AET/9QBF//UARv/1AEf/9QBI//UASf/1AEr/9QBL//UATf/1AFv/9QBc',
        '//UAXf/1AF7/9QBf//UAYP/1AGH/9QBi//UAZf/1ACwAOv/4ADv/+AA8//gAPv/4AD//+ABA//gAQf/4AEP/+ABE//gARf/4AEb/+ABH//gA',
        'SP/4AEn/+ABK//gAS//4AE3/+ABV//oAWP/2AFn/9gBa//YAW//4AFz/+ABd//gAXv/4AF//+ABg//gAYf/4AGL/+ABj//YAZf/4AGb/9gBn',
        '//YAav/2AGv/9gBs//YAbf/2AG7/9gBv//oAcP/6AHL/+gBz//oAdP/6AHX/9gACAAH/6AAW//gAKwA6/+IAO//iADz/4gA+/+IAP//iAED/',
        '4gBB/+IAQ//iAET/4gBF/+IARv/iAEf/4gBI/+IASf/iAEr/4gBL/+IATf/iAFj/+QBZ//kAWv/5AFv/4gBc/+IAXf/iAF7/4gBf/+IAYP/i',
        'AGH/4gBi/+IAY//5AGX/4gBm//kAZ//5AGr/+QBr//kAbP/5AG3/+QBu//kAb//iAHD/4gBy/+IAc//iAHT/4gB1//kACAAh//IALv+oADf/',
        '0ABv/+4AcP/uAHL/7gBz/+4AdP/uAAIAFQAAADf/5gAmADr/9gA7//YAPP/2AD7/9gA///YAQP/2AEH/9gBD//YARP/2AEX/9gBG//YAR//2',
        'AEj/9gBJ//YASv/2AEv/9gBN//YAWP/+AFn//gBa//4AW//2AFz/9gBd//YAXv/2AF//9gBg//YAYf/2AGL/9gBj//4AZf/2AGb//gBn//4A',
        'av/+AGv//gBs//4Abf/+AG7//gB1//4ABwABAAYALv/0AG//7gBw/+4Acv/uAHP/7gB0/+4ALAAB/8AAOv++ADv/vgA8/74APv++AD//vgBA',
        '/74AQf++AEP/vgBE/74ARf++AEb/vgBH/74ASP++AEn/vgBK/74AS/++AE3/vgBY/9oAWf/aAFr/2gBb/74AXP++AF3/vgBe/74AX/++AGD/',
        'vgBh/74AYv++AGP/2gBl/74AZv/aAGf/2gBq/9oAa//aAGz/2gBt/9oAbv/aAG//1gBw/9YAcv/WAHP/1gB0/9YAdf/kACgAAf+yACH/9AA6',
        '/9gAO//YADz/2AA+/9gAP//YAED/2ABB/9gAQ//YAET/2ABF/9gARv/YAEf/2ABI/9gASf/YAEr/2ABL/9gATf/YAFj/7gBZ/+4AWv/uAFv/',
        '2ABc/9gAXf/YAF7/2ABf/9gAYP/YAGH/2ABi/9gAY//uAGX/2ABm/+4AZ//uAGr/7gBr/+4AbP/uAG3/7gBu/+4Adf/uACwAAf+8ADr/1gA7',
        '/9YAPP/WAD7/1gA//9YAQP/WAEH/1gBD/9YARP/WAEX/1gBG/9YAR//WAEj/1gBJ/9YASv/WAEv/1gBN/9YAWP/0AFn/9ABa//QAW//WAFz/',
        '1gBd/9YAXv/WAF//1gBg/9YAYf/WAGL/1gBj//QAZf/WAGb/9ABn//QAav/0AGv/9ABs//QAbf/0AG7/9ABv//0AcP/9AHL//QBz//0AdP/9',
        'AHX/9AAfADr/4AA7/+AAPP/gAD7/4AA//+AAQP/gAEH/4ABD/+AARP/gAEX/4ABG/+AAR//gAEj/4ABJ/+AASv/gAEv/4ABN/+AAW//gAFz/',
        '4ABd/+AAXv/gAF//4ABg/+AAYf/gAGL/4ABl/+AAb//iAHD/4gBy/+IAc//iAHT/4gArADr/qgA7/6oAPP+qAD7/qgA//6oAQP+qAEH/qgBD',
        '/6oARP+qAEX/qgBG/6oAR/+qAEj/qgBJ/6oASv+qAEv/qgBN/6oAWP/OAFn/zgBa/84AW/+qAFz/qgBd/6oAXv+qAF//qgBg/6oAYf+qAGL/',
        'qgBj/84AZf+qAGb/zgBn/84Aav/OAGv/zgBs/84Abf/OAG7/zgBv/9wAcP/cAHL/3ABz/9wAdP/cAHX/yAAaADr/9AA7//QAPP/0AD7/9AA/',
        '//QAQP/0AEH/9ABD//QARP/0AEX/9ABG//QAR//0AEj/9ABJ//QASv/0AEv/9ABN//QAW//0AFz/9ABd//QAXv/0AF//9ABg//QAYf/0AGL/',
        '9ABl//QAAgBPAAAApP/6AAEApP/6AAIATQAAAKT/9AABAKT/9AABAGf//wABAK4AEgABAFv//wAmADr/9AA7//QAPP/0AD7/9AA///QAQP/0',
        'AEH/9ABD//QARP/0AEX/9ABG//QAR//0AEj/9ABJ//QASv/0AEv/9ABN//QAWP/6AFn/+gBa//oAW//0AFz/9ABd//QAXv/0AF//9ABg//QA',
        'Yf/0AGL/9ABj//oAZf/0AGb/+gBn//oAav/6AGv/+gBs//oAbf/6AG7/+gB1//oACAABABAAAgAQAAMAEAAEABAABQAQAAYAEAAHABAACAAQ',
        'AAwAWAAAAFkAAABaAAAAYwAAAGYAAABn/6wAagAAAGsAAABsAAAAbQAAAG4AAAB1AAAAAgB8AAQAAADIASYACQAGAAAAAAAAAAD/6v/uAAAA',
        'AAAA/+wAAAAAAAAAAAAAAAD/8gAAAAAAAAAAAAD/1gAAAAD/8AAAAAAAAAAAAAD/8AAAAAAAAAAAAAD/5gAAAAAAAAAAAAD/9wAAAAAAAAAA',
        'AAD/7gAAAAAAAAAAAAIADAABAAcAAAAMAA0ABwAhACcACQAuADUAEAA3ADgAGAA6AEQAGgBHAEsAJQBOAE4AKgBWAFYAKwBYAGQALABpAGkA',
        'OQBvAHQAOgACAA8AAQAHAAMADAANAAEAIQAnAAEALgAuAAQALwAzAAEANAA1AAQANwA4AAQAOgBAAAIATgBOAAIAVgBWAAYAWABaAAIAaQBp',
        'AAcAbwBwAAUAcQBxAAgAcgB0AAUAAgAUAC4ALgADADQANQADADcAOAADADoAPAABAD4AQQABAEMASwABAE0ATQABAFsAYgABAGUAZQABAG8A',
        'cAAEAHEAcQAFAHIAdAAEAJUAlQACAJcAlwACAJsAmwACAKQApAACAKYApgACAKgAqAACAKsArAACALMAtAACAAQAAAABAAgAAQAMABoAAQCQ',
        'AMQAAQAFANUA1wDYANsA3AACABMAAQAHAAAACgASAAcAFAAUABAAFgAdABEAHwAoABkALAAzACMANQA1ACsANwBBACwAQwBFADcARwBLADoA',
        'TQBXAD8AWQBiAEoAZgBnAFQAaQBuAFYAcABwAFwAcgB3AF0AvwC/AGMA3gDgAGQA4wDjAGcABQAAABYAAAAcAAAAIgAAACgAAAAuAAEA3gH0',
        'AAEA7AH0AAEBRAH0AAEBBQH0AAEAlgH0AGgA2ADYANgA0gDYANgA3gDkAOQA6gDwAUQBRAFEAPYBRAD8AQgBCAEIAQIBCAEOARQBGgEgASYB',
        'PgE+AT4BLAE+ATIBOAE+AUQBSgFQAVwBXAFcAVYBXAFiAWgBaAFuAXQBgAGAAXoBgAGAAYYBjAGSAZIBmAGeAaoBqgGkAaoBqgGwAbwBvAG8',
        'AbwBtgG8AcIByAHOAdQB2gIWAhYCFgIcAhYB4AHmAewB8gH4Af4CCgIKAgoCBAIKAhACFgIWAhwCIgIoAi4CNAI6AkACRgJMAAEBZQOZAAEB',
        'ZQKwAAEBZQOBAAEBgAKwAAEBMQKwAAEBXwKwAAEBKAOZAAEBhQK8AAEAmAOZAAEAkgKwAAEBnwKeAAEBTQK8AAEAkQKwAAEBgQKkAAEBgQN1',
        'AAEBigOZAAEBiQKwAAEBigOBAAEBigKwAAEBKAKwAAEBNwKwAAEBJAKwAAEBYAOZAAEBYAKwAAEB7AKeAAEBQwKeAAEBPQKwAAEBCAH0AAEA',
        '/ALdAAEA/AH0AAEA/ALFAAECYQH0AAEBKAH0AAEB0gK8AAEBIgH0AAEBIwLdAAEBIwH0AAEAewK8AAEAgwLdAAEAgwH0AAEAngH0AAEBDQMg',
        'AAEAewKwAAEBGQH0AAEBGQLFAAEBHAH0AAEBIALFAAEC3AH0AAEArwH0AAEA+AH0AAEAwQH0AAEBGgLdAAEBGgH0AAEBogH0AAEBIAH0AAEB',
        'IALdAAEA7gH0AAEAngK8AAEAsgK8AAEBKAJiAAEA8gLdAAEAmwH0AAEAVgH0AAEAtQLFAAAAAQAAAAoAJgAoAAJERkxUAA5sYXRuABgABAAA',
        'AAD//wAAAAAAAAAAAAAAAA=='))
    'Gabarito-Bold.ttf' = (-join @(
        'AAEAAAAOAIAAAwBgR0RFRgdgBxQAAESIAAAAaEdQT1Ovcv8SAABE8AAAXfhHU1VCuPq49AAAougAAAAqT1MvMmJJfVMAAAFoAAAAYGNtYXCD',
        'WykyAAAFZAAAApRnYXNwAAAAEAAARIAAAAAIZ2x5ZhigtJcAAAnQAAA4cGhlYWQyq/gjAAAA7AAAADZoaGVhBv0CAQAAASQAAAAkaG10eMQH',
        'I2oAAAHIAAADmmxvY2FbW03TAAAH+AAAAdZtYXhwAPkApgAAAUgAAAAgbmFtZS9/VlUAAEJAAAACIHBvc3T/QABQAABEYAAAACAAAQAAAAEA',
        'AHqa3mhfDzz1CAMD6AAAAADg7s5wAAAAAOdW5f//fP77A9ID1gABAAYAAgAAAAAAAAABAAADrP78AAAD+f98/igD0gABAAAAAAAAAAAAAAAA',
        'AAAA4wABAAAA6gBaAAcASgAEAAEAAAAAAAAAAAAAAAAAAwABAAQCBwK8AAUAAAKKAlgAAABLAooCWAAAAV4AUAEmAAAAAAAAAAAAAAAAAAAA',
        'BwAAAAAAAAAAAAAAAE5ZUEUAoAAgIhIDrP78AAAD5gEnAAAAAQAAAAAB6QKpAAAAIAANA0IAQAKOAAsCjgALAo4ACwKOAAsCjgALAo4ACwKO',
        'AAsCjgALA1gACwJOADwCuAAVArgAFQKVADwCvQAQAhcAPAIXADwCFwA8AhcAPAIXADwCAQA8AssAFQKmADwBCgA8AQoAOwEK//oBCv/eAQr/',
        '6AImAB0CdwA8Ae8APANfABUCxAA8AsQAPALmABUC5gAVAuYAFQLmABUC5gAVAuYAFQLmABUD+QAVAkMAPAJDADwC5gAVAlgAPAI5ABgCPgAJ',
        'ApwAOQKcADkCnAA5ApwAOQKcADkCgwAHA90ACwKfAAcCYP/9AmD//QJBACgB/AAXAfwAFwH8ABcB/AAXAfwAFwH8ABcB/AAXAx0AFwI7ADQB',
        '/wAXAf8AFwI7ABcCMgAgAhYAFwIWABcCFgAXAhYAFwIWABcBUgAUAj4AGQIqADQA/gApAP4ANgD+ADQA/v/zAP7/1wD+/+IBBP/3AQT/9wIA',
        'ADQBDgA0A0gANAIpADQCKQA0AjIAGAIyABgCMgAYAjIAGAIyABgCOAAbAjIAGANxABsCOwA0AjsANAI7ABcBbwA0AcMAGwJUADABjQAVAioA',
        'LgIqAC4CKgAuAioALgIqAC4CCQAKAvkACAIQAAoCJQAJAiUACQIlAAkB3wAlAXYAFgGpABMCMgAgAW0AGAIFABkCEwASAkkAIgIYACUCMAAf',
        'AfMAHQImACQCLwAcARP/fANqAAwDfAAMA9cADgD3AAwBZQAZAV8ADgGCAAwB9AAAAQQAAAEEAAAAyAAAAAAAAAEZACcBHwAiARkAJwEfACED',
        'OQAnAR4AMQEeADECHwAcAgAAKAEZACcBcwAoAbkAGwKvACIB7v/5Ae7/+QFxABwCPQAXA9AAFgIqABUBYAArAWAACAFIACwBSAAgAU0AOQFJ',
        'ABIA9wAWAecAFgHnABQB5gASAPcAFAD3ABICVAAgAlQAGQFlACABZQAZAYUAGADHABgDWwAdAoQAKQK/ACkCIwAgApwAHwKbAB8DUgAZAYoA',
        'FwEDAD8BAwA/AgoAGwJEABsCKwAgAoMAIAIYACYCOwAMAp4AXAKeAI4CngBgAp4ATwKeAGUCngBuAp4AbgKeAFwCngA2Ap4AWgKeAGcCKgAu',
        'AwoAEgHzACIB8wAiAAAAZAAAAMIAAACgAAAAqwAAAH0AAACCAAAAogAAAFgAAACDAAAAxQAAAKMAAABwAAAAjQIwAGQAoACrAH0AogBYAIMA',
        'owAAAAAAAgAAAAMAAAAUAAMAAQAAABQABAKAAAAAPgAgAAQAHgAvADkAfgCsAP8BAgExAVMCxgLaAtwDAQMEAwgDIyACIAkgCyAUIBogHiAi',
        'ICYgOiBEIKwhIiGRIZMiEv//AAAAIAAwADoAoACuAQIBMQFSAsYC2gLcAwADAwMIAyMgAiAJIAsgEyAYIBwgIiAmIDkgRCCsISIhkSGTIhL/',
        '/wAAAEoAAAAAAAD/Af8gAAD+H/4M/gv91/3Z/c39u+CK4IbgheCOAAAAAOB54G/geeBA4Bffmt9C30HetQABAD4AAABaAOIA+gAAAAABmAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAABhAGIAAAAAAAAAAAAAAAAAAAAAAAAAAAAjQCWALQAnQDCANIAtwC1AKQApQCcAMYAkgCgAJEAngCTAJQA',
        'zADKAMsAmAC2AAEACgALAA0ADwAUABUAFgAXABwAHQAeAB8AIAAiACoALAAtAC4ALwAwADUANgA3ADgAOgCoAJ8AqQDQAKMA4wA7AEMARABG',
        'AEgATQBOAE8AUABWAFgAWQBaAFsAXQBlAGcAaABpAGsAbABxAHIAcwB0AHcApgC+AKcAzgCOAJcAwADEAMEAxQC/ALkA4gC6AHgAsADPALsA',
        '6AC9AM0AiQCKAOQA0QC4AJoA6QCIAHkAsQCGAIUAhwCZAAYAAgAEAAgABQAHAAkADAATABAAEQASABsAGAAZABoADgAhACYAIwAkACgAJQDI',
        'ACcANAAxADIAMwA5ACsAagA/ADwAPQBBAD4AQABCAEUATABJAEoASwBVAFIAUwBUAEcAXABhAF4AXwBjAGAAyQBiAHAAbQBuAG8AdQBmAHYA',
        'KQBkAK4ArwCqAKwArQCrAAAAWwB2AIIAjgCaAKYAsgC+AMoA9wEvAV8BagGQAb0B2gHmAfIB/gIKAiICXQJ3AoMCjwKbAqcCswLTAu8DAAMx',
        'A0sDVwONA5kDpQOxA70D/QQJBFUEeQSeBNwFBgVHBVoFewWHBZMFnwWrBb4F4wYDBh0GKQZCBoUGkAabBqYGsQa8BscHNgdtB5kHpAfaCCII',
        'WAhjCG4IeQiECKgI8gkZCSUJMQk8CUgJVAlgCWwJiQmiCbsJ/QooCjMKXwpqCnUKgAqLCr8KygsnC18LlwvOC/EMLgx8DKIMzAzXDOIM7Qz4',
        'DQ0NLA1LDWENbA13DZEN1Q4BDjMOTQ59DsUO4w8ZD1kPbQ/BEAEQDxAfEC8QPxBYEIQQyhDnEOcQ5xDnEOcQ5xEDESIRVBGJEZkRuRHZEhQS',
        'UhJbEncSmRK7EskS2RLmEvMTABMNEysTSROgE/cUEBQoFDEUPhRKFFYUdhSUFKAUrBS8FMwU2BTmFWEVpxXeFkcWnxbzFy0XWRdlF3gXsRf5',
        'GEYYgxjCGOQY+BkGGR4ZSxleGXIZhxmiGckZ3BntGh0adxqKGpwawhrYGuYa9BsGGyEbTRt2G4QbmhvAG+Yb+BwAHAgcEBwYHCAcKBwwHDgA',
        'AAAHAED/xAMCAvoABAASAB4AKgAvADUAOAAAVxE3IRElNjYzMhYXNyYmIyIGBzcyNjU0JiMiBhUUFjMyNjU0JiMiBhUUFgEhESEHExEzNSER',
        'ATcVQNcB6/48EzEgHjEUGBU9KSs8FlMKEBAKCxAQXQwQEAwKDw/+vAJK/mu1MsoBHP4amDwCX9f8yrYUFxcUGhgeHhhzDwwLEBALDA8PDAsQ',
        'EAsMD/75Ar62/ioBjsz9pgHAmpoAAAIACwAAAoQCqQADAAsAAFMhFSEHEzMTIwMzA6ABQP7AlfKh5pS6MMgBBod/Aqn9VwJF/bsA//8ACwAA',
        'AoQDvwYmAAEAAAAHANgAWADA//8ACwAAAoQDmQYmAAEAAAAHANoANgDA//8ACwAAAoQDuAYmAAEAAAAHANkANQDA//8ACwAAAoQDjwYmAAEA',
        'AAAHANUANgDA//8ACwAAAoQDvwYmAAEAAAAHANcAEQDA//8ACwAAAoQD1gYmAAEAAAAHANsANgDA//8ACwAAAoQDkQYmAAEAAAAHANwANgDA',
        'AAQACwAAAy4CqQAJAA0AEQAVAABhAyEVITcTJyEVJTUhFQUBMwEBNSEVAapCAbH+rjkxNQEy/V0BZv4aAQiX/vMBTAEQAqmNSv3EY42IiIiI',
        'Aqn9VwEMjY0AAAIAPAAAAikCqQASACYAAHMRMzIWFhUUBgYjNzIWFhUUBiMDESczMjY1NCYjIzUzMjY1NCYjIzz0VGYvK0ovAztOKHVydDSm',
        'Jy0rJ6iZKCgpJ5UCqSpTPjFLKiAsTDBgYAJe/fQ6JiEkJH4gIh8jAAABABX/9AKqArQAHgAARSImJjU0PgIzMhYXByYmIyIGBhUUFhYzMjY3',
        'FwYGAW9qm1UzXH9MeJophSFZPDlZMzNZOTxZIYUpmgxan2dNgV8zaGAzOTU1XkA/XzQ0OTNgaP//ABX/JwKqArQGJgALAAAABgDfUgAAAgA8',
        'AAACgAKpAAoAFwAAcxEzMhYWFRQGBiMnJzMyNjY1NCYmIyM3PO5qmVNTmmpbOos9WzMyWz2TQQKpUZlrbJhQVjcpWEZFWCsrAAMAEAAAApsC',
        'qQAKAA4AGwAAcxEzMhYWFRQGBiMBNSEVByczMjY2NTQmJiMjN1fuaZpTVJpp/swBVHs7jD1aNDNaPZNBAqlRmWtsmFABEYWFuzcpWEZFWCsr',
        'AAIAPAAAAe0CqQADAA0AAFM1IRUBNxEnIRUhESEVngEY/uUzOAFX/k8BsQEQi4sBDjv99zuLAqmLAP//ADwAAAHtA78GJgAPAAAABwDYAB8A',
        'wP//ADwAAAHtA7gGJgAPAAAABwDZ//wAwP//ADwAAAHtA48GJgAPAAAABwDV//0AwP//ADwAAAHtA78GJgAPAAAABwDX/9gAwAACADwAAAHp',
        'AqkAAwAKAABTNSEVAyMRIRUhN6MBFOmSAa3+sjMBAoyM/v4CqY09AAABABX/9AK4ArQAJwAARSImJjU0PgIzMhYXByYmIyIGBhUUFhYzMjY2',
        'NxcjNSEWFhUUDgIBb2edVjNcf0x1mSqFIVg6OVkzM1k5NVIyAyrxAUwEBDVbdgxanWRPg180Y1w1NjE1YEM+XzUoSzIzgxAkEkZzUywAAwA8',
        'AAACagKpAAMABwALAABhETMRIREzEQM1IRUB2JL90pI0AW8Cqf1XAqn9VwEHjY0AAAEAPAAAAM4CqQADAABzIxEzzpKSAqkA//8AOwAAASED',
        'vwYmABcAAAAHANj/kADA////+gAAAREDvAYmABcAAAAHAOH/bQDA////3gAAAS4DjwYmABcAAAAHAOD/bgDA////6AAAAM4DvwYmABcAAAAH',
        'ANf/SADAAAEAHf/yAe0CqQATAABlMjY1ETMRFAYGIyImJjU1MxUUFgEFKSyTNGdNTGg0ky1/MCwBzv40RWo8OGhGJyQuLgACADwAAAJxAqkA',
        'AwALAABzETMRMwE1ATMBNwE8kuX+5wEitf7BBAE7Aqn9VwFIFwFK/pUs/pYAAAEAPAAAAdoCqQAGAABhIREzESchAdr+YpIlATECqf2tNwAB',
        'ABUAAANLAqkAGwAAcxMzEyMTMxMjAyYmJzMGBgcDIwMmJiczBgYHAxV4g6MHo4N5ky8JDwUpEB8VaHNoFR8QKQUOCi8Cqf4uAdL9VwEwPXk9',
        'QnQ7/tYBKjxzQj15Pf7QAAEAPAAAAogCqQALAABhATcRIxEzAQcRMxECBP6LP5KFAW04kgH5Ef32Aqn+EAoB+v1XAP//ADwAAAKIA5EGJgAg',
        'AAAABwDcAE4AwAACABX/9ALSArUAEwAjAABTND4CMzIeAhUUDgIjIi4CNxQWFjMyNjY1NCYmIyIGBhUzXoBOTIFeMzNegUxOgF4zlTRbOzpb',
        'NDRbOjtbNAFUTYFfNDRfgU1NgV8zM1+BTT9eNDReQD9eMzRdAP//ABX/9ALSA78GJgAiAAAABwDYAH0AwP//ABX/9ALSA7gGJgAiAAAABwDZ',
        'AFoAwP//ABX/9ALSA48GJgAiAAAABwDVAFsAwP//ABX/9ALSA78GJgAiAAAABwDXADYAwAADABX/2wLSAs4AAwAXACcAAEEBJwEBND4CMzIe',
        'AhUUDgIjIi4CNxQWFjMyNjY1NCYmIyIGBgKx/e9tAhL90DNegE5MgV4zM16BTE6AXjOVNFs7Ols0NFs6O1s0An79XU8CpP6GTYFfNDRfgU1N',
        'gV8zM1+BTT9eNDReQD9eMzRd//8AFf/0AtIDkQYmACIAAAAHANwAWgDAAAQAFf/0A88CtQATACMALQAxAABFIi4CNTQ+AjMyHgIVFA4CJzI2',
        'NjU0JiYjIgYGFRQWFhcRIRUhNxEnIRUBNSEVAVhHdlcvL1d2R0Z0VS4uVXQ3OFYyMlY4N1YwMFb5Aab+ty4zAU7+uQEPDDNfgU1NgV80O2R+',
        'REN+ZTqPNF5AP140NF5AP140gwKpjT399j6NAQ+NjQAAAQA8AAACMQKpABYAAFMzMjY1NCYjIzcRIxEzMhYWFRQGBiMjrno3PT02fCGS901y',
        'Pz9zTIUBSTcyNTUh/cMCqTxvTExvOwAAAgA8AAACMQKpAAMAFwAAcxEzESc1MzI2NTQmIyM1MzIWFhUUBgYjPJIgejc9PTd7hkxzPz9zTAKp',
        '/VdejTczNDWMPG5LTG88AAADABX/0QLSArUAAwAXACcAAEUDMxMBND4CMzIeAhUUDgIjIi4CNxQWFjMyNjY1NCYmIyIGBgIh0ZXR/V8zXoBO',
        'TIFeMzNegUxOgF4zlTRbOzpbNDRbOjtbNC8BW/6lAYNNgV80NF+BTU2BXzMzX4FNP140NF5AP14zNF0AAgA8AAACPQKpABYAGgAAcxEzMhYW',
        'FRQGBiMjNTMyNjU0JiMjNxEzAzMTPPtJc0NDc0mJfjc9PTd/Ic+RoJECqTpqSUpqOY0xLy8xIf3DARX+6wAAAQAY/+8CIQK3ACsAAEUiJiYn',
        'NxYWMzI2NTQmJicuAjU0NjYzMhYXByYmIyIGFRQWFx4CFRQGBgEnO2dRHHIdVDQtLhU2M1NhKDtuTFZ3JHIaSSQrLzBGVGYuPXARI0c4RzAy',
        'Jh8UHRoMFDxTMzxdNkQ3TyIeIR4cJRAUOlQ7PF43AAIACQAAAjQCqQADAAcAAHMRMxEBNSEV05P+owIrAmT9nAIcjY0AAQA5//QCYwKpABMA',
        'AEUiJiY1ETMRFBYzMjY1ETMRFAYGAU5ae0CSQ0BAQpNAewxCg2IBjv5vR09PRwGR/nJig0L//wA5//QCYwO/BiYAMAAAAAcA2ABZAMD//wA5',
        '//QCYwO4BiYAMAAAAAcA2QA1AMD//wA5//QCYwOPBiYAMAAAAAcA1QA3AMD//wA5//QCYwO/BiYAMAAAAAcA1wASAMAAAQAHAAACfQKpAAcA',
        'AHMDMxMjEzMD7ueVwznEk+gCqf27AkX9VwACAAsAAAPSAqkACAARAABhAyczEycTMwMhAzMTBxMzBwMCdrIcjLZHm5S7/a+7k5xHtYwbsgJM',
        'Xf2oBAJU/VcCqf2sBAJYXf20AAEABwAAApgCqQAPAABTFyM3MwMnEyMDMwMjExcDvaYipbD2Bv60rjGstPsB9QKp+/v+mC/+kAEE/vwBcC8B',
        'aAAB//0AAAJeAqkACwAAQSMTMwM3ESMRFwMzAVJFtJ3yCpIK8aIBRAFl/i5U/tUBK1QB0gD////9AAACXgO/BiYAOAAAAAcA2AA4AMAAAQAo',
        'AAACIwKpAAsAAEEHITUhFQEnIRUhNQGLBP6oAfD+nxkBfv4FAlY6jWv+EzyNbAACABf/8wHPAfUAIQAtAABXIiYmNTQ2NjMyFhcnNTQmIyIG',
        'Byc2NjMyFhYVESMnNwYGJzI2NTQmIyIGFRQWyTVRLDBRMklaDz8mKhtGJSssZTVEXC13HUEQWhwhJychISYmDSlKMTRJKEI+C3IbKA0SaBYa',
        'MFg6/s1fFDxEaCIaHCAgHBoi//8AF//zAc8C/wYmADsAAAAGANgNAP//ABf/8wHPAvgGJgA7AAAABgDZ6gD//wAX//MBzwLPBiYAOwAAAAYA',
        '1esA//8AF//zAc8C/wYmADsAAAAGANfGAP//ABf/8wHPAxYGJgA7AAAABgDb6wD//wAX//MBzwLRBiYAOwAAAAYA3OsAAAMAF//yAwcB9QAf',
        'ACsATwAAVyImNTQ2NjMyFhcnNTQmIyIGByc2NjMyFhYVFSM3BgYnMjY1NCYjIgYVFBYFIiYmNTQ2NjMyFhYVFAYHITUzBzYmIyIGFRUUFjMy',
        'NjcXBgbTWGQwUTJGVw87JykaQyQqKmEwQ1stjmAdXyQgJycgIiYmAVtJajo5ZkVHZDQBAv6v4REBMikqODk0KDMQYxpwDltKNEkoQj4Lchso',
        'DRJoFhowWDrUFEM+aSIaHCAgHBoiZz9zTkx0QUBvSBAfCmMUNzk5ODc3PSMfNzxDAAMANP/0AiQCqQAPABcAIwAARSImJjU0NjYzMhYWFRQG',
        'BiURMxEjFTMHNzI2NTQmIyIGFRQWAUNAYDU0X0FCZjo5Zf6ukgkJJYYtOzstLDw8DD9zT1NyO0F0S0t1QQwCqf645H19QzU0Q0M0NUMAAQAX',
        '//QB9QH1ABsAAEUiJiY1NDY2MzIWFwcmJiMiBhUUFjMyNjcXBgYBEUtxPj5xS1J4GoQOLiMsPDwsIy4OhBp6DEJ0S0tzQlBEOx8jPTY2PSIf',
        'OkRR//8AF/8nAfUB9QYmAEQAAAAGAN/yAAADABf/9AIHAqkADwAbACMAAFciJiY1NDY2MzIWFhUUBgYnMjY1NCYjIgYVFBYXJzM1IxEzEfhC',
        'Zjk6ZkJBXzU2YCQtOzstLTs7syUJCZIMQXVLS3RBO3JTT3M/iUM1NENDNDVDfX3kAUj9VwADACD/9AIRAs0AGwAnAC8AAEUiJiY1NDY2MzIW',
        'FyMuAic3Fx4EFRQGBicyNjU0JiMiBhUUFgMnPwIXBwcBD0dsPDtiPElgDhgFRY5zMhNXgFk2GUF0Ri06Oi0tOjojPGEsWD5JMww5ZkJFZDdI',
        'O0hzVhhsBRNBVmJmMGGHRH43LC01NS0sNwFOSk8tR005MgABABf/9wIBAfUAIwAARSImJjU0NjYzMhYWFRQGByE1IQc0JiMiBhUVFBYzMjY3',
        'FwYGAQxJbz09b0lLbjwCAf6LAQURNzkzPT84LzcTYyB0CT5yTUx0QURzSA0YB2grN0Y+Mzc3PSYcNztBAP//ABf/9wIBAv8GJgBIAAAABgDY',
        'FwD//wAX//cCAQL4BiYASAAAAAYA2fMA//8AF//3AgECzwYmAEgAAAAGANX1AP//ABf/9wIBAv8GJgBIAAAABgDX0AAAAgAUAAABSgK3ABAA',
        'FAAAcxE0NjYzMhYXFSYmIyIGFRETITUhVilLMhooDAkVDxkbVv7VASsCCTdOKQYDhQIEHSD+DgFUhgAAAwAZ/zgCCgH1ABYAJgAyAABFIiYm',
        'Jyc3FhYzMjY1NTM1IzczERQGBiciJiY1NDY2MzIWFhUUBgYnMjY1NCYjIgYVFBYBDidRRBcIaRkzKC46CgolbTxxYkJlOzlmQT1cNDJbIi47',
        'Oy4uOzvIFzctETYnIjs7hMN7/l1Wej7iPGxFRms9PGpISmo5gD4vMT4+MS8+AAIANAAAAfwCqQADABcAAHMRMxEzETQmIyIGBgcnPgIzMh4C',
        'FRE0kqQeGRUtKhArGkJOKzE+IQsCqf1XASIqGxEeE2cdMBwhOkkn/tYA//8AKQAAANUC2gYmAFEAAAAHANb/ZwAAAAEANgAAAMgB6QADAABz',
        'IxEzyJKSAekA//8ANAAAARoC/wYmAFEAAAAGANiJAP////MAAAEKAvwGJgBRAAAABwDh/2YAAP///9cAAAEnAs8GJgBRAAAABwDg/2cAAP//',
        '/+IAAADIAv8GJgBRAAAABwDX/0IAAP////f/PQDbAtoGJgBXAAAABwDW/20AAAAB//f/PQDPAekAEAAAVyImJzUWFjMyNjURMxEUBgY3GiEF',
        'BQ8LExSSH0PDCAJ7AQIbFwH4/e4oRysAAgA0AAACCgKpAAcACwAAdzU3MwcnEyMBMxEjmcik3gTnqv7UkZH2E+D7MP7iAqn9VwABADT/+wD1',
        'AqkADQAAVyImJjURMxEUFjMVBga9JT4mkRsVCiEFHj81Ahz+GCUVhwIDAAIANAAAAxsB9QAZACwAAHMRMxcnPgIzMh4CFREjETQmIyIGBycz',
        'ESERNCYjIgYHJz4CMzIeAhURNGweMhlATCkxOx8Lkh4WHzwYGikBwh0WIDwYKxpASykxPB4MAelhBB0wHCE6SSf+1gEiKhslHUr+kQEiKhsl',
        'HWcdMBwhOkkn/tYAAAEANAAAAfwB9QAaAABBMh4CFREjETQmIyIGBgcnMxEjETMXJz4CAWExPiELkh4ZFS0qEBopkmweMhpCTgH1ITpJJ/7W',
        'ASIqGxEeE0r+kQHpYQQdMBz//wA0AAAB/ALRBiYAWwAAAAYA3P8AAAIAGP/0AhoB9QAPABsAAEUiJiY1NDY2MzIWFhUUBgYnMjY1NCYjIgYV',
        'FBYBGEx0QEB0TE10QUF0TTE9PTEvPT0MQXRLTHRBQXRMS3RBjj8zNEA/NDQ/AP//ABj/9AIaAv8GJgBdAAAABgDYIwD//wAY//QCGgL4BiYA',
        'XQAAAAYA2QAA//8AGP/0AhoCzwYmAF0AAAAGANUBAP//ABj/9AIaAv8GJgBdAAAABgDX3AAAAwAb/98CHQIQAA8AGwAfAABFIiYmNTQ2NjMy',
        'FhYVFAYGJzI2NTQmIyIGFRQWBycBFwEcTXRAQHRNTHRBQXRMN0dHNzhGRmBRAYVODEF0S0x0QUF0TEt0QX9GOTxJSDw5R5Q8AfU8AP//ABj/',
        '9AIaAtEGJgBdAAAABgDcAAAAAwAb//QDXQH1AA8AGwBAAABFIiYmNTQ2NjMyFhYVFAYGJzI2NTQmIyIGFRQWBSImJjU0NjYzMhYWFRQGByE1',
        'Mwc0JiMiBgYVFBYWMzI2NxcGBgELR2w9PWxHRmo7O2o6Lzo6Ly07OwGERmw8PGxGSms6AQL+lPwSNjIhNR0dOCkrNRJjH3QMQXRLTHRBQXRM',
        'S3RBjj80M0A/NDQ/jj9zTkx0QURzSA8aCGgmOkMhQC4rPyMmHDc8QwAAAwA0/0ICJAH1AA8AFwAjAABFIiYmNTQ2NjMyFhYVFAYGBREzFyMV',
        'MxETMjY1NCYjIgYVFBYBQkFfNDVgQENlOTpm/rBtJQkJYS07Oy0sPDwMO3JTUHM+QXRMS3RBsgKnfeT+ugE7QzQ1Q0M0NUMAAAMANP9CAiQC',
        'qQAPABcAIwAARSImJjU0NjYzMhYWFRQGBgURMxEjFTMREzI2NTQmIyIGFRQWAUJBXzQ1YEBDZTk6Zv6wkgkJYS07Oy0sPDwMO3JTUHM+QXRM',
        'S3RBsgNn/sPk/roBO0M0NUNDNDVDAAADABf/QgIHAfUADwAbACMAAFciJiY1NDY2MzIWFhUUBgYnMjY1NCYjIgYVFBYTETM1IzczEflCZjo5',
        'ZkJAYDY1XyYtOzstLTs7jgkJJW0MQXRLTHRBPnNQU3I7iUM1NENDNTRD/sUBRuR9/VkAAAIANAAAAV4B9QAEABMAAFMXESMRFyc1Nz4CMzIW',
        'FxUjIgagJpJyGQkMLT0gEBoIIUBJAemH/p4B6dgLcQwRLB8EBYUpAAABABv/8QGtAfgAKAAAVyImJzcWFjMyNjU0JiYnJiY1NDY2MzIWFwcm',
        'JiMiBhUUFhcWFhUUBgbnO2cqUyI+JRYbECwqTUsuVjtGYiBaFj4nFR4kNltPMlgPLjhQIx4TDgwQEAsTST0sSSw1Jk0UHBAQDxQNFko+MEko',
        'AAEAMP/vAkMCtwA1AABFIiYnNxYWMzI2NTQmJyYmNTQ2NzY2NTQmIyIGFREjETQ2NjMyFhYVFAYHBgYVFBYXFhYVFAYBlDNhJ1ETKBoXHBsu',
        'KSYVGBIUJycqM5I5bU9BZTkfGRERFCA2L2ARLTZRIx4ZFA8oHx03HRkoGBMeEhshNDD+NgHKR2s7LEsuJTMaERoNDxgYKEkvQ1cAAAIAFf/4',
        'AWACXwARABUAAEUiJjURJzczERQWMzI2NxUGBgE1IRUBD1FdAh52IBoPGwkRJ/7tAUsIUFsBQAZ2/mQiHQUDiQUGAWuGhgABAC7/9AH2AekA',
        'GgAAVyIuAjURMxEUFjMyNjY3FyMRMxEjJxcOAtk2QyUNkiIZFiooEBkpk20eMhg/RgwgOUkpASr+3ikbDx0VSgFv/hdhBBwxHP//AC7/9AH2',
        'Av8GJgBsAAAABgDYHAD//wAu//QB9gL4BiYAbAAAAAYA2fkA//8ALv/0AfYCzwYmAGwAAAAGANX6AP//AC7/9AH2Av8GJgBsAAAABgDX1QAA',
        'AQAKAAACAAHpAAcAAEEDIwMzEyMTAgCwjbmWfSh4Aen+FwHp/o0BcwAAAQAIAAAC8QHpAA8AAHMDMxMjEzMTIxMzAyMDMwObk49qNntyezVp',
        'ipODcixyAen+hQF7/oUBe/4XAVD+sAABAAoAAAIHAekADwAAYSczByMTFwMzFyM3MwM3EwFjbiVto7oCuqRsKW2kuwO7ra0BDC8BDKys/vQv',
        '/vQAAAIACf9CAh8B6QADAAcAAHcDMxMHATMBzcSUuvMBJ5T+2iUBxP5S+QKn/Vn//wAJ/0ICHwL/BiYAdAAAAAYA2B4A//8ACf9CAh8CzwYm',
        'AHQAAAAGANX8AAABACUAAAG6AekACwAAZRUhNQEXITUhFQEnAbr+awEaN/60AYz+5S2BgXEBOkOBcf7FRAAAAgAWATMBXQKzACMALwAAUyIm',
        'JjU0NjYzMh4CMSc1NCYjIgYHJzY2MzIWFRUjJzcUBgYnMjY1NCYjIgYVFBahJ0AkJj4lJzEbCi8dHhQxHCAiRSlOTlwVKx01ExkfHxkXICAB',
        'MyA3Iyg2HR4nHg1UFBwKDlARFFJI3UoeHzMfUBgSEhoaEhIYAAIAEwEyAZYCsgAPABsAAFMiJiY1NDY2MzIWFhUUBgYnMjY1NCYjIgYVFBbU',
        'OVcxMVc5OlcxMVg5IikpIiEpKQEyMVc4OFYyMlY4OFcxbi4kJSwsJSQuAAACACD/9AISArUADwAfAABFIiYmNTQ2NjMyFhYVFAYGJzI2NjU0',
        'JiYjIgYGFRQWFgEZS3E9PXFLTHA9PXBMJisUEywmJi0SEywMVJ1ubp5WVp5ubp1UjjlgODRgPj5gNDhgOQAAAQAYAAABJgKpAA0AAFMXDgIj',
        'NTI2NjczESOUMgYvSTAmQS4JcJICMigSIxeKGCwd/VcAAAEAGQAAAd0CtQAdAABBFAYGBwcnIRUhNTc+AjU0JiMiBgcnPgIzMhYWAdcXNzCe',
        'EQEz/k20Ki4RJhwfQSRoHEVZNkFcMQH1Kk5SM61CjXq/LTstFSAkKjFPLUUoNFcAAAEAEv/0AfYCtQAxAABFIiYnNxYWMzI2NTQmJiMiBgc1',
        'FhYzMjY1NCYjIgYHJzY2MzIWFhUUBiM3MhYWFRQGBgEMUncxXR9EKjE1ITomDBoOEBQKNTgpJSQ+Hl42b0hBXjF4bAFNdD83aQw7O1khICwj',
        'HiURAQJ/AgEmIx4iIyNePzcwUjVUZUEtWD85XTgAAAIAIgAAAjMCqQAFAA0AAEERIzUnNwE1EzMDJyEVAdmUDDv+rpeRmAsBjAHS/i7+Ja/+',
        'zlcBsv5HPo4AAAEAJf/0Af8CqQAiAABTJxEhFSE3ESc2NjMyFhYVFAYGIyImJzcWFjMyNjU0JiMiBql1AaT+tTM3HVM8N1w3P2xGTXkjexQ2',
        'Hi8yNCocMQEBGwGNjj3+6h4wLjZkRUtpNz01TRsbMyonMhcAAAIAH//0AhcCtQAeACoAAFM0NjYzMhYXByYmIyIGBhcjNjYzMhYWFRQGBiMi',
        'JiY3FBYzMjY1NCYjIgYfRoFYOmopUBw9IShCJQMgGmJBPFkwOGtNUHdBoDkrLTg4LSs5AUF3plcrJWYWGC9sXDs/N189Q2k9SZUEKzAwKysx',
        'MQAAAQAdAAAB2wKpAAcAAHMBFyE1IRUBNQEcHP6wAb7+/AJPM418/dMAAAMAJP/0AgICtQAhAC0AOQAARSImJjU0NjY3By4CNTQ2NjMyFhYV',
        'FAYGByceAhUUBgYnMjY1NCYjIgYVFBYTMjY1NCYjIgYVFBYBE05rNilONwE0RiQzY0pKYzIgQjECNkkmNmtOKjExKioxMSojKysjIysrDDRc',
        'OixNOQ0+DjlJJjVXNDRXNSRHOQ84DTlMKjpcNIksJSYtLSYlLAErJh0dJCQdHSYAAAIAHP/0AhUCtQAeACoAAEEUBgYjIiYnNxYWMzI2Nicz',
        'BgYjIiYmNTQ2NjMyFhYHNCYjIgYVFBYzMjYCFUaBWDtpKlIbPiApQSUDIBpiQTtaMTlrTVB3QaA5Ky04OC0rOQFoeKVXKyRmFRgvbFw8Pjdf',
        'PUNpPUqUBSwvMCsrMTEAAf98/8sBmALEAAMAAEcnARcmXgG8YDUyAscx//8ADP/LA0sCxAQmAIgApgAnAIQA9wAAAAcAiQIE/pr//wAM/8sD',
        'cALEBCYAiACmACcAhAD3AAAABwCLAfr+mv//AA7/ywPLAsQEJgCKAKYAJwCEAVEAAAAHAIsCVf6aAAEADAFmANUDAwAMAABTFwYGIzUyNjY3',
        'MxEjaCAIRS8cMSMFVG0CsBsVHmUPGxL+YwAAAQAZAWYBRwMLABoAAEEUBgcHJzMVITU3NjY1NCYjIgYHJzY2MzIWFgFDLSdRD7j+23EiIRQO',
        'ESYWThpLOSs+IwKQJ0MoUiNpUnEiLQ8PDhkaOig4IjgAAAEADgFeAUsDCwAwAABTIiYnNx4CMzI2NTQmIyIGBzUWFjMyNjU0JiMiBgcnNjYz',
        'MhYVFAYjNzIWFhUUBgasL0wcRBIZFxESHxwjCRcPEg8HGR4WEhUpFkQpRi1DTU1LCjFHJylIAV4nKUEREwcSEQ4UAQFZAQEVFA4QFhlGLSJA',
        'LzY/Mx80ICc+JAAAAgAMAWYBdgMDAAUADQAAQREjNSc3BzUTMwMnIRUBP2wDIeVfamAFAQYChP7ikBtz0TwBFP7pL2gAAAEAJ//2APIAwAAP',
        'AABXIiYmNTQ2NjMyFhYVFAYGjBsuHBwuGx0uGxsuChwuGxwuGxsuHBsuHAAAAQAi/18A/QDFABEAAHcUBgcnNjY1NCYnPgIzMhYW/UhPRCQh',
        'Ix0KIisWGzAeSjt3OUAgQRsgKQ8gIw8eNgACACf/9gDyAf4ADwAfAABXIiYmNTQ2NjMyFhYVFAYGAyImJjU0NjYzMhYWFRQGBowbLhwcLhsd',
        'LhsbLh0bLhwcLhsdLhsbLgocLhscLhsbLhwbLhwBPhwuGxwtHBwtHBsuHAAAAgAh/18A/AH+AA8AIQAAUyImJjU0NjYzMhYWFRQGBhcUBgcn',
        'NjY1NCYnPgIzMhYWjxsuHBwuGx0uHBwuUEdQRCQiJB0KIysVGzAeATQcLhscLRwcLRwbLhzqO3c5QCBBGyApDyAjDx42//8AJ//2AxEAwAQm',
        'AJEAAAAnAJEBDgAAAAcAkQIfAAAAAgAx//kA7QLJAAUAEQAAUzMDByMnEyImNTQ2MzIWFRQGPKUKDHkMSSc3NycnNzcCyf64oqP+dzcnJzc3',
        'Jyc3AAIAMf9FAO0CFQAFABEAAFcjEzczFwMyFhUUBiMiJjU0NuKlCQ15DEgnNjYnJzg3uwFIoqIBiDYoJzc3Jyg2AAACABz/+QH3AswAGgAm',
        'AAB3Jzc+AjU0JiMiBgcHJzc2NjMyFhYVFAYGBwMiJjU0NjMyFhUUBvNJRSsyFiogGz4qIFkWL3RGQ2M2IUw/Pyc3NycnNzfVcC8dKScYHicb',
        'JxxqFTE8Nl05MFBKKP7rNicnNzcnJzYAAgAo/0ECAwIVABsAJwAAQRcHDgIVFBYzMjY2NzcXBwYGIyImJjU0NjY3EzIWFRQGIyImNTQ2ASxJ',
        'RSsyFiofFCYuHCBZFS91R0JiNyJLPkAmODgmJzg3AThwLxwqJhkeJwseGhtpFjA9N104MU9LKAEVNignNzcnKDYA//8AJwC4APIBggYHAJEA',
        'AADCAAEAKACHAUsBqwAPAAB3IiYmNTQ2NjMyFhYVFAYGuihCKChCKChBKChBhydDKChCKChCKChDJwAAAQAbAVQBngLQABEAAFMnNwc1Fyc3',
        'FzcXBzcVJxcHJ6phTnx5TWA5Nl9JcnVMXzYBVDNmDGYNZDJwbzNhDGYMZDNsAAAEACL//AKNArAAAwAHAAsADwAAUzMDIwEVITUFFSE1ATMD',
        'I+B7f3sCLP3EAg39xAGie397ArD9TAINcnL0cXEBm/1MAAH/+f+ZAfQC6QADAABXJwEXc3oBgnlnOQMXOQAB//n/mQH0AukAAwAARQE3AQF7',
        '/n56AYFnAxc5/OkAAAEAHADaAVUBXwADAABlITUhAVX+xwE52oUAAQAXANsCJgFeAAMAAGUhNSECJv3xAg/bgwABABYA2wO7AV4AAwAAZSE1',
        'IQO7/FsDpduDAAEAFf+XAhUADgADAABFITUhAhX+AAIAaXcAAQAr/3YBVwMeAA8AAFMUFhcHLgI1NDY2NxcGBrhVSmA6XDY1XTpgSlUBSni3',
        'TFk0iqxqaqyKNFlMuAAAAQAI/3YBNQMeAA8AAFM0Jic3HgIVFAYGByc2NqdUS2A6XTY2XTpgS1QBSni3TFk0iqxqaqyJNVlMtwAAAQAs/2QB',
        'KAMvAD8AAFMyFhYVFA4CFRQWMzMXBgYjIi4CNTQ+AjU0JicnNTc2NjU0LgI1ND4CMzIWFwcjIgYVFB4CFRQGBiN/J0MoGB8ZHxwqAhMfDjRI',
        'LBQcJx0WFjIyFhYdJxwULEg0Dh8TAiocHxkfGChDJwFsJT4nGjQyMBgVFoUEAhgqNBwhOzUxFxEaChViFAoaERcxNjsgHDQqGAMDhRUWGC8y',
        'NBwlPyUAAQAg/2QBHAMvAD8AAFMVIiYmNTQ+AjU0JiMjJzY2MzIeAhUUDgIVFBYXFxUHBgYVFB4CFRQOAiMiJic3MzI2NTQuAjU0NjbJJ0Mp',
        'GSAYHh0pAxMgDjNILBQdJR0VFzIyFxUdJR0ULEgzDiATAykdHhggGSlDAWxFJT8lHDQyLxgWFYUDAxgqNBwgOzYxFxEaChRiFQoaERcxNTsh',
        'HDQqGAIEhRYVGDAyNBonPiUAAwA5/2ABNwMJAAMABwALAABTNTMVAyMRMwM1MxWZnmySkjKeAn+KivzhA6n8V4qKAAADABL/YAEQAwkAAwAH',
        'AAsAAFMjNTMDETMRIyM1M6+dnTKTYJ6eAn+K/FcDqfxXiv//ABb/KgDnAHwEBwCvAAT9wf//ABb/KwHXAH0EJwCvAAT9wgAHAK8A9P3C//8A',
        'FAFyAdUCwwQmAK4AAAAHAK4A8AAA//8AEgFpAdMCuwQmAK8AAAAHAK8A8AAAAAEAFAFyAOUCwwARAABTIiYmNTQ2NjcXBgYVFBYXBgZ+HDAe',
        'H0M1OiMfHh8JOAFyHDYkIkxMIT0jPxodIhIgJwABABIBaQDjArsAEAAAUyc2NjU0Jic2NjMyFhYVFAZLOSMfHx8KOCEbMR5HAWk9Iz8aHSET',
        'ICgdNSUzdv//ACAAXgI7AfwEJgCyAAAABwCyAO8AAP//ABkAXgI0AfwEJgCzAAAABwCzAO8AAAABACAAXgFMAfwABQAAdyc3MwcXs5OUmJOS',
        'Xs7Q0M4AAAEAGQBeAUUB/AAFAAB3NyczFwcakpOYlJNeztDQzgD//wAYAW4BaAKpBCYAtQAAAAcAtQC+AAAAAQAYAW4AqgKpAAQAAFMnNTMR',
        'OyOSAW6ok/7FAAMAHf+4Az8C6gAQAEsAWQAAZSImJjU0NjYzMhYWFRQOAhciLgI1ND4CMzIeAhUUDgIjIiY1NDY/AjMHBgYVFBYzMjY2NTQm',
        'JiMiBgYVFBYWMzI2NxcGBgMyNjY1NCYjIgYGFRQWAWspQic4XzguPB4aM0krXZtyPkF0llVTjWg6LEdSJTpMAQEXNVQkAwUTDxMmGj9yS1N/',
        'SEmAU0JeLks0kYsZJBMSFRolExOPKEgvRG1AK0ctJ1RKLNc6a5NaXJlvPDlifERLZDsaQ0EGDgeFabkMIw4PERo5MEFpPkuCVFF+RykkXzQ4',
        'AUklORwXICY5GxgfAAEAKf/0AnICzAAxAABBISIGFRQWMzI2NTUzFRQOAiMiJiY1NDY2MwciJjU0NjYzMhYWFwcmJiMiBhUUFjMhAnL+sy85',
        'OS44LpMxTVYkUXA7QXVODmF0MF9HHUFIJGcaLBgiKDUyATABLi0qKCxGQVtkU2o6FjtlPDVdOUpmUy9YOw0pKVwaEycdICsAAgAp/3UCoQLP',
        'AA4AIQAAQREjIiYmNTQ2NjMhFQchExEzERQGBiMiJiYnJzcWFjMyNgFeN0ZzRU1+SwFiWP7YppI2blEpVk4cBXEeOCMwNwJ5/jZGeE1ae0BY',
        'MP4fAh799092QRpAOgpANyM4AAACACD/bAIDAv8AIwBHAABBByIGFRQWFhcWFhUUBgYjIiYnNxYWMzI2NTQmJicmJjU0NjYTNzY2NTQmJicm',
        'JjU0NjYzMhYXByYmIyIGFRQWFx4CFRQGBgEWGBwlEjMua2c9akVUfiRvIkcnICwXOjdeUTZlSh8aJBY+O15TN2ZHUnEicBlDIiApK0FHXCw7',
        'aQHWWSIaEBoXDBpZUThZM0ZORzQiGxgQHBoMFllGL04u/rlbASAYEh0bDRZiSTdZNEA0TyIZHBkXJA8RMUk2L0wtAAADAB8AkAJ9AvEAEwAj',
        'AD0AAGUiLgI1ND4CMzIeAhUUDgInMjY2NTQmJiMiBgYVFBYWNyImNTQ2MzIWFwcmJiMiBhUUFjMyNjcXBgYBTT9uUy4vU24+Pm9TMC9Ubj86',
        'XTc3XTk6XTg4XT5EV1VGL0gVUQwcExsfHxsSHQxRFUiQMFRtPUBvVDAwVG9APW1UMF43Xzo9Xzc3Xz06Xzc2VkVEVio0JBYSIh4fIRIXJTUq',
        'AAQAHwCQAn0C8QASABYAKgA6AABBNTMyNTQjIzcVIxEzMhYVFAYjFyMnMwMiDgIVFB4CMzI+AjU0LgIDIiYmNTQ2NjMyFhYVFAYGAR8xKioz',
        'GVZvN0tLN4JhPWFHPm5TLy5Tbj8/blQvMFNvPjldODhdOjldNzddAX1QISAV8QEsODk4OEt3AUgwVG9APW1UMDBUbT1Ab1Qw/f03Xzo9Xzc3',
        'Xz06XzcAAAMAGQEmA0YCqQADAAcAIwAAQSE1IQcRIxETEzMXMzczEyMnJzMwDgIHByMnLgMxMwcHAWj+sQFPanjhPmZLAkpmPnIRBwwFCAcC',
        'LlovAQcIBgwHEQI1dDD+rQFT/q0Bg729/n2JeBghHQWjowUdIRh4iQAAAgAXAVABcwKjAA8AGwAAUyImJjU0NjYzMhYWFRQGBicyNjU0JiMi',
        'BhUUFsQvUC4uUC8wTzAvUDAdJycdHCcnAVAuTS4wTS0tTTAvTS1mJh0dJiYdHSYAAAEAP/+CAMUDOgADAABXIxEzxYaGfgO4AAIAP/+CAMUD',
        'OgADAAcAAFMjETMRIxEzxYaGhoYBlQGl/EgBpQAAAwAb//kB/gK1AAMABwAkAABTNTMVAzUzFSciJiY1NDY2MzIWFwcuAiMiBhUUFjMyNjcX',
        'BgbJioqKQUpwPT9wSFZ5HYALGiUeMDk6MCotEIAdewISo6P956WlWkN0Skl0Q0tJPBcfEUE1N0EnHztITQAABgAbADoCKQI+AA8AEwAXACMA',
        'JwArAABlIiYmNTQ2NjMyFhYVFAYGByc3FycnNxcXMjY1NCYjIgYVFBYXJzcXJyc3FwEiOGA6OmA4O184OF/jX3lgYHlfei4hKiohISsryXpf',
        'enpfel9pOGA7PF84OF88O2A4L196X7B7X3rVLCEgLCwgISy1el96y2B6XwAAAwAg/4UCCwL0AAMALgAyAABTNTMVExQGBiMiJic3FhYzMjY1',
        'NCYmJy4CNTQ2NjMyFhcHJiYjIgYVFBYWFxYWATUzFdeCsj5tSFN+J3EiSSUkLxY6OEJSJjloSVF1InEaRSIkKhMwLXBn/syCAketrf51Ols1',
        'Q1BGMiEfGREgHAwPNU0wOVs2QjdPIxofGBAaFgoaX/52qakAAAMAIP/0AnIClgAeACIAJgAAUxQWMzI2NxcGBiMiLgI1ND4CMzIWFwcmJiMi',
        'BgYXITUhNyE1IfBOTyk3IWQzaUs9blMwMFNuPUlnM2QgNyY0RyKQ/qABfQr+eQGlAUhacRYaYy4oMVt9S0l6WjEoLWAXFTJZuWsoawAAAgAm',
        'AAAB+wKVACQAKAAAUzQ2NjMyFhcHJiYjIgYVFB4CFRQGBgcnIRUhJzc2NjU0LgIFITUhSzJdQUVsKGUZOSAcKRUcFSQ2GRQBZP5HHCsjIhce',
        'FgFQ/pIBbgHgMVIyMjlbIBkjHhk0NjogKlA8DmeNXBoURSIeMzM/w30AAQAMAAACLwKJABYAAHM1IzUzNSM1MwMzExMzAzMVIxUzFSMV0qKi',
        'omeLjoKFjo9no6OjUngseQEa/ugBGP7meSx4UgACAFwAXQJDAkwAAwAHAABlETMRJTUhFQEFj/7IAeddAe/+Ea+MjAAAAQCOAQ8CEQGaAAMA',
        'AEEhNSECEf59AYMBD4sAAAIAYABlAj8CRAADAAcAAGUHATcDARcBAj9i/oNiYgF9Yv6Dx2IBfWL+gwF9Yv6DAAMATwAzAlACdgALABcAGwAA',
        'ZSImNTQ2MzIWFRQGAyImNTQ2MzIWFRQGFyE1IQFNLjo6Li46Oi4uOjouLjo61f3/AgEzMygnNDQnKDMBjTMnKTMzKSczso0AAAIAZQB5AjoB',
        '1gADAAcAAFM1IRUFNSEVZQHV/isB1QFPh4fWh4cAAQBuABoCMQJCAAcAAHcnJRUlNwUVrkABZf6bQAGDGmrcZdxr7FEAAAEAbgAaAjECRQAH',
        'AABlJTUlFwU1BQHu/oABgEP+mwFlGutU7G7caNwAAAMAXAAEAkMCggADAAcACwAAUzUhFQE1IRUlETMRXAHn/hkB5/7AjQFcjo7+qI2NygG0',
        '/kwAAAEANgDJAmgBmQAYAAB3Jz4CMzIeAjMyNjcXBgYjIi4CIyIGo20WMUEvITAqKBccJxJsHlFHITEpKBccJck6KT8kFBkTJyM4P04TGhIl',
        'AAIAWgBkAkUBkAADAAcAAGUjETMVITUhAkWPj/4VAetkASyOjgAAAQBnARcCNwI5AAUAAEEHJwcnNwI3TZubTegBbFWFhVXNAAIALv9CAfYB',
        '6QAaAB4AAFMzERQWMzI2NjcXIxEzESMnFw4CIyIuAjU1NxEjLpIiGRYqKBAZKZNtHjIYP0YnNkMlDZKSAen+3ikbDx0VSgFv/hdhBBwxHCA5',
        'SSkYFP5XAAUAEv/yAvgCqwADABMAHwAvADsAAFcnARcBIiYmNTQ2NjMyFhYVFAYGJzI2NTQmIyIGFRQWASImJjU0NjYzMhYWFRQGBicyNjU0',
        'JiMiBhUUFqBYAh1Y/f4uTS4uTS4vTS0uTC8YHx8YGB4eAawuTS4uTS4vTS0uTC8YHx8YGB4eDkICckP+/i1LLS9KLC1KLi1LLW8eGBgfHxgY',
        'Hv4jLEstL0ssLEwuLUssbh4YGR4eGRgeAAIAIv/HAdEDSgACAAYAAEEhEwczESMB0f5R2EqTkwHVAXW5/TYAAgAi/vsB0QJ+AAIABgAAdyED',
        'NyMRMyIBr9hJkpJw/ou5AsoAAgBkAi4BzALPAAsAFwAAUzQ2MzIWFRQGIyImNzQ2MzIWFRQGIyImZC4iIS4tIiMtySwjIi4uIiMsAn4iLy8i',
        'IS8uIiIvLyIhLy4AAAEAwgIuAW4C2gALAABTNDYzMhYVFAYjIibCLycnLy8nJy8CgycwMCcmLy8AAQCgAiQBhgL/AAMAAEEnNxcBQKBGoAIk',
        'lEeTAAEAqwIkAZEC/wADAABTJzcX8EWfRwIkSJNHAAABAH0CKAGzAvgABgAAUyc3FwcnM8RHm5tGdEACKEONjUNsAAABAIICQwGuAtkADQAA',
        'QSImJzMWFjMyNjczBgYBGEJRA2MBGBoZGgFiAlECQ1BGHiEhHkZQAAACAKICMAGOAxYADwAbAABBIiYmNTQ2NjMyFhYVFAYGJzI2NTQmIyIG',
        'FRQWARggNiAgNiAhNSAgNSEPExMPDxMUAjAeNCAhNR4eNSEgNB5REw4QEhIPDxMAAQBYAjoB2ALRABcAAEEiJyYmIyIHJzY2MzIWFxYWMzI2',
        'NxcGBgFZISkPEwocFlkWPSoUJBYLFQoPFw1YFj8COhgKByctMjYODAcJEhgtNTUAAAEAgwJDAa0CuQADAABBITUhAa3+1gEqAkN2AAABAMX/',
        'IQFr/8YACwAAVzQ2MzIWFRQGIyImxTIhIzAwIyEy',
        'jiMxMSMhMDAAAAEAo/8nAYMAAAAXAABFIiYnNxYWMzI2NTQmIyM3MwcnMhYVFAYBDR40',
        'GBwRJxIUExEXPBVSDhs6Pz7ZDwxDCAsOCgoLYUYrMCouNgACAHACLgHAAs8ACwAXAABBIiY1NDYzMhYVFAYjIiY1NDYzMhYVFAYBcCQsLCQj',
        'LS3TJCwsJCQsLAIuLSMkLS0kIy0tIyQtLSQjLQAAAQCNAigBpAL8AAYAAFMnNxcHJzPXSouMS1kwAihCkpJCZgD//wBkAi4BzALPBAYA1QAA',
        '//8AoAIkAYYC/wQGANcAAP//AKsCJAGRAv8EBgDYAAD//wB9AigBswL4BAYA2QAA//8AogIwAY4DFgQGANsAAP//AFgCOgHYAtEEBgDcAAD/',
        '/wCDAkMBrQK5BAYA3QAA//8Ao/8nAYMAAAQGAN8AAAAAAAwAlgADAAEECQAAAKwAAAADAAEECQABABAArAADAAEECQACAAgAvAADAAEECQAD',
        'ADYAxAADAAEECQAEABoA+gADAAEECQAFABoBFAADAAEECQAGABoBLgADAAEECQAOADYBSAADAAEECQAQABAArAADAAEECQARAAgAvAADAAEE',
        'CQECAAwBfgADAAEECQEGAAgAvABDAG8AcAB5AHIAaQBnAGgAdAAgADIAMAAyADMAIABUAGgAZQAgAEcAYQBiAGEAcgBpAHQAbwAgAFAAcgBv',
        'AGoAZQBjAHQAIABBAHUAdABoAG8AcgBzACAAKABoAHQAdABwAHMAOgAvAC8AZwBpAHQAaAB1AGIALgBjAG8AbQAvAG4AYQBpAHAAZQBmAG8A',
        'dQBuAGQAcgB5AC8AZwBhAGIAYQByAGkAdABvACkARwBhAGIAYQByAGkAdABvAEIAbwBsAGQAMQAuADAAMAAwADsATgBZAFAARQA7AEcAYQBi',
        'AGEAcgBpAHQAbwAtAFIAZQBnAHUAbABhAHIARwBhAGIAYQByAGkAdABvACAAQgBvAGwAZABWAGUAcgBzAGkAbwBuACAAMQAuADAAMAAwAEcA',
        'YQBiAGEAcgBpAHQAbwAtAEIAbwBsAGQAaAB0AHQAcABzADoALwAvAHMAYwByAGkAcAB0AHMALgBzAGkAbAAuAG8AcgBnAC8ATwBGAEwAVwBl',
        'AGkAZwBoAHQAAwAAAAAAAP89AFAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAH//wAPAAEAAgAOAAAAAAAAAEgAAgAJAAEAKgABACwARgABAEgA',
        'VgABAFgAZQABAGcAaQABAGsAdwABANUA1QADANcA2AADANwA3gADAAEAAgAAAAwAAAASAAEAAQDeAAEABQDVANcA2ADcAN0AAQAAAAoAJgBA',
        'AAJERkxUAA5sYXRuAA4ABAAAAAD//wACAAAAAQACa2VybgAObWFyawAUAAAAAQAAAAAAAQABAAIABlhYAAIACAACAApChgABAZQABAAAAMUB',
        'wgHCAcIBwgHCAcIBwgHCBV4CTAKqAqo4Pjg+BV4FXgVeBV4FXgMEA2o8WDxYPFg8WDxYPFgIEgP0BHY8WDxYOD44Pjg+OD44PgTQOD4FXgWU',
        'BhIGYAcKPdYHeAgSCBIIEggSCBIIaAjmCWQJ4gniCmgKrgquCq4KrgquCq4Krg4CDkwK+Ar4CzILRA4CDgIOAg4CDgILghAwDbAMzgvwDAIM',
        'TAxWDLwMzgzoDVYNsA2wDbAOTA5MDkwOTA5MDkwOTA4CDkwOTA7WDwwPVg+sD/4QMBAwEDAQMBAwEGIQrBDqESwRLBEsEXIRqBKWE/w8WBS2',
        'FXwWfheUGQYZrBsuHFgdOh3kHwIf3CDaIfAj2iPaI/AlNiVMJZ4m2CiSKUQqEitMLS4veECwQLBAsDEeMnAztjUgNUI2aDxYN2Y3ZjeUN7Y3',
        'lDe2N+g38jfoN/I4JDgkOD44yDlSOig6ZjpmOoA7RjxYPFg8hjz0PdY+ND8mP8xAlkCwQMpBVEFmQXRBhkIMQiJCMEI6AAIABwABAB4AAAAg',
        'AFYAHgBYAIQAVQCIAIoAggCRAMwAhQDOAM8AwQDRANIAwwAiAFn/8QB4/6gAef+nAHr/6QB7/9QAfP/8AH3/9gB+/+sAf//wAID/6ACB/+kA',
        'gv/oAIP//ACI/60Aif+3AIr/tACY/6YAmQALAJr/3wCb/+MAnP+vAJ4AEwCf/6IApP/yAKb//AC3//AAuP/dALn/9wC8/5oAvf+wAMD/4QDB',
        '//EAw//oAMX/6QAXAFn//AB4/+YAef/tAHr//AB7//cAfP/8AH3/9wB+//wAgf/3AIj/3ACJ/+0Aiv/tAJL/7wCY//wAmf/jAJv/9wCc//EA',
        'nv/3AJ//9QCj/+YApf/2ALf//AC8/+EAFgB4//wAef/8AID//ACB//oAiP/sAIn/8ACK//AAkv/tAJn/9ACd//MAnv/jAJ//7QCj/9kApf/6',
        'ALf//AC4//cAuf/8ALz/6AC9//wAw//2AMT//ADF//oAGQBR//cAUwAJAFQAGwBVABsAeP/8AHn/9wB6//wAfv/zAID/9wCC//cAiAAEAJL/',
        'yACZ/8MAnAAOAJ3/2wCe/8AAnwALAKP/fAClAAsApwAGAKkACwC3//cAvAALAMH/9wDD//wAIgAB/9cAWf/8AHj/8QB5//QAe//8AHz/+gB9',
        '/+sAfv/yAIH/5QCC//0Ag//+AIQAFgCI/+8Aif/8AIr//gCS/8sAl//8AJj/8gCZ/+EAnP/3AJ7/zgCf/+UAo//FAKX/2wCm//UAqf/sALf/',
        '9wC8/9IAvf/3AMH//ADE//4Axf/8AMj/+gDL//wAIABUACkAVQAvAFn/+gB2/9kAeP/hAHn/0gB6/98Ae//hAH3/6QB+/9sAf//8AID/5QCC',
        '/+MAiAAEAIn/4wCS/+wAmP/6AJr/wACb/+EAnP/6AJ3/wwCfABQApP/fAKUAEACm//UApwALAKkACwC3/9IAuP/xAL3/+gDA/+kAw//GABYA',
        'eP+wAHn/mQB7/+EAfP/8AH7/5QCA//cAgf/pAIj/ygCJ/7sAiv/KAJj/wACb/+YAnP+FAJ4ABACf/4IAowAJALj/6wC8/5kAvf+gAMD/4QDB',
        '//EAw//mACMAAf/OAC//8wBZ//wAeP/xAHn/9AB7//wAfP/6AH3/6wB+//IAgf/lAIL//QCD//4AhAAWAIj/7wCJ//wAiv/+AJL/ywCX//wA',
        'mP/yAJn/4QCc//cAnv/OAJ//5QCj/8UApf/bAKb/9QCp/+wAt//3ALz/0gC9//cAwf/8AMT//gDF//wAyP/6AMv//AANAFn//gB4/+8Aef/3',
        'AHr/9wB7//wAff/8AH7/+gCJ//wAiv/8AJ3/9wCfAAsAt//3AMH//AAfAFQAAABZ//oAeP/3AH3/9wB+/+EAf//8AID/9wCB//cAgv/zAIj/',
        '4QCJ//wAkv+bAJf/9wCZ/6cAmv/3AJv/9wCd/9oAnv+lAJ//9gCj/0oApP/8AKX/9wCp//oAt//xALj/9wC5//wAvP/hAL3//ADB//wAxP/8',
        'AMX//AATAFn//gB4//UAef/1AJL/yACY/9kAmf/OAJv/9wCc/+kAnf/3AJ7/wwCf/9cAo/93AKX/1wCp//cAt//3ALj//AC8/8YAwf/3AMT/',
        '9wAqAAH/6AAC/+gAA//oAAT/6AAF/+gABv/oAAf/6AAI/+gACf/oAFn//AB4//EAef/0AHv//AB8//oAff/rAH7/8gCB/+UAgv/9AIP//gCE',
        'ABYAiP/vAIn//ACK//4Akv/LAJf//ACY//IAmf/hAJz/9wCe/84An//lAKP/xQCl/9sApv/1AKn/7AC3//cAvP/SAL3/9wDB//wAxP/+AMX/',
        '/ADI//oAy//8ABsAWf/8AHj/8QB5//MAff/3AH7/8wB///cAgf/3AIL/9wCI/+0Aif/8AIr//ACS/+oAmv/3AJv/7wCd//UAo//8AKT/9wCm',
        '//wAt//pALj//AC5//oAvP/hAMD/9wDB//oAw//1AMT/+gDF//oAJgAn/+gAPP/AAD3/yAA+/9EAQf/VAHb/5QB4//IAef/1AHr/7AB+/9EA',
        'gP/fAIEABACC/9sAg//zAIn//ACK//wAkv+sAJf/0ACZ/68Amv+2AJv/vQCcAAsAnf/NAJ7/rACfABcAo/+qAKT/7wClABgApgAEAKcAFACp',
        'ABQAt//3ALj/8QDA/+gAwf/xAMP/7QDE/+EAxQAEABUAWf/6AHj/8wB5//oAgf/3AIL//ACJ//wAkv/dAJn/1gCb//cAnf/3AJ7/0QCf//cA',
        'o//XAKT//ACl//cApv/3AKn//AC3//cAvP/3AMP/9QDE//oAHwBUAB0AVQAhAHj/7wB5//IAev/sAHz/9QB9//wAfv/OAID/4QCC/+UAg//y',
        'AIn/9wCS/7AAl//YAJn/qQCa/9EAm//PAJ3/uwCe/5MAnwAOAKP/oQCk/98ApQALAKb/+gC3/+EAuP/zALn/9QDA/98Awf/zAMP/6ADE//AA',
        'HwBTAAQAVAAhAFUAJQBZ//wAeP/0AHn/9AB6//wAff/8AH7/5QCA/+MAgv/pAIP/+gCIAAkAkv+7AJf/7ACZ/8EAmv/hAJv/3ACd/8gAnv+1',
        'AJ8ACQCj/7AApP/3AKUAFACpAAkAt//1ALj//ADA//AAwf/1AMP/6gDE/+sAHwBUABcAVQAXAFn//AB4/94Aef/cAHr/4wB7//MAff/jAH7/',
        '3AB//+wAgP/hAIL/4wCD//wAif/oAJL/7ACY//MAmf/3AJr/vQCb/7kAnP/sAJ3/6ACeAAYApP/qALf/3AC4/9wAuf/3ALz/9wC9/+wAwP/Q',
        'AMH/4QDD/9YAIQBUABsAVQAbAHj/5gB5/9wAev/cAHv/9wB8//AAff/pAH7/1wCA/9wAgv/fAIP/8ACJ/+wAkv+cAJf/zgCY//oAmf+TAJr/',
        'xACb/7AAnf+zAJ7/iQCfAA4Ao/+IAKT/4QClAAsApwALALf/3wC4/98Avf/pAMD/ywDB/9sAw//NAMT/0QARAFQABABVAAQAWf/+AHj/5gB5',
        '/+sAkv/3AJkACwCa/88Am//XAJ3/6QCeAAYApP/3ALf/9wC4//cAvf/8AMD/9wDD/+kAEgBZ//oAeP/1AHn/9QB7/+UAff/8AIH/7wCI/8MA',
        'if/3AIr/9QCS//cAmP/BAJz/4wCf/7oAt//8ALj/+gC8/7MAvf/yAMD//AAOAHj//gB7//wAgf/rAIj/0QCJ//wAkv/8AJj/yACc//YAnv/2',
        'AJ//wwCj/+wAt//8ALz/3wC9//cABABUAA4AeP/8ALj/+gC8//cADwBZ//4AeP/3AHn//ACI//cAkv/zAJj/8wCZ//wAnP/yAJ7/3gCf/+wA',
        'o//OAKX//AC4//wAvP/fAL3//AAbAFMAIQBUAC8AVQArAHkACQB6AAYAewAGAH7/9wCIABcAiQAQAIoAEACS/9cAmAAEAJn/3wCa//cAnAAJ',
        'AJ7/6QCfABQAo//eAKQACwClAAoApwAYAKkACQC3//cAvAAGAMAABgDEAAQAxQAUAAQAeP/2AJL//AC3//wAvP/gABIALwAnADUAHQA2ACkA',
        'NwAXADgAGwA5ABsAOgAEAFkADgCfADEApQArAKcALwCpADYArQAWAK8AFgC0ABEAtQARALwAGQDFABEAAgAvABgANgAEABkANQAdADYAIQA3',
        'ABcAOAAOADkADgA6AAQAQwAOAE8ADgBQABcAVgAXAFgADgBZAA4AZgAOAHgACQCYAAkAnwAaAKUALwCnABYAqQAvAKwADQCtABEArgANAK8A',
        'EQC8ABoAxQANAAQAeP/2AJL//AC3//wAvP/+AAYAVAAXAFUACwB4//YAkv/8ALf//AC8//4AGwB4//YAef/+AHr/8gB9//wAfv/cAH//7ACA',
        '//IAgf/zAIL/7gCI/9cAif/sAIr//ACS/+gAmP/EAJr/2ACb/88AnP/tAJ3/7ACf/+YApP/8AKb//AC3/+sAuP/3ALn/8wC8/8EAwP/3AMH/',
        '8wAWAHj/9QB5//UAe//zAH7//ACB//cAiP/6AIn/+gCK//wAkv/8AJj/5QCa//cAm//zAJz//ACf//cApAALALf//AC4//cAvP/lAL3/7QDA',
        '//cAwf/8AMP/8wAUAFn//gB4//QAef/wAHv/8gB9//wAgf/oAIQASQCI/8MAif/3AIr/9QCS//cAmP/XAJz/6ACf/8cAt//8ALj/+gC8/7MA',
        'vf/2AMD//ADF//4AEgBZ//4AeP/0AHn/9ACB/9sAiP/OAIn/6ACK/+0Akv/6AJj/yACc/+wAnv/tAJ//ywCj/+wApAAEAKX/6AC3//wAvP+5',
        'AL3/7AAiAFn/+AB4/+kAef/hAHv/2AB8//cAff/zAH///ACB/9gAg//8AIQAIwCI/7wAif/vAIr/7wCS/+wAmP+2AJn/8ACc/9sAnv/jAJ//',
        'vQCj/+EApP/3AKX/4QCp//oAt//8ALj//AC8/7oAvf/oAMD//gDB//wAw//8AMT/9QDF//wAyP/8AMv/9wANAFYACwB4//oAef/8AIH/1wCI',
        '//MAkv/zAJj/xQCZ//cAnP/8AJ7//ACf/8sAvP/FAL3//AASAHz/8wB9//cAfv/pAIH/8wCI/+kAkv+7AJj/5QCZ/8kAmv/vAJv/9wCd/+kA',
        'nv/HAJ//7ACj/7cApf/tAKn/7AC3/+kAvP/NABUAeP/uAHn//AB8//AAff/8AIj/6ACJ//wAkv/wAJj/xwCZ//wAmv/3AJz/5QCe/+wAn//f',
        'AKP/6wCl/+gAt//3ALn//AC8/80Avf/3AMD//ADE//cAFABZ//4AeP/iAHn/3ACS//wAl//3AJj/3ACZ//cAmv/1AJv/9wCc/9wAn//bAKT/',
        '8wCl//cAt//3ALj/9QC5//wAvP/RAL3/8ADA//YAw//3AAwAeP/8AHn//AB+//cAiP/fAJj/9wCa//cAnP/8AJ4ACQCf//AAt//8ALz/4QDA',
        '//wADAB4//oAef/8AIH/1wCI//MAkv/zAJj/xQCZ//cAnP/8AJ7//ACf/8sAvP/FAL3//AASAHz/7AB9//MAfv/3AIH/5QCI//YAkv/FAJj/',
        '0gCZ/84Amv/vAJv/7QCd//cAnv+zAJ//9wCj/68Apf/sALf/8gC8/+0AwAAGAA8AfP/sAH3/9QB+//IAgf/oAIj/3wCS/7sAmP/HAJn/0gCa',
        '//wAnf/sAJ7/xwCj/8EApf/3ALf/9wC8/9cAEAB4//kAfv/jAIj/4QCS/+gAmP++AJr/1ACb/9sAnP/8AJ3//ACeAAsAn//pAKT/8wC3//MA',
        'vP/SAMD/9wDD//wAEQB8//UAfv/fAIH/5QCI/+MAkv+0AJf//ACY/8EAmf/IAJr/6ACb//MAnf/wAJ7/sACf/+wAo/+qAKX/7wC3//MAvP/Z',
        'AA0AeP/+AH7/8wCB//MAiP/sAJL//ACY/7QAmv/fAJv/4wCc//MAn//vALf/9wC4//wAvP/IADsAAf/UAAL/1AAD/9QABP/UAAX/1AAG/9QA',
        'B//UAAj/1AAJ/9QAHP/qADD//AAx//wAMv/8ADP//AA0//wANf/5ADf/7AA4/+kAOf/pADr//AA7//EAPP/xAD3/8QA+//EAP//xAED/8QBB',
        '//EAQv/xAET//ABF//wARv/8AEf//ABI//wASf/8AEr//ABL//wATP/8AE7//ABd//wAXv/8AF///ABg//wAYf/8AGL//ABj//wAZP/8AGf/',
        '/AB+//cAkf/iAJL/2QCV/+IAmf/SAJ7/zACj/9AAqv/ZAKv/2QC6//cAu//3ALz/9wBZAAH/pwAC/6cAA/+nAAT/pwAF/6cABv+nAAf/pwAI',
        '/6cACf+nAAv/9AAM//QAFf/0ABz/1wAi//QAI//0ACT/9AAl//QAJv/0ACf/9AAo//QAKf/0ACz/9AAu//IAMP/6ADH/+gAy//oAM//6ADT/',
        '+gA1/+0ANv/0ADf/3AA4/9wAOf/cADr/8QA7/+QAPP/kAD3/5AA+/+QAP//kAED/5ABB/+QAQv/kAET/4QBF/+EARv/hAEf/4QBI/+EASf/h',
        'AEr/4QBL/+EATP/hAE7/4QBd/+EAXv/hAF//4QBg/+EAYf/hAGL/4QBj/+EAZP/hAGf/4QBp/+gAeP/6AHn//AB+//UAkf/dAJL/2QCV/90A',
        'mP/3AJn/1QCa/+8Am//vAJ3/8wCe/8QAo//MAKX/9wCq/9UAq//VALD/5gCy/+YAtv/0ALf/8wC5//wAuv/8ALv//AC8//wAwP/8AML/8gDE',
        '//cALgAB/+kAAv/pAAP/6QAE/+kABf/pAAb/6QAH/+kACP/pAAn/6QAv/+wANf/oADb/9wA3/+MAOP/cADn/3AA7//YAPP/2AD3/9gA+//YA',
        'P//2AED/9gBB//YAQv/2AHz/9wB9//MAgf/wAIj/7ACK//oAkf/lAJL/7ACV/+UAmP/lAJn/9wCc/+0Anv/tAJ//3wCgAAkAoQAJAKIACQCj',
        '/8UApf/hAKn/+gC0//oAtf/6ALz/1wDHAAkAMQAB//cAAv/3AAP/9wAE//cABf/3AAb/9wAH//cACP/3AAn/9wAL//wADP/8ABX//AAc//wA',
        'Iv/8ACP//AAk//wAJf/8ACb//AAn//wAKP/8ACn//AAs//wALv/8AC//8gA1/+wANv/3ADj/6AA5/+gAfv/qAID/9gCI//IAif/1AJj/9QCa',
        '//UAm//3AJz//ACf/+wAsP/sALL/7AC0//YAtf/2ALb//AC6//cAu//3ALz/4QDA//cAwv/8AMP/8wDG//MAQAAB/+8AAv/vAAP/7wAE/+8A',
        'Bf/vAAb/7wAH/+8ACP/vAAn/7wAv//UANf/jADb/8gA3/+gAOP/jADn/4wA7//cAPP/3AD3/9wA+//cAP//3AED/9wBB//cAQv/3AET//ABF',
        '//wARv/8AEf//ABI//wASf/8AEr//ABL//wATP/8AE7//ABd//wAXv/8AF///ABg//wAYf/8AGL//ABj//wAZP/8AGf//AB4//oAe//6AHz/',
        '+gCBAAAAiP/yAIn/9QCK//oAkf/yAJL/9ACV//IAmP/zAJz//ACe/+kAn//tAKP/3wCl//UAt//8ALr/8wC7//MAvP/cAMD/9wDE//cARQAB',
        '/+0AAv/tAAP/7QAE/+0ABf/tAAb/7QAH/+0ACP/tAAn/7QAu//cAL/+6ADX/0QA2/+oAN//pADj/1wA5/9cAO//3ADz/9wA9//cAPv/3AD//',
        '9wBA//cAQf/3AEL/9wBa//wAW//8AFz//ABl//wAaP/8AGn//ABx//wAcv/6AHP/9wB0//oAdf/6AHb/+gB4/9gAef/mAHv/3AB8/+UAff/z',
        'AH//8gCB//IAg//1AIj/5gCJ//UAiv/mAJH/3wCS//YAlf/fAJj/xACZ//IAnP/BAJ7/7QCf/74Ao//PAKX/8gCs/98Arf/1AK7/3wCv//UA',
        'tP+9ALX/vQC4//UAuv/WALv/1gC8/6oAvf/sAML/9wBcAAH/6AAC/+gAA//oAAT/6AAF/+gABv/oAAf/6AAI/+gACf/oAAv//AAM//wAFf/8',
        'ACL//AAj//wAJP/8ACX//AAm//wAJ//8ACj//AAp//wALP/8AC7/9wAw//cAMf/3ADL/9wAz//cANP/3ADX/9wA2//cAN//sADv//AA8//wA',
        'Pf/8AD7//AA///wAQP/8AEH//ABC//wARP/+AEX//gBG//4AR//+AEj//gBJ//4ASv/+AEv//gBM//4ATv/+AFr//gBb//4AXP/+AF3//gBe',
        '//4AX//+AGD//gBh//4AYv/+AGP//gBk//4AZf/+AGf//gBo//4Acf/qAHL/9gBz/+gAdP/rAHX/6wB2/+sAeP/3AHn/+gB7//oAfP/8AH7/',
        '/ACR/+gAkv/sAJX/6ACY//UAmf/8AJ7/6ACf//cAo//mAKX/+gCq//oAq//6ALb//AC4//cAuv/3ALv/9wC8/+0Awv/3AMT/+gDI//cAKQAB',
        '/+wAAv/sAAP/7AAE/+wABf/sAAb/7AAH/+wACP/sAAn/7AAw//wAMf/8ADL//AAz//wANP/8ADb//AA3//IAOP/8ADn//ABN//wAa//8AHH/',
        '+gBy//YAc//tAHT/8AB1//AAdv/wAJH/9QCS//AAlf/1AJn//ACe/+gAn//6AKP/3gCl//UApv/8AKn/+gCw//wAsf/8ALL//ACz//wAyP/8',
        'AGAAAf+vAAL/rwAD/68ABP+vAAX/rwAG/68AB/+vAAj/rwAJ/68AC//tAAz/7QAV/+0AHP+vACL/7QAj/+0AJP/tACX/7QAm/+0AJ//tACj/',
        '7QAp/+0ALP/tAC8ADQA2AAQAO//sADz/7AA9/+wAPv/sAD//7ABA/+wAQf/sAEL/7ABE/+MARf/jAEb/4wBH/+MASP/jAEn/4wBK/+MAS//j',
        'AEz/4wBO/+MAWv/8AFv//ABc//wAXf/jAF7/4wBf/+MAYP/jAGH/4wBi/+MAY//jAGT/4wBl//wAZ//jAGj//ABp/+UAeP/8AHr/9QB7AAkA',
        'fv/RAID/4wCC//UAg//6AJH/ogCS/6cAlf+iAJf/9QCZ/7QAmv/XAJv/8gCd/9sAnv+FAKD/8wCh//MAov/zAKP/cACk//cAqv+cAKv/nACs',
        'AAkArQAUAK4ACQCvABQAsP/NALL/zQC2/+0At//jAMD/6ADE//IAxv/hAMf/8wDJ//cAyv/8AMz/7ADO//cASgAB/+gAAv/oAAP/6AAE/+gA',
        'Bf/oAAb/6AAH/+gACP/oAAn/6AAL//0ADP/9ABX//QAi//0AI//9ACT//QAl//0AJv/9ACf//QAo//0AKf/9ACz//QAv/9sAMP/8ADH//AAy',
        '//wAM//8ADT//AA1/+UANv/jADf/4wA4/98AOf/fADv/9wA8//cAPf/3AD7/9wA///cAQP/3AEH/9wBC//cAdP/6AHX/+gB2//oAeP/lAHv/',
        '9QB8//YAff/wAH7/9wCA//wAgf/2AIP/+gCI/+YAif/6AIr/9QCR/+wAkv/pAJX/7ACY//UAm//1AJz/9wCe/+wAn//hAKP/4wCl/+gArP/2',
        'AK7/9gCw//wAsf/3ALL//ACz//cAtP/yALX/8gC2//0AvP/SADgAAf/oAAL/6AAD/+gABP/oAAX/6AAG/+gAB//oAAj/6AAJ/+gAL//bADD/',
        '9wAx//cAMv/3ADP/9wA0//cANf/tADb/6QA3/+MAOP/lADn/5QA7/+wAPP/sAD3/7AA+/+wAP//sAED/7ABB/+wAQv/sAHH/9wB7//oAfP/y',
        'AH3/6AB///UAgP/8AIH/3wCC/+4AiP/sAJH/zwCS/8wAlf/PAJj/3wCZ//IAnP/pAJ7/zQCf/9sAo//mAKX/2wCp//UAqv/yAKv/8gC0//cA',
        'tf/3ALf/6AC8/9cAwP/3ANL/+gAqAAoAlQALABoADAAaAA0AlQAPAJUAEACVABEAlQASAJUAEwCVABQAlQAVABoAFgCVABcAlQAYAJUAGQCV',
        'ABoAlQAbAJUAHQCVAB4AlQAgAJUAIQCVACIAGgAjABoAJAAaACUAGgAmABoAJwAaACgAGgApABoAKgCVACsAlQAsABoALQCVAFoAIwBbACMA',
        'XAAjAGUAIwBoACMAqACVALYAGgC+AJUAvwCVAEcAAf/RAAL/0QAD/9EABP/RAAX/0QAG/9EAB//RAAj/0QAJ/9EACv/+AA3//gAP//4AEP/+',
        'ABH//gAS//4AE//+ABT//gAW//4AF//+ABj//gAZ//4AGv/+ABv//gAc/7sAHf/+AB7//gAg//4AIf/+ACr//gAr//4ALf/+ADD//gAx//4A',
        'Mv/+ADP//gA0//4AOAAEADkABAA7/+8APP/vAD3/7wA+/+8AP//vAED/7wBB/+8AQv/vAET/8wBF//MARv/zAEf/8wBI//MASf/zAEr/8wBL',
        '//MATP/zAE0ADgBO//MAXf/zAF7/8wBf//MAYP/zAGH/8wBi//MAY//zAGT/8wBn//MAawAOAHIADgCo//4Avv/+AL///gA2AAH/wQAC/8EA',
        'A//BAAT/wQAF/8EABv/BAAf/wQAI/8EACf/BAAv//AAM//wAFf/8ABz/ogAi//wAI//8ACT//AAl//wAJv/8ACf//AAo//wAKf/8ACz//AAu',
        '//wAO//vADz/7wA9/+8APv/vAD//7wBA/+8AQf/vAEL/7wBE/+8ARf/vAEb/7wBH/+8ASP/vAEn/7wBK/+8AS//vAEz/7wBO/+8AXf/vAF7/',
        '7wBf/+8AYP/vAGH/7wBi/+8AY//vAGT/7wBn/+8AfP/1AH7/+gC2//wAwv/8AD8AAf+3AAL/twAD/7cABP+3AAX/twAG/7cAB/+3AAj/twAJ',
        '/7cAC//6AAz/+gAV//oAHP+aACL/+gAj//oAJP/6ACX/+gAm//oAJ//6ACj/+gAp//oALP/6AC7//AA3//oAO//vADz/7wA9/+8APv/vAD//',
        '7wBA/+8AQf/vAEL/7wBE/+MARf/jAEb/4wBH/+MASP/jAEn/4wBK/+MAS//jAEz/4wBO/+MAWv/8AFv//ABc//wAXf/jAF7/4wBf/+MAYP/j',
        'AGH/4wBi/+MAY//jAGT/4wBl//wAZ//jAGj//ABp//wAev/6AHz/9QB+//IAgP/6ALb/+gDC//wARQAO/+YAHP/6AC7/9wAv/6IAMP/tADH/',
        '7QAy/+0AM//tADT/7QA1/6cANv+5ADf/8wA4/50AOf+dADv/9wA8//cAPf/3AD7/9wA///cAQP/3AEH/9wBC//cARP/zAEX/8wBG//MAR//z',
        'AEj/8wBJ//MASv/zAEv/8wBM//MATf/tAE7/8wBZ//cAXf/zAF7/8wBf//MAYP/zAGH/8wBi//MAY//zAGT/8wBn//MAaf/3AGr/9wBr/+0A',
        'bP/zAG3/8wBu//MAb//zAHD/8wBx/7kAcv/DAHP/7wB0/8MAdf/DAHb/wwB4/7cAef/dAHr/8wB7/+YAff/3AH7/7wB///MAgP/zAIH/5gCC',
        '//cApf/3AML/9wB6AAr/9wAL/8gADP/IAA3/9wAO/+YAD//3ABD/9wAR//cAEv/3ABP/9wAU//cAFf/IABb/9wAX//cAGP/3ABn/9wAa//cA',
        'G//3ABz/9QAd//cAHv/3ACD/9wAh//cAIv/IACP/yAAk/8gAJf/IACb/yAAn/8gAKP/IACn/yAAq//cAK//3ACz/yAAt//cALv/tAC//qgAw',
        '/90AMf/dADL/3QAz/90ANP/dADX/rAA2/7YAN//3ADj/kwA5/5MAO//tADz/7QA9/+0APv/tAD//7QBA/+0AQf/tAEL/7QBD//wARP/pAEX/',
        '6QBG/+kAR//pAEj/6QBJ/+kASv/pAEv/6QBM/+kATf/XAE7/6QBP//wAUP/8AFH//ABS//wAVv/8AFj//ABZ//UAWv/8AFv//ABc//wAXf/p',
        'AF7/6QBf/+kAYP/pAGH/6QBi/+kAY//pAGT/6QBl//wAZv/8AGf/6QBo//wAaf/yAGr//ABr/9cAbP/yAG3/8gBu//IAb//yAHD/8gBx/7kA',
        'cv/HAHP/9wB0/88Adf/PAHb/zwB4/9AAef/dAHr/7AB7/6YAfP/3AH3//AB+/8UAf//lAID/5QCB/84Agv/yAIP/8ACf/8cApP/6AKj/9wC2',
        '/8gAvv/3AL//9wDC/+0ABQB7//wAff/8AIH/8wCf//UApv/6AFEAC//mAAz/5gAO/+8AFf/mABz/+gAi/+YAI//mACT/5gAl/+YAJv/mACf/',
        '5gAo/+YAKf/mACz/5gAu//cAL//VADD/7QAx/+0AMv/tADP/7QA0/+0ANf/QADb/4gA3//MAOP+7ADn/uwA7//wAPP/8AD3//AA+//wAP//8',
        'AED//ABB//wAQv/8AET/8wBF//MARv/zAEf/8wBI//MASf/zAEr/8wBL//MATP/zAE3/7QBO//MAWf/6AF3/8wBe//MAX//zAGD/8wBh//MA',
        'Yv/zAGP/8wBk//MAZ//zAGn//ABq//wAa//tAGz/8wBt//MAbv/zAG//8wBw//MAcf/mAHL/4gBz/+8AdP/dAHX/3QB2/90AeP/VAHn/4gB6',
        '//MAe//mAH7/8wB///MAgP/zAIH/1QCC//oAg//3ALb/5gDC//cABQBZ//wAdP/8AHX//AB2//wAfv/3ABQAC//8AAz//AAV//wAHP/1ACL/',
        '/AAj//wAJP/8ACX//AAm//wAJ//8ACj//AAp//wALP/8AC//0AA1/9sANv/sADj/zgA5/84AOv/3ALb//ABOAAH/wwAC/8MAA//DAAT/wwAF',
        '/8MABv/DAAf/wwAI/8MACf/DAAv/8wAM//MAFf/zABz/0wAi//MAI//zACT/8wAl//MAJv/zACf/8wAo//MAKf/zACz/8wAvAAMAMP/3ADH/',
        '9wAy//cAM//3ADT/9wA1//MANv/8ADf/4wA4/+wAOf/sADr/9wA7//MAPP/zAD3/8wA+//MAP//zAED/8wBB//MAQv/zAET/5gBF/+YARv/m',
        'AEf/5gBI/+YASf/mAEr/5gBL/+YATP/mAE7/5gBa//wAW//8AFz//ABd/+YAXv/mAF//5gBg/+YAYf/mAGL/5gBj/+YAZP/mAGX//ABn/+YA',
        'aP/8AGn/9QBq//wAbP/8AG3//ABu//wAb//8AHD//ABxAAsAff/8AH7/6QCe/9UAtv/zAG4AAf/zAAL/8wAD//MABP/zAAX/8wAG//MAB//z',
        'AAj/8wAJ//MACv/vAAv/2AAM/9gADf/vAA7/8wAP/+8AEP/vABH/7wAS/+8AE//vABT/7wAV/9gAFv/vABf/7wAY/+8AGf/vABr/7wAb/+8A',
        'HP/YAB3/7wAe/+8AIP/vACH/7wAi/9gAI//YACT/2AAl/9gAJv/YACf/2AAo/9gAKf/YACr/7wAr/+8ALP/YAC3/7wAu/+MAL/+6ADD/3AAx',
        '/9wAMv/cADP/3AA0/9wANf+xADb/ygA3//MAOP+qADn/qgA7/+oAPP/qAD3/6gA+/+oAP//qAED/6gBB/+oAQv/qAET/6ABF/+gARv/oAEf/',
        '6ABI/+gASf/oAEr/6ABL/+gATP/oAE3/3gBO/+gAVgArAFn/6QBd/+gAXv/oAF//6ABg/+gAYf/oAGL/6ABj/+gAZP/oAGf/6ABp/+UAav/z',
        'AGv/3gBs/+wAbf/sAG7/7ABv/+wAcP/sAHH/4wBy/+kAd//8AHj/9QB5/90Aev/sAHv/4QCA/+gAgv/mAJ4AHwCf/8IAqP/vALb/2AC+/+8A',
        'v//vAML/4wAsAAH/3wAC/98AA//fAAT/3wAF/98ABv/fAAf/3wAI/98ACf/fAB7/7AAu//oAL/+2ADX/0QA2/+gAN/+9ADj/xAA5/8QAOv/P',
        'ADv//AA8//wAPf/8AD7//AA///wAQP/8AEH//ABC//wATf/8AFn//ABp//wAa//8AHH/7wBy//wAc//UAHT/8wB1//MAdv/zAHf/3wB5/+8A',
        'e//KAHz/2wB9/+EAgf/EAJ7/1QDC//oAMwAB/+MAAv/jAAP/4wAE/+MABf/jAAb/4wAH/+MACP/jAAn/4wAu/+8AL/+9ADD/9wAx//cAMv/3',
        'ADP/9wA0//cANf/HADb/3AA3/7kAOP+0ADn/tAA6/9cAO//6ADz/+gA9//oAPv/6AD//+gBA//oAQf/6AEL/+gBN//wAaf/8AGv//ABs//wA',
        'bf/8AG7//ABv//wAcP/8AHH/7QBz/98AdP/vAHX/7wB2/+8Ad//jAHj/9wB5//cAfP/vAH3/7wCB/70Anv/1AML/7wBOAAH/rwAC/68AA/+v',
        'AAT/rwAF/68ABv+vAAf/rwAI/68ACf+vAAv/9wAM//cADv/3ABX/9wAc/2kAIv/3ACP/9wAk//cAJf/3ACb/9wAn//cAKP/3ACn/9wAs//cA',
        'Lv/3AC8ABwA3/+wAO//oADz/6AA9/+gAPv/oAD//6ABA/+gAQf/oAEL/6ABE/9sARf/bAEb/2wBH/9sASP/bAEn/2wBK/9sAS//bAEz/2wBN',
        'AAAATv/bAFr/9wBb//cAXP/3AF3/2wBe/9sAX//bAGD/2wBh/9sAYv/bAGP/2wBk/9sAZf/3AGf/2wBo//cAaf/hAGr/8wBrAAAAbP/3AG3/',
        '9wBu//cAb//3AHD/9wB3//cAev/tAHz//AB9//wAfv/SAID/9wCC//MAg//vAJ7/vAC2//cAwv/3AHgAAf/HAAL/xwAD/8cABP/HAAX/xwAG',
        '/8cAB//HAAj/xwAJ/8cACv/qAAv/5QAM/+UADf/qAA7/7AAP/+oAEP/qABH/6gAS/+oAE//qABT/6gAV/+UAFv/qABf/6gAY/+oAGf/qABr/',
        '6gAb/+oAHP/BAB3/6gAe/+oAIP/qACH/6gAi/+UAI//lACT/5QAl/+UAJv/lACf/5QAo/+UAKf/lACr/6gAr/+oALP/lAC3/6gAu//AAL//R',
        'ADD/8gAx//IAMv/yADP/8gA0//IANf/mADb/4AA3/98AOP/VADn/1QA6/+IAO//vADz/7wA9/+8APv/vAD//7wBA/+8AQf/vAEL/7wBE/+EA',
        'Rf/hAEb/4QBH/+EASP/hAEn/4QBK/+EAS//hAEz/4QBN//IATv/hAFD/9wBR//cAUv/3AFb/9wBZ//oAWv/1AFv/9QBc//UAXf/hAF7/4QBf',
        '/+EAYP/hAGH/4QBi/+EAY//hAGT/4QBl//UAZ//hAGj/9QBp/94Aav/hAGv/8gBs//UAbf/1AG7/9QBv//UAcP/1AHH/9wBz//cAdP/oAHX/',
        '6AB2/+gAev/1AHz/9QB9//UAfv/XAIH/6ACe/9sAn//1AKj/6gC2/+UAvv/qAL//6gDC//AAkgAB/6IAAv+iAAP/ogAE/6IABf+iAAb/ogAH',
        '/6IACP+iAAn/ogAK//cAC//cAAz/3AAN//cADv/3AA//9wAQ//cAEf/3ABL/9wAT//cAFP/3ABX/3AAW//cAF//3ABj/9wAZ//cAGv/3ABv/',
        '9wAc/5EAHf/3AB7/9wAg//cAIf/3ACL/3AAj/9wAJP/cACX/3AAm/9wAJ//cACj/3AAp/9wAKv/3ACv/9wAs/9wALf/3AC8AFwAw//cAMf/3',
        'ADL/9wAz//cANP/3ADUADgA2AAQAOAALADkACwA7/7cAPP+3AD3/twA+/7cAP/+3AED/twBB/7cAQv+3AET/swBF/7MARv+zAEf/swBI/7MA',
        'Sf+zAEr/swBL/7MATP+zAE3/4QBO/7MAUf/vAFQAMQBVADUAWv/cAFv/3ABc/9wAXf+zAF7/swBf/7MAYP+zAGH/swBi/7MAY/+zAGT/swBl',
        '/9wAZ/+zAGj/3ABp/8EAav/lAGv/4QBs/98Abf/fAG7/3wBv/98AcP/fAHH/7wBy//cAc//cAHT/7QB1/+0Adv/tAHf/7wB6/+gAe//3AHz/',
        '6QB9//IAfv+3AH//8wCA/9gAgQALAIL/3wCD/+YAkf/NAJL/xwCT/+wAlP/sAJX/zQCX/+wAmf+zAJr/2wCb/9MAnf/mAJ7/nQCfABQAo/+u',
        'AKT/9QClAA4Apv/1AKcADgCo//cAqQAOAKr/uQCr/7kArQAOAK8ADgCw/9MAsv/TALQADgC1AA4Atv/cALf/8gC+//cAv//3AGkAAQAOAAIA',
        'DgADAA4ABAAOAAUADgAGAA4ABwAOAAgADgAJAA4AC//FAAz/xQAV/8UAHP/1ACL/xQAj/8UAJP/FACX/xQAm/8UAJ//FACj/xQAp/8UALP/F',
        'AC7/9AAv/6oAMP/XADH/1wAy/9cAM//XADT/1wA1/5kANv+7ADj/nQA5/50AO//yADz/8gA9//IAPv/yAD//8gBA//IAQf/yAEL/8gBE//kA',
        'Rf/5AEb/+QBH//kASP/5AEn/+QBK//kAS//5AEz/+QBN/9UATv/5AFYAJQBZ//wAXf/5AF7/+QBf//kAYP/5AGH/+QBi//kAY//5AGT/+QBn',
        '//kAa//VAGz/8gBt//IAbv/yAG//8gBw//IAcf++AHL/zQB0//cAdf/3AHb/9wB4/6cAef/IAHr/6AB7/8gAff/2AH7/2QB//+8AgP/VAIH/',
        '2wCC/+kAmP/VAJz/wgCd//UAngAUAJ//ogCjAAsApP/1AKUADgCnAAsAqQAOAKz/vACt/80Arv+8AK//zQCw/9MAsv/TALT/wgC1/8IAtv/F',
        'ALf/9QDC//QAVAAL/8UADP/FAA7/5gAV/8UAHP/lACL/xQAj/8UAJP/FACX/xQAm/8UAJ//FACj/xQAp/8UALP/FAC7/2QAv/6oAMP/XADH/',
        '1wAy/9cAM//XADT/1wA1/6EANv+wADj/iAA5/4gAO//oADz/6AA9/+gAPv/oAD//6ABA/+gAQf/oAEL/6ABE/+EARf/hAEb/4QBH/+EASP/h',
        'AEn/4QBK/+EAS//hAEz/4QBN/9gATv/hAFYADgBZ//oAXf/hAF7/4QBf/+EAYP/hAGH/4QBi/+EAY//hAGT/4QBn/+EAaf/rAGv/2ABs/+8A',
        'bf/vAG7/7wBv/+8AcP/vAHH/rwBy/8EAc//6AHT/2wB1/9sAdv/bAHj/0AB5/+8Aev/FAHv/wQB9/+0Afv+ZAH//0gCA/94Agf/6AIL/4wCY',
        '/+EAnP/bAJ//gwC2/8UAwv/ZAMP/2wBRAAv/2wAM/9sAFf/bABz/5gAi/9sAI//bACT/2wAl/9sAJv/bACf/2wAo/9sAKf/bACz/2wAu//AA',
        'LwAYADD/9wAx//cAMv/3ADP/9wA0//cANQALADYAFAA4AAsAOQALADv/9wA8//cAPf/3AD7/9wA///cAQP/3AEH/9wBC//cARP/hAEX/4QBG',
        '/+EAR//hAEj/4QBJ/+EASv/hAEv/4QBM/+EATf/sAE7/4QBUACcAVQArAFYAKwBZ//4AXf/hAF7/4QBf/+EAYP/hAGH/4QBi/+EAY//hAGT/',
        '4QBn/+EAaf/iAGr//ABr/+wAbP/2AG3/9gBu//YAb//2AHD/9gBx/+wAcv/3AHf//AB6/+EAe//1AHz/+gB9//UAfv/UAID/6QCC/+gAg//6',
        'AJH/7ACV/+wAnwAOALb/2wC3//UAwv/wAFoAAf/yAAL/8gAD//IABP/yAAX/8gAG//IAB//yAAj/8gAJ//IACv/8AA3//AAP//wAEP/8ABH/',
        '/AAS//wAE//8ABT//AAW//wAF//8ABj//AAZ//wAGv/8ABv//AAc//cAHf/8AB7//AAg//wAIf/8ACr//AAr//wALf/8AC7//AAv/+8AMP/8',
        'ADH//AAy//wAM//8ADT//AA1/98ANv/3ADf/6gA4/+EAOf/hADr/9wA7//wAPP/8AD3//AA+//wAP//8AED//ABB//wAQv/8AET/9wBF//cA',
        'Rv/3AEf/9wBI//cASf/3AEr/9wBL//cATP/3AE3/9wBO//cAXf/3AF7/9wBf//cAYP/3AGH/9wBi//cAY//3AGT/9wBn//cAaf/3AGv/9wBs',
        '//wAbf/8AG7//ABv//wAcP/8AHP/8wB3//wAfP/zAH7/9wCB/+8Anv/sAJ//7ACo//wAvv/8AL///ADC//wACAAvABQAOAALADkACwBUACsA',
        'VQA7AFYANgCeAAYAnwAOAEkAAf/8AAL//AAD//wABP/8AAX//AAG//wAB//8AAj//AAJ//wAC//6AAz/+gAV//oAHP/1ACL/+gAj//oAJP/6',
        'ACX/+gAm//oAJ//6ACj/+gAp//oALP/6AC8ABAAw//cAMf/3ADL/9wAz//cANP/3ADX/+gA7//cAPP/3AD3/9wA+//cAP//3AED/9wBB//cA',
        'Qv/3AET/9wBF//cARv/3AEf/9wBI//cASf/3AEr/9wBL//cATP/3AE3/9gBO//cAWv/6AFv/+gBc//oAXf/3AF7/9wBf//cAYP/3AGH/9wBi',
        '//cAY//3AGT/9wBl//oAZ//3AGj/+gBp//AAa//2AGz//ABt//wAbv/8AG///ABw//wAcf/1AHz/9QB+//wAtv/6AD8AC//sAAz/7AAV/+wA',
        'HP/6ACL/7AAj/+wAJP/sACX/7AAm/+wAJ//sACj/7AAp/+wALP/sAC8AFAAw//wAMf/8ADL//AAz//wANP/8ADYACQA7//wAPP/8AD3//AA+',
        '//wAP//8AED//ABB//wAQv/8AET/+gBF//oARv/6AEf/+gBI//oASf/6AEr/+gBL//oATP/6AE7/+gBUAC8AVQAxAFYAKwBd//oAXv/6AF//',
        '+gBg//oAYf/6AGL/+gBj//oAZP/6AGf/+gBs//wAbf/8AG7//ABv//wAcP/8AHr/+gB7//UAfP/6AH7/7wCA//UAngAOAJ8AFAC2/+wACwBZ',
        '//wAa//cAHj/3QB5/8wAev/vAHv/twB+/9IAf//6AID/6QCB/+oAn/+zAAgAVAARAFUAFgB8//UAfv/oAID//ACC//oAnv/mAJ8ACwAMAFQA',
        'DQBVAAkAeP/3AHn/9wB6/+EAfP/2AH7/0gB///wAgP/cAIL/8wCe/80AnwAGAAIAfv/zAIL/9wAMAHj/8wB5/+YAe//yAHz/1wB9/+8Af//3',
        'AID//ACB/7YAgv/8AIP/9wCe/9UAn//hAAYAUwANAFQADQBVAA0AfP/6AH7/6ACe/+EAIgAB/84AWf/8AHj/8QB5//QAe//8AHz/+gB9/+sA',
        'fv/yAIH/5QCC//0Ag//+AIQAFgCI/+8Aif/8AIr//gCS/8sAl//8AJj/8gCZ/+EAnP/3AJ7/zgCf/+UAo//FAKX/2wCm//UAqf/sALf/9wC8',
        '/9IAvf/3AMH//ADE//4Axf/8AMj/+gDL//wAIgAB/+UAAv/lAAP/5QAE/+UABf/lAAb/5QAH/+UACP/lAAn/5QAOAAQAHP/YAC7//AAv/9gA',
        'Nf/sADb/9gA3/+EAOP/jADn/4wA6/+UAO//8ADz//AA9//wAPv/8AD///ABA//wAQf/8AEL//AB8/9wAff/sAIH/4QCe/9sAn//1AKP/2wDC',
        '//wANQAB//EAAv/xAAP/8QAE//EABf/xAAb/8QAH//EACP/xAAn/8QAc//cAO//0ADz/9AA9//QAPv/0AD//9ABA//QAQf/0AEL/9ABE//cA',
        'Rf/3AEb/9wBH//cASP/3AEn/9wBK//cAS//3AEz/9wBO//cAVAARAFUAEQBa//MAW//zAFz/8wBd//cAXv/3AF//9wBg//cAYf/3AGL/9wBj',
        '//cAZP/3AGX/8wBn//cAaP/zAGn/9wBs//cAbf/3AG7/9wBv//cAcP/3AHj//AB8//wAfv/sAA8AAf/8AAL//AAD//wABP/8AAX//AAG//wA',
        'B//8AAj//AAJ//wAbP/8AG3//ABu//wAb//8AHD//AB5//wABgBZ//wAeP/3AHn//AB8//IAff/vAH7/3wAxAAH/7QAC/+0AA//tAAT/7QAF',
        '/+0ABv/tAAf/7QAI/+0ACf/tABz/qAAu//cAL//yADX/7QA3/+MAOP/3ADn/9wA7//AAPP/wAD3/8AA+//AAP//wAED/8ABB//AAQv/wAEQA',
        'CwBFAAsARgALAEcACwBIAAsASQALAEoACwBLAAsATAALAE4ACwBVAAQAXQALAF4ACwBfAAsAYAALAGEACwBiAAsAYwALAGQACwBnAAsAeP/3',
        'AHn//AB6AAYAfP/3AML/9wBEAAH/tAAC/7QAA/+0AAT/tAAF/7QABv+0AAf/tAAI/7QACf+0AAv/9wAM//cAFf/3ABz/kwAi//cAI//3ACT/',
        '9wAl//cAJv/3ACf/9wAo//cAKf/3ACz/9wA3/+wAOP/pADn/6QA6//cAO//oADz/6AA9/+gAPv/oAD//6ABA/+gAQf/oAEL/6ABE/+gARf/o',
        'AEb/6ABH/+gASP/oAEn/6ABK/+gAS//oAEz/6ABO/+gAWf/3AFr//ABb//wAXP/8AF3/6ABe/+gAX//oAGD/6ABh/+gAYv/oAGP/6ABk/+gA',
        'Zf/8AGf/6ABo//wAaf/tAGz//ABt//wAbv/8AG///ABw//wAeP/8AH7/1wC2//cACwCA//oAgf/3AIQAnQCI//UAif/tAIr/+gCS//IAnv/y',
        'AJ//9wCk//wAvP/YABsAAf/6AAL/+gAD//oABP/6AAX/+gAG//oAB//6AAj/+gAJ//oAN//wADj/9wA5//cAOv/3AGoABABsAAQAbQAEAG4A',
        'BABvAAQAcAAEAHEAFABzAAQAdAAEAHUABAB2AAQAeQAJAHoACQCDAAkAOAAB//EAAv/xAAP/8QAE//EABf/xAAb/8QAH//EACP/xAAn/8QAL',
        '//wADP/8ABX//AAc//cAIv/8ACP//AAk//wAJf/8ACb//AAn//wAKP/8ACn//AAs//wAL//xADX//AA3/+EAOP/jADn/4wA7//4APP/+AD3/',
        '/gA+//4AP//+AED//gBB//4AQv/+AET//ABF//wARv/8AEf//ABI//wASf/8AEr//ABL//wATP/8AE7//ABd//wAXv/8AF///ABg//wAYf/8',
        'AGL//ABj//wAZP/8AGf//ABp//wAtv/8ABcAWf/+AHj/5QB5//UAfP/3AH3/8wCI/+sAif/cAIr/6wCS//MAmP/rAJn/7wCb//wAnP/6AJ3/',
        '/ACe//oAo//ZAKT//ACl//wAt//6ALj//AC8//oAwP/+AMP//AA8AAv/5QAM/+UAFf/lABz/9wAi/+UAI//lACT/5QAl/+UAJv/lACf/5QAo',
        '/+UAKf/lACz/5QAw//UAMf/1ADL/9QAz//UANP/1ADv/+gA8//oAPf/6AD7/+gA///oAQP/6AEH/+gBC//oARP/vAEX/7wBG/+8AR//vAEj/',
        '7wBJ/+8ASv/vAEv/7wBM/+8ATf/sAE7/7wBd/+8AXv/vAF//7wBg/+8AYf/vAGL/7wBj/+8AZP/vAGf/7wBp//oAa//sAGz//ABt//wAbv/8',
        'AG///ABw//wAcf/1AHT/6AB1/+gAdv/oAHr/9QCA//UAtv/lACkAC//zAAz/8wAV//MAHP/8ACL/8wAj//MAJP/zACX/8wAm//MAJ//zACj/',
        '8wAp//MALP/zADj/7AA5/+wARP/2AEX/9gBG//YAR//2AEj/9gBJ//YASv/2AEv/9gBM//YATf/1AE7/9gBd//YAXv/2AF//9gBg//YAYf/2',
        'AGL/9gBj//YAZP/2AGf/9gBr//UAcf/3AHj//AB6//oAgP/8ALb/8wAyAAH/6QAC/+kAA//pAAT/6QAF/+kABv/pAAf/6QAI/+kACf/pAAv/',
        '/AAM//wAFf/8ABz//AAi//wAI//8ACT//AAl//wAJv/8ACf//AAo//wAKf/8ACz//ABE//wARf/8AEb//ABH//wASP/8AEn//ABK//wAS//8',
        'AEz//ABO//wAVAARAFUAEQBa//4AW//+AFz//gBd//wAXv/8AF///ABg//wAYf/8AGL//ABj//wAZP/8AGX//gBn//wAaP/+AHv/+gC2//wA',
        'BgB7/9UAfP/bAH3/2wB+//wAgf/bAIL/+gAGAHoACQB7/9gAfP/lAH3/3wCB/9QAn//hACIAC//6AAz/+gAV//oAIv/6ACP/+gAk//oAJf/6',
        'ACb/+gAn//oAKP/6ACn/+gAs//oARP/8AEX//ABG//wAR//8AEj//ABJ//wASv/8AEv//ABM//wATv/8AF3//ABe//wAX//8AGD//ABh//wA',
        'Yv/8AGP//ABk//wAZ//8AH3/9wCB/+8Atv/6AAQAe//3AHz/6AB9/+8Agf/vAAMAfP/zAH3/9wCB/+8ABAB7/+0AfP/zAH3/4QCB/+EAIQAL',
        '//wADP/8ABX//AAi//wAI//8ACT//AAl//wAJv/8ACf//AAo//wAKf/8ACz//ABE//cARf/3AEb/9wBH//cASP/3AEn/9wBK//cAS//3AEz/',
        '9wBO//cAXf/3AF7/9wBf//cAYP/3AGH/9wBi//cAY//3AGT/9wBn//cAff/zALb//AAFAE0ADgBrAA4AfP/zAH3/7ACB//MAAwB6AA4AgAAL',
        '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',
        'AP/D//f/+v/V/+AAAAAA//EAAAAAAAAAAP/8AAAAAP/r//v/0v/rAAAAAAAA//wAAAAAAAAAAAAA/+wAAv/bAAAAAP/DAAD/7AAAAAD/3gAJ',
        'ABH//gAA/8f/+gAA/+f/7AAAAAD/7gAAAAAAAAAAAAAAAAAA/+P/8v/8/+r/9wAA//r/9gAA//MAAAAAAAD/7f/5/9MAAP/8/+MAAP/SAAD/',
        '/AAAAAAAAP/6AAD/t//x//X//AAAAAAAAP/0AAAAAAAAAAD/+gAAAAD/8AAAAAD/+v/6AAAAAP/+AAD/9wAAAAD/+gAAAAD/2AAA//MAAAAA',
        '//cAAAAAAAAAAAAAAAAAAP/N/+f/7AAAAAAAAAAA//oAAP/8AAD//AAAAAIACwABAFYAAABYAHcAVgB7AHsAdgCTAJQAdwCgAKIAeQCpALYA',
        'fAC6ALsAigC+AL8AjADCAMIAjgDHAMcAjwDRANEAkAABAAEA0QADAAMAAwADAAMAAwADAAMABQAbAA8ADwAAAAAABQAFAAUABQAFABwAAAAB',
        'AAEAAQABAAEAAQAEAB0AHgAfAAEAAQAAAAAAAAAAAAAAAAAAAAUAIAAjAAAAIQAQACIABAAEAAQABAAEACQAJQAmABEAEQAnAAYABgAGAAYA',
        'BgAGAAYABwACABIAEgAoACkABwAHAAcABwAHACoACAALAAkACQAMAAwADAAJAA0AAAAsAC0ACwALAAsAAgACAAIAAgACAAIAAgAHAAIAAgAI',
        'AC4ALwArADAACAAIAAgACAAIADIAMwA0AA4ADgAOADUAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAEwATAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAKAAoACgAAAAAAAAAAAAAAAAABABgAGAAZABoAGQAaABUAFgAVABYAFwAXAAAAAAAA',
        'AAAAFAAUAAAAAAABAAEAAAAAABAAAAAAAAAAAAAKAAAAAAAAAAAAAAAAAAAAAAAAADEAAQABANIABAAEAAQABAAEAAQABAAEAAQAAQADAAMA',
        'AQAcAAEAAQABAAEAAQABAAMAAQABAAEAAQABAAEADwABAAEAHQABAAEAAwADAAMAAwADAAMAAwADAAEAAQADAAEAEAAeAAYABgAGAAYABgAf',
        'ACAAIQARABEAIgAFAAUABQAFAAUABQAFAAUABwACAAIAAgACAAIAAgACAAIAAgAVAAIABwAKAAoACgAMAAwADAANAAAABwAHAAgACAAIAAIA',
        'AgACAAIAAgACAAIAAgAIAAcAAgAIACUAIwAVAAkACQAJAAkACQAnACgAKQAOAA4ADgAqAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAFAAAABIAEgAUAAAAAAAAAAAAAAAAAAAAAAAAAAAACwALAAsAAAAAAAAAAAAAAAEAAAAZABkAGgAbABoA',
        'GwAWABcAFgAXABgAGAADAAAAAAAAABMAEwAAAAAAAQABAAAAAAAQAAAAAAAAAAAACwAAAAAAAAAAAAAAAAAAAAAAAAAmACQABAAAAAEACAAB',
        'AAwAHAACAEQAcAABAAYA1QDXANgA3ADdAN4AAgAGAAEAKgAAACwARgAqAEgAVgBFAFgAZQBUAGcAaQBiAGsAdwBlAAYAAAAmAAAAGgAAACAA',
        'AAAmAAAEQgABBNIAAQE9AekAAQD2AekAAQEYAekAcgL8AdwDDgHcAcoB3AMCAdwDCAHcAw4B3AHQAdwB1gHcAeIAAAHoAe4B9AI8AfQB+gIA',
        'AgYCDAAAAhICKgIkAioCGAIqAh4CKgIkAioCMALMAjYCPAJCAkgCcgLMAloCzAJOAswCVALMAloCzAJgAAACZgJsAnICeAJ+AoQCigKWApAC',
        'lgLSAtgCqALYApwC2AKiAtgCqALYAq4C2AK0AtgCugLAAsYCzALSAtgDRALeAuQC6gLwAvYC/AMUAw4DFAMCAxQDCAMUAw4DFAMaAyADJgAA',
        'AywDMgM4AAADPgAAA0QDSgNQA3QDYgN0A1YDdANcA3QDYgN0A2gDdANuA3QDegAAA8IEQAOAA6oDgAOGA4wEQAOSA6oDpAOqA5gDqgOeA6oD',
        'pAOqA7ADtgReA7wDwgSmA8gD5gPOA+YD4APmA9QD5gPaA+YD4APmA+wD8gAAA/gD/gQEBAoEEAQWBKYEHASmBF4EQAQuBEAEIgRABCgEQAQu',
        'BEAENAAABDoEQARGBEwEUgRYBF4EZARqBHAEdgR8BIIEiASOBKYEoASmBJQEpgSaBKYEoASmBKwEsgS4AAAEvgTEBMoAAATQAAAE1gAABNwE',
        '4gABAU4DmQABAU4D1gABAU4DkQABAUcAAAABAdsCqQABAR8CqQABAScAAAABAW0CqQABAW//JwABAUECqQABAUsAAAABAVECqQABARUCqQAB',
        'ARUDuAABARUDjgABARUDvgABARUAAAABARECqQABAXACqQABAW8AAAABAVMCqQABAVMAAAABAIUDvAABAIYDjgABAIUDvgABAaMCqQABAUQC',
        'qQABAUMAAAABAIUCqQABARMAAAABAbACqQABAbAAAAABAWYCqQABAWYDkQABAWoAAAABAXMDuAABAXMDjgABAXMDvgABAYACvgABAXMDkQAB',
        'AhACqQABAf0AAAABASkCqQABAIUAAAABAXMCqQABAXsAAAABATQAAAABASMCqQABASn//QABARwCqQABARwAAAABAU4CqQABAU4DuAABAU4D',
        'jgABAU4DvgABAU4AAAABAUICqQABAUIAAAABAe8CqQABAVACqQABAVAAAAABAS4CqQABAS4DvgABASsCqQABASwAAAABAQMB6QABAQMC+AAB',
        'AQMCzwABAQMC/wABAQMDFgABAQMC0QABAREAAAABAaEB6QABAQ4B6QABAQ//JwABAb4CqQABAQwB6QABAQwC+AABAQwCzwABAQwC/wABAQ8A',
        'AAABAMMCqQABAKAAAAABAR//RwABAH0CqQABAH8C2gABAH8B6QABAH4C/AABAH8CzwABAH8C/wABAH8AAAABAIUC2gABAIL/RwABARYAAAAB',
        'AHwCqQABAJoAAAABAacB6QABAacAAAABARcB6QABARcC0QABARkC+AABARkCzwABARkC/wABARwB6QABARkC0QABAR4AAAABAb8B6QABAb8A',
        'AAABASEB6QABAR7/RwABARkB6QABAR7/QgABAMwB6QABAH0AAAABAOUB6QABAPAAAAABAMcB6QABAOwAAAABARIB6QABARIC+AABARICzwAB',
        'ARIC/wABARgAAAABAQUB6QABAQUAAAABAYAB6QABAQgB6QABAQgAAAABARQB6QABARQC/wABARQCzwABAPEB6QABAPEAAAABAAAACgAmACgA',
        'AkRGTFQADmxhdG4AGAAEAAAAAP//AAAAAAAAAAAAAAAA'))
}
$script:famBody = New-Object Windows.Media.FontFamily('Segoe UI Variable Text, Segoe UI')
$script:famHead = $script:famBody
function Init-Fonts {
    try {
        $fd = Join-Path $stateDir 'fonts'
        New-Item -ItemType Directory -Force -Path $fd | Out-Null
        foreach ($fn in $script:fontB64.Keys) {
            $by = [Convert]::FromBase64String([string]$script:fontB64[$fn]); $ff = Join-Path $fd $fn
            if (-not (Test-Path $ff) -or (Get-Item $ff).Length -ne $by.Length) { [System.IO.File]::WriteAllBytes($ff, $by) }
        }
        $script:fontB64 = @{}
        $fu = New-Object Uri(($fd.TrimEnd('\') + '\'))
        $script:famBody = New-Object Windows.Media.FontFamily($fu, './#Figtree, Segoe UI Variable Text, Segoe UI')
        $script:famHead = New-Object Windows.Media.FontFamily($fu, './#Gabarito, Segoe UI Variable Display, Segoe UI')
    } catch { Write-Log ('Schriften: ' + $_.Exception.Message) }
    $win.FontFamily = $script:famBody
    foreach ($n in 'RoomName', 'Level', 'Headline', 'HelpTitle', 'DrawerTitle', 'TourH', 'PillText', 'WTemp', 'V1', 'V2', 'V3', 'V4') { $ui.$n.FontFamily = $script:famHead }
}
function Set-DialogLook($d, [string]$title) { $d.FontFamily = $script:famBody; $t = $d.FindName($title); if ($t) { $t.FontFamily = $script:famHead } }
Init-Fonts

# ---------- Die anderen Wächter: Blattwächter und Wasserwächter ----------
# Wie es dort steht, aus den Entitäten in Home Assistant (gemeinsame Sprache: docs/FAMILY.md im Repository luftwaechter-ha)
function Get-FamilyLevels($fam) {
    $out = @()
    $rank = @{ neutral = 0; gut = 1; mittel = 2; schlecht = 3 }; $map = @{ good = 'gut'; fair = 'mittel'; poor = 'schlecht' }
    foreach ($f in @($fam)) {
        if ($null -eq $f -or [string]$f.g -notin 'blattwaechter', 'wasserwaechter') { continue }
        $lv = 'neutral'
        foreach ($e in @($f.e)) {
            if ($null -eq $e -or [string]$e.s -in '', 'unavailable', 'unknown') { continue }
            $v = $null
            if ($e.j) { $v = $map[[string]$e.s] }
            elseif ([string]$f.g -eq 'wasserwaechter') { $v = $map[[string]$e.l]; if (-not $v) { $v = 'gut' } }
            elseif ([string]$e.s -eq 'on') { $v = $(if (@($e.r | Where-Object { [string]$_ -in 'health_poor', 'soil_dry' }).Count -gt 0) { 'schlecht' } else { 'mittel' }) }
            else { $v = 'gut' }
            if ($v -and $rank[$v] -gt $rank[$lv]) { $lv = $v }
        }
        $out += [pscustomobject]@{ app = [string]$f.g; level = $lv }
    }
    return , $out
}
function Get-GuardianText([string]$lv) { switch ($lv) { 'gut' { return (T 'fam_good') } 'mittel' { return (T 'fam_fair') } 'schlecht' { return (T 'fam_poor') } default { return (T 'fam_none') } } }
function Show-Family($list) {
    foreach ($g in @(@('B', 'blattwaechter', 'blatt', 'Blattwächter'), @('W', 'wasserwaechter', 'wasser', 'Wasserwächter'))) {
        $x = @($list | Where-Object { $null -ne $_ -and [string]$_.app -eq $g[1] }) | Select-Object -First 1
        $box = $ui.('Fam' + $g[0]); $mi = $(if ($g[0] -eq 'B') { $miBlatt } else { $miWasser })
        if ($null -eq $x) { $box.Visibility = 'Collapsed'; if ($mi) { $mi.Visibility = 'Collapsed' }; continue }
        $lv = [string]$x.level
        $ui.('Fam' + $g[0] + 'I').Source = (Get-Mascot $g[2] $lv)
        $dot = $ui.('Fam' + $g[0] + 'D')
        if ($lv -eq 'mittel') { $dot.Fill = Brush '#FFF2B233'; $dot.Visibility = 'Visible' } elseif ($lv -eq 'schlecht') { $dot.Fill = Brush '#FFFF6B5E'; $dot.Visibility = 'Visible' } else { $dot.Visibility = 'Collapsed' }
        $tip = $g[3] + ': ' + (Get-GuardianText $lv)
        $box.ToolTip = $tip + ' · ' + (T 'fam_open'); [System.Windows.Automation.AutomationProperties]::SetName($box, $tip)
        $box.Visibility = 'Visible'; if ($mi) { $mi.Visibility = 'Visible' }
    }
}
# Neben den Gesichtern ist weniger Platz: dann nur der Name
function Get-Tagline { if ($ui.FamB.Visibility -eq 'Visible' -or $ui.FamW.Visibility -eq 'Visible') { return (T 'tagline_s') }; return (T 'tagline') }
function Get-GuardianUrl([string]$app) { if ($script:haMode -and $script:haUrl) { return ($script:haUrl.TrimEnd('/') + '/' + $app) }; return ('https://github.com/' + $repoOwner + '/' + $app) }
function Open-Guardian([string]$app) { try { Start-Process (Get-GuardianUrl $app) } catch { Write-Log ('Wächter öffnen: ' + $_.Exception.Message) } }

# Linien-Symbole für die Gerätegruppen, im Stil der anderen Wächter
$script:iconPaths = @{
    Licht = 'M9,18.5 L15,18.5 M10,21.5 L14,21.5 M12,3 A6,6 0 0 0 8.4,13.8 C9.2,14.5 9.5,15.2 9.5,16 L14.5,16 C14.5,15.2 14.8,14.5 15.6,13.8 A6,6 0 0 0 12,3 Z'
    Strom = 'M9,3 L9,8 M15,3 L15,8 M6,8 L18,8 L18,11 A6,6 0 0 1 6,11 Z M12,17 L12,21.5'
    Heizung = 'M14,14.2 L14,5 A2,2 0 0 0 10,5 L10,14.2 A4,4 0 1 0 14,14.2 Z'
    Rollo = 'M3,4 L21,4 M6,4 L6,20 L18,20 L18,4 M6,9 L18,9 M6,14 L18,14'
}
function New-Icon([string]$name, [double]$size, [string]$hex) {
    $vb = New-Object Windows.Controls.Viewbox; $vb.Width = $size; $vb.Height = $size
    $cv = New-Object Windows.Controls.Canvas; $cv.Width = 24; $cv.Height = 24
    $p = New-Object Windows.Shapes.Path; $p.Data = [Windows.Media.Geometry]::Parse($script:iconPaths[$name])
    $p.Stroke = Brush $hex; $p.StrokeThickness = 2.2; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; $p.StrokeLineJoin = 'Round'
    [void]$cv.Children.Add($p); $vb.Child = $cv
    return $vb
}
# Klare Worte: statt "Alles in Ordnung" steht da, welcher Wert daneben liegt (wie in der Ansicht in Home Assistant)
function Get-PlainAdvice([string]$headline, $raw, $lv) {
    if ($headline -notin 'Alles in Ordnung', 'All good') { return $null }
    $best = -1
    for ($i = 0; $i -lt 4; $i++) { if ($null -ne @($raw)[$i] -and $null -ne @($lv)[$i] -and [int]@($lv)[$i] -ge 1 -and ($best -lt 0 -or [int]@($lv)[$i] -gt [int]@($lv)[$best])) { $best = $i } }
    if ($best -lt 0) { return $null }
    $v = [double]@($raw)[$best]
    $low = (($best -eq 2 -and $v -lt 17) -or ($best -eq 3 -and $v -lt 30))
    $nm = @('CO₂', (Lx 'Feinstaub' 'Fine dust'), (Lx 'Temperatur' 'Temperature'), (Lx 'Luftfeuchte' 'Humidity'))[$best]
    $h = $nm + ' ' + $(if ($low) { Lx 'zu niedrig' 'too low' } else { Lx 'zu hoch' 'too high' }) + ': ' + (Fmt $v (@(0, 0, 1, 0)[$best])) + [string][char]0xA0 + (@('ppm', 'µg/m³', '°C', '%')[$best])
    return [pscustomobject]@{ headline = $h; detail = (Lx 'Die Luft selbst ist in Ordnung, ein Fenster muss nicht auf.' 'The air itself is fine, no window needs to be opened.') }
}
# Farben eines eigenen Servers (Server-Modus) auf die Farben der Familie umsetzen
function Convert-Color([string]$hex) { switch ($hex.ToUpper()) { '#2E9E5B' { return '#7DBB45' } '#E8A317' { return '#E0A93B' } '#D9472B' { return '#E06060' } '#7A8594' { return '#8C97A4' } default { return $hex } } }

$script:faceLevels = @{}
$script:faceBreath = $false
$script:faceCheers = 0
function Get-FaceScale {
    if (-not $ui.FaceImg) { return $null }
    if ($ui.FaceImg.RenderTransform -isnot [Windows.Media.ScaleTransform]) {
        $ui.FaceImg.RenderTransformOrigin = New-Object Windows.Point(0.5, 0.5)
        $ui.FaceImg.RenderTransform = New-Object Windows.Media.ScaleTransform(1, 1)
    }
    return $ui.FaceImg.RenderTransform
}
# The mascot breathes very gently (about 3 %). Off with "Reduce motion" and with the emoji faces; the window never needs to be on top for it.
function Set-FaceMotion {
    try {
        $want = (-not [bool]$state.reduceMotion) -and (-not [bool]$state.emojiFaces)
        $st = Get-FaceScale
        if ($null -eq $st) { return }
        if ($want -eq $script:faceBreath) { return }
        $script:faceBreath = $want
        foreach ($pr in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) {
            if ($want) {
                $an = New-Object Windows.Media.Animation.DoubleAnimation(1.0, 1.035, [TimeSpan]::FromMilliseconds(2600))
                $an.AutoReverse = $true
                $an.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
                $an.EasingFunction = New-Object Windows.Media.Animation.SineEase
                $st.BeginAnimation($pr, $an)
            } else { $st.BeginAnimation($pr, $null) }
        }
    } catch { Write-Log ('Face motion: ' + $_.Exception.Message) }
}
# A short cheer (a small hop in size) when a room's air gets better; never with "Reduce motion" or the emoji faces.
function Play-FaceCheer {
    if ([bool]$state.reduceMotion -or [bool]$state.emojiFaces) { return $false }
    try {
        $st = Get-FaceScale
        if ($null -eq $st) { return $false }
        $script:faceCheers++
        $script:faceBreath = $false
        foreach ($pr in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) {
            $an = New-Object Windows.Media.Animation.DoubleAnimation(1.0, 1.22, [TimeSpan]::FromMilliseconds(260))
            $an.AutoReverse = $true
            $an.RepeatBehavior = New-Object Windows.Media.Animation.RepeatBehavior(2)
            $an.EasingFunction = New-Object Windows.Media.Animation.SineEase
            if ($pr -eq [Windows.Media.ScaleTransform]::ScaleXProperty) { $an.Add_Completed({ Set-FaceMotion }) }
            $st.BeginAnimation($pr, $an)
        }
        return $true
    } catch { Write-Log ('Face cheer: ' + $_.Exception.Message); return $false }
}
function Get-FaceKey([string]$lv) { if ($lv -in 'gut', 'mittel', 'schlecht') { return $lv } return 'unknown' }
# Face of the room: the mascot image, or the emoji when "Emoji faces" is on or the image cannot be loaded.
function Set-FaceView([string]$lv, [string]$emoji) {
    $ui.Face.Text = $emoji
    if (-not [bool]$state.emojiFaces -and $ui.FaceImg) {
        try {
            $key = Get-FaceKey $lv
            $ui.FaceImg.Source = (Get-Mascot $key)
            $ui.FaceImg.Visibility = 'Visible'; $ui.Face.Visibility = 'Collapsed'
            $rk = [string]$state.room
            $prevKey = $script:faceLevels[$rk]
            $script:faceLevels[$rk] = $key
            Set-FaceMotion
            if ($prevKey -and $prevKey -ne $key -and $key -eq 'gut' -and $prevKey -in 'mittel', 'schlecht') { [void](Play-FaceCheer) }
            $txt = $(switch ($key) { 'gut' { T 'lv_good' } 'mittel' { T 'lv_mid' } 'schlecht' { T 'lv_bad' } default { T 'no_vals' } })
            [System.Windows.Automation.AutomationProperties]::SetName($ui.FaceImg, (T 'face_alt' $txt))
            return
        } catch { Write-Log ('Face: ' + $_.Exception.Message) }
    }
    if ($ui.FaceImg) { $ui.FaceImg.Visibility = 'Collapsed' }
    $ui.Face.Visibility = 'Visible'
    Set-FaceMotion
}
function Refresh-Faces { if ($script:last) { try { Show-Data $script:last } catch { Write-Log ('Refresh-Faces: ' + $_.Exception.Message) } } }
function Toggle-Faces { $state.emojiFaces = -not [bool]$state.emojiFaces; $miFaces.IsChecked = [bool]$state.emojiFaces; Save-State; Refresh-Faces }
# Tray icon: the mascot face with a small dot in the level colour (so colour still carries the level), or the plain coloured circle.
function Get-TrayIcon([string]$hex, [string]$lv = '') {
    $mascot = (-not [bool]$state.emojiFaces) -and $lv -ne ''
    $ck = $hex + '|' + $(if ($mascot) { Get-FaceKey $lv } else { '' })
    if ($script:trayIcons.ContainsKey($ck)) { return $script:trayIcons[$ck] }
    $bmp = New-Object System.Drawing.Bitmap(32, 32)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)
    $col = [System.Drawing.ColorTranslator]::FromHtml($hex)
    $br = New-Object System.Drawing.SolidBrush($col)
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 3)
    $drawn = $false
    if ($mascot) {
        try {
            $ms = New-Object System.IO.MemoryStream (, [Convert]::FromBase64String([string]$script:mascotB64[((Get-FaceKey $lv) + '_t')]))
            $img = [System.Drawing.Image]::FromStream($ms)
            $g.DrawImage($img, 0, 0, 32, 32)
            $pen.Width = 2
            $g.FillEllipse($br, 17, 17, 14, 14); $g.DrawEllipse($pen, 17, 17, 14, 14)
            $img.Dispose(); $ms.Dispose(); $drawn = $true
        } catch { Write-Log ('Tray mascot: ' + $_.Exception.Message) }
    }
    if (-not $drawn) { $g.FillEllipse($br, 3, 3, 25, 25); $g.DrawEllipse($pen, 3, 3, 25, 25) }
    $g.Dispose(); $br.Dispose(); $pen.Dispose()
    $h = $bmp.GetHicon()
    $ic = [System.Drawing.Icon]::FromHandle($h)
    $script:trayIcons[$ck] = @{ icon = $ic; handle = $h }
    $bmp.Dispose()
    return $script:trayIcons[$ck]
}
function Init-Tray {
    try {
        $script:tray = New-Object System.Windows.Forms.NotifyIcon
        $cm = New-Object System.Windows.Forms.ContextMenuStrip
        $script:trayMiOpen = $cm.Items.Add('Luftwächter')
        $script:trayMiRefresh = $cm.Items.Add('Refresh now')
        $script:trayMiHa = $cm.Items.Add('Open Home Assistant')
        $script:trayMiHa.Visible = [bool]$script:haMode
        $script:trayMiHa.Add_Click({ try { if ($script:haUrl) { Start-Process $script:haUrl } } catch {} })
        $script:trayMiQuiet = $cm.Items.Add('Quiet for 1 hour')
        $script:trayMiRefresh.Add_Click({ Update-Widget })
        $script:trayMiQuiet.Add_Click({ Toggle-Snooze })
        $script:trayMiQuietM = $cm.Items.Add('Quiet until tomorrow morning')
        $script:trayMiQuietM.Add_Click({ Set-Snooze 'morning' })
        $script:trayMiOpacity = $cm.Items.Add('Transparency')
        $script:trayMiOpacity.Add_Click({ Step-Opacity })
        $script:trayMiLock = $cm.Items.Add('Lock position')
        $script:trayMiLock.Add_Click({ $state.locked = -not [bool]$state.locked; $miLock.IsChecked = [bool]$state.locked; Save-State; Apply-Lang })
        $script:trayMiExit = $cm.Items.Add('Exit')
        $script:trayMiOpen.Add_Click({ Show-Window })
        $script:trayMiExit.Add_Click({ Exit-App })
        $script:tray.ContextMenuStrip = $cm
        $script:tray.Add_MouseClick({ param($s, $e) if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Show-Window } })
        $script:tray.Icon = (Get-TrayIcon '#9AA5B1' 'unknown').icon
        $script:tray.Text = 'Luftwächter'
        $script:tray.Visible = [bool]$state.tray
    } catch { Write-Log ('Tray: ' + $_.Exception.Message); $script:tray = $null }
}
function Get-WorstRoom($d) {
    $rank = @{ gut = 0; mittel = 1; schlecht = 2 }
    $wk = $rank[[string]$d.level]; if ($null -eq $wk) { $wk = 0 }
    $wr = $null
    foreach ($r in @($d.rooms)) { $rk = $rank[[string]$r.level]; if ($null -ne $rk -and $rk -gt $wk) { $wk = $rk; $wr = $r } }
    return $wr
}
function Update-Tray($d, [string]$act) {
    if (-not $script:tray) { return }
    try {
        $script:tray.Visible = [bool]$state.tray
        if (-not $state.tray) { return }
        $hex = [string]$d.color
        if ($hex -notmatch '^#[0-9A-Fa-f]{6}$') { $hex = '#9AA5B1' }
        $script:tray.Icon = (Get-TrayIcon $hex ([string]$d.level)).icon
        $co2 = ''
        foreach ($v in @($d.values)) { if ([string]$v.key -like 'CO*') { $co2 = ' · ' + [string]$v.value + ' ' + [string]$v.unit; break } }
        $tip = [string]$d.room.name + $co2 + ' · ' + [string]$d.headline
        $wr = Get-WorstRoom $d
        $l2 = ''
        if ($wr) { $l2 = (T 'tray_worst' ([string]$wr.name)); if ($l2.Length -gt 30) { $l2 = $l2.Substring(0, 29) + '…' } }
        $max1 = 63 - $(if ($l2) { $l2.Length + 1 } else { 0 })
        if ($tip.Length -gt $max1) { $tip = $tip.Substring(0, [Math]::Max($max1 - 1, 1)) + '…' }
        if ($l2) { $tip += "`n" + $l2 }
        if ($tip.Length -gt 63) { $tip = $tip.Substring(0, 62) + '…' }
        $script:tray.Text = $tip
        $h = (Get-Date).Hour
        if ($null -ne $script:lastAction -and $act -ne $script:lastAction -and ($act -eq 'oeffnen' -or $act -eq 'schliessen') -and -not (Test-Quiet) -and (((Get-Date) - $script:lastBalloon).TotalMinutes -gt 30)) {
            $script:lastBalloon = Get-Date
            $script:tray.ShowBalloonTip(8000, [string]$d.headline, [string]$d.detail, [System.Windows.Forms.ToolTipIcon]::Info)
        }
    } catch { Write-Log ('Update-Tray: ' + $_.Exception.Message) }
}
function Close-Tray {
    try {
        if ($script:tray) { $script:tray.Visible = $false; $script:tray.Dispose() }
        foreach ($k in @($script:trayIcons.Keys)) { try { [LW.Native]::DestroyIcon([IntPtr]$script:trayIcons[$k].handle) | Out-Null } catch {} }
    } catch {}
}
$script:compact = ($state.size -eq 'C')
$script:helpOpen = $false

function Save-State {
    try {
        $o = @{ quietOn = [bool]$state.quietOn; quietFrom = [int]$state.quietFrom; quietTo = [int]$state.quietTo; alerts = @($state.alerts); left = $win.Left; top = $win.Top; topmost = $state.topmost; topmostSet = $state.topmostSet; popup = $state.popup; tray = $state.tray; room = $state.room; size = $state.size; weatherOpen = $state.weatherOpen; drawerOpen = $state.drawerOpen; sound = $state.sound; sparkHours = $state.sparkHours; metric = $state.metric; hidden = @($state.hidden); lang = $state.lang; hist = $state.hist; hist7 = $state.hist7; sensors = $state.sensors; simple = $state.simple; tourDone = $state.tourDone; demo = $state.demo; theme = $state.theme; seenVer = $state.seenVer; snooze = [string]$state.snooze; opacity = $state.opacity; locked = $state.locked; taskbar = $state.taskbar; hoverFull = $state.hoverFull; snap = $state.snap; startHidden = $state.startHidden; symbols = $state.symbols; reduceMotion = $state.reduceMotion; emojiFaces = $state.emojiFaces }
        $tmp = $stateFile + '.tmp'
        ($o | ConvertTo-Json -Depth 4) | Set-Content -Path $tmp -Encoding UTF8
        Move-Item -Force $tmp $stateFile
    } catch { Write-Log ('Speichern: ' + $_.Exception.Message) }
}

function Blend([string]$hex, [string]$base, [double]$t) {
    $a = [Convert]::ToInt32($hex.Substring($hex.Length - 6, 2), 16), [Convert]::ToInt32($hex.Substring($hex.Length - 4, 2), 16), [Convert]::ToInt32($hex.Substring($hex.Length - 2, 2), 16)
    $b = [Convert]::ToInt32($base.Substring($base.Length - 6, 2), 16), [Convert]::ToInt32($base.Substring($base.Length - 4, 2), 16), [Convert]::ToInt32($base.Substring($base.Length - 2, 2), 16)
    $r = for ($i = 0; $i -lt 3; $i++) { [int]($b[$i] + ($a[$i] - $b[$i]) * $t) }
    return ('#FF{0:X2}{1:X2}{2:X2}' -f $r[0], $r[1], $r[2])
}

function Get-Json([string]$u) {
    $req = [System.Net.HttpWebRequest]::Create($u)
    $req.Timeout = 15000
    $req.ReadWriteTimeout = 15000
    $req.UserAgent = 'Luftwaechter/3.0'
    $req.Headers.Add('Cache-Control', 'no-cache')
    $resp = $req.GetResponse()
    try {
        $sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
        $txt = $sr.ReadToEnd(); $sr.Close()
    } finally { $resp.Close() }
    return ($txt | ConvertFrom-Json)
}

function Send-Command($body) {
    if (-not $script:canSwitch) { return }
    try {
        if ($script:haMode) {
            Send-HaCommand $body
        } else {
            $json = $body | ConvertTo-Json -Compress
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
            $req = [System.Net.HttpWebRequest]::Create($switchUrl)
            $req.Method = 'POST'; $req.ContentType = 'application/json; charset=utf-8'
            $req.Timeout = 8000; $req.ReadWriteTimeout = 8000
            $req.ContentLength = $bytes.Length
            $st = $req.GetRequestStream(); $st.Write($bytes, 0, $bytes.Length); $st.Close()
            $resp = $req.GetResponse(); $resp.Close()
        }
    } catch { Write-Log ('Schalten: ' + $_.Exception.Message) }
    $script:devSig = ''
    Update-Widget
}

function Set-IconColor($canvas, $brush) {
    foreach ($ch in $canvas.Children) {
        if ($ch.Stroke) { $ch.Stroke = $brush }
        if ($ch.Fill) { $ch.Fill = $brush }
    }
}

function Set-Ring([double]$pct, $brush) {
    $r = 40.0
    if ($pct -lt 0.06) { $pct = 0.06 }
    if ($pct -gt 0.999) { $pct = 0.999 }
    $ang = 2 * [Math]::PI * $pct
    $x = 40 + $r * [Math]::Sin($ang)
    $y = 40 - $r * [Math]::Cos($ang)
    $large = 0; if ($pct -gt 0.5) { $large = 1 }
    $path = 'M 40,0 A 40,40 0 ' + $large + ' 1 ' + $x.ToString('0.##', $inv) + ',' + $y.ToString('0.##', $inv)
    $ui.Arc.Data = [Windows.Media.Geometry]::Parse($path)
    $ui.Arc.Stroke = $brush
}

# ---------- CO2-Verlauf (3 Stunden, pro Raum gespeichert) ----------
function Add-Hist([string]$room, $co2, $extra) {
    if ($null -eq $co2) { return }
    $now = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $arr = @()
    if ($state.hist.ContainsKey($room)) { $arr = @($state.hist[$room]) }
    $lastTs = 0
    if ($arr.Count -gt 0) { $lastTs = [int]($arr[$arr.Count - 1].Split(':')[0]) }
    if (($now - $lastTs) -ge 60) {
        $arr += ('{0}:{1}:{2}:{3}:{4}' -f $now, [int]$co2, [string]$extra[0], [string]$extra[1], [string]$extra[2])
        $cut = $now - 24 * 3600
        $arr = @($arr | Where-Object { [int]($_.Split(':')[0]) -ge $cut })
        $state.hist[$room] = $arr
        # Wochenverlauf: alle 10 Minuten ein Punkt, 7 Tage lang
        $a7 = @()
        if ($state.hist7.ContainsKey($room)) { $a7 = @($state.hist7[$room]) }
        $l7 = 0
        if ($a7.Count -gt 0) { $l7 = [int]($a7[$a7.Count - 1].Split(':')[0]) }
        if (($now - $l7) -ge 600) {
            $a7 += $arr[$arr.Count - 1]
            $cut7 = $now - 7 * 24 * 3600
            $state.hist7[$room] = @($a7 | Where-Object { [int]($_.Split(':')[0]) -ge $cut7 })
        }
    }
}

function Show-Spark([string]$room, [string]$col) {
    $ui.Spark.Children.Clear()
    $m = [int]$state.metric
    for ($k = 0; $k -lt 4; $k++) { $ui.('C' + ($k + 1)).Background = Brush $(if ($k -eq $m) { '#FF5A5598' } else { '#FF29264C' }) }
    $lblKey = @('spark_co2', 'spark_dust', 'spark_temp', 'spark_hum')[$m]
    $unit = @('ppm', 'µg', '°C', '%')[$m]
    $lbl = (T $lblKey $state.sparkHours)
    if ([int]$state.sparkHours -eq 168) { $lbl = $lbl.Replace('168 Std', (Lx '7 Tage' '7 days')).Replace('168 h', (Lx '7 Tage' '7 days')) }
    $ui.SparkLabel.Text = $lbl
    $lineCol = @($col, '#C792EA', '#FF8A65', '#4FC3F7')[$m]
    $arr = @()
    if ($state.hist.ContainsKey($room)) { $arr = @($state.hist[$room]) }
    if ([int]$state.sparkHours -eq 168 -and $state.hist7.ContainsKey($room)) { $arr = @($state.hist7[$room]) }
    $w = 205.0; $h = 62.0
    $now = [double]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    $pts = @()
    $field = $m + 1
    foreach ($e in $arr) {
        $p = $e.Split(':')
        if ($p.Count -le $field -or [string]$p[$field] -eq '') { continue }
        $v = 0.0
        if ([double]::TryParse([string]$p[$field], [Globalization.NumberStyles]::Float, $inv, [ref]$v)) { $pts += , @([double]$p[0], $v) }
    }
    $dmin = 0.0; $dmax = 0.0
    if ($pts.Count -gt 0) { $dmin = ($pts | ForEach-Object { $_[1] } | Measure-Object -Minimum).Minimum; $dmax = ($pts | ForEach-Object { $_[1] } | Measure-Object -Maximum).Maximum }
    switch ($m) {
        0 { $minv = 400.0; $maxv = [Math]::Max(1600.0, $dmax); $refs = @(1000.0) }
        1 { $minv = 0.0; $maxv = [Math]::Max(25.0, $dmax * 1.1); $refs = @(20.0) }
        2 { $minv = [Math]::Floor($dmin) - 1; $maxv = [Math]::Ceiling($dmax) + 1; $refs = @(); if ($pts.Count -eq 0) { $minv = 18.0; $maxv = 26.0 } }
        3 { $minv = [Math]::Min(20.0, $dmin - 2); $maxv = [Math]::Max(80.0, $dmax + 2); $refs = @(30.0, 60.0) }
    }
    if ($maxv - $minv -lt 6) { $c0 = ($maxv + $minv) / 2; $minv = $c0 - 3; $maxv = $c0 + 3 }
    $yOf = { param($v) $h - 4 - (($v - $minv) / ($maxv - $minv)) * ($h - 8) }
    foreach ($rv in $refs) {
        $ln = New-Object Windows.Shapes.Line
        $y1 = & $yOf $rv
        $ln.X1 = 0; $ln.X2 = $w; $ln.Y1 = $y1; $ln.Y2 = $y1
        $ln.Stroke = Brush '#FF5A5598'; $ln.StrokeThickness = 1; $dc = New-Object Windows.Media.DoubleCollection; $dc.Add(3.0); $dc.Add(4.0); $ln.StrokeDashArray = $dc
        [void]$ui.Spark.Children.Add($ln)
    }
    $winSec = [double]$state.sparkHours * 3600.0
    if ($pts.Count -ge 2) {
        $span = $now - [double]$pts[0][0]
        if ($span -lt $winSec) { $winSec = [Math]::Max(900.0, $span * 1.05) }
    }
    $script:sp = @{ pts = $pts; now = $now; win = $winSec; w = $w; unit = $unit }
    if ($pts.Count -ge 2) {
        $poly = New-Object Windows.Shapes.Polygon
        $pc = New-Object Windows.Media.PointCollection
        foreach ($p in $pts) {
            $x = $w - (($now - $p[0]) / $winSec) * $w
            if ($x -lt 0) { continue }
            $pc.Add((New-Object Windows.Point($x, (& $yOf $p[1]))))
        }
        if ($pc.Count -ge 2) {
            $lastX = $pc[$pc.Count - 1].X; $firstX = $pc[0].X
            $line = New-Object Windows.Shapes.Polyline
            $line.Points = $pc; $line.Stroke = Brush $lineCol; $line.StrokeThickness = 2.2; $line.StrokeLineJoin = 'Round'
            $fillPc = New-Object Windows.Media.PointCollection
            $fillPc.Add((New-Object Windows.Point($firstX, $h)))
            foreach ($q in $pc) { $fillPc.Add($q) }
            $fillPc.Add((New-Object Windows.Point($lastX, $h)))
            $poly.Points = $fillPc; $poly.Fill = Brush ('#40' + $lineCol.Substring($lineCol.Length - 6))
            [void]$ui.Spark.Children.Add($poly); [void]$ui.Spark.Children.Add($line)
        }
    } elseif ($m -gt 0) {
        $tb = New-Text (T 'spark_wait') 11 '#FFC0BCE0' $false
        [Windows.Controls.Canvas]::SetLeft($tb, 4); [Windows.Controls.Canvas]::SetTop($tb, 20)
        [void]$ui.Spark.Children.Add($tb)
    }
    if ($m -gt 0) {
        $today = (Get-Date).Date; $tv = @()
        foreach ($q in $pts) { $lt = [DateTimeOffset]::FromUnixTimeSeconds([long]$q[0]).LocalDateTime; if ($lt -ge $today) { $tv += , @([double]$q[1], $lt) } }
        if ($tv.Count -ge 2) {
            $mnI = $tv[0]; $mxI = $tv[0]
            foreach ($q in $tv) { if ($q[0] -lt $mnI[0]) { $mnI = $q }; if ($q[0] -gt $mxI[0]) { $mxI = $q } }
            $ui.Peak.Text = (T 'mm2' ($mnI[0].ToString('0.#', $inv)) ($mxI[0].ToString('0.#', $inv)) $unit).Replace('{3}', $mnI[1].ToString('HH:mm')).Replace('{4}', $mxI[1].ToString('HH:mm'))
        } else { $ui.Peak.Text = '' }
    }
}

function Get-SparkPoint([double]$x) {
    $sp = $script:sp
    if (-not $sp -or @($sp.pts).Count -lt 2) { return $null }
    $ts = $sp.now - (($sp.w - $x) / $sp.w) * $sp.win
    $best = $null; $bd = [double]::MaxValue
    foreach ($q in $sp.pts) { $dd = [Math]::Abs($q[0] - $ts); if ($dd -lt $bd) { $bd = $dd; $best = $q } }
    if ($null -eq $best) { return $null }
    $lt = [DateTimeOffset]::FromUnixTimeSeconds([long]$best[0]).LocalDateTime
    $fmt = $(if ([int]$state.sparkHours -eq 168) { 'dd.MM. HH:mm' } else { 'HH:mm' })
    return @{ text = ($lt.ToString($fmt) + ' · ' + ([double]$best[1]).ToString('0.#', $inv) + ' ' + $sp.unit); px = ($sp.w - (($sp.now - $best[0]) / $sp.win) * $sp.w) }
}
function Clear-SparkMark {
    for ($i = $ui.Spark.Children.Count - 1; $i -ge 0; $i--) { if ([string]$ui.Spark.Children[$i].Tag -eq 'mark') { $ui.Spark.Children.RemoveAt($i) } }
}

function Get-Trend([string]$room) {
    $arr = @()
    if ($state.hist.ContainsKey($room)) { $arr = @($state.hist[$room]) }
    if ($arr.Count -lt 5) { return '' }
    $now = [int]($arr[$arr.Count - 1].Split(':')[0]); $cur = [int]($arr[$arr.Count - 1].Split(':')[1])
    $ref = $arr[0]
    foreach ($e in $arr) { if ([int]($e.Split(':')[0]) -ge ($now - 1800)) { $ref = $e; break } }
    $d = $cur - [int]($ref.Split(':')[1])
    $mins = [int](($now - [int]($ref.Split(':')[0])) / 60)
    if ($mins -lt 5) { return '' }
    if ($d -gt 50) { return ([string][char]0x2197) + ' ' + (T 'tr_up' $mins) }
    if ($d -lt -50) { return ([string][char]0x2198) + ' ' + (T 'tr_dn' $mins) }
    return ([string][char]0x2192) + ' ' + (T 'tr_flat')
}

function Get-Forecast([string]$room, $co2) {
    if ($null -eq $co2) { return '' }
    $arr = @()
    if ($state.hist.ContainsKey($room)) { $arr = @($state.hist[$room]) }
    if ($arr.Count -lt 4) { return '' }
    $last = $arr[$arr.Count - 1].Split(':')
    $nowT = [double]$last[0]; $nowV = [double]$last[1]
    $ref = $null
    foreach ($e in $arr) { $p = $e.Split(':'); if ([double]$p[0] -ge ($nowT - 900)) { $ref = $p; break } }
    if ($null -eq $ref) { return '' }
    $mins = ($nowT - [double]$ref[0]) / 60.0
    if ($mins -lt 4) { return '' }
    $slope = ($nowV - [double]$ref[1]) / $mins
    if ($slope -le -4 -and $co2 -gt 700) {
        $m = [int][Math]::Ceiling(($co2 - 700) / (-$slope))
        if ($m -lt 1) { $m = 1 }
        if ($m -le 90) { return (T 'fc_good' $m) }
    }
    if ($slope -ge 3 -and $co2 -lt 1000) {
        $m = [int][Math]::Ceiling((1000 - $co2) / $slope)
        if ($m -lt 1) { $m = 1 }
        if ($m -le 120) { return (T 'fc_over' $m) }
    }
    return ''
}

function Get-Peak([string]$room) {
    $arr = @()
    if ($state.hist.ContainsKey($room)) { $arr = @($state.hist[$room]) }
    if ($arr.Count -eq 0) { return '' }
    $today = (Get-Date).Date
    $best = $null; $bt = $null; $n = 0; $sum = 0; $good = 0
    foreach ($e in $arr) {
        $p = $e.Split(':'); $t = [DateTimeOffset]::FromUnixTimeSeconds([long]$p[0]).LocalDateTime
        if ($t -ge $today) {
            $v = [int]$p[1]; $n++; $sum += $v; if ($v -lt 1000) { $good++ }
            if (($null -eq $best) -or ($v -gt $best)) { $best = $v; $bt = $t }
        }
    }
    if ($null -eq $best) { return '' }
    $r = (T 'peak' $best ([string]$bt.ToString('HH:mm')))
    if ($n -ge 10) { $r += ("`n" + (T 'avg' ([int][Math]::Round($sum / $n)) ([int][Math]::Round(100.0 * $good / $n)))) }
    return $r
}

# ---------- Geräte-Fläche ----------
function New-Text([string]$t, [double]$size, [string]$fg, [bool]$bold) {
    $tb = New-Object Windows.Controls.TextBlock
    $tb.Text = $t; $tb.FontSize = $size; $tb.Foreground = Brush $fg
    if ($bold) { $tb.FontWeight = 'Bold' }
    return $tb
}
function New-Btn([string]$t, $tag) {
    $b = New-Object Windows.Controls.Border
    $b.Background = Brush '#FF3B3862'; $b.CornerRadius = New-Object Windows.CornerRadius(9)
    $b.Padding = New-Object Windows.Thickness(10, 4, 10, 4); $b.Margin = New-Object Windows.Thickness(3, 0, 0, 0); $b.Cursor = 'Hand'
    $b.Child = (New-Text $t 14 '#FFFFFFFF' $true)
    $b.Tag = $tag
    $b.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; $c = @{ room = $state.room; entity = $s.Tag.e; action = $s.Tag.a }; if ($null -ne $s.Tag.v) { $c.value = $s.Tag.v }; Send-Command $c })
    return $b
}

function Build-Devices($devs) {
    $ui.DevPanel.Children.Clear()
    $hid = @($state.hidden)
    $nRx = '(?i)internetzugang|internet access|child lock|kindersicherung|reversal|calibrat|kalibrier|bluetooth proxy|nicht stören|do not disturb|benachrichtigung|notification|schlafmodus|sleep mode|display|backlight|auto.?update|firmware|identify|restart|neustart|pairing|permit join'
    $devs = @($devs | Where-Object { ($hid -notcontains [string]$_.entity) -and -not ($script:haMode -and -not [bool]$cfg.showAllDevices -and ([string]$_.type -eq 'switch') -and (([string]$_.name) -match $nRx)) })
    $groups = @('Licht', 'Strom', 'Heizung', 'Rollo')
    $any = $false
    foreach ($g in $groups) {
        $items = @($devs | Where-Object { $_.group -eq $g })
        if ($items.Count -eq 0) { continue }
        $any = $true
        $hd = New-Object Windows.Controls.StackPanel; $hd.Orientation = 'Horizontal'
        [void]$hd.Children.Add((New-Icon $g 15 '#FFD9D0FF'))
        $ht = New-Text (T ('grp_' + $g)) 12 '#FFC8C5E6' $true; $ht.Margin = New-Object Windows.Thickness(6, 0, 0, 0); $ht.VerticalAlignment = 'Center'
        [void]$hd.Children.Add($ht)
        $hd.Margin = New-Object Windows.Thickness(2, 10, 0, 3)
        [void]$ui.DevPanel.Children.Add($hd)
        foreach ($dv in $items) {
            $row = New-Object Windows.Controls.Border
            $row.Background = Brush '#FF29264C'; $row.CornerRadius = New-Object Windows.CornerRadius(14)
            $row.Padding = New-Object Windows.Thickness(10, 6, 10, 6); $row.Margin = New-Object Windows.Thickness(0, 2, 0, 2)
            $dp = New-Object Windows.Controls.DockPanel
            $row.Child = $dp
            $entity = [string]$dv.entity
            $row.Tag = $entity
            $row.Add_MouseRightButtonUp({ param($s, $e)
                $e.Handled = $true
                $m = New-Object Windows.Controls.ContextMenu
                $mi = New-Object Windows.Controls.MenuItem; $mi.Header = (T 'dev_hide'); $mi.Tag = [string]$s.Tag
                $mi.Add_Click({ param($s2, $e2) $state.hidden = @(@($state.hidden) + [string]$s2.Tag); Save-State; $script:devSig = ''; if ($script:last) { Show-Data $script:last } })
                [void]$m.Items.Add($mi); $m.PlacementTarget = $s; $m.IsOpen = $true
            })
            $ctl = $null
            switch ([string]$dv.type) {
                'switch' {
                    $sw = New-Object Windows.Controls.Border
                    $sw.Width = 44; $sw.Height = 24; $sw.CornerRadius = New-Object Windows.CornerRadius(12); $sw.Cursor = 'Hand'
                    $knob = New-Object Windows.Shapes.Ellipse
                    $knob.Width = 18; $knob.Height = 18; $knob.Fill = Brush '#FFFFFFFF'; $knob.VerticalAlignment = 'Center'
                    $isOn = ([string]$dv.state -eq 'on')
                    if ($isOn) { $sw.Background = Brush '#FF9A8DF0'; $knob.HorizontalAlignment = 'Right'; $knob.Margin = New-Object Windows.Thickness(0, 0, 3, 0) }
                    else { $sw.Background = Brush '#FF5A5598'; $knob.HorizontalAlignment = 'Left'; $knob.Margin = New-Object Windows.Thickness(3, 0, 0, 0) }
                    $sw.Child = $knob
                    $sw.Tag = $entity
                    $sw.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; $s.Opacity = 0.5; Send-Command @{ room = $state.room; entity = [string]$s.Tag; action = 'toggle' } })
                    $ctl = $sw
                }
                'climate' {
                    $sp = New-Object Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'
                    $cur = [double]$dv.target
                    $minus = New-Btn ([string][char]0x2212) @{ e = $entity; a = 'temp'; v = ($cur - 0.5) }
                    $val = New-Text ($(if ($state.lang -eq 'en') { $cur.ToString('0.0', $inv) } else { ($cur.ToString('0.0', $inv)).Replace('.', ',') }) + '°') 17 '#FFFFFFFF' $true
                    $val.VerticalAlignment = 'Center'; $val.Margin = New-Object Windows.Thickness(6, 0, 3, 0)
                    $plus = New-Btn '+' @{ e = $entity; a = 'temp'; v = ($cur + 0.5) }
                    [void]$sp.Children.Add($minus); [void]$sp.Children.Add($val); [void]$sp.Children.Add($plus)
                    $ctl = $sp
                }
                'cover' {
                    $sp = New-Object Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'
                    [void]$sp.Children.Add((New-Btn ([string][char]0x25B2) @{ e = $entity; a = 'open' }))
                    [void]$sp.Children.Add((New-Btn ([string][char]0x25A0) @{ e = $entity; a = 'stop' }))
                    [void]$sp.Children.Add((New-Btn ([string][char]0x25BC) @{ e = $entity; a = 'close' }))
                    $ctl = $sp
                }
                'meter' {
                    $ctl = (New-Text ([string]$dv.value) 16 '#FFFFFFFF' $true)
                }
                'button' {
                    $ctl = New-Btn 'Start' @{ e = $entity; a = 'press' }
                }
            }
            if ($ctl) { [Windows.Controls.DockPanel]::SetDock($ctl, 'Right'); $ctl.VerticalAlignment = 'Center'; if ((-not $script:canSwitch) -and ([string]$dv.type -ne 'meter')) { $ctl.Opacity = 0.35; $ctl.IsEnabled = $false } ; [void]$dp.Children.Add($ctl) }
            $sp2 = New-Object Windows.Controls.StackPanel; $sp2.VerticalAlignment = 'Center'
            [void]$sp2.Children.Add((New-Text ([string]$dv.name) 14 '#FFFFFFFF' $false))
            if ($dv.detail) { [void]$sp2.Children.Add((New-Text ([string]$dv.detail) 11 '#FFC8C5E6' $false)) }
            [void]$dp.Children.Add($sp2)
            [void]$ui.DevPanel.Children.Add($row)
        }
    }
    if ($hid.Count -gt 0) {
        $uh = New-Text (T 'dev_unhide' $hid.Count) 11 '#FFD9D0FF' $false
        $uh.Margin = New-Object Windows.Thickness(2, 10, 0, 0); $uh.Cursor = 'Hand'
        $uh.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; $state.hidden = @(); Save-State; $script:devSig = ''; if ($script:last) { Show-Data $script:last } })
        [void]$ui.DevPanel.Children.Add($uh)
    }
    if (-not $any) {
        $t = New-Text (T 'no_dev') 13 '#FFC8C5E6' $false
        $t.TextWrapping = 'Wrap'; $t.Margin = New-Object Windows.Thickness(0, 12, 0, 0)
        [void]$ui.DevPanel.Children.Add($t)
    }
    if (-not $script:canSwitch) {
        $t = New-Text (T 'no_switch') 11 '#FFC8C5E6' $false
        $t.Margin = New-Object Windows.Thickness(2, 10, 0, 0)
        [void]$ui.DevPanel.Children.Add($t)
    }
}

function Set-Summary($start, $now) {
    if ($null -eq $start -or $null -eq $now) { return }
    $script:sumText = ([string][char]0x2714) + ' ' + (T 'aired' ([int]$start) ([int]$now))
    $script:sumUntil = (Get-Date).AddMinutes(5)
}

# ---------- Haus-Überblick: alle Räume auf einen Blick ----------
function Build-Strip {
    $ui.RoomStrip.Children.Clear()
    $short = @{}
    try {
        $src = $cfg.roomShort
        if ($state.lang -eq 'en' -and $cfg.roomShortEn) { $src = $cfg.roomShortEn }
        if ($src) { foreach ($pp in $src.PSObject.Properties) { $short[[string]$pp.Name] = [string]$pp.Value } }
    } catch {}
    foreach ($r in $script:rooms) {
        $key = [string]$r.key
        $pill = New-Object Windows.Controls.Border
        $pill.CornerRadius = New-Object Windows.CornerRadius(10)
        $pill.Padding = New-Object Windows.Thickness(8, 3, 9, 3)
        $pill.Margin = New-Object Windows.Thickness(0, 0, 5, 4)
        $pill.Cursor = 'Hand'
        $pill.BorderThickness = New-Object Windows.Thickness(1.5)
        if ($key -eq [string]$state.room) { $pill.Background = Brush '#FF5A5598'; $pill.BorderBrush = Brush '#FFFFFFFF' }
        else { $pill.Background = Brush '#FF29264C'; $pill.BorderBrush = Brush '#00FFFFFF' }
        $sp = New-Object Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'
        $dot = New-Object Windows.Shapes.Ellipse; $dot.Width = 9; $dot.Height = 9; $dot.Margin = New-Object Windows.Thickness(0, 0, 6, 0); $dot.VerticalAlignment = 'Center'
        $c = '#FF8C97A4'; if ($r.color) { $c = [string]$r.color }
        $dot.Fill = Brush $c
        $lbl = [string]$r.name; if ($short.ContainsKey($key)) { $lbl = $short[$key] }
        $tb = New-Object Windows.Controls.TextBlock; $tb.Text = $lbl; $tb.FontSize = 12; $tb.Foreground = Brush '#FFFFFFFF'
        if ($key -eq [string]$state.room) { $tb.FontWeight = 'Bold' }
        [void]$sp.Children.Add($dot); [void]$sp.Children.Add($tb)
        $pill.Child = $sp
        $pill.Tag = $key
        $chipTip = [string]$r.name; if ($r.co2) { $chipTip += ' · CO₂ ' + [string]$r.co2 + ' ppm' }; $lt0 = Get-LevelText ([string]$r.level); if ($lt0) { $chipTip += ' · ' + $lt0 }
        $pill.ToolTip = $chipTip
        [System.Windows.Automation.AutomationProperties]::SetName($pill, $chipTip)
        $pill.Add_MouseLeftButtonDown({ param($s2, $e2) $e2.Handled = $true; $state.room = [string]$s2.Tag; $script:ventEnd = $null; $script:prevOpen = $null; $script:sumText = ''; $script:lastAction = $null; $script:devSig = ''; $script:openSince = $null; Save-State; Update-Widget })
        Add-Hover $pill
        [void]$ui.RoomStrip.Children.Add($pill)
    }
}

# ---------- Ansicht ----------
function Toggle-Symbols { $state.symbols = -not [bool]$state.symbols; $miSymbols.IsChecked = [bool]$state.symbols; Save-State; if ($script:last) { Show-Data $script:last } }
function Toggle-Mode { $state.simple = -not [bool]$state.simple; Apply-View; Save-State; Apply-Lang }
function Apply-Simple {
    $sm = [bool]$state.simple
    $ui.BtnModeT.Text = $(if ($sm) { T 'mode_more' } else { T 'mode_simple' })
    $ui.BtnMode.ToolTip = (T 'mode_tip')
    $ui.TabLbl.Text = (T 'tab_lbl')
    $ui.TourOkT.Text = (T 'tour_ok')
    $script:tourMode = ''
    if ($sm -and -not $state.tourDone -and -not $script:compact) {
        $script:tourMode = 'tour'; $ui.TourH.Text = (T 'tour_h'); $ui.TourT.Text = (T 'tour_t')
    } elseif ($state.tourDone -and [string]$state.seenVer -ne $appVersion -and -not $script:compact) {
        if ($null -eq $script:newsText) {
            $script:newsText = ''
            try {
                $ent = @(Read-Changelog) | Where-Object { $_.ver -eq $appVersion } | Select-Object -First 1
                if ($ent) { $script:newsText = ((@($ent.lines) -join "`n") -replace "\*\*", "") }
            } catch {}
            if ($script:newsText.Length -gt 320) { $script:newsText = $script:newsText.Substring(0, 317) + '…' }
        }
        if ($script:newsText) { $script:tourMode = 'news'; $ui.TourH.Text = (T 'news_h' $appVersion); $ui.TourT.Text = $script:newsText }
        else { $state.seenVer = $appVersion }
    }
    if ($script:tourMode) { $ui.Tour.Visibility = 'Visible' } else { $ui.Tour.Visibility = 'Collapsed' }
    if ($script:compact) { return }
    $hide = $(if ($sm) { 'Collapsed' } else { 'Visible' })
    foreach ($n in 'GrpTiles', 'Peak', 'GrpFoot', 'SzBox', 'Time') { $ui.$n.Visibility = $hide }
    if ($sm) { $ui.WLine.Visibility = 'Collapsed'; $ui.WFull.Visibility = 'Collapsed' }
    elseif ($state.weatherOpen) { $ui.WLine.Visibility = 'Collapsed'; $ui.WFull.Visibility = 'Visible' } else { $ui.WLine.Visibility = 'Visible'; $ui.WFull.Visibility = 'Collapsed' }
    if ($sm) {
        $ui.Copy.Visibility = 'Collapsed'
        $ui.GrpUpd.Visibility = 'Visible'
        $ui.Headline.FontSize = 26; $ui.Detail.FontSize = 16; $ui.Level.FontSize = 28; $ui.Trend.FontSize = 14
        $ui.TabArr.Visibility = 'Collapsed'; $ui.TabLbl.Visibility = 'Visible'; $ui.Tab.Height = 170; $ui.Tab.Width = 34
    } else {
        $ui.Copy.Visibility = 'Visible'; $ui.GrpUpd.Visibility = 'Visible'
        $ui.Headline.FontSize = 22; $ui.Detail.FontSize = 13; $ui.Level.FontSize = 24; $ui.Trend.FontSize = 12
        $ui.TabArr.Visibility = 'Visible'; $ui.TabLbl.Visibility = 'Collapsed'; $ui.Tab.Height = 120; $ui.Tab.Width = 28
    }
}
function Apply-View {
    $scale = 1.0
    switch ($state.size) { 'S' { $scale = 0.82 } 'L' { $scale = 1.2 } 'XL' { $scale = 1.45 } default { $scale = 1.0 } }
    $ui.Scaler.LayoutTransform = New-Object Windows.Media.ScaleTransform($scale, $scale)
    $ui.Ver.Text = $version
    if ($state.drawerOpen -and -not ($state.size -eq 'C')) { $ui.Card.CornerRadius = New-Object Windows.CornerRadius(24, 0, 0, 24); $ui.Band.CornerRadius = New-Object Windows.CornerRadius(22, 0, 0, 0) } else { $ui.Card.CornerRadius = New-Object Windows.CornerRadius(24); $ui.Band.CornerRadius = New-Object Windows.CornerRadius(22, 22, 0, 0) }
    foreach ($k in 'S', 'M', 'L', 'C', 'P') { $ui.('Sz' + $k).Foreground = Brush '#FFC0BCE0'; $ui.('Sz' + $k).FontWeight = 'Normal'; $ui.('SzB' + $k).Background = Brush '#00000000' }
    if ($state.size -ne 'XL') { $ui.('Sz' + $state.size).Foreground = Brush '#FFFFFFFF'; $ui.('Sz' + $state.size).FontWeight = 'Bold'; $ui.('SzB' + $state.size).Background = Brush '#FF5A5598' }
    $script:compact = ($state.size -eq 'C' -or $state.size -eq 'P')
    if ($state.size -eq 'P') { $ui.Card.Visibility = 'Collapsed'; $ui.Pill.Visibility = 'Visible' } else { $ui.Card.Visibility = 'Visible'; $ui.Pill.Visibility = 'Collapsed' }
    if ($script:compact) { $ui.Details.Visibility = 'Collapsed'; $ui.Detail.Visibility = 'Collapsed'; $ui.Drawer.Visibility = 'Collapsed'; $ui.Tab.Visibility = 'Collapsed' }
    else {
        $ui.Details.Visibility = 'Visible'; $ui.Detail.Visibility = 'Visible'
        if ($state.weatherOpen) { $ui.WLine.Visibility = 'Collapsed'; $ui.WFull.Visibility = 'Visible' } else { $ui.WLine.Visibility = 'Visible'; $ui.WFull.Visibility = 'Collapsed' }
        if ($state.drawerOpen) { $ui.Drawer.Visibility = 'Visible'; $ui.Tab.Visibility = 'Collapsed' } else { $ui.Drawer.Visibility = 'Collapsed'; $ui.Tab.Visibility = 'Visible' }
    }
    Apply-Simple
    if ($script:helpOpen) { $ui.Help.Visibility = 'Visible'; $ui.Card.Visibility = 'Collapsed'; $ui.Pill.Visibility = 'Collapsed'; $ui.Drawer.Visibility = 'Collapsed'; $ui.Tab.Visibility = 'Collapsed' } else { $ui.Help.Visibility = 'Collapsed' }
    if ($scale -eq 1.0) { [System.Windows.Media.TextOptions]::SetTextFormattingMode($win, [System.Windows.Media.TextFormattingMode]::Display) } else { [System.Windows.Media.TextOptions]::SetTextFormattingMode($win, [System.Windows.Media.TextFormattingMode]::Ideal) }
    $win.UpdateLayout()
    # Bildschirmgrenzen über alle Monitore (nicht nur den Hauptmonitor)
    $vl = [System.Windows.SystemParameters]::VirtualScreenLeft; $vt = [System.Windows.SystemParameters]::VirtualScreenTop
    $vr = $vl + [System.Windows.SystemParameters]::VirtualScreenWidth; $vb = $vt + [System.Windows.SystemParameters]::VirtualScreenHeight
    if ($win.Left + $win.ActualWidth -gt $vr) { $win.Left = [Math]::Max($vl, $vr - $win.ActualWidth - 6) }
    if ($win.Top + $win.ActualHeight -gt $vb) { $win.Top = [Math]::Max($vt, $vb - $win.ActualHeight - 6) }
}

function Get-DayScore([string]$room) {
    if (-not $state.hist.ContainsKey($room)) { return $null }
    $mid = [int][DateTimeOffset]::new((Get-Date).Date).ToUnixTimeSeconds()
    $n = 0; $good = 0
    foreach ($e in @($state.hist[$room])) {
        $f = ([string]$e).Split(':')
        if ($f.Count -lt 2 -or [int]$f[0] -lt $mid) { continue }
        $n++; if ([int]$f[1] -lt 1000) { $good++ }
    }
    if ($n -lt 20) { return $null }
    return [int][Math]::Round(100.0 * $good / $n)
}
function Get-WeekScore([string]$room) {
    if (-not $state.hist7.ContainsKey($room)) { return $null }
    $n = 0; $good = 0
    foreach ($e in @($state.hist7[$room])) {
        $f = ([string]$e).Split(':')
        if ($f.Count -lt 2) { continue }
        $n++; if ([int]$f[1] -lt 1000) { $good++ }
    }
    if ($n -lt 72) { return $null }
    return [int][Math]::Round(100.0 * $good / $n)
}
function Get-Symbol([string]$lv) {
    if (-not $state.symbols) { return '' }
    switch ($lv) { 'gut' { return '✓ ' } 'mittel' { return '! ' } 'schlecht' { return '✕ ' } default { return '' } }
}
function Get-LevelText([string]$lv) {
    $t = ''
    switch ($lv) { 'gut' { $t = (T 'lv_good') } 'mittel' { $t = (T 'lv_mid') } 'schlecht' { $t = (T 'lv_bad') } }
    if ($t) { return ((Get-Symbol $lv) + $t) }
    return ''
}
function Get-HouseFace($rooms) {
    $rr = @($rooms)
    if (@($rr | Where-Object { [string]$_.level -eq 'schlecht' }).Count -gt 0) { return [char]::ConvertFromUtf32(0x1F637) }
    if (@($rr | Where-Object { [string]$_.level -eq 'mittel' }).Count -gt 0) { return [char]::ConvertFromUtf32(0x1F610) }
    if ($rr.Count -gt 0) { return [char]::ConvertFromUtf32(0x1F642) }
    return ''
}
function Get-HouseText($rooms) {
    $rr = @($rooms); $n = $rr.Count
    if ($n -eq 0) { return '' }
    $b = @($rr | Where-Object { [string]$_.level -eq 'schlecht' }).Count
    $m = @($rr | Where-Object { [string]$_.level -eq 'mittel' }).Count
    if ($b -gt 0) { return (T 'house_bad' $b $n) }
    if ($m -gt 0) { return (T 'house_mid' $m $n) }
    return (T 'house_ok' 0 $n)
}
function Update-HouseTitle($d) {
    try {
        $h = Get-HouseText $d.rooms
        $fc = Get-HouseFace $d.rooms
        $win.Title = $(if ($fc) { $fc + ' ' } else { '' }) + $(if ($h) { 'Luftwächter · ' + $h } else { 'Luftwächter' })
        [System.Windows.Automation.AutomationProperties]::SetName($ui.Card, (T 'sr_card' ([string]$d.room.name) (Get-LevelText ([string]$d.level)) ([string]$d.headline)))
    } catch { Write-Log ('Titel: ' + $_.Exception.Message) }
}
function Apply-Window {
    try {
        $win.Opacity = (Get-TargetOpacity $win.IsMouseOver)
        $win.ShowInTaskbar = ([bool]$state.taskbar -or -not [bool]$state.tray)
    } catch { Write-Log ('Fenster: ' + $_.Exception.Message) }
}
function Get-TargetOpacity([bool]$hover) {
    if ($hover -and [bool]$state.hoverFull) { return 1.0 }
    return [double]$state.opacity
}
$script:settingKeys = @('theme', 'lang', 'sound', 'popup', 'tray', 'simple', 'topmost', 'opacity', 'locked', 'taskbar', 'hoverFull', 'quietOn', 'quietFrom', 'quietTo', 'symbols', 'reduceMotion', 'emojiFaces')
function Export-Settings([string]$path) {
    try {
        $o = [ordered]@{ app = $appName; version = $appVersion }
        foreach ($k in $script:settingKeys) { $o[$k] = $state[$k] }
        ($o | ConvertTo-Json -Depth 3) | Set-Content -Path $path -Encoding UTF8
        return $true
    } catch { Write-Log ('Sicherung: ' + $_.Exception.Message); return $false }
}
function Import-Settings([string]$path) {
    try {
        $s = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
        if ([string]$s.app -ne $appName) { return $false }
        if (@('auto', 'day', 'night') -contains [string]$s.theme) { $state.theme = [string]$s.theme }
        if (@('de', 'en') -contains [string]$s.lang) { $state.lang = [string]$s.lang }
        foreach ($k in 'sound', 'popup', 'tray', 'simple', 'topmost', 'locked', 'taskbar', 'hoverFull', 'quietOn', 'symbols', 'reduceMotion', 'emojiFaces') { if ($null -ne $s.$k) { $state[$k] = [bool]$s.$k } }
        foreach ($k in 'quietFrom', 'quietTo') { if ($null -ne $s.$k -and [int]$s.$k -ge 0 -and [int]$s.$k -le 23) { $state[$k] = [int]$s.$k } }
        if ($null -ne $s.opacity -and [double]$s.opacity -ge 0.5 -and [double]$s.opacity -le 1.0) { $state.opacity = [double]$s.opacity }
        return $true
    } catch { Write-Log ('Wiederherstellen: ' + $_.Exception.Message); return $false }
}
function Step-Opacity {
    $state.opacity = $(if ([double]$state.opacity -gt 0.9) { 0.85 } elseif ([double]$state.opacity -gt 0.75) { 0.7 } else { 1.0 })
    Apply-Window; Save-State; Apply-Lang
}
function Test-Autostart { return [bool](Test-Path $startupLnk) }
function Set-Autostart([bool]$on) {
    try {
        if ($on) {
            $vbs = Join-Path $dir 'Start.vbs'
            if (-not (Test-Path $vbs)) { return $false }
            $sh = New-Object -ComObject WScript.Shell
            $lnk = $sh.CreateShortcut($startupLnk)
            $lnk.TargetPath = 'wscript.exe'
            $lnk.Arguments = '"' + $vbs + '"'
            $lnk.WorkingDirectory = $dir
            $lnk.Save()
        } else { Remove-Item -Force $startupLnk -ErrorAction SilentlyContinue }
        return $true
    } catch { Write-Log ('Autostart: ' + $_.Exception.Message); return $false }
}
function Get-WidgetBitmap {
    $el = $ui.Scaler
    $old = $el.LayoutTransform
    try {
        # The widget is scaled with a layout transform; measure and draw it at its natural size, then draw at (scale x 2) for a sharp picture.
        $s = 1.0; try { $s = [double]$old.Value.M11 } catch {}
        if ($s -lt 0.5 -or $s -gt 4) { $s = 1.0 }
        $el.LayoutTransform = [System.Windows.Media.Transform]::Identity
        $el.UpdateLayout()
        $w = [double]$el.ActualWidth; $h = [double]$el.ActualHeight
        if ($w -lt 10 -or $h -lt 10) {
            $el.Measure((New-Object System.Windows.Size 700, 2000)); $w = [double]$el.DesiredSize.Width; $h = [double]$el.DesiredSize.Height
            $el.Arrange((New-Object System.Windows.Rect 0, 0, $w, $h)); $el.UpdateLayout()
        }
        if ($w -lt 10 -or $h -lt 10) { return $null }
        $k = 2.0 * $s
        $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap ([int][Math]::Ceiling(($w + 32) * $k)), ([int][Math]::Ceiling(($h + 32) * $k)), 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
        $dv = New-Object System.Windows.Media.DrawingVisual
        $dc = $dv.RenderOpen()
        $dc.PushTransform((New-Object System.Windows.Media.ScaleTransform $k, $k))
        # fixed frame with room for the glow: without it the picture is stretched to whatever the brush finds
        $vbr = New-Object System.Windows.Media.VisualBrush $el; $vbr.ViewboxUnits = 'Absolute'; $vbr.Viewbox = New-Object System.Windows.Rect -16, -16, ($w + 32), ($h + 32); $vbr.Stretch = 'Fill'
        $dc.DrawRectangle($vbr, $null, (New-Object System.Windows.Rect 0, 0, ($w + 32), ($h + 32)))
        $dc.Pop(); $dc.Close()
        $rtb.Render($dv)
        return $rtb
    } catch { Write-Log ('Bild: ' + $_.Exception.Message); return $null }
    finally { $el.LayoutTransform = $old; try { $el.UpdateLayout() } catch {} }
}
function Save-WidgetPicture([string]$folder) {
    $bmp = Get-WidgetBitmap
    if (-not $bmp) { return $null }
    try {
        if (-not $folder) { $folder = [Environment]::GetFolderPath('MyPictures') }
        if (-not (Test-Path $folder)) { New-Item -ItemType Directory -Force -Path $folder | Out-Null }
        $path = Join-Path $folder ('Luftwaechter-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.png')
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [System.IO.File]::Create($path)
        try { $enc.Save($fs) } finally { $fs.Dispose() }
        return $path
    } catch { Write-Log ('Bild speichern: ' + $_.Exception.Message); return $null }
}
function Copy-WidgetPicture {
    $bmp = Get-WidgetBitmap
    if ($bmp) { try { [System.Windows.Clipboard]::SetImage($bmp); return $true } catch { Write-Log ('Bild kopieren: ' + $_.Exception.Message) } }
    return $false
}
function Get-AboutText { return ((T 'about_t' $appVersion) -replace '\\n', [Environment]::NewLine) }
function Get-ConfigWarnings {
    $w = @()
    try {
        if ($cfg.refreshSeconds -and (([int]$cfg.refreshSeconds -lt 2) -or ([int]$cfg.refreshSeconds -gt 10))) { $w += 'refreshSeconds is outside 2-10 and is limited' }
        if ($cfg.updateCheckMinutes -and (([int]$cfg.updateCheckMinutes -lt 15) -or ([int]$cfg.updateCheckMinutes -gt 1440))) { $w += 'updateCheckMinutes is outside 15-1440 and is limited' }
        if ($cfg.haUrl -and ([string]$cfg.haUrl -notmatch '^https?://')) { $w += 'haUrl does not start with http:// or https://' }
        if ($cfg.url -and ([string]$cfg.url -notmatch '^https?://')) { $w += 'url does not start with http:// or https://' }
    } catch { $w += 'config.json has a value of the wrong type' }
    if ($state.quietOn -and [int]$state.quietFrom -eq [int]$state.quietTo) { $w += 'quiet hours start and end are the same hour, so they never apply' }
    return $w
}
function Get-Diagnostics {
    $mode = $(if ($state.demo) { 'demo' } elseif ($script:haMode) { 'home-assistant' } else { 'url' })
    $lines = @(
        ('Luftwächter ' + $appVersion),
        ('PowerShell ' + $PSVersionTable.PSVersion.ToString() + ' · ' + [Environment]::OSVersion.VersionString),
        ('Mode: ' + $mode + ' · language: ' + [string]$state.lang + ' · size: ' + [string]$state.size),
        ('Rooms: ' + @($script:rooms).Count + ' · failed updates in a row: ' + [string]$script:fails),
        ('Time: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm') + ' · time zone: ' + [TimeZoneInfo]::Local.Id),
        ('Autostart: ' + (Test-Path $startupLnk) + ' · Home Assistant set up: ' + [bool]$script:haMode + ' · tray: ' + [string]$state.tray + ' · quiet: ' + (Test-Snooze)),
        ('Window: opacity ' + [string]$state.opacity + ' · locked: ' + [string]$state.locked + ' · taskbar: ' + [string]$state.taskbar + ' · opaque on hover: ' + [string]$state.hoverFull),
        ('Quiet hours: ' + $(if ($state.quietOn) { [string]$state.quietFrom + '-' + [string]$state.quietTo } else { 'off' }) + ' · alerts logged: ' + @($state.alerts).Count),
        ('Running: ' + $(try { [int]((Get-Date) - $script:startedAt).TotalMinutes } catch { 0 }) + ' min · last good update: ' + $(if ($script:lastOkAt) { $script:lastOkAt.ToString('HH:mm:ss') } else { 'none' }) + ' · theme: ' + [string]$state.theme),
        ('Display options: shapes ' + [string]$state.symbols + ' · reduce motion: ' + [string]$state.reduceMotion + ' · emoji faces: ' + [string]$state.emojiFaces),
        ('Window options: snap ' + [string]$state.snap + ' · start hidden: ' + [string]$state.startHidden),
        ('Files: settings ' + $(try { [int]((Get-Item $stateFile).Length / 1KB) } catch { 0 }) + ' KB · log ' + $(try { [int]((Get-Item $logFile).Length / 1KB) } catch { 0 }) + ' KB · history rooms ' + @($state.hist.Keys).Count),
        ('Config warnings: ' + $(if (@(Get-ConfigWarnings).Count) { (@(Get-ConfigWarnings) -join '; ') } else { 'none' })),
        ('Last error: ' + $(if ($script:lastErr) { ([string]$script:lastErr -replace 'https?://\S+', '<address>') } else { 'none' })),
        '--- log (last 20 lines) ---'
    )
    try { if (Test-Path $logFile) { $lines += @(Get-Content $logFile -Tail 20 -Encoding UTF8) } } catch {}
    return ($lines -join [Environment]::NewLine)
}
function Copy-Diagnostics {
    try { $script:lastDiag = Get-Diagnostics; [System.Windows.Clipboard]::SetText($script:lastDiag) } catch { Write-Log ('Diagnose: ' + $_.Exception.Message) }
}
function Copy-AllRooms {
    try {
        if (-not $script:rooms -or @($script:rooms).Count -eq 0) { return }
        $parts = @('Luftwächter · ' + (Get-Date).ToString('dd.MM.yyyy HH:mm') + ' · ' + (Get-HouseText $script:rooms))
        foreach ($r in @($script:rooms)) {
            $co = ''; if ($r.co2) { $co = ' · ' + [string]$r.co2 + ' ppm' }
            $parts += ([string]$r.name + $co + ' · ' + (Get-LevelText ([string]$r.level)))
        }
        $script:lastCopyAll = ($parts -join [Environment]::NewLine)
        [System.Windows.Clipboard]::SetText($script:lastCopyAll)
    } catch { Write-Log ('Alle kopieren: ' + $_.Exception.Message) }
}
function Select-RoomIndex([int]$i) {
    $keys = @($script:rooms | ForEach-Object { [string]$_.key })
    if ($i -lt 0 -or $i -ge $keys.Count -or $keys[$i] -eq [string]$state.room) { return }
    $state.room = $keys[$i]
    $script:ventEnd = $null; $script:prevOpen = $null; $script:sumText = ''; $script:lastAction = $null; $script:devSig = ''; $script:openSince = $null
    Save-State; Update-Widget
}
function Copy-Readings {
    try {
        $d = $script:last; if (-not $d) { return }
        $parts = @('Luftwächter · ' + [string]$d.room.name + ' · ' + (Get-Date).ToString('dd.MM.yyyy HH:mm'))
        foreach ($v in @($d.values)) { $parts += ([string]$v.key + ': ' + [string]$v.value + ' ' + [string]$v.unit) }
        $parts += [string]$d.headline
        [System.Windows.Clipboard]::SetText(($parts -join [Environment]::NewLine))
        $script:lastCopy = ($parts -join [Environment]::NewLine)
    } catch { Write-Log ('Kopieren: ' + $_.Exception.Message) }
}
function Export-History {
    try {
        $rn = @{}
        foreach ($r in @($script:rooms)) { $rn[[string]$r.key] = [string]$r.name }
        $de = ($state.lang -ne 'en')
        $hdr = $(if ($de) { 'Zeit;Raum;CO2 ppm;Feinstaub ug/m3;Temperatur C;Luftfeuchte %' } else { 'Time;Room;CO2 ppm;Fine dust ug/m3;Temperature C;Humidity %' })
        $lines = New-Object System.Collections.Generic.List[string]
        $lines.Add($hdr)
        foreach ($k in @($state.hist7.Keys)) {
            $nm = $(if ($rn.ContainsKey($k)) { $rn[$k] } else { $k })
            foreach ($e in @($state.hist7[$k])) {
                $f = ([string]$e).Split(':')
                if ($f.Count -lt 2) { continue }
                $t = [DateTimeOffset]::FromUnixTimeSeconds([int64]$f[0]).LocalDateTime.ToString('yyyy-MM-dd HH:mm')
                $row = @($t, $nm, $f[1], $(if ($f.Count -gt 2) { $f[2] } else { '' }), $(if ($f.Count -gt 3) { $f[3] } else { '' }), $(if ($f.Count -gt 4) { $f[4] } else { '' }))
                if ($de) { for ($i = 2; $i -lt 6; $i++) { $row[$i] = ([string]$row[$i]).Replace('.', ',') } }
                $lines.Add(($row -join ';'))
            }
        }
        $docs = [Environment]::GetFolderPath('MyDocuments')
        $file = Join-Path $docs ('Luftwaechter-Verlauf-' + (Get-Date).ToString('yyyyMMdd-HHmm') + '.csv')
        [System.IO.File]::WriteAllLines($file, $lines, (New-Object System.Text.UTF8Encoding($true)))
        $script:lastExport = $file
        if (-not $SmokeTest) { Start-Process 'explorer.exe' -ArgumentList ('/select,"' + $file + '"') }
    } catch { Write-Log ('Export: ' + $_.Exception.Message) }
}
$script:snoozeUntil = $null
try { if ($state.snooze) { $sn0 = [datetime]::Parse([string]$state.snooze, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind); if ($sn0 -gt (Get-Date)) { $script:snoozeUntil = $sn0 } } } catch {}
function Set-Snooze([string]$mode) {
    if ($mode -eq 'off') { $script:snoozeUntil = $null }
    elseif ($mode -eq 'morning') { $t0 = (Get-Date).Date.AddHours(7); if ($t0 -le (Get-Date).AddMinutes(30)) { $t0 = $t0.AddDays(1) }; $script:snoozeUntil = $t0 }
    else { $script:snoozeUntil = (Get-Date).AddHours(1) }
    $state.snooze = $(if ($script:snoozeUntil) { $script:snoozeUntil.ToString('o') } else { '' })
    Save-State; Apply-Lang; if ($script:last) { Show-Data $script:last }
}
function Toggle-Snooze { if (Test-Snooze) { Set-Snooze 'off' } else { Set-Snooze 'hour' } }
function Clamp-ToScreen {
    $vl = [System.Windows.SystemParameters]::VirtualScreenLeft; $vt = [System.Windows.SystemParameters]::VirtualScreenTop
    $vr = $vl + [System.Windows.SystemParameters]::VirtualScreenWidth; $vb = $vt + [System.Windows.SystemParameters]::VirtualScreenHeight
    $w1 = [Math]::Max($win.ActualWidth, 120); $h1 = [Math]::Max($win.ActualHeight, 60)
    $moved = $false
    if ($win.Left + $w1 -lt $vl + 60 -or $win.Left -gt $vr - 60 -or $win.Top + $h1 -lt $vt + 40 -or $win.Top -gt $vb - 40) {
        $w0 = [System.Windows.SystemParameters]::WorkArea
        $win.Left = [Math]::Max($w0.Left, $w0.Right - $w1 - 20); $win.Top = $w0.Top + 20; $moved = $true
    }
    return $moved
}
function Test-Snooze { return ($null -ne $script:snoozeUntil -and (Get-Date) -lt $script:snoozeUntil) }
function Test-QuietHours([datetime]$now = (Get-Date)) {
    if (-not $state.quietOn) { return $false }
    $h = $now.Hour; $a = [int]$state.quietFrom; $b = [int]$state.quietTo
    if ($a -eq $b) { return $false }
    if ($a -lt $b) { return ($h -ge $a -and $h -lt $b) }
    return ($h -ge $a -or $h -lt $b)
}
function Test-Quiet { return ((Test-Snooze) -or (Test-QuietHours)) }
function Step-Quiet {
    $f = [int]$state.quietFrom; $t = [int]$state.quietTo
    if (-not $state.quietOn) { $state.quietOn = $true; $state.quietFrom = 22; $state.quietTo = 7 }
    elseif ($f -eq 22 -and $t -eq 7) { $state.quietFrom = 23; $state.quietTo = 6 }
    elseif ($f -eq 23 -and $t -eq 6) { $state.quietFrom = 21; $state.quietTo = 8 }
    elseif ($f -eq 21 -and $t -eq 8) { $state.quietFrom = 20; $state.quietTo = 9 }
    else { $state.quietOn = $false }
    Save-State; Apply-Lang
}
function Add-AlertLog([string]$act, [string]$headline) {
    try {
        $line = (Get-Date).ToString('dd.MM. HH:mm') + '  ' + $(if ($act -eq 'oeffnen') { '▲ ' } else { '▼ ' }) + $headline
        $state.alerts = @(@($line) + @($state.alerts) | Select-Object -First 15)
        Update-AlertHeader
    } catch { Write-Log ('Alarmliste: ' + $_.Exception.Message) }
}
function Update-AlertHeader {
    $n = @($state.alerts).Count
    $miAlerts.Header = (T 'm_alerts') + $(if ($n -gt 0) { ' (' + $n + ')' } else { '' })
}
function Clear-Alerts { $state.alerts = @(); Update-AlertHeader; Save-State }
function Get-DefaultSettings { return @{ theme = 'auto'; sound = $true; popup = $true; tray = $true; simple = $true; topmost = $false; opacity = 1.0; locked = $false; taskbar = $true; hoverFull = $true; quietOn = $true; quietFrom = 22; quietTo = 7; symbols = $false; reduceMotion = $false; emojiFaces = $false; snap = $true; startHidden = $false } }
function Reset-Settings {
    try {
        $f = Join-Path $stateDir 'settings-before-reset.json'
        if (-not (Export-Settings $f)) { return $false }
        $def = Get-DefaultSettings
        foreach ($k in $def.Keys) { $state[$k] = $def[$k] }
        $state.topmostSet = $false; $state.snooze = ''
        $win.Topmost = $false
        return $true
    } catch { Write-Log ('Zurücksetzen: ' + $_.Exception.Message); return $false }
}
function Sync-MenuChecks {
    $miPop.IsChecked = [bool]$state.popup; $miTray.IsChecked = [bool]$state.tray; $miSound.IsChecked = [bool]$state.sound; $miTop.IsChecked = [bool]$state.topmost
    $miLock.IsChecked = [bool]$state.locked; $miTaskbar.IsChecked = [bool]$state.taskbar; $miHover.IsChecked = [bool]$state.hoverFull
    $miSnap.IsChecked = [bool]$state.snap; $miStartHid.IsChecked = [bool]$state.startHidden; $miSymbols.IsChecked = [bool]$state.symbols; $miMotion.IsChecked = [bool]$state.reduceMotion; $miFaces.IsChecked = [bool]$state.emojiFaces
}
function Hide-Widget {
    if ($state.tray -and $script:tray) { $win.Hide(); return $true }
    $win.WindowState = 'Minimized'; return $false
}
function Show-Alerts {
    try {
        $txt = $(if (@($state.alerts).Count -eq 0) { T 'alerts_none' } else { (@($state.alerts) -join [Environment]::NewLine) })
        [void][System.Windows.MessageBox]::Show($txt, (T 'alerts_title'))
    } catch { Write-Log ('Alarme: ' + $_.Exception.Message) }
}
function Send-TestAlert {
    try {
        [System.Media.SystemSounds]::Asterisk.Play()
        if ($script:tray) { $script:tray.ShowBalloonTip(5000, (T 'test_title'), (T 'test_body'), [System.Windows.Forms.ToolTipIcon]::Info) }
        else { [void][System.Windows.MessageBox]::Show((T 'test_body'), (T 'test_title')) }
    } catch { Write-Log ('Testalarm: ' + $_.Exception.Message) }
}
function Show-Data($d) {
    $script:rooms = @($d.rooms)
    if ([string]$script:lastShownRoom -ne [string]$d.room.key) { if ($script:lastShownRoom) { Fade-In $ui.Panel; Fade-In $ui.Arc }; $script:lastShownRoom = [string]$d.room.key }
    foreach ($r0 in $script:rooms) { if ($r0.color) { $r0.color = (Convert-Color ([string]$r0.color)) } }
    if ($d.colors) { $d.colors = @($d.colors | ForEach-Object { Convert-Color ([string]$_) }) }
    if ($d.color) { $d.color = (Convert-Color ([string]$d.color)) }
    Build-Strip
    Show-Family $d.guardians
    $ui.TitleTag.Text = $(if (Test-Snooze) { T 'quiet_tag' ($script:snoozeUntil.ToString('HH:mm')) } else { Get-Tagline })
    Update-HouseTitle $d
    if (-not $state.room -and $d.room.key) { $state.room = [string]$d.room.key }
    $col = [string]$d.color
    $b = Brush $col
    $ui.Card.BorderBrush = $b
    $ui.Tab.BorderBrush = $b; $ui.Drawer.BorderBrush = $b
    $ui.Glow.Color = ([Windows.Media.ColorConverter]::ConvertFromString($col))
    if (-not $script:themeBg) { $script:themeBg = '#FF1A1931' }
    $ui.Card.Background = Brush $script:themeBg; $ui.Drawer.Background = Brush $script:themeBg
    $ui.Panel.Background = Brush (Blend-Hex $col 0.2)
    $ui.Level.Foreground = $b
    $ui.RoomSub.Text = [string]$d.room.name
    $ui.DrawerTitle.Text = (T 'dev_title') + [string]$d.room.name
    $lvl = (T 'no_vals'); $face = [char]::ConvertFromUtf32(0x1F914)
    switch ([string]$d.level) {
        'gut'      { $lvl = (T 'lv_good');      $face = [char]::ConvertFromUtf32(0x1F60A) }
        'mittel'   { $lvl = (T 'lv_mid');   $face = [char]::ConvertFromUtf32(0x1F610) }
        'schlecht' { $lvl = (T 'lv_bad'); $face = [char]::ConvertFromUtf32(0x1F61F) }
    }
    $ui.Level.Text = ((Get-Symbol ([string]$d.level)) + $lvl); Set-FaceView ([string]$d.level) $face
    $ui.Pill.BorderBrush = $b; $ui.PillDot.Foreground = $b
    $ui.PillText.Text = [string]$d.room.name + ' · ' + $(if ($d.values -and $d.values[0].value) { [string]$d.values[0].value + ' ppm' } else { (T 'pill_no') })

    $co2 = $null
    $tmp = 0.0
    if ([double]::TryParse((([string]$d.values[0].value) -replace ',', '.'), [Globalization.NumberStyles]::Float, $inv, [ref]$tmp)) { $co2 = $tmp }
    if ($null -ne $co2) { Set-Ring ((2000.0 - $co2) / 1600.0) $b } else { Set-Ring 0.06 (Brush $grey) }
    $ex = @('', '', '')
    $vals = @($d.values)
    for ($j = 1; $j -le 3; $j++) {
        if ($vals.Count -gt $j) { $t2 = 0.0; if ([double]::TryParse((([string]$vals[$j].value) -replace ',', '.'), [Globalization.NumberStyles]::Float, $inv, [ref]$t2)) { $ex[$j - 1] = $t2.ToString('0.##', $inv) } }
    }
    Add-Hist ([string]$d.room.key) $co2 $ex
    $trTxt = Get-Trend ([string]$d.room.key)
    $fc = Get-Forecast ([string]$d.room.key) $co2
    if ($fc) { $trTxt = ($trTxt + "`n" + $fc).Trim() }
    $ui.Trend.Text = $trTxt
    $ui.Peak.Text = Get-Peak ([string]$d.room.key)
    Show-Spark ([string]$d.room.key) $col

    $isOpen = ([string]$d.window -eq 'offen')
    if ($isOpen) { $ui.IcOpen.Visibility = 'Visible'; $ui.IcClosed.Visibility = 'Collapsed'; Set-IconColor $ui.IcOpen $b }
    else { $ui.IcOpen.Visibility = 'Collapsed'; $ui.IcClosed.Visibility = 'Visible'; Set-IconColor $ui.IcClosed $b }

    $script:curCo2 = $co2
    if ($null -ne $script:prevOpen) {
        if ($isOpen -and -not $script:prevOpen) { $script:ventStartCo2 = $co2 }
        if ((-not $isOpen) -and $script:prevOpen) { Set-Summary $script:ventStartCo2 $co2; $script:ventStartCo2 = $null }
    }
    $script:prevOpen = $isOpen
    if ($isOpen) { if ((-not $script:openSince) -or ($script:openRoom -ne $d.room.key)) { $script:openSince = Get-Date; $script:openRoom = [string]$d.room.key } } else { $script:openSince = $null }
    $detail = [string]$d.detail
    $ui.BarTrack.Visibility = 'Collapsed'
    if ($isOpen -and $script:openSince -and ([string]$d.action -eq 'offen_lassen') -and $d.ventMin) {
        $el = ((Get-Date) - $script:openSince).TotalMinutes
        $rem = [Math]::Ceiling([double]$d.ventMin - $el)
        if ($rem -gt 0) { $detail = (T 'rem' ([int]$rem)) } else { $detail = (T 'vent_ok') }
        $ui.BarTrack.Visibility = 'Visible'
        $frac = [Math]::Min(1.0, [Math]::Max(0.03, $el / [double]$d.ventMin))
        $ui.BarFill.Width = [Math]::Max(4, $frac * 190)
        $ui.BarFill.Background = $b
    }
    $ui.Headline.Text = [string]$d.headline
    $ui.Detail.Text = $detail
    $ds = $null
    if ($state.simple -and -not $script:compact) { $ds = Get-DayScore ([string]$d.room.key) }
    if ($null -ne $ds) {
        $k = $(if ($ds -ge 90) { 'day_good' } elseif ($ds -ge 70) { 'day_ok' } else { 'day_low' })
        $wk = Get-WeekScore ([string]$d.room.key)
        $ui.DayScore.Text = (T $k $ds) + $(if ($null -ne $wk) { T 'week_tag' $wk } else { '' }); $ui.DayScore.Visibility = 'Visible'
    } else { $ui.DayScore.Visibility = 'Collapsed' }
    # Lüftungs-Timer (per Tippen auf die Rat-Fläche), vor allem für Räume ohne Fensterkontakt
    $actNow = [string]$d.action
    if ($script:ventEnd -and -not $isOpen) {
        $remMin = ($script:ventEnd - (Get-Date)).TotalMinutes
        $ui.BarTrack.Visibility = 'Visible'
        $ui.BarFill.Background = $b
        if ($remMin -gt 0) {
            $ui.Headline.Text = (T 'vent_run')
            $ui.Detail.Text = (T 'vent_left' ([int][Math]::Ceiling($remMin)))
            $ui.BarFill.Width = [Math]::Max(4, [Math]::Min(1.0, 1.0 - $remMin / [double]$script:ventLen) * 190)
        } else {
            if (-not $script:ventDone) {
                $script:ventDone = $true; $script:ventDoneAt = Get-Date
                Set-Summary $script:ventStartCo2 $co2; $script:ventStartCo2 = $null
                if ($state.sound -and -not (Test-Quiet)) { try { [System.Media.SystemSounds]::Exclamation.Play() } catch {} }
            }
            $ui.Headline.Text = (T 'vent_close')
            $ui.Detail.Text = (T 'vent_over')
            $ui.BarFill.Width = 190
            if (((Get-Date) - $script:ventDoneAt).TotalMinutes -gt 3) { $script:ventEnd = $null; $script:ventDone = $false }
        }
    } elseif ($actNow -eq 'oeffnen' -and -not $isOpen) {
        $ui.Detail.Text = $detail + (T 'tap_timer')
    }

    $short = @('CO₂', (T 'k_pm'), (T 'k_t'), (T 'k_h'))
    for ($i = 0; $i -lt 4; $i++) {
        $v = $d.values[$i]; $n = $i + 1
        $ui.('V' + $n).Text = [string]$v.value
        $ui.('K' + $n).Text = $short[$i] + ' ' + [string]$v.unit
        if ($null -ne $v.level) { $ui.('D' + $n).Fill = Brush ([string]$d.colors[[int]$v.level]) } else { $ui.('D' + $n).Fill = Brush $grey }
    }

    if ((Get-Date) -lt $script:sumUntil -and $script:sumText) { $ui.Peak.Text = $script:sumText }

    # Wetter
    $o = $d.outside
    if ($o -and $o.temp) {
        $ui.WLineText.Text = ([string]$o.icon) + '  ' + [string]$o.temp + ' °C  ' + [string]$o.cond + '  ·  ' + [string]$o.wind + ' km/h  ·  ' + [string]$o.hum + ' %'
        $ui.WIcon.Text = [string]$o.icon; $ui.WTemp.Text = [string]$o.temp + ' °C'; $ui.WCond.Text = [string]$o.cond
        $lab = @('Wind', (T 'w_hum'), (T 'w_cl'), (T 'w_pr'))
        $val = @(([string]$o.wind + ' km/h ' + [string]$o.windDir), ([string]$o.hum + ' %'), ([string]$o.cloud + ' %'), ([string]$o.press + ' hPa'))
        for ($i = 0; $i -lt 4; $i++) { $ui.('WK' + ($i + 1)).Text = $lab[$i]; $ui.('WV' + ($i + 1)).Text = $val[$i] }
        $ui.WTip.Text = [string]$o.tip
        $ui.WOut.Children.Clear()
        foreach ($q in @($o.out)) {
            $sp = New-Object Windows.Controls.StackPanel; $sp.HorizontalAlignment = 'Center'
            $t1 = New-Object Windows.Controls.TextBlock; $t1.Text = ([string]$q.h + ' h'); $t1.FontSize = 11; $t1.Foreground = Brush '#FFC8C5E6'; $t1.HorizontalAlignment = 'Center'
            $t2 = New-Object Windows.Controls.TextBlock; $t2.Text = [string]$q.ic; $t2.FontSize = 17; $t2.Foreground = Brush '#FFFFFFFF'; $t2.HorizontalAlignment = 'Center'; $t2.FontFamily = New-Object Windows.Media.FontFamily('Segoe UI Emoji')
            $t3 = New-Object Windows.Controls.TextBlock; $t3.Text = ([string]$q.tp + '°'); $t3.FontSize = 13; $t3.FontWeight = 'SemiBold'; $t3.Foreground = Brush '#FFFFFFFF'; $t3.HorizontalAlignment = 'Center'
            [void]$sp.Children.Add($t1); [void]$sp.Children.Add($t2); [void]$sp.Children.Add($t3)
            [void]$ui.WOut.Children.Add($sp)
        }
        if (@($o.out).Count -gt 0) { $ui.WOutB.Visibility = 'Visible' } else { $ui.WOutB.Visibility = 'Collapsed' }
    } else {
        $ui.WIcon.Text = ''; $ui.WTemp.Text = '–'; $ui.WCond.Text = ''; for ($i = 1; $i -le 4; $i++) { $ui.('WV' + $i).Text = '–' }
        $ui.WLineText.Text = (T 'w_na'); $ui.WTip.Text = (T 'w_na'); $ui.WOutB.Visibility = 'Collapsed' }

    $ui.Time.Text = [string]$d.updated
    if ($d.warn) { $ui.Footer.Text = [string]$d.warn; $ui.Footer.Foreground = Brush '#FFFFC857'; $ui.Footer.Cursor = 'Hand'; $ui.Footer.ToolTip = (Lx 'Ein Sensor liefert keine aktuellen Werte. Klick: Sensoren für diesen Raum wählen.' 'A sensor is not delivering current values. Click: choose sensors for this room.') }
    elseif ($null -ne $d.nsrc) { $ui.Footer.Text = (Lx ('Messwerte: ' + $d.nsrc + ' Sensoren · Home Assistant') ('Readings: ' + $d.nsrc + ' sensors · Home Assistant')); $ui.Footer.Foreground = Brush '#FFC0BCE0'; $ui.Footer.Cursor = 'Arrow'; $ui.Footer.ToolTip = $null }
    else { $ui.Footer.Text = (Get-FooterText); $ui.Footer.Foreground = Brush '#FFC0BCE0'; $ui.Footer.Cursor = 'Arrow' }

    # Geräte nur neu bauen, wenn sich etwas geändert hat
    $sig = (@($d.devices) | ForEach-Object { [string]$_.entity + ':' + [string]$_.state + ':' + [string]$_.target + ':' + [string]$_.detail }) -join '|'
    $sig = [string]$d.room.key + '#' + $sig
    if ($sig -ne $script:devSig) { $script:devSig = $sig; Build-Devices @($d.devices) }

    $script:pulse = ([string]$d.action -eq 'oeffnen')
    # sanfter Hinweiston, wenn sich der Rat ändert (nicht nachts, höchstens alle 30 Min)
    $act = [string]$d.action
    $h = (Get-Date).Hour
    if ($null -ne $script:lastAction -and $act -ne $script:lastAction -and ($act -eq 'oeffnen' -or $act -eq 'schliessen')) { Add-AlertLog $act ([string]$d.headline) }
    if ($state.sound -and -not (Test-Quiet) -and $null -ne $script:lastAction -and $act -ne $script:lastAction -and ($act -eq 'oeffnen' -or $act -eq 'schliessen') -and (((Get-Date) - $script:lastChime).TotalMinutes -gt 30)) {
        try { [System.Media.SystemSounds]::Asterisk.Play() } catch {}
        $script:lastChime = Get-Date
    }
    if ($state.popup -and -not (Test-Quiet) -and -not $state.topmost -and $null -ne $script:lastAction -and $act -ne $script:lastAction -and ($act -eq 'oeffnen' -or $act -eq 'schliessen') -and (((Get-Date) - $script:lastPop).TotalMinutes -gt 30)) {
        $script:lastPop = Get-Date
        $win.Topmost = $true
        $popTimer.Stop(); $popTimer.Start()
    }
    Update-Tray $d $act
    $script:lastAction = $act
    if ($script:haStarting -and -not $state.demo) { Show-Starting }
    Apply-View
}

function Show-Setup {
    $g = Brush $grey
    $ui.Card.BorderBrush = $g; $ui.Level.Text = '–'; $ui.Level.Foreground = $g; Set-FaceView 'unknown' ([char]::ConvertFromUtf32(0x1F527))
    $ui.PillText.Text = (T 'setup'); $ui.PillDot.Foreground = $g; Set-Ring 0.06 $g
    $ui.Panel.Background = Brush '#FF3B3862'; if ($script:haMode) { $ui.Headline.Text = (T 'ha_norooms'); $ui.Detail.Text = (T 'ha_norooms_d') } else { $ui.Headline.Text = (T 'setup'); $ui.Detail.Text = (T 'setup_d') }
    $ui.RoomSub.Text = ''; $ui.Time.Text = ''; $script:pulse = $false
}

# ---------- Home Assistant direkt: Räume, Messwerte und Geräte automatisch finden ----------
$script:HaTpl = @'
{%- set rooms = namespace(l=[]) -%}
{%- set lab = label_entities('airguard') -%}
{%- set own = integration_entities('luftwaechter') | list -%}
{%- for a in areas() -%}
{%- set es = namespace(l=[]) -%}
{%- for e in area_entities(a) -%}
{%- set dom = e.split('.')[0] -%}
{%- if states[e] is not none and e not in own -%}
{%- set dc = state_attr(e, 'device_class') -%}
{%- if (dom == 'sensor' and dc in ['carbon_dioxide', 'pm25', 'temperature', 'humidity']) or (dom == 'binary_sensor' and dc in ['window', 'opening', 'door']) or dom in ['light', 'switch', 'climate', 'cover', 'button'] -%}
{%- set inn = namespace(p=false, r=false) -%}
{%- if dom == 'sensor' and dc == 'temperature' and device_id(e) -%}
{%- for x in device_entities(device_id(e)) -%}
{%- if x.startswith('climate.') or state_attr(x, 'device_class') == 'humidity' -%}{%- set inn.r = true -%}
{%- elif state_attr(x, 'device_class') in ['power', 'energy', 'apparent_power'] -%}{%- set inn.p = true -%}{%- endif -%}
{%- endfor -%}
{%- endif -%}
{%- set es.l = es.l + [{'x': inn.p and not inn.r and e not in lab, 'i': e, 'd': dom, 'c': dc, 's': states(e), 'n': (state_attr(e, 'friendly_name') or e), 't': state_attr(e, 'temperature'), 'cu': state_attr(e, 'current_temperature'), 'ha': state_attr(e, 'hvac_action'), 'p': state_attr(e, 'current_position'), 'lr': as_timestamp(states[e].last_reported or states[e].last_updated, 0), 'lc': as_timestamp(states[e].last_changed, 0)}] -%}
{%- endif -%}
{%- endif -%}
{%- endfor -%}
{%- if es.l | length > 0 -%}
{%- set rooms.l = rooms.l + [{'a': a, 'n': area_name(a), 'e': es.l}] -%}
{%- endif -%}
{%- endfor -%}
{%- set wl = states.weather | list -%}
{%- set hs = namespace(d=none) -%}
{%- for s in states.sensor if hs.d is none and s.attributes.rooms is defined and s.attributes.summary is defined and s.attributes.lang is defined -%}
{%- set bl = namespace(o={}) -%}
{%- set cur = namespace(l=[]) -%}
{%- for r in s.attributes.rooms -%}{%- set cur.l = cur.l + [{'k': r.key, 'a': r.action, 'h': r.headline, 'd': r.detail, 'm': r.ventMin, 'o': r.openMin, 'l': r.level, 'v': r['values'] | map(attribute='level') | list, 'w': r['values'] | map(attribute='raw') | list}] -%}{%- endfor -%}
{%- set bl.o = dict(bl.o, **{s.attributes.lang: cur.l}) -%}
{%- for lg, v in (s.attributes.alt or {}).items() -%}
{%- set al = namespace(l=[]) -%}
{%- for r in v.rooms -%}{%- set al.l = al.l + [{'k': r.key, 'a': r.action, 'h': r.headline, 'd': r.detail, 'm': r.ventMin, 'o': r.openMin, 'l': r.level, 'v': r['values'] | map(attribute='level') | list, 'w': r['values'] | map(attribute='raw') | list}] -%}{%- endfor -%}
{%- set bl.o = dict(bl.o, **{lg: al.l}) -%}
{%- endfor -%}
{%- set hs.d = bl.o -%}
{%- endfor -%}
{%- set rs = namespace(v=none) -%}
{%- for b in states.binary_sensor -%}{%- if rs.v is none and b.state in ['on', 'off'] and ((b.name | lower | regex_search('(^|[ _.])(rain|regen)$')) or (b.entity_id | regex_search('(^|[_.])(rain|regen)$'))) -%}{%- set rs.v = b.state -%}{%- endif -%}{%- endfor -%}
{%- set fam = namespace(l=[]) -%}
{%- for g in ['blattwaechter', 'wasserwaechter'] -%}
{%- set ge = integration_entities(g) | list -%}
{%- if ge | length > 0 -%}
{%- set gl = namespace(l=[]) -%}
{%- for e in ge if states[e] is not none -%}
{%- set ga = states[e].attributes -%}
{%- if ga.guardian is defined and ga.guardian == g -%}{%- set gl.l = gl.l + [{'s': states(e), 'l': ga.level | default(none), 'r': ga.reasons | default([]) | list}] -%}
{%- elif g == 'blattwaechter' and ga.planting is defined and ga.judged_on is defined -%}{%- set gl.l = gl.l + [{'s': states(e), 'j': true}] -%}{%- endif -%}
{%- endfor -%}
{%- set fam.l = fam.l + [{'g': g, 'e': gl.l}] -%}
{%- endif -%}
{%- endfor -%}
__WIDLINE__
{{ {'r': rooms.l, 'f': fam.l, 'L': lab, 'rs': rs.v, 'hs': hs.d, 'w': ({'id': wid, 't': state_attr(wid, 'temperature'), 'c': states(wid), 'h': state_attr(wid, 'humidity'), 'ws': state_attr(wid, 'wind_speed'), 'wu': state_attr(wid, 'wind_speed_unit'), 'wb': state_attr(wid, 'wind_bearing'), 'cl': state_attr(wid, 'cloud_coverage'), 'p': state_attr(wid, 'pressure')} if wid else none)} | tojson }}
'@

# Luftwächter-Integration in Home Assistant: ihr Rat ist die eine Quelle der Wahrheit, das Widget zeigt ihn nur an
function Get-IntegrationAdvice($hs, [string]$key, [string]$lang) {
    if ($null -eq $hs -or -not $key) { return $null }
    $l = $lang; if (-not ($hs.PSObject.Properties.Name -contains $l)) { return $null }
    $r = @($hs.$l | Where-Object { [string]$_.k -eq $key }) | Select-Object -First 1
    if ($null -eq $r) { return $null }
    $map = @{ open = 'oeffnen'; close = 'schliessen'; keep_open = 'offen_lassen'; wait = 'warten'; keep_closed = 'zu_lassen'; unknown = 'unbekannt' }
    $act = $map[[string]$r.a]
    if (-not $act) { return $null }
    return [pscustomobject]@{ action = $act; headline = [string]$r.h; detail = [string]$r.d; ventMin = [int]$r.m; openMin = [int]$r.o }
}
# Bewertung der Integration (gut, mittel, schlecht je Messwert), damit eigene Grenzen in Home Assistant auch hier gelten
function Get-IntegrationLevels($hs, [string]$key) {
    if ($null -eq $hs -or -not $key) { return $null }
    $p = @($hs.PSObject.Properties)[0]; if ($null -eq $p) { return $null }
    $r = @($p.Value | Where-Object { [string]$_.k -eq $key }) | Select-Object -First 1
    if ($null -eq $r -or @($r.v).Count -ne 4) { return $null }
    $wi = [Array]::IndexOf(@('good', 'fair', 'poor'), [string]$r.l); if ($wi -lt 0) { if ([string]$r.l -ne 'unknown') { return $null }; $wi = $null }
    $lv = @(foreach ($q in @($r.v)) { if ($null -eq $q) { , $null } else { [int]$q } })
    $raw = $null; if (@($r.w).Count -eq 4) { $raw = @(foreach ($q in @($r.w)) { if ($null -eq $q) { , $null } else { [double]$q } }) }
    return [pscustomobject]@{ worst = $wi; lv = $lv; raw = $raw }
}
function Lx([string]$de, [string]$en) { if ($state.lang -eq 'en') { return $en } else { return $de } }
function Num($v) {
    $o = 0.0
    if ($null -ne $v -and [double]::TryParse((([string]$v) -replace ',', '.'), [Globalization.NumberStyles]::Float, $inv, [ref]$o)) { return $o }
    return $null
}
function Fmt($v, [int]$dg) {
    if ($null -eq $v) { return [string][char]0x2013 }
    $s = ([double]$v).ToString('F' + $dg, $inv)
    if ($state.lang -ne 'en') { $s = $s.Replace('.', ',') }
    return $s
}
function LvAbove($v, $g, $f) { if ($null -eq $v) { return $null }; if ($v -lt $g) { return 0 }; if ($v -lt $f) { return 1 }; return 2 }
function LvRange($v, $g1, $g2, $f1, $f2) { if ($null -eq $v) { return $null }; if (($v -ge $g1) -and ($v -le $g2)) { return 0 }; if (($v -ge $f1) -and ($v -le $f2)) { return 1 }; return 2 }
function Test-Cand($e, [string]$dc) {
    $v = Num $e.s
    if ($null -eq $v) { return $false }
    $t = (([string]$e.i) + ' ' + ([string]$e.n)).ToLower()
    if ($dc -eq 'temperature') { if ($e.x) { return $false }; if ($t -match 'taupunkt|dew|device[ _]temp|ger[aä]tetemp|chip|cpu|prozessor|battery|batterie|(^|[ _.])(core|kern|mcu|case|geh[aä]use|nozzle|d[uü]se|heatbed|druckbett)([ _]?temp|$)') { return $false }; return ($v -gt -30 -and $v -lt 60) }
    if ($dc -eq 'humidity') { if ($t -match 'absolut') { return $false }; return ($v -ge 0 -and $v -le 100) }
    if ($dc -eq 'carbon_dioxide') { return ($v -ge 250 -and $v -le 10000) }
    return ($v -ge 0 -and $v -le 2000)
}
function Get-Cands($ents, [string]$dc) {
    return @($ents | Where-Object { $_.d -eq 'sensor' -and $_.c -eq $dc -and (Test-Cand $_ $dc) })
}
# liefert den Wert eines Raums: gewählter Sensor, sonst Mittelwert der Sensoren (Label "airguard" bevorzugt, veraltete ausgenommen)
function Short-Name([string]$n, [string]$room) {
    if ($room -and $n.StartsWith($room, [StringComparison]::OrdinalIgnoreCase)) { $n = $n.Substring($room.Length).TrimStart(' ', '-', ':', '·').Trim() }
    if ($n.Length -gt 34) { $n = $n.Substring(0, 33) + '…' }
    return $n
}
function Pick-Val($ents, [string]$dc, $lab, [string]$selId, [string]$room) {
    $c = @(Get-Cands $ents $dc)
    if ($c.Count -eq 0) { return $null }
    $nowE = [double][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if ($selId) { $one = @($c | Where-Object { [string]$_.i -eq $selId }); if ($one.Count -gt 0) { $ag = 0; if ([double]$one[0].lr -gt 0) { $ag = [int][Math]::Max(0, ($nowE - [double]$one[0].lr) / 60) }; return [pscustomobject]@{ v = (Num $one[0].s); n = 1; age = $ag; skipped = @(); name = (Short-Name ([string]$one[0].n) $room); dc = $dc } } }
    $lb = @($c | Where-Object { @($lab) -contains [string]$_.i })
    if ($lb.Count -gt 0) { $c = $lb }
    $mx = ($c | ForEach-Object { [double]$_.lr } | Measure-Object -Maximum).Maximum
    $skipped = @()
    # Luftqualitäts-Monitore melden alle paar Sekunden (30 min = veraltet); Temperatur-/Feuchte-Sensoren auf Batterie melden nur bei Änderung (6 h)
    $lim = 1800; if ($dc -eq 'temperature' -or $dc -eq 'humidity') { $lim = 21600 }
    if ($mx -gt 0) { $fresh = @($c | Where-Object { [double]$_.lr -ge ($mx - $lim) }); if ($fresh.Count -gt 0) { $skipped = @($c | Where-Object { [double]$_.lr -lt ($mx - $lim) } | ForEach-Object { Short-Name ([string]$_.n) $room }); $c = $fresh } }
    $sum = 0.0; foreach ($e in $c) { $sum += (Num $e.s) }
    $ag = 0; if ($mx -gt 0) { $ag = [int][Math]::Max(0, ($nowE - $mx) / 60) }
    return [pscustomobject]@{ v = ($sum / $c.Count); n = $c.Count; age = $ag; skipped = $skipped; name = (Short-Name ([string]$c[0].n) $room); dc = $dc }
}
function Eval-HaRoom($r, $lab, $sel) {
    $ents = @($r.e)
    $vCo2 = Pick-Val $ents 'carbon_dioxide' $lab ([string]$sel.co2) ([string]$r.n)
    $vPm = Pick-Val $ents 'pm25' $lab ([string]$sel.pm) ([string]$r.n)
    $vT = Pick-Val $ents 'temperature' $lab ([string]$sel.t) ([string]$r.n)
    $vH = Pick-Val $ents 'humidity' $lab ([string]$sel.h) ([string]$r.n)
    $co2 = $null; if ($vCo2) { $co2 = $vCo2.v }
    $pm = $null; if ($vPm) { $pm = $vPm.v }
    $tt = $null; if ($vT) { $tt = $vT.v }
    $hh = $null; if ($vH) { $hh = $vH.v }
    $warn = ''
    foreach ($pv in @($vCo2, $vPm, $vT, $vH)) {
        if (-not $pv -or $warn) { continue }
        $lim = 20; if ($pv.dc -eq 'temperature' -or $pv.dc -eq 'humidity') { $lim = 360 }
        if ($pv.age -ge $lim) { $warn = (Lx ('⚠ ' + $pv.name + ' meldet seit ' + $pv.age + ' min nichts') ('⚠ ' + $pv.name + ' silent for ' + $pv.age + ' min')) }
        elseif (@($pv.skipped).Count -gt 0) { $warn = (Lx ('⚠ ignoriert (veraltet): ' + [string]@($pv.skipped)[0]) ('⚠ ignored (stale): ' + [string]@($pv.skipped)[0])) }
    }
    $nsrc = 0; foreach ($pv in @($vCo2, $vPm, $vT, $vH)) { if ($pv) { $nsrc += $pv.n } }
    $hasAir = (@($ents | Where-Object { $_.d -eq 'sensor' -and ($_.c -eq 'carbon_dioxide' -or $_.c -eq 'pm25') }).Count -gt 0)
    $lvl = @((LvAbove $co2 1000 1500), (LvAbove $pm 20 50), (LvRange $tt 17 23 13 25), (LvRange $hh 30 60 25 70))
    $known = @($lvl | Where-Object { $null -ne $_ })
    # Ohne CO2 und Feinstaub lässt sich die Luft nicht beurteilen: Die Temperatur allein macht keinen Raum rot
    if ($null -eq $co2 -and $null -eq $pm) { $known = @() }
    $worst = $null; if ($known.Count -gt 0) { $worst = ($known | Measure-Object -Maximum).Maximum }
    return [pscustomobject]@{ co2 = $co2; pm = $pm; t = $tt; h = $hh; lv = $lvl; worst = $worst; air = $hasAir; warn = $warn; nsrc = $nsrc }
}
$script:fcCache = $null
$script:fcAt = [DateTime]::MinValue
function Get-HaRain([string]$wid) {
    # liefert die erste Stunde (lokale Uhrzeit, Text) in den nächsten 6 h mit Regen/Schnee/Gewitter, sonst ''
    if (-not $wid) { return '' }
    try {
        if (((Get-Date) - $script:fcAt).TotalMinutes -gt 15) {
            $script:fcAt = Get-Date
            $body = (@{ entity_id = $wid; type = 'hourly' } | ConvertTo-Json -Compress)
            $txt = Invoke-Ha $script:haUrl $script:haTok 'POST' '/api/services/weather/get_forecasts?return_response' $body
            $js = $txt | ConvertFrom-Json
            $resp = $js.service_response
            $first = @($resp.PSObject.Properties)[0]
            $script:fcCache = @($first.Value.forecast)
        }
        $now = [DateTimeOffset]::UtcNow
        foreach ($f in @($script:fcCache)) {
            $t = [DateTimeOffset]::Parse([string]$f.datetime, $inv)
            if ($t -le $now) { continue }
            if (($t - $now).TotalHours -gt 6) { break }
            $c = [string]$f.condition; $pr = Num $f.precipitation
            if (@('rainy', 'pouring', 'lightning-rainy', 'lightning', 'snowy', 'snowy-rainy', 'hail') -contains $c -or ($null -ne $pr -and $pr -ge 0.3)) { return $t.ToLocalTime().ToString('HH:mm') }
        }
    } catch { Write-Log ('Vorhersage: ' + $_.Exception.Message) }
    return ''
}
function Build-HaData($data, [string]$wantRoom) {
    $script:haData = $data
    $en = ($state.lang -eq 'en')
    $colors = @('#7DBB45', '#E0A93B', '#E06060')
    $lnames = @('gut', 'mittel', 'schlecht')
    $list = @()
    foreach ($r in @($data.r)) {
        $ev = Eval-HaRoom $r @($data.L) $state.sensors[[string]$r.a]
        if ($cfg.useIntegration -ne $false -and -not $state.sensors[[string]$r.a]) {
            $il = Get-IntegrationLevels $data.hs ([string]$r.a)
            if ($null -ne $il) {
                $ev.worst = $il.worst; $ev.lv = $il.lv
                # auch die Werte übernehmen, damit Widget und Home Assistant dieselben Zahlen zeigen
                if ($il.raw) { $ev.co2 = $il.raw[0]; $ev.pm = $il.raw[1]; $ev.t = $il.raw[2]; $ev.h = $il.raw[3] }
            }
        }
        if ($ev.air) { $list += [pscustomobject]@{ key = [string]$r.a; name = [string]$r.n; raw = $r; ev = $ev } }
    }
    if ($list.Count -eq 0) { return $null }
    $list = @($list | Sort-Object { $_.name })
    $chosen = $list[0]
    foreach ($x in $list) { if ($x.key -eq $wantRoom -or $x.name -ieq $wantRoom) { $chosen = $x; break } }
    $state.room = $chosen.key

    # Wetter
    $wx = $data.w
    $ot = $null; $cond = ''
    if ($wx) { $ot = Num $wx.t; $cond = [string]$wx.c }
    $condDe = @{ 'clear-night' = 'klar'; cloudy = 'bewölkt'; partlycloudy = 'teils bewölkt'; sunny = 'sonnig'; rainy = 'Regen'; pouring = 'Starkregen'; snowy = 'Schnee'; 'snowy-rainy' = 'Schneeregen'; fog = 'Nebel'; windy = 'windig'; 'windy-variant' = 'windig'; hail = 'Hagel'; lightning = 'Gewitter'; 'lightning-rainy' = 'Gewitter mit Regen'; exceptional = 'Unwetter' }
    $condEn = @{ 'clear-night' = 'clear'; cloudy = 'cloudy'; partlycloudy = 'partly cloudy'; sunny = 'sunny'; rainy = 'rain'; pouring = 'heavy rain'; snowy = 'snow'; 'snowy-rainy' = 'sleet'; fog = 'fog'; windy = 'windy'; 'windy-variant' = 'windy'; hail = 'hail'; lightning = 'thunderstorm'; 'lightning-rainy' = 'thunderstorm with rain'; exceptional = 'severe weather' }
    $iconCp = @{ 'clear-night' = 0x1F319; cloudy = 0x2601; partlycloudy = 0x26C5; sunny = 0x2600; rainy = 0x1F327; pouring = 0x1F327; snowy = 0x1F328; 'snowy-rainy' = 0x1F328; fog = 0x1F32B; windy = 0x1F4A8; 'windy-variant' = 0x1F4A8; hail = 0x1F328; lightning = 0x26C8; 'lightning-rainy' = 0x26C8; exceptional = 0x26A0 }
    $rainAt = ''
    if ($wx) { $rainAt = Get-HaRain ([string]$wx.id) }
    if ($cond -eq 'rainy' -or $cond -eq 'pouring') { $rainAt = '' }
    $outlook = @()
    if ($wx -and $script:fcCache) {
        $nowO = [DateTimeOffset]::UtcNow; $nO = 0
        foreach ($f in @($script:fcCache)) {
            try { $t = [DateTimeOffset]::Parse([string]$f.datetime, $inv) } catch { continue }
            if ($t -le $nowO) { continue }
            $nO++
            if ($nO % 2 -ne 0) { continue }
            $fi = ''; if ($iconCp.ContainsKey([string]$f.condition)) { $fi = [char]::ConvertFromUtf32([int]$iconCp[[string]$f.condition]) }
            $outlook += [pscustomobject]@{ h = $t.ToLocalTime().ToString('HH'); ic = $fi; tp = (Fmt (Num $f.temperature) 0) }
            if ($outlook.Count -ge 6) { break }
        }
    }
    $badOut = (@('pouring', 'lightning', 'lightning-rainy', 'hail', 'snowy-rainy', 'exceptional') -contains $cond)

    $rooms = @()
    foreach ($x in $list) {
        $ew = $x.ev.worst
        $nm = 'unbekannt'; $cl = '#8C97A4'
        if ($null -ne $ew) { $nm = $lnames[$ew]; $cl = $colors[$ew] }
        $c2 = ''; if ($null -ne $x.ev.co2) { $c2 = [string][int][Math]::Round($x.ev.co2) }
        $rooms += [pscustomobject]@{ key = $x.key; name = $x.name; level = $nm; color = $cl; co2 = $c2 }
    }

    $ev = $chosen.ev
    $co2 = $ev.co2; $pm = $ev.pm; $tt = $ev.t; $hh = $ev.h; $worst = $ev.worst
    $wins = @($chosen.raw.e | Where-Object { $_.d -eq 'binary_sensor' -and ($_.c -eq 'window' -or $_.c -eq 'opening' -or ($_.c -eq 'door' -and (([string]$_.i + ' ' + [string]$_.n) -match '(?i)fenster|window'))) })
    $hasWindow = ($wins.Count -gt 0)
    $wst = 'unbekannt'
    if ($hasWindow) {
        if (@($wins | Where-Object { $_.s -eq 'on' }).Count -gt 0) { $wst = 'offen' }
        elseif (@($wins | Where-Object { $_.s -eq 'off' }).Count -eq $wins.Count) { $wst = 'zu' }
    }
    $openMin = 0
    if ($wst -eq 'offen') {
        $stamps = @($wins | Where-Object { $_.s -eq 'on' -and $_.lc -gt 0 } | ForEach-Object { [double]$_.lc })
        if ($stamps.Count -gt 0) { $openMin = [int][Math]::Max(0, ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - ($stamps | Measure-Object -Minimum).Minimum) / 60) }
    }
    $rsOn = $null
    if ($data.rs) { $rsOn = ([string]$data.rs -eq 'on') }
    $rainNow = ($cond -eq 'rainy' -or $cond -eq 'pouring' -or $cond -eq 'lightning-rainy' -or $cond -eq 'lightning' -or $cond -eq 'snowy' -or $cond -eq 'snowy-rainy' -or $cond -eq 'hail')
    if ($null -ne $rsOn) { $rainNow = $rsOn }
    $needVent = (($null -ne $co2) -and ($co2 -ge 1000)) -or (($null -ne $hh) -and ($hh -gt 60)) -or (($null -ne $tt) -and ($tt -ge 25) -and ($null -ne $ot) -and ($ot -lt ($tt - 2)))
    if ($null -ne $ot -and $ot -lt 5) { $howT = (Lx 'Ganz öffnen, 5 Minuten lüften.' 'Open fully, ventilate for 5 minutes.'); $howM = 5 }
    elseif ($null -ne $ot -and $ot -lt 15) { $howT = (Lx 'Ganz öffnen, 10 Minuten lüften.' 'Open fully, ventilate for 10 minutes.'); $howM = 10 }
    else { $howT = (Lx 'Fenster öffnen, ca. 15 Minuten lüften.' 'Open the window, ventilate for about 15 minutes.'); $howM = 15 }
    $action = ''; $headline = ''; $detail = ''; $ventMin = 0
    if (($null -eq $co2) -and ($null -eq $pm)) {
        $action = 'unbekannt'; $headline = (Lx 'Keine Messwerte' 'No data'); $detail = (Lx 'Der Sensor meldet gerade nichts. Bitte später nochmal schauen.' 'The sensor is not reporting right now. Please check again later.')
    } elseif ($wst -eq 'offen') {
        if (($null -ne $co2) -and ($co2 -lt 700) -and -not (($null -ne $tt) -and ($tt -ge 25)) -and -not (($null -ne $hh) -and ($hh -gt 60))) {
            $action = 'schliessen'; $headline = (Lx 'Bitte Fenster schließen' 'Please close the window'); $detail = (Lx 'Die Luft ist wieder frisch.' 'The air is fresh again.')
            if ($null -ne $ot -and $ot -lt 15) { $detail += (Lx ' Sonst wird es kalt im Zimmer.' ' Otherwise the room gets cold.') }
        } elseif (($null -ne $co2) -and ($co2 -lt 1000) -and -not (($null -ne $tt) -and ($tt -ge 25)) -and -not (($null -ne $hh) -and ($hh -gt 60)) -and ((($null -ne $ot) -and ($ot -lt 10) -and ($openMin -ge 5)) -or $rainNow)) {
            $action = 'schliessen'; $headline = (Lx 'Bitte Fenster schließen' 'Please close the window')
            if (($null -ne $ot) -and ($ot -lt 10)) { $ots = [string][Math]::Round($ot); $detail = (Lx ('Die Luft ist in Ordnung und draußen sind ' + $ots + ' °C. Zu lassen spart Heizenergie.') ('The air is fine and it is ' + $ots + ' °C outside. Closing saves heating energy.')) }
            else { $detail = (Lx 'Die Luft ist wieder frisch.' 'The air is fresh again.') }
            if ($rainNow) { $detail += (Lx ' Es regnet draußen.' ' It is raining outside.') }
        } else {
            $action = 'offen_lassen'; $headline = (Lx 'Fenster offen lassen' 'Keep the window open'); $detail = (Lx 'Die Luft wird gerade besser.' 'The air is getting better.'); $ventMin = $howM
        }
        if ($openMin -ge 5 -and ($action -eq 'schliessen' -or $action -eq 'offen_lassen')) { $detail += (Lx (' Fenster seit ' + $openMin + ' min offen.') (' Window open for ' + $openMin + ' min.')) }
    } elseif ($needVent) {
        if ($badOut) {
            $cd = $condDe[$cond]; if (-not $cd) { $cd = 'Unwetter' }
            $ce = $condEn[$cond]; if (-not $ce) { $ce = 'severe weather' }
            $action = 'warten'; $headline = (Lx 'Jetzt noch nicht lüften' 'Do not ventilate yet'); $detail = (Lx ('Draußen ist ' + $cd + '. Später lüften.') ('Outside: ' + $ce + '. Ventilate later.'))
        } elseif (($null -ne $rsOn) -and $rsOn -and -not (($null -ne $co2) -and ($co2 -ge 1500))) {
            $action = 'warten'; $headline = (Lx 'Jetzt noch nicht lüften' 'Do not ventilate yet'); $detail = (Lx 'Es regnet. Lüften, sobald der Regen aufhört.' 'It is raining. Ventilate once the rain stops.')
        } else {
            $action = 'oeffnen'
            if ($hasWindow) { $headline = (Lx 'Bitte Fenster öffnen' 'Please open the window') } else { $headline = (Lx 'Bitte lüften' 'Please ventilate') }
            $detail = $howT
            if ($rainAt) { $detail += (Lx (' Bald lüften: ab ' + $rainAt + ' Uhr kommt Regen.') (' Ventilate soon: rain from ' + $rainAt + '.')) }
            if (($null -ne $co2) -and ($co2 -ge 1500)) { $detail += (Lx ' Die Luft ist verbraucht.' ' The air is stale.') }
        }
    } elseif (($null -ne $pm) -and ($pm -ge 35)) {
        $action = 'zu_lassen'
        if ($hasWindow) { $headline = (Lx 'Fenster zu lassen' 'Keep the window closed') } else { $headline = (Lx 'Nicht dauerhaft lüften' 'Do not ventilate continuously') }
        $detail = (Lx 'Viel Feinstaub im Raum. Nicht dauerhaft lüften.' 'High fine dust in the room. Do not ventilate continuously.')
    } else {
        $action = 'zu_lassen'; $headline = (Lx 'Alles in Ordnung' 'All good')
        if ($hasWindow) { $detail = (Lx 'Das Fenster kann zu bleiben.' 'The window can stay closed.') } else { $detail = (Lx 'Die Luft ist in Ordnung.' 'The air is fine.') }
    }
    if ($cfg.useIntegration -ne $false) {
        $ia = Get-IntegrationAdvice $data.hs ([string]$chosen.key) ([string]$state.lang)
        if ($null -ne $ia -and $ia.action -ne 'unbekannt') { $action = $ia.action; $headline = $ia.headline; $detail = $ia.detail; $ventMin = $ia.ventMin; $openMin = $ia.openMin }
    }
    $pa = Get-PlainAdvice $headline @($co2, $pm, $tt, $hh) $ev.lv
    if ($null -ne $pa) { $headline = $pa.headline; $detail = $pa.detail }
    $values = @(
        [pscustomobject]@{ key = 'CO₂'; value = (Fmt $co2 0); unit = 'ppm'; level = $ev.lv[0] },
        [pscustomobject]@{ key = 'Feinstaub'; value = (Fmt $pm 0); unit = 'µg'; level = $ev.lv[1] },
        [pscustomobject]@{ key = 'Temperatur'; value = (Fmt $tt 1); unit = '°C'; level = $ev.lv[2] },
        [pscustomobject]@{ key = 'Luftfeuchte'; value = (Fmt $hh 0); unit = '%'; level = $ev.lv[3] }
    )

    # Wetter-Anzeige
    $outside = $null
    if ($null -ne $ot) {
        $ws = Num $wx.ws
        $wu = [string]$wx.wu
        if ($null -ne $ws) { if ($wu -eq 'm/s') { $ws = $ws * 3.6 } elseif ($wu -eq 'mph') { $ws = $ws * 1.609344 } elseif ($wu -eq 'kn') { $ws = $ws * 1.852 } }
        $dirs = $(if ($en) { @('N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW') } else { @('N', 'NO', 'O', 'SO', 'S', 'SW', 'W', 'NW') })
        $wbN = Num $wx.wb
        $windDir = ''
        if ($null -ne $wbN) { $windDir = $dirs[[int]([Math]::Round($wbN / 45.0)) % 8] } elseif ($wx.wb) { $windDir = [string]$wx.wb }
        $oh = Num $wx.h
        $tip = (Lx 'Gute Zeit zum Lüften.' 'Good time to ventilate.')
        if ($cond -eq 'rainy' -or $cond -eq 'pouring') { $tip = (Lx 'Es regnet: Fenster nur kurz öffnen (Stoßlüften 3 Min) oder in einer Regenpause lüften.' 'It is raining: open the window only briefly (3 min burst) or wait for a break in the rain.') }
        elseif ($rainAt) { $tip = (Lx ('Gute Zeit zum Lüften, ab ' + $rainAt + ' Uhr kommt Regen.') ('Good time to ventilate, rain from ' + $rainAt + '.')) }
        elseif ($ot -lt 5) { $tip = (Lx 'Es ist kalt: lieber kurz und ganz öffnen (Stoßlüften 5 Min), das spart Heizenergie.' 'It is cold: better open fully for a short time (5 min burst), it saves heating energy.') }
        elseif ($ot -ge 25) { $tip = (Lx 'Es ist warm draußen: morgens oder abends lüften, tagsüber Fenster zu lassen.' 'It is warm outside: ventilate in the morning or evening, keep windows closed during the day.') }
        elseif (($null -ne $oh) -and ($oh -gt 90)) { $tip = (Lx 'Draußen ist es feucht: kurz lüften, nicht dauerhaft kippen.' 'It is humid outside: ventilate briefly, do not leave the window tilted.') }
        $cn = $(if ($en) { $condEn[$cond] } else { $condDe[$cond] }); if (-not $cn) { $cn = $cond }
        $ic = ''; if ($iconCp.ContainsKey($cond)) { $ic = [char]::ConvertFromUtf32([int]$iconCp[$cond]) }
        $outside = [pscustomobject]@{ temp = (Fmt $ot 0); cond = [string]$cn; icon = $ic; wind = (Fmt $ws 0); windDir = $windDir; hum = (Fmt $oh 0); cloud = (Fmt (Num $wx.cl) 0); press = (Fmt (Num $wx.p) 0); tip = $tip; out = $outlook }
    }

    # Geräte des Raums
    $script:haDevs = @{}
    $lab = @($data.L)
    # Ein Label an einem Sensor wählt nur Sensoren; die Geräteliste begrenzt erst ein Label an einem Gerät
    $useLab = (@($lab | Where-Object { ([string]$_).Split('.')[0] -in 'light', 'switch', 'climate', 'cover', 'button' }).Count -gt 0)
    $devices = @()
    $grp = @{ light = @('Licht', 'switch'); switch = @('Strom', 'switch'); climate = @('Heizung', 'climate'); cover = @('Rollo', 'cover'); button = @('Strom', 'button') }
    foreach ($x in @($chosen.raw.e)) {
        $dom = [string]$x.d
        if (-not $grp.ContainsKey($dom)) { continue }
        if ($dom -eq 'button' -and -not $useLab) { continue }
        if ($useLab -and ($lab -notcontains [string]$x.i)) { continue }
        if ($x.s -eq 'unavailable' -or $x.s -eq 'unknown') { continue }
        $nm = [string]$x.n
        if ($nm.StartsWith($chosen.name + ' ', [StringComparison]::OrdinalIgnoreCase) -and $nm.Length -gt ($chosen.name.Length + 1)) { $nm = $nm.Substring($chosen.name.Length + 1) }
        $nm = ($nm -replace '\s+-\s+(Schalter|Switch)$', '')
        $wds = @($nm -split '\s+')
        if ($wds.Count -ge 3) { $pre = (($wds[0..($wds.Count - 2)] -join '').ToLower()); if ($pre.EndsWith($wds[$wds.Count - 1].ToLower())) { $nm = ($wds[0..($wds.Count - 2)] -join ' ') } }
        if ($dom -eq 'climate' -and ($nm -ieq $chosen.name)) { $nm = (Lx 'Heizung' 'Heating') }
        $o = [pscustomobject]@{ group = $grp[$dom][0]; entity = [string]$x.i; name = $nm; type = $grp[$dom][1]; state = [string]$x.s; detail = ''; target = $null; value = '' }
        if ($dom -eq 'climate') {
            $tg = Num $x.t; $cu = Num $x.cu
            if ($null -eq $tg) { $tg = 21 }
            $o.target = $tg
            $d1 = ''; if ($null -ne $cu) { $d1 = (Lx 'Ist ' 'Now ') + (Fmt $cu 1) + ' °C' }
            if ($x.ha -eq 'heating') { $d1 += (Lx ' · heizt' ' · heating') } elseif ($x.ha -eq 'idle') { $d1 += (Lx ' · aus' ' · off') }
            $o.detail = $d1
        }
        if ($dom -eq 'cover') {
            $pp = Num $x.p
            if ($x.s -eq 'open') { $o.detail = (Lx 'offen' 'open') } elseif ($x.s -eq 'closed') { $o.detail = (Lx 'zu' 'closed') } elseif ($x.s -eq 'opening') { $o.detail = (Lx 'öffnet' 'opening') } elseif ($x.s -eq 'closing') { $o.detail = (Lx 'schließt' 'closing') } elseif ($null -ne $pp) { $o.detail = [string][int][Math]::Round($pp) + ' %' } else { $o.detail = [string]$x.s }
        }
        $script:haDevs[[string]$x.i] = $true
        $devices += $o
    }

    $wk = 'unbekannt'; $wc = '#8C97A4'
    if ($null -ne $worst) { $wk = $lnames[$worst]; $wc = $colors[$worst] }
    return [pscustomobject]@{
        room = [pscustomobject]@{ key = $chosen.key; name = $chosen.name }; rooms = $rooms
        level = $wk; color = $wc; headline = $headline; detail = $detail; action = $action
        window = $wst; hasWindow = $hasWindow; ventMin = $ventMin; openMin = $openMin; values = $values; colors = $colors
        mold = $false; warn = $ev.warn; nsrc = $ev.nsrc; outside = $outside; devices = $devices; guardians = (Get-FamilyLevels $data.f); updated = (Get-Date).ToString('HH:mm:ss')
    }
}
# ---------- Neustart von Home Assistant: warten, statt aus halben Daten zu raten ----------
$script:haStarting = $false; $script:haStartAt = $null; $script:haRunAt = $null; $script:haDown = $false; $script:haSeen = $null
# Was eine vollständige Antwort enthielt: Rat der Integration, andere Wächter, Wetter und Räume mit Luftwerten
function Get-HaParts($data) {
    $p = @()
    if ($data.hs) { $p += 'advice' }
    foreach ($f in @($data.f)) { if ($f) { $p += 'guardian:' + [string]$f.g } }
    if ($data.w -and $null -ne (Num $data.w.t)) { $p += 'weather' }
    foreach ($r in @($data.r)) { if (@($r.e | Where-Object { $_.d -eq 'sensor' -and $_.c -in 'carbon_dioxide', 'pm25' -and $null -ne (Num $_.s) }).Count -gt 0) { $p += 'room:' + [string]$r.a } }
    return , $p
}
function Get-HaRunState { try { return [string]((Invoke-Ha $script:haUrl $script:haTok 'GET' '/api/config' '' | ConvertFrom-Json).state) } catch { return '' } }
# Fragt Home Assistant nur dann nach seinem Zustand, wenn etwas fehlt, das vorher da war, oder beim ersten Mal
function Test-HaStarting($data, [scriptblock]$ask = { Get-HaRunState }) {
    $now = Get-Date
    $parts = Get-HaParts $data
    $lost = @($script:haSeen | Where-Object { $_ -and $parts -notcontains $_ })
    if ($null -eq $script:haSeen -or $lost.Count -gt 0 -or $script:haStarting) {
        $st = [string](& $ask)
        if ($st -and $st -ne 'RUNNING') {
            if (-not $script:haStartAt) { $script:haStartAt = $now }
            $script:haRunAt = $null
            if (($now - $script:haStartAt).TotalMinutes -lt 15) { $script:haStarting = $true; return $true }
        } elseif ($lost.Count -gt 0 -and ($script:haStarting -or $script:haDown)) {
            # läuft schon, aber noch nicht alles ist wieder da: höchstens 5 Minuten darauf warten
            if (-not $script:haRunAt) { $script:haRunAt = $now }
            if (($now - $script:haRunAt).TotalMinutes -lt 5) { $script:haStarting = $true; return $true }
        }
    }
    $script:haStarting = $false; $script:haStartAt = $null; $script:haRunAt = $null; $script:haDown = $false; $script:haSeen = $parts
    return $false
}
function Show-Starting {
    $g = Brush $grey
    $ui.Card.BorderBrush = $g; $ui.Tab.BorderBrush = $g; $ui.Drawer.BorderBrush = $g; $ui.Pill.BorderBrush = $g; $ui.PillDot.Foreground = $g
    $ui.Glow.Color = ([Windows.Media.ColorConverter]::ConvertFromString($grey))
    $ui.Panel.Background = Brush '#FF3B3862'
    $ui.Headline.Text = (T 'start_h')
    $ui.Detail.Text = $(if ($script:last -and $script:lastOkAt) { T 'start_d' $script:lastOkAt.ToString('HH:mm') } else { T 'start_d0' })
    $ui.BarTrack.Visibility = 'Collapsed'; $ui.DayScore.Visibility = 'Collapsed'
    $script:pulse = $false
    if (-not $script:last) { $ui.Level.Text = '–'; $ui.Level.Foreground = $g; Set-FaceView 'unknown' ([char]::ConvertFromUtf32(0x1F914)); Set-Ring 0.06 $g; $ui.PillText.Text = (T 'start_h'); $ui.RoomSub.Text = ''; $ui.Trend.Text = '' }
    if ($script:tray -and $state.tray) { try { $script:tray.Icon = (Get-TrayIcon '#8C97A4' 'unknown').icon; $script:tray.Text = (T 'start_tip') } catch {} }
}
function Get-HaData([string]$wantRoom) {
    $wid = [string]$cfg.weatherEntity
    if ($wid -match '^weather\.[a-z0-9_]+$') { $wl = "{%- set wid = '" + $wid + "' -%}" }
    else { $wl = "{%- set wid = (wl | first) if (wl | length) > 0 else none -%}`n{%- set wid = wid.entity_id if wid else none -%}" }
    $tpl = $script:HaTpl.Replace('__WIDLINE__', $wl)
    $body = (@{ template = $tpl } | ConvertTo-Json -Compress)
    try { $txt = Invoke-Ha $script:haUrl $script:haTok 'POST' '/api/template' $body }
    catch {
        $body = (@{ template = $tpl.Replace("label_entities('airguard')", '[]') } | ConvertTo-Json -Compress)
        $txt = Invoke-Ha $script:haUrl $script:haTok 'POST' '/api/template' $body
    }
    $data = $txt | ConvertFrom-Json
    if (Test-HaStarting $data) { return [pscustomobject]@{ starting = $true } }
    return (Build-HaData $data $wantRoom)
}
function Send-HaCommand($body) {
    $ent = [string]$body.entity; $act = [string]$body.action
    if (-not $script:haDevs.ContainsKey($ent)) { Write-Log ('Schalten abgelehnt (nicht in der Liste): ' + $ent); return }
    $dom = $ent.Split('.')[0]
    $svc = ''; $payload = @{ entity_id = $ent }
    switch ($act) {
        'toggle' { if ($dom -eq 'light' -or $dom -eq 'switch') { $svc = $dom + '/toggle' } }
        'temp' { if ($dom -eq 'climate') { $tv = Num $body.value; if ($null -ne $tv) { $payload.temperature = [Math]::Max(5.0, [Math]::Min(30.0, $tv)); $svc = 'climate/set_temperature' } } }
        'open' { if ($dom -eq 'cover') { $svc = 'cover/open_cover' } }
        'close' { if ($dom -eq 'cover') { $svc = 'cover/close_cover' } }
        'stop' { if ($dom -eq 'cover') { $svc = 'cover/stop_cover' } }
        'press' { if ($dom -eq 'button') { $svc = 'button/press' } }
    }
    if (-not $svc) { Write-Log ('Schalten: unbekannte Aktion ' + $act + ' für ' + $ent); return }
    [void](Invoke-Ha $script:haUrl $script:haTok 'POST' ('/api/services/' + $svc) ($payload | ConvertTo-Json -Compress))
}

function Show-SensorDialog {
    if (-not $script:haData) { return }
    $room = @($script:haData.r | Where-Object { [string]$_.a -eq [string]$state.room })[0]
    if (-not $room) { return }
    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Luftwächter" Width="520" SizeToContent="Height" WindowStartupLocation="CenterScreen" Topmost="True" ResizeMode="NoResize" Background="#FF1A1931" FontFamily="Segoe UI">
  <StackPanel Margin="22">
    <TextBlock x:Name="STitle" Foreground="White" FontSize="21" FontWeight="Bold" TextWrapping="Wrap"/>
    <TextBlock x:Name="SIntro" Foreground="#FFC8C5E6" FontSize="13" TextWrapping="Wrap" Margin="0,6,0,14"/>
    <TextBlock x:Name="SL0" Foreground="White" FontSize="13" FontWeight="SemiBold"/><ComboBox x:Name="SC0" Margin="0,4,0,10" Padding="6,4" FontSize="13"/>
    <TextBlock x:Name="SL1" Foreground="White" FontSize="13" FontWeight="SemiBold"/><ComboBox x:Name="SC1" Margin="0,4,0,10" Padding="6,4" FontSize="13"/>
    <TextBlock x:Name="SL2" Foreground="White" FontSize="13" FontWeight="SemiBold"/><ComboBox x:Name="SC2" Margin="0,4,0,10" Padding="6,4" FontSize="13"/>
    <TextBlock x:Name="SL3" Foreground="White" FontSize="13" FontWeight="SemiBold"/><ComboBox x:Name="SC3" Margin="0,4,0,14" Padding="6,4" FontSize="13"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right"><Button x:Name="SNo" Padding="16,6" Margin="0,0,8,0"/><Button x:Name="SYes" Padding="16,6" IsDefault="True"/></StackPanel>
  </StackPanel>
</Window>
"@
    $d = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$x)))
    Set-DialogLook $d 'STitle'
    $script:sdDlg = $d
    $d.FindName('STitle').Text = (T 'sens_title' ([string]$room.n)); $d.FindName('SIntro').Text = (T 'sens_intro')
    $d.FindName('SNo').Content = (T 'ha_cancel'); $d.FindName('SYes').Content = (T 'sens_save')
    $defs = @(@('co2', 'carbon_dioxide', 'sens_co2', 0), @('pm', 'pm25', 'sens_pm', 0), @('t', 'temperature', 'sens_t', 1), @('h', 'humidity', 'sens_h', 0))
    $cur = $state.sensors[[string]$state.room]
    $nowE = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $script:sdBoxes = @()
    for ($k = 0; $k -lt 4; $k++) {
        $df = $defs[$k]
        $d.FindName('SL' + $k).Text = (T $df[2])
        $cb = $d.FindName('SC' + $k)
        $cands = @(Get-Cands @($room.e) $df[1])
        $a = New-Object System.Windows.Controls.ComboBoxItem
        $a.Tag = ''
        if ($cands.Count -eq 0) { $a.Content = (T 'sens_none') } elseif ($cands.Count -eq 1) { $a.Content = (Lx 'Automatisch' 'Automatic') } else { $a.Content = (Lx ('Automatisch (Mittelwert aus ' + $cands.Count + ')') ('Automatic (average of ' + $cands.Count + ')')) }
        [void]$cb.Items.Add($a)
        $cb.SelectedItem = $a
        foreach ($c in $cands) {
            $age = ''
            if ([double]$c.lr -gt 0) { $m = [int][Math]::Max(0, ($nowE - [double]$c.lr) / 60); if ($m -ge 5) { $age = ' · ' + (Lx ('vor ' + $m + ' min') ($m.ToString() + ' min ago')) } }
            $it = New-Object System.Windows.Controls.ComboBoxItem
            $it.Content = ([string]$c.n + ' · ' + (Fmt (Num $c.s) $df[3]) + $age); $it.Tag = [string]$c.i
            [void]$cb.Items.Add($it)
            if ($cur -and [string]$cur[$df[0]] -eq [string]$c.i) { $cb.SelectedItem = $it }
        }
        $cb.Tag = $df[0]
        $script:sdBoxes += $cb
    }
    $d.FindName('SNo').Add_Click({ $script:sdDlg.DialogResult = $false })
    $d.FindName('SYes').Add_Click({
        $h = @{}
        foreach ($b in $script:sdBoxes) { $sel = $b.SelectedItem; if ($sel -and [string]$sel.Tag) { $h[[string]$b.Tag] = [string]$sel.Tag } }
        if ($h.Count -gt 0) { $state.sensors[[string]$state.room] = $h } else { $state.sensors.Remove([string]$state.room) }
        Save-State
        $script:sdDlg.DialogResult = $true
    })
    $res = $d.ShowDialog()
    if ($res) { $script:devSig = ''; Update-Widget }
}
function Show-HaDialog {
    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Luftwächter" Width="480" SizeToContent="Height" WindowStartupLocation="CenterScreen" Topmost="True" ResizeMode="NoResize" Background="#FF1A1931" FontFamily="Segoe UI">
  <StackPanel Margin="22">
    <TextBlock x:Name="HTitle" Foreground="White" FontSize="21" FontWeight="Bold" TextWrapping="Wrap"/>
    <TextBlock x:Name="HIntro" Foreground="#FFC8C5E6" FontSize="13" TextWrapping="Wrap" Margin="0,6,0,14"/>
    <TextBlock x:Name="HUrlL" Foreground="White" FontSize="13" FontWeight="SemiBold"/>
    <DockPanel Margin="0,4,0,12"><Button x:Name="HFind" DockPanel.Dock="Right" Padding="12,4" Margin="8,0,0,0"/><TextBox x:Name="HUrl" Padding="6,4" FontSize="13"/></DockPanel>
    <TextBlock x:Name="HTokL" Foreground="White" FontSize="13" FontWeight="SemiBold"/>
    <PasswordBox x:Name="HTok" Padding="6,4" FontSize="13" Margin="0,4,0,6"/>
    <TextBlock x:Name="HOpen" Foreground="#FFD9D0FF" FontSize="12" Cursor="Hand" Margin="0,0,0,10"/>
    <TextBlock x:Name="HMsg" Foreground="#FFFFD27A" FontSize="12.5" TextWrapping="Wrap" Margin="0,0,0,10"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right"><Button x:Name="HNo" Padding="16,6" Margin="0,0,8,0"/><Button x:Name="HYes" Padding="16,6" IsDefault="True"/></StackPanel>
  </StackPanel>
</Window>
"@
    $d = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$x)))
    Set-DialogLook $d 'HTitle'
    $script:hdDlg = $d
    $script:hdUrl = $d.FindName('HUrl'); $script:hdTok = $d.FindName('HTok'); $script:hdMsg = $d.FindName('HMsg')
    $d.FindName('HTitle').Text = (T 'ha_title'); $d.FindName('HIntro').Text = (T 'ha_intro')
    $d.FindName('HUrlL').Text = (T 'ha_url'); $d.FindName('HTokL').Text = (T 'ha_tok')
    $d.FindName('HOpen').Text = (T 'ha_open'); $d.FindName('HFind').Content = (T 'ha_find')
    $d.FindName('HNo').Content = (T 'ha_cancel'); $d.FindName('HYes').Content = (T 'ha_go')
    $script:hdUrl.Text = $(if ($script:haUrl) { $script:haUrl } else { 'http://homeassistant.local:8123' })
    $d.FindName('HOpen').Add_MouseLeftButtonDown({ try { $u0 = Normalize-HaUrl $script:hdUrl.Text; if ($u0) { Start-Process ($u0 + '/profile/security') } } catch {} })
    $d.FindName('HFind').Add_Click({
        $script:hdMsg.Text = (T 'ha_searching'); $script:hdDlg.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Render)
        $f = @(Find-Ha)
        if ($f.Count -gt 0) { $script:hdUrl.Text = $f[0]; $script:hdMsg.Text = (T 'ha_found' $f[0]) } else { $script:hdMsg.Text = (T 'ha_nofind') }
    })
    $d.FindName('HNo').Add_Click({ $script:hdDlg.DialogResult = $false })
    $d.FindName('HYes').Add_Click({
        $u1 = Normalize-HaUrl $script:hdUrl.Text; $t1 = ([string]$script:hdTok.Password).Trim()
        if (-not $u1 -or -not $t1) { $script:hdMsg.Text = (T 'ha_empty'); return }
        $script:hdMsg.Text = (T 'ha_testing'); $script:hdDlg.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Render)
        $r1 = Test-Ha $u1 $t1
        if ($r1 -eq 'ok') {
            Save-HaUrl $cfgFile $u1; Save-HaToken $t1
            $script:haUrl = $u1; $script:haTok = $t1; $script:haMode = $true; $script:canSwitch = $true
            $script:devSig = ''; $script:last = $null; $script:fails = 0
            $script:hdDlg.DialogResult = $true
        } elseif ($r1 -eq 'auth') { $script:hdMsg.Text = (T 'ha_auth') } else { $script:hdMsg.Text = (T 'ha_net') }
    })
    $f0 = @(); $r = $d.ShowDialog()
    if ($r -eq $true) { Update-Widget }
}

function Get-DemoData([string]$wantRoom) {
    # Simulierte Räume für Ausprobieren ohne Home Assistant: CO2 steigt, Fenster auf, fällt wieder (Zyklus 14 Minuten)
    $dn = @(@('living', (Lx 'Wohnzimmer' 'Living room'), 0), @('office', (Lx 'Büro' 'Office'), 4), @('bed', (Lx 'Schlafzimmer' 'Bedroom'), 8))
    $mins = ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() / 60.0)
    $green = '#7DBB45'; $amber = '#E0A93B'; $red = '#E06060'
    $rooms = @(); $cur = $null
    foreach ($r in $dn) {
        $ph = (($mins + $r[2]) % 14.0)
        if ($ph -lt 9) { $co2 = 620 + 95 * $ph } else { $co2 = 1475 - 150 * ($ph - 9) }
        $co2 = [int][Math]::Round($co2)
        $lv = $(if ($co2 -lt 1000) { 'gut' } elseif ($co2 -lt 1400) { 'mittel' } else { 'schlecht' })
        $col = $(if ($lv -eq 'gut') { $green } elseif ($lv -eq 'mittel') { $amber } else { $red })
        $rooms += @{ key = $r[0]; name = $r[1]; level = $lv; color = $col; co2 = [string]$co2; ph = $ph }
    }
    foreach ($r in $rooms) { if ($r.key -eq $wantRoom) { $cur = $r } }
    if ($null -eq $cur) { $cur = $rooms[0] }
    $co2 = [int]$cur.co2; $ph = [double]$cur.ph
    if ($ph -ge 9) { $act = 'offen_lassen'; $win = 'offen'; $hl = (Lx 'Fenster offen lassen' 'Keep the window open'); $dt = (Lx 'Frische Luft kommt herein.' 'Fresh air is coming in.') }
    elseif ($co2 -ge 1000) { $act = 'oeffnen'; $win = 'zu'; $hl = (Lx 'Bitte Fenster öffnen' 'Please open the window'); $dt = (Lx 'Weit öffnen, etwa 5 Minuten lüften.' 'Open fully and ventilate for about 5 minutes.') }
    else { $act = 'zu_lassen'; $win = 'zu'; $hl = (Lx 'Die Luft ist gut' 'The air is good'); $dt = (Lx 'Gerade ist nichts zu tun.' 'Nothing to do right now.') }
    $lvl = [string]$cur.level
    $rr = @(); foreach ($r in $rooms) { $rr += @{ key = $r.key; name = $r.name; level = $r.level; color = $r.color; co2 = $r.co2 } }
    $cl = $(if ($co2 -lt 1000) { 0 } elseif ($co2 -lt 1400) { 1 } else { 2 })
    $t = 21.0 + 0.4 * [Math]::Sin($mins / 5.0)
    return [pscustomobject]@{
        room = [pscustomobject]@{ key = $cur.key; name = ($cur.name + ' · ' + (T 'demo_tag')) }
        rooms = @($rr | ForEach-Object { [pscustomobject]$_ })
        level = $lvl; color = [string]$cur.color; headline = $hl; detail = $dt; action = $act; window = $win; hasWindow = $false; ventMin = 5
        values = @(
            [pscustomobject]@{ key = 'CO₂'; value = [string]$co2; unit = 'ppm'; level = $cl },
            [pscustomobject]@{ key = (Lx 'Feinstaub' 'Fine dust'); value = '7'; unit = 'µg'; level = 0 },
            [pscustomobject]@{ key = (Lx 'Temperatur' 'Temperature'); value = (Fmt $t 1); unit = '°C'; level = 0 },
            [pscustomobject]@{ key = (Lx 'Luftfeuchte' 'Humidity'); value = '46'; unit = '%'; level = 0 })
        colors = @($green, $amber, $red); mold = $false
        outside = [pscustomobject]@{ temp = '7'; cond = 'cloudy'; icon = [string][char]0x2601; wind = '12'; windDir = 'SW'; hum = '80'; cloud = '90'; press = '1012'; tip = (Lx 'Guter Zeitpunkt zum Lüften.' 'Good time to ventilate.') }
        devices = @()
        guardians = @([pscustomobject]@{ app = 'blattwaechter'; level = 'gut' }, [pscustomobject]@{ app = 'wasserwaechter'; level = 'mittel' })
        updated = (Get-Date).ToString('HH:mm:ss')
    }
}
function Blend-Hex([string]$hex, [double]$a) {
    $h = $hex.Substring($hex.Length - 6)
    $base = @(26, 25, 49)
    $o = '#FF'
    for ($i = 0; $i -lt 3; $i++) {
        $c = [Convert]::ToInt32($h.Substring($i * 2, 2), 16)
        $o += ([int][Math]::Round($base[$i] + $a * ($c - $base[$i]))).ToString('X2')
    }
    return $o
}
function Apply-Theme {
    $night = $false
    $hh = (Get-Date).Hour
    switch ([string]$state.theme) { 'night' { $night = $true } 'day' { $night = $false } default { $night = ($hh -ge 22 -or $hh -lt 7) } }
    $bg = $(if ($night) { '#FF100F1F' } else { '#FF1A1931' })
    $script:themeBg = $bg
    foreach ($b in @($ui.Card, $ui.Drawer, $ui.Pill)) { if ($b) { $b.Background = Brush $bg } }
    $bd = Brush $(if ($night) { '#FF2C2958' } else { '#FF38346B' })
    $ui.Band.Background = $bd; $ui.FamBD.Stroke = $bd; $ui.FamWD.Stroke = $bd
    $script:nightOn = $night
}
function Update-Widget {
    if (Clamp-ToScreen) { Write-Log 'Fenster zurück auf den Bildschirm geholt'; Save-State }
    if ($state.demo) { $script:haStarting = $false; try { $d = Get-DemoData ([string]$state.room); $script:fails = 0; $script:last = $d; Show-Data $d } catch { Write-Log ('Demo: ' + $_.Exception.Message) }; return }
    if (-not $script:haMode -and $url -notmatch '^https?://') { Show-Setup; return }
    try {
        if ($script:haMode) {
            $d = Get-HaData ([string]$state.room)
            if ($d -and $d.starting) { $script:fails = 0; Show-Starting; return }
            if ($null -eq $d) { Show-Setup; return }
        } else {
            $u = $url
            if ($u.Contains('?')) { $u += '&' } else { $u += '?' }
            $u += 'room=' + [Uri]::EscapeDataString([string]$state.room) + '&lang=' + [string]$state.lang
            $d = Get-Json $u
        }
        $script:fails = 0
        $script:last = $d
        $script:lastOkAt = Get-Date
        Show-Data $d
    } catch {
        Write-Log ('Aktualisieren: ' + $_.Exception.Message + ' @' + $_.InvocationInfo.ScriptLineNumber)
        $script:lastErr = [string]$_.Exception.Message
        $script:fails++
        $script:haDown = $true
        if ($script:fails -ge 3) {
            $g = Brush $grey
            $ui.Card.BorderBrush = $g
            $ui.Level.Text = (T 'offline'); $ui.PillText.Text = (T 'offline'); $ui.PillDot.Foreground = $g; $ui.Level.Foreground = $g
            Set-FaceView 'unknown' ([char]::ConvertFromUtf32(0x1F50C))
            Set-Ring 0.06 $g
            $ui.Panel.Background = Brush '#FF3B3862'
            $ui.Headline.Text = (T 'no_conn'); $ui.Headline.ToolTip = (T 'offline_hint'); $ui.Detail.ToolTip = (T 'offline_hint')
            $script:pulse = $false
            if ($script:tray -and $state.tray) { try { $script:tray.Icon = (Get-TrayIcon '#8C97A4' 'unknown').icon; $script:tray.Text = (T 'offline_tip') } catch {} }
            if ($script:last) {
                if ($script:lastOkAt) { $ui.Detail.Text = (T 'stale2' $script:lastOkAt.ToString('HH:mm') ([int][Math]::Floor(((Get-Date) - $script:lastOkAt).TotalMinutes))) } else { $ui.Detail.Text = (T 'stale') }
                $ui.Time.Text = (T 'asof') + [string]$script:last.updated
            }
            else { $ui.Detail.Text = (T 'no_air') }
        }
    }
}

# ---------- Fenster-Position ----------
$wa = [System.Windows.SystemParameters]::WorkArea
$win.WindowStartupLocation = 'Manual'
$vl0 = [System.Windows.SystemParameters]::VirtualScreenLeft; $vt0 = [System.Windows.SystemParameters]::VirtualScreenTop
$vr0 = $vl0 + [System.Windows.SystemParameters]::VirtualScreenWidth; $vb0 = $vt0 + [System.Windows.SystemParameters]::VirtualScreenHeight
if ($null -ne $state.left -and $null -ne $state.top -and $state.left -ge ($vl0 - 50) -and $state.left -le ($vr0 - 120) -and $state.top -ge ($vt0 - 10) -and $state.top -le ($vb0 - 120)) {
    $win.Left = [double]$state.left; $win.Top = [double]$state.top
} else { $win.Left = $wa.Right - 480; $win.Top = $wa.Top + 20 }
$win.Topmost = [bool]$state.topmost

# ---------- Bedienung ----------
$ui.Pill.Add_MouseLeftButtonDown({ param($s, $e)
    if ($e.ClickCount -eq 2) {
        $e.Handled = $true
        $back = 'M'; if ($script:prevSize -and $script:prevSize -ne 'P') { $back = $script:prevSize }
        $state.size = $back; Apply-View; Save-State
    }
})
$win.Add_MouseLeftButtonDown({ param($s, $e) if ($e.ClickCount -eq 2) { Update-Widget } else { if (-not $state.locked) { try { $win.DragMove(); Snap-Edges; Save-State } catch {} } } })
function Snap-Edges {
    if (-not [bool]$state.snap) { return }
    # rastet an den Rändern des Bildschirms ein, auf dem das Widget steht (Abstand unter 18 px)
    $wa0 = [System.Windows.SystemParameters]::WorkArea
    try {
        $src = [System.Windows.PresentationSource]::FromVisual($win)
        $sx = 1.0; $sy = 1.0
        if ($src -and $src.CompositionTarget) { $sx = $src.CompositionTarget.TransformToDevice.M11; $sy = $src.CompositionTarget.TransformToDevice.M22 }
        $cx = [int](($win.Left + $win.ActualWidth / 2) * $sx); $cy = [int](($win.Top + 20) * $sy)
        $wa = [System.Windows.Forms.Screen]::FromPoint((New-Object System.Drawing.Point($cx, $cy))).WorkingArea
        $wa0 = New-Object System.Windows.Rect(($wa.Left / $sx), ($wa.Top / $sy), ($wa.Width / $sx), ($wa.Height / $sy))
    } catch {}
    $w = $win.ActualWidth; $h = $win.ActualHeight; $m = 18
    if ($win.Left -gt ($wa0.Right + 5) -or ($win.Left + $w) -lt ($wa0.Left - 5) -or $win.Top -gt ($wa0.Bottom + 5)) { return }
    if ([Math]::Abs($win.Left - $wa0.Left) -lt $m) { $win.Left = $wa0.Left }
    elseif ([Math]::Abs(($win.Left + $w) - $wa0.Right) -lt $m) { $win.Left = $wa0.Right - $w }
    if ([Math]::Abs($win.Top - $wa0.Top) -lt $m) { $win.Top = $wa0.Top }
    elseif ([Math]::Abs(($win.Top + $h) - $wa0.Bottom) -lt $m) { $win.Top = $wa0.Bottom - $h }
}
$ui.RoomStrip.Add_MouseWheel({ param($s, $e) if (-not ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control)) { $e.Handled = $true; if ($e.Delta -gt 0) { Switch-Room -1 } else { Switch-Room 1 } } })
function Set-Glow($el, [bool]$on) {
    if ($null -eq $el) { return }
    if ($on) {
        $fx = New-Object Windows.Media.Effects.DropShadowEffect
        $fx.Color = [Windows.Media.Colors]::White; $fx.BlurRadius = 10; $fx.ShadowDepth = 0; $fx.Opacity = 0.45
        $el.Effect = $fx
    } else { $el.Effect = $null }
}
function Add-Hover($el) {
    if ($null -eq $el) { return }
    $el.Add_MouseEnter({ param($s1, $e1) Set-Glow $s1 $true })
    $el.Add_MouseLeave({ param($s1, $e1) Set-Glow $s1 $false })
}
function Fade-In($el, [int]$ms = 170) {
    $script:fadeSkipped = [bool]$state.reduceMotion
    if ($script:fadeSkipped) { return }
    try {
        $an = New-Object Windows.Media.Animation.DoubleAnimation(0.5, $(if ($el -eq $win) { [double]$state.opacity } else { 1.0 }), [TimeSpan]::FromMilliseconds($ms))
        $an.FillBehavior = [Windows.Media.Animation.FillBehavior]::Stop
        $el.BeginAnimation([Windows.UIElement]::OpacityProperty, $an)
    } catch { Write-Log ('Fade: ' + $_.Exception.Message) }
}
foreach ($hn in 'FamB', 'FamW', 'BtnHelp', 'BtnLang', 'BtnMode', 'BtnUpd', 'TourOk', 'WMore', 'WLess', 'C1', 'C2', 'C3', 'C4', 'SzBS', 'SzBM', 'SzBL', 'SzBC', 'SzBP', 'DrawerClose', 'HelpClose', 'Tab') { Add-Hover $ui.$hn }
function Switch-Room([int]$dir) {
    $keys = @($script:rooms | ForEach-Object { [string]$_.key })
    if ($keys.Count -lt 2) { return }
    $i = [Array]::IndexOf($keys, [string]$state.room); if ($i -lt 0) { $i = 0 }
    $state.room = $keys[(($i + $dir) % $keys.Count + $keys.Count) % $keys.Count]
    $script:ventEnd = $null; $script:prevOpen = $null; $script:sumText = ''; $script:lastAction = $null; $script:devSig = ''; $script:openSince = $null
    Save-State; Update-Widget
}
$win.Add_KeyDown({ param($s, $e)
    switch ($e.Key) {
        'Left' { Switch-Room -1; $e.Handled = $true }
        'Right' { Switch-Room 1; $e.Handled = $true }
        'D' { $mods = [System.Windows.Input.Keyboard]::Modifiers; if (($mods -band [System.Windows.Input.ModifierKeys]::Control) -and ($mods -band [System.Windows.Input.ModifierKeys]::Shift)) { Copy-Diagnostics } else { Toggle-Mode }; $e.Handled = $true }
        'S' { $mods = [System.Windows.Input.Keyboard]::Modifiers; if (($mods -band [System.Windows.Input.ModifierKeys]::Control) -and ($mods -band [System.Windows.Input.ModifierKeys]::Shift)) { [void](Save-WidgetPicture ''); $e.Handled = $true } }
        'O' { Step-Opacity; $e.Handled = $true }
        'E' { Export-History; $e.Handled = $true }
        'W' { $state.weatherOpen = -not [bool]$state.weatherOpen; Apply-View; Save-State; $e.Handled = $true }
        'P' { $state.topmost = -not [bool]$state.topmost; $state.topmostSet = $true; $win.Topmost = [bool]$state.topmost; $miTop.IsChecked = [bool]$state.topmost; Save-State; $e.Handled = $true }
        'L' { $state.lang = $(if ($state.lang -eq 'de') { 'en' } else { 'de' }); Apply-Lang; Save-State; Update-Widget; $e.Handled = $true }
        'U' { Invoke-UpdateFlow $true; $e.Handled = $true }
        'Home' { Select-RoomIndex 0; $e.Handled = $true }
        'End' { $nr = @($script:rooms).Count; if ($nr -gt 0) { Select-RoomIndex ($nr - 1) }; $e.Handled = $true }
        'G' { if ($script:haMode -and $script:haUrl) { try { Start-Process $script:haUrl } catch {} ; $e.Handled = $true } }
        'F5' { Update-Widget; $e.Handled = $true }
        'R' { if (-not [System.Windows.Input.Keyboard]::Modifiers) { Update-Widget; $e.Handled = $true } }
        'H' { if (-not [System.Windows.Input.Keyboard]::Modifiers) { [void](Hide-Widget); $e.Handled = $true } }
        'N' { if (Test-Snooze) { Set-Snooze 'off' } else { Set-Snooze 'morning' }; $e.Handled = $true }
        'Y' { Toggle-Symbols; $e.Handled = $true }
        'M' { if (-not [System.Windows.Input.Keyboard]::Modifiers) { Toggle-Faces; $e.Handled = $true } }
        'OemQuestion' { $script:helpOpen = -not $script:helpOpen; if ($script:helpOpen) { Build-Help }; Apply-View; $e.Handled = $true }
        'F1' { $script:helpOpen = -not $script:helpOpen; if ($script:helpOpen) { Build-Help }; Apply-View; $e.Handled = $true }
        'Q' { Toggle-Snooze; $e.Handled = $true }
        'A' { Show-Alerts; $e.Handled = $true }
        'T' { $state.theme = $(switch ([string]$state.theme) { 'auto' { 'day' } 'day' { 'night' } default { 'auto' } }); Apply-Theme; Save-State; Apply-Lang; $e.Handled = $true }
        'C' { $mods = [System.Windows.Input.Keyboard]::Modifiers; if ($mods -band [System.Windows.Input.ModifierKeys]::Control) { if ($mods -band [System.Windows.Input.ModifierKeys]::Shift) { Copy-AllRooms } else { Copy-Readings }; $e.Handled = $true } }
        { $_ -match '^(D|NumPad)[1-9]$' } { Select-RoomIndex ([int]([string]$_)[-1].ToString() - 1); $e.Handled = $true }
        'Escape' { $script:helpOpen = $false; $state.drawerOpen = $false; Apply-View; $e.Handled = $true }
        { $_ -eq 'OemPlus' -or $_ -eq 'Add' } { Step-Size 1; $e.Handled = $true }
        { $_ -eq 'OemMinus' -or $_ -eq 'Subtract' } { Step-Size -1; $e.Handled = $true }
    }
})

$ui.Spark.Background = [Windows.Media.Brushes]::Transparent
$ui.Spark.Add_MouseMove({ param($s, $e)
    $aw = [Math]::Max($s.ActualWidth, 1.0); $w2 = 205.0
    $r = Get-SparkPoint ($e.GetPosition($s).X * ($w2 / $aw))
    if (-not $r) { return }
    $ui.SparkR.Text = [string]$r.text
    Clear-SparkMark
    $ln = New-Object Windows.Shapes.Line
    $ln.X1 = $r.px; $ln.X2 = $r.px; $ln.Y1 = 0; $ln.Y2 = 62; $ln.Stroke = Brush '#FFE6EBF2'; $ln.StrokeThickness = 1; $ln.Tag = 'mark'; $ln.IsHitTestVisible = $false
    [void]$ui.Spark.Children.Add($ln)
})
$ui.Spark.Add_MouseLeave({ Clear-SparkMark; $ui.SparkR.Text = (T 'now') })

foreach ($k in 'S', 'M', 'L', 'C', 'P') {
    $ui.('SzB' + $k).Tag = $k
    $ui.('SzB' + $k).Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; if ([string]$s.Tag -eq 'P' -and $state.size -ne 'P') { $script:prevSize = $state.size }; $state.size = [string]$s.Tag; Apply-View; Save-State })
}
$ui.WLine.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; $state.weatherOpen = $true; Apply-View; Save-State })
$ui.WLess.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; $state.weatherOpen = $false; Apply-View; Save-State })
$ui.Panel.Add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    if ($script:ventEnd) { $script:ventEnd = $null; $script:ventDone = $false }
    elseif ($script:last -and ([string]$script:last.action -eq 'oeffnen')) {
        $len = 10
        if ($script:last.ventMin -and [int]$script:last.ventMin -gt 0) { $len = [int]$script:last.ventMin }
        $script:ventLen = $len; $script:ventEnd = (Get-Date).AddMinutes($len); $script:ventDone = $false; $script:ventStartCo2 = $script:curCo2
    }
    if ($script:last) { Show-Data $script:last }
})
for ($k = 0; $k -lt 4; $k++) {
    $cb = $ui.('C' + ($k + 1)); $cb.Tag = $k
    $cb.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; $state.metric = [int]$s.Tag; if ($script:last) { Show-Data $script:last }; Save-State })
    $cb.Add_MouseRightButtonUp({ param($s, $e) $e.Handled = $true; Show-HelpSection (19 + [int]$s.Tag) })
}
$ui.SparkBox.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; if ($state.sparkHours -eq 3) { $state.sparkHours = 24 } elseif ($state.sparkHours -eq 24) { $state.sparkHours = 168 } else { $state.sparkHours = 3 }; if ($script:last) { Show-Data $script:last }; Save-State })
$ui.TourOk.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; $state.tourDone = $true; $state.seenVer = $appVersion; $ui.Tour.Visibility = 'Collapsed'; Save-State; Apply-View })
$ui.BtnMode.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; Toggle-Mode })
$ui.Tab.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; $state.drawerOpen = $true; Apply-View; Save-State })
$ui.DrawerClose.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; $state.drawerOpen = $false; Apply-View; Save-State })

$ui.Footer.Add_MouseLeftButtonDown({ param($s, $e) if ($script:last -and $script:last.warn) { $e.Handled = $true; Show-SensorDialog } })

$menu = New-Object System.Windows.Controls.ContextMenu
$miRefresh = New-Object System.Windows.Controls.MenuItem; $miRefresh.Header = 'Jetzt aktualisieren'
$miPop = New-Object System.Windows.Controls.MenuItem; $miPop.IsCheckable = $true; $miPop.IsChecked = [bool]$state.popup
$miTop = New-Object System.Windows.Controls.MenuItem; $miTop.Header = 'Immer im Vordergrund'; $miTop.IsCheckable = $true; $miTop.IsChecked = [bool]$state.topmost
$miLog = New-Object System.Windows.Controls.MenuItem; $miLog.Header = 'Protokoll öffnen (bei Problemen)'
$miReset = New-Object System.Windows.Controls.MenuItem; $miReset.Header = 'Fenster zurücksetzen (oben rechts)'
$miSound = New-Object System.Windows.Controls.MenuItem; $miSound.Header = 'Hinweiston beim Lüften'; $miSound.IsCheckable = $true; $miSound.IsChecked = [bool]$state.sound
$miTray = New-Object System.Windows.Controls.MenuItem; $miTray.IsCheckable = $true; $miTray.IsChecked = [bool]$state.tray
$miHa = New-Object System.Windows.Controls.MenuItem
$miMode = New-Object System.Windows.Controls.MenuItem
$miBlatt = New-Object System.Windows.Controls.MenuItem; $miBlatt.Visibility = 'Collapsed'; $miBlatt.Add_Click({ Open-Guardian 'blattwaechter' })
$miWasser = New-Object System.Windows.Controls.MenuItem; $miWasser.Visibility = 'Collapsed'; $miWasser.Add_Click({ Open-Guardian 'wasserwaechter' })
$miBig = New-Object System.Windows.Controls.MenuItem
$miSmall = New-Object System.Windows.Controls.MenuItem
$miCopy = New-Object System.Windows.Controls.MenuItem
$miCopyAll = New-Object System.Windows.Controls.MenuItem
$miExport = New-Object System.Windows.Controls.MenuItem
$miSnooze = New-Object System.Windows.Controls.MenuItem
$miTheme = New-Object System.Windows.Controls.MenuItem
$miDemo = New-Object System.Windows.Controls.MenuItem
$miHaSup = New-Object System.Windows.Controls.MenuItem
$miCoffee = New-Object System.Windows.Controls.MenuItem
$miCoffee.Add_Click({ try { Start-Process 'https://buymeacoffee.com/dstasiak' } catch {} })
$miSens = New-Object System.Windows.Controls.MenuItem
$miHelp = New-Object System.Windows.Controls.MenuItem
$miUpd = New-Object System.Windows.Controls.MenuItem
$miCfg = New-Object System.Windows.Controls.MenuItem
$miHaOpen = New-Object System.Windows.Controls.MenuItem
$miHaPanel = New-Object System.Windows.Controls.MenuItem
$miDiag = New-Object System.Windows.Controls.MenuItem
$miPicSave = New-Object System.Windows.Controls.MenuItem
$miLock = New-Object System.Windows.Controls.MenuItem; $miLock.IsCheckable = $true; $miLock.IsChecked = [bool]$state.locked
$miOpacity = New-Object System.Windows.Controls.MenuItem
$miTaskbar = New-Object System.Windows.Controls.MenuItem; $miTaskbar.IsCheckable = $true; $miTaskbar.IsChecked = [bool]$state.taskbar
$miAuto = New-Object System.Windows.Controls.MenuItem; $miAuto.IsCheckable = $true
$miSnap = New-Object System.Windows.Controls.MenuItem; $miSnap.IsCheckable = $true; $miSnap.IsChecked = [bool]$state.snap
$miStartHid = New-Object System.Windows.Controls.MenuItem; $miStartHid.IsCheckable = $true; $miStartHid.IsChecked = [bool]$state.startHidden
$miReport = New-Object System.Windows.Controls.MenuItem
$miQuietH = New-Object System.Windows.Controls.MenuItem
$miAlerts = New-Object System.Windows.Controls.MenuItem
$miTestAl = New-Object System.Windows.Controls.MenuItem
$miQuietH.Add_Click({ Step-Quiet })
$miAlerts.Add_Click({ Show-Alerts })
$miTestAl.Add_Click({ Send-TestAlert })
$miSymbols = New-Object System.Windows.Controls.MenuItem; $miSymbols.IsCheckable = $true; $miSymbols.IsChecked = [bool]$state.symbols
$miMotion = New-Object System.Windows.Controls.MenuItem; $miMotion.IsCheckable = $true; $miMotion.IsChecked = [bool]$state.reduceMotion
$miFaces = New-Object System.Windows.Controls.MenuItem; $miFaces.IsCheckable = $true; $miFaces.IsChecked = [bool]$state.emojiFaces
$miClrAl = New-Object System.Windows.Controls.MenuItem
$miReset2 = New-Object System.Windows.Controls.MenuItem
$miHover = New-Object System.Windows.Controls.MenuItem; $miHover.IsCheckable = $true; $miHover.IsChecked = [bool]$state.hoverFull
$miBkSave = New-Object System.Windows.Controls.MenuItem
$miBkLoad = New-Object System.Windows.Controls.MenuItem
$miPicCopy = New-Object System.Windows.Controls.MenuItem
$miAbout = New-Object System.Windows.Controls.MenuItem
$miNews = New-Object System.Windows.Controls.MenuItem
$miBug = New-Object System.Windows.Controls.MenuItem
$miData = New-Object System.Windows.Controls.MenuItem
$miExit = New-Object System.Windows.Controls.MenuItem
$miRefresh.Add_Click({ Update-Widget })
$miTop.Add_Click({ $state.topmost = [bool]$miTop.IsChecked; $state.topmostSet = $true; $win.Topmost = $state.topmost; Save-State })
$miTray.Add_Click({ $state.tray = [bool]$miTray.IsChecked; if ($script:tray) { $script:tray.Visible = $state.tray }; Save-State })
$miPop.Add_Click({ $state.popup = [bool]$miPop.IsChecked; Save-State })
$miLog.Add_Click({ try { if (-not (Test-Path $logFile)) { Set-Content -Path $logFile -Value (T 'no_errors') -Encoding UTF8 }; Start-Process notepad.exe -ArgumentList ('"' + $logFile + '"') } catch {} })
$miReset.Add_Click({ $w0 = [System.Windows.SystemParameters]::WorkArea; $win.Left = [Math]::Max($w0.Left, $w0.Right - $win.ActualWidth - 20); $win.Top = $w0.Top + 20; Save-State })
$miSound.Add_Click({ $state.sound = $miSound.IsChecked; Save-State })
$miExit.Add_Click({ Exit-App })
$miHa.Add_Click({ Show-HaDialog })
$miHaOpen.Add_Click({ try { if ($script:haUrl) { Start-Process $script:haUrl } } catch { Write-Log ('HA öffnen: ' + $_.Exception.Message) } })
$miHaPanel.Add_Click({ try { if ($script:haUrl) { Start-Process ($script:haUrl.TrimEnd('/') + '/luftwaechter') } } catch { Write-Log ('HA-Ansicht: ' + $_.Exception.Message) } })
$miDiag.Add_Click({ Copy-Diagnostics })
$miPicSave.Add_Click({ $pp = Save-WidgetPicture ''; if ($pp) { try { Start-Process explorer.exe -ArgumentList ('/select,"' + $pp + '"') } catch {} } })
$miPicCopy.Add_Click({ [void](Copy-WidgetPicture) })
$miLock.Add_Click({ $state.locked = [bool]$miLock.IsChecked; Save-State })
$miOpacity.Add_Click({ Step-Opacity })
$miSnap.Add_Click({ $state.snap = [bool]$miSnap.IsChecked; Save-State })
$miStartHid.Add_Click({ $state.startHidden = [bool]$miStartHid.IsChecked; Save-State })
$miReport.Add_Click({ try { Copy-Diagnostics; Start-Process ($repoUrl + '/issues/new?template=bug_report.yml') } catch { Write-Log ('Melden: ' + $_.Exception.Message) } })
$miHover.Add_Click({ $state.hoverFull = [bool]$miHover.IsChecked; Save-State })
$miSymbols.Add_Click({ $state.symbols = [bool]$miSymbols.IsChecked; Save-State; if ($script:last) { Show-Data $script:last } })
$miMotion.Add_Click({ $state.reduceMotion = [bool]$miMotion.IsChecked; Save-State; Set-FaceMotion })
$miFaces.Add_Click({ $state.emojiFaces = [bool]$miFaces.IsChecked; Save-State; Refresh-Faces })
$miClrAl.Add_Click({ Clear-Alerts })
$miReset2.Add_Click({
    try {
        $ans = [System.Windows.MessageBox]::Show((T 'reset_ask'), (T 'm_reset2'), 'YesNo', 'Question')
        if ($ans -eq 'Yes' -and (Reset-Settings)) { Sync-MenuChecks; Apply-Window; Apply-Theme; Apply-Lang; Apply-View; Save-State; Update-Widget }
    } catch { Write-Log ('Zurücksetzen: ' + $_.Exception.Message) }
})
$miBkSave.Add_Click({
    try {
        $f = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Luftwaechter-Einstellungen.json'
        if (Export-Settings $f) { Start-Process explorer.exe -ArgumentList ('/select,"' + $f + '"') }
    } catch { Write-Log ('Sicherung: ' + $_.Exception.Message) }
})
$miBkLoad.Add_Click({
    try {
        $d = New-Object System.Windows.Forms.OpenFileDialog
        $d.Filter = 'Luftwächter (*.json)|*.json'; $d.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
        if ($d.ShowDialog() -eq 'OK' -and (Import-Settings $d.FileName)) {
            $miPop.IsChecked = [bool]$state.popup; $miTray.IsChecked = [bool]$state.tray; $miSound.IsChecked = [bool]$state.sound; $miTop.IsChecked = [bool]$state.topmost
            $miLock.IsChecked = [bool]$state.locked; $miTaskbar.IsChecked = [bool]$state.taskbar; $miHover.IsChecked = [bool]$state.hoverFull; $miSymbols.IsChecked = [bool]$state.symbols; $miMotion.IsChecked = [bool]$state.reduceMotion; $miFaces.IsChecked = [bool]$state.emojiFaces
            $win.Topmost = [bool]$state.topmost; Apply-Window; Apply-Theme; Apply-Lang; Save-State; Update-Widget
        }
    } catch { Write-Log ('Wiederherstellen: ' + $_.Exception.Message) }
})
$win.Add_MouseEnter({ if ($state.hoverFull) { $win.Opacity = 1.0 } })
$win.Add_MouseLeave({ $win.Opacity = [double]$state.opacity })
$miTaskbar.Add_Click({ $state.taskbar = [bool]$miTaskbar.IsChecked; Apply-Window; Save-State })
$miAuto.Add_Click({ if (-not (Set-Autostart ([bool]$miAuto.IsChecked))) { $miAuto.IsChecked = (Test-Autostart) } })
$miAbout.Add_Click({ try { [void][System.Windows.MessageBox]::Show((Get-AboutText), (T 'm_about'), 'OK', 'Information') } catch { Write-Log ('Über: ' + $_.Exception.Message) } })
$miNews.Add_Click({ try { Start-Process ('https://github.com/DanStasiak/airguard-widget/releases/tag/v' + $appVersion) } catch { Write-Log ('Versionshinweise: ' + $_.Exception.Message) } })
$miBug.Add_Click({ try { Start-Process 'https://github.com/DanStasiak/airguard-widget/issues/new/choose' } catch { Write-Log ('Problem melden: ' + $_.Exception.Message) } })
$miData.Add_Click({ try { if (Test-Path $stateDir) { Start-Process explorer.exe -ArgumentList ('"' + $stateDir + '"') } } catch { Write-Log ('Datenordner: ' + $_.Exception.Message) } })
$miMode.Add_Click({ Toggle-Mode })
$miCopy.Add_Click({ Copy-Readings })
$miCopyAll.Add_Click({ Copy-AllRooms })
$miExport.Add_Click({ Export-History })
$miSnooze.Add_Click({ Toggle-Snooze })
$miSnoozeM = New-Object System.Windows.Controls.MenuItem
$miSnoozeM.Add_Click({ Set-Snooze 'morning' })
$miTheme.Add_Click({ $state.theme = $(switch ([string]$state.theme) { 'auto' { 'day' } 'day' { 'night' } default { 'auto' } }); Apply-Theme; Save-State; Apply-Lang })
$miDemo.Add_Click({ $state.demo = -not [bool]$state.demo; $state.room = ''; Save-State; Apply-Lang; Update-Widget })
$miHaSup.Add_Click({ try { Start-Process 'https://www.home-assistant.io/' } catch {} })
function Step-Size([int]$dir) {
    $ord = @('S', 'M', 'L', 'XL')
    $i = [Array]::IndexOf($ord, [string]$state.size)
    if ($i -lt 0) { $i = 1 }
    $n = [Math]::Max(0, [Math]::Min($ord.Count - 1, $i + $dir))
    $state.size = $ord[$n]; Apply-View; Save-State
}
$miBig.Add_Click({ Step-Size 1 })
$miSmall.Add_Click({ Step-Size -1 })
$win.Add_PreviewMouseWheel({ param($s, $e) if ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) { $e.Handled = $true; if ($e.Delta -gt 0) { Step-Size 1 } else { Step-Size -1 } } })
$miSens.Add_Click({ Show-SensorDialog })
$miHelp.Add_Click({ $script:helpOpen = $true; Apply-View })
$miCfg.Add_Click({ try { if (-not (Test-Path $cfgFile)) { Copy-Item (Join-Path $dir 'config.example.json') $cfgFile }; Start-Process notepad.exe -ArgumentList ('"' + $cfgFile + '"') } catch { Write-Log ('Konfig: ' + $_.Exception.Message) } })
$miUpd.Add_Click({ Invoke-UpdateFlow $true })
$miAdv = New-Object System.Windows.Controls.MenuItem
foreach ($mx in @($miHaOpen, $miHaPanel, $miHa, $miSens, $miCfg, $miAuto, $miBkSave, $miBkLoad, $miData, $miAlerts, $miClrAl, $miTestAl, $miReset2, $miReport, $miDiag, $miLog, $miDemo)) { [void]$miAdv.Items.Add($mx) }
function Update-HaMenu { $miAuto.IsChecked = (Test-Autostart); if ($script:trayMiHa) { $script:trayMiHa.Visible = [bool]$script:haMode }; $vis = $(if ($script:haMode) { 'Visible' } else { 'Collapsed' }); $miHaOpen.Visibility = $vis; $miHaPanel.Visibility = $vis }
$menu.Add_Opened({ Update-HaMenu })
$menuGroups = @(
    @($miMode, $miTheme, $miBig, $miSmall, $miBlatt, $miWasser),
    @($miSnooze, $miSnoozeM, $miQuietH, $miPop, $miTray, $miSound, $miTop),
    @($miRefresh, $miCopy, $miCopyAll, $miExport),
    @($miReset, $miLock, $miOpacity, $miHover, $miSymbols, $miMotion, $miFaces, $miTaskbar, $miSnap, $miStartHid, $miPicSave, $miPicCopy, $miAdv),
    @($miHelp, $miNews, $miBug, $miAbout, $miCoffee, $miHaSup, $miUpd),
    @($miExit)
)
for ($gi = 0; $gi -lt $menuGroups.Count; $gi++) {
    if ($gi -gt 0) { [void]$menu.Items.Add((New-Object System.Windows.Controls.Separator)) }
    foreach ($mx in $menuGroups[$gi]) { [void]$menu.Items.Add($mx) }
}
$win.ContextMenu = $menu


# ---------- Sprache / Hilfe ----------
function Get-FooterText { if ($footerCfg) { return $footerCfg }; return (T 'footer') }
$script:helpOrder = @(1, 2, 3, 23, 4, 5, 19, 20, 21, 22, 6, 7, 8, 9, 10, 18, 11, 15, 16, 13, 14, 17, 12)
$script:helpOpenSec = @{ 1 = $true }
$script:helpBodies = @{}; $script:helpHeads = @{}; $script:helpTitles = @{}
function Get-HelpLive([int]$id) {
    if ($id -lt 19 -or $id -gt 22 -or -not $script:last) { return '' }
    try {
        $v = @($script:last.values)[$id - 19]
        if ($null -eq $v -or [string]$v.value -eq '') { return '' }
        $lv = @('gut', 'mittel', 'schlecht')[[int]$v.level]
        return ' · ' + (T 'help_now' ([string]$v.value) ([string]$v.unit) (Get-LevelText $lv))
    } catch { return '' }
}
function Set-HelpHead([int]$id) {
    $open = [bool]$script:helpOpenSec[$id]
    $script:helpHeads[$id].Text = $(if ($open) { '▾ ' } else { '▸ ' }) + $script:helpTitles[$id]
    $script:helpBodies[$id].Visibility = $(if ($open) { 'Visible' } else { 'Collapsed' })
}
function Toggle-HelpSection([int]$id, $force = $null) {
    $open = -not [bool]$script:helpOpenSec[$id]
    if ($null -ne $force) { $open = [bool]$force }
    $script:helpOpenSec[$id] = $open
    Set-HelpHead $id
}
function Set-HelpAll([bool]$open) { foreach ($id in $script:helpOrder) { $script:helpOpenSec[$id] = $open; Set-HelpHead $id } }
function Show-HelpSection([int]$id) {
    $script:helpOpen = $true
    Build-Help
    Toggle-HelpSection $id $true
    Apply-View
    try { $ui.HelpBody.UpdateLayout(); $script:helpHeads[$id].BringIntoView() } catch {}
}
function Build-Help {
    $ui.HelpBody.Children.Clear()
    $script:helpBodies = @{}; $script:helpHeads = @{}; $script:helpTitles = @{}
    $bar = New-Object Windows.Controls.StackPanel; $bar.Orientation = 'Horizontal'; $bar.Margin = New-Object Windows.Thickness(0, 4, 0, 2)
    $ex = New-Text (T 'help_expand') 12 '#FFD9D0FF' $false; $ex.Cursor = 'Hand'
    $sep = New-Text '   ·   ' 12 '#FFC0BCE0' $false
    $co = New-Text (T 'help_collapse') 12 '#FFD9D0FF' $false; $co.Cursor = 'Hand'
    $ex.Add_MouseLeftButtonDown({ param($s1, $e1) $e1.Handled = $true; Set-HelpAll $true })
    $co.Add_MouseLeftButtonDown({ param($s1, $e1) $e1.Handled = $true; Set-HelpAll $false })
    [void]$bar.Children.Add($ex); [void]$bar.Children.Add($sep); [void]$bar.Children.Add($co)
    [void]$ui.HelpBody.Children.Add($bar)
    foreach ($i in $script:helpOrder) {
        $script:helpTitles[$i] = (T ('h' + $i)) + (Get-HelpLive $i)
        $h = New-Text '' 15 '#FFFFFFFF' $true
        $h.Margin = New-Object Windows.Thickness(0, 10, 0, 2); $h.Cursor = 'Hand'; $h.Tag = $i; $h.TextWrapping = 'Wrap'
        $h.Add_MouseLeftButtonDown({ param($s1, $e1) $e1.Handled = $true; Toggle-HelpSection ([int]$s1.Tag) })
        $bk = 'b' + $i; $bt = $(if ($i -eq 12) { T $bk $repoUrl } else { T $bk }); $b = New-Text $bt 13 '#FFECEAF8' $false
        $b.TextWrapping = 'Wrap'; $b.Margin = New-Object Windows.Thickness(16, 0, 0, 4)
        $script:helpHeads[$i] = $h; $script:helpBodies[$i] = $b
        Set-HelpHead $i
        [void]$ui.HelpBody.Children.Add($h); [void]$ui.HelpBody.Children.Add($b)
    }
    $ui.HelpTitle.Text = (T 'help_title') + ' · Luftwächter'
    $ui.HelpVer.Text = $version + '  ·  ' + $copyright
}
function Apply-Lang {
    $ui.SzC.Text = (T 'sz_c'); $ui.SzP.Text = (T 'sz_p')
    $ui.WMoreT.Text = (T 'more'); $ui.WLessT.Text = (T 'less'); $ui.WTitleT.Text = (T 'outside') + $(if ($place) { ' · ' + $place.ToUpper() } else { '' })
    $ui.SparkR.Text = (T 'now'); $ui.SparkBox.ToolTip = (T 'spark_tip'); for ($k = 1; $k -le 4; $k++) { $ui.('C' + $k).ToolTip = (T ('chip_tip_' + $k)) }; $ui.Pill.ToolTip = (T 'pill_tip')
    $ui.BtnHelp.ToolTip = (T 'help_tip'); $ui.BtnLang.ToolTip = (T 'lang_tip')
    $ui.SzBS.ToolTip = (T 'sz_tip_s'); $ui.SzBM.ToolTip = (T 'sz_tip_m'); $ui.SzBL.ToolTip = (T 'sz_tip_l'); $ui.SzBC.ToolTip = (T 'sz_tip_c'); $ui.SzBP.ToolTip = (T 'sz_tip_p')
    $ui.Time.ToolTip = (T 'time_tip'); $ui.DrawerClose.ToolTip = (T 'drawer_close_tip'); $ui.Tab.ToolTip = (T 'tab_tip'); $ui.HelpClose.ToolTip = (T 'help_close_tip'); $miAdv.Header = (T 'm_adv')
    foreach ($k in 'De', 'En') { $ui.('Lang' + $k).Foreground = Brush '#FFC0BCE0'; $ui.('Lang' + $k).FontWeight = 'Normal' }
    if ($state.lang -eq 'en') { $ui.LangEn.Foreground = Brush '#FFFFFFFF'; $ui.LangEn.FontWeight = 'Bold' } else { $ui.LangDe.Foreground = Brush '#FFFFFFFF'; $ui.LangDe.FontWeight = 'Bold' }
    $miBlatt.Header = (T 'm_blatt'); $miWasser.Header = (T 'm_wasser'); $miCopy.Header = (T 'm_copy'); $miCopyAll.Header = (T 'm_copy_all'); $miExport.Header = (T 'm_export');
    if ($script:trayMiExit) { $script:trayMiOpacity.Text = (T 'm_opacity' ([int][Math]::Round([double]$state.opacity * 100))); $script:trayMiLock.Text = (T 'm_lock'); $script:trayMiLock.Checked = [bool]$state.locked; $script:trayMiExit.Text = (T 'm_exit'); $script:trayMiRefresh.Text = (T 'm_refresh'); $script:trayMiQuietM.Text = (T 'm_snooze_m'); $script:trayMiQuiet.Text = $(if (Test-Snooze) { T 'm_snooze_off' ($script:snoozeUntil.ToString('HH:mm')) } else { T 'm_snooze' }) }
 $miSnoozeM.Header = (T 'm_snooze_m'); $miSnooze.Header = $(if (Test-Snooze) { T 'm_snooze_off' ($script:snoozeUntil.ToString('HH:mm')) } else { T 'm_snooze' }); $miTheme.Header = $(switch ([string]$state.theme) { 'day' { T 'm_theme_day' } 'night' { T 'm_theme_night' } default { T 'm_theme_auto' } }); $miDemo.Header = $(if ($state.demo) { T 'm_demo_off' } else { T 'm_demo' }); $miHaSup.Header = (T 'm_ha_support'); $miBig.Header = (T 'm_bigger'); $miSmall.Header = (T 'm_smaller'); $miRefresh.Header = (T 'm_refresh'); $miTop.Header = (T 'm_top'); $miPop.Header = (T 'm_pop'); $miTray.Header = (T 'm_tray'); if ($script:trayMiOpen) { $script:trayMiOpen.Text = (T 'tray_open'); $script:trayMiExit.Text = (T 'm_exit') }; $miSound.Header = (T 'm_sound'); $miReset.Header = (T 'm_reset'); $miLog.Header = (T 'm_log'); $miHelp.Header = (T 'm_help'); $miHa.Header = (T 'm_ha'); $miHaOpen.Header = (T 'm_ha_open'); $miHaPanel.Header = (T 'm_ha_panel'); $miDiag.Header = (T 'm_diag'); $miNews.Header = (T 'm_news'); $miBug.Header = (T 'm_bug'); $miData.Header = (T 'm_data'); $miPicSave.Header = (T 'm_pic_save'); $miLock.Header = (T 'm_lock'); $miOpacity.Header = (T 'm_opacity' ([int][Math]::Round([double]$state.opacity * 100))); $miTaskbar.Header = (T 'm_taskbar'); $miAuto.Header = (T 'm_auto'); $miHover.Header = (T 'm_hover'); $miSnap.Header = (T 'm_snap'); $miStartHid.Header = (T 'm_starthid'); $miReport.Header = (T 'm_report'); $miCoffee.Header = (T 'm_coffee'); $miAlerts.Header = (T 'm_alerts'); $miTestAl.Header = (T 'm_test_alert'); $miQuietH.Header = (T 'm_quiet_h' $(if ($state.quietOn) { ('{0:00}–{1:00}' -f [int]$state.quietFrom, [int]$state.quietTo) } else { T 'm_quiet_off' })); $miBkSave.Header = (T 'm_bk_save'); $miBkLoad.Header = (T 'm_bk_load'); $miPicCopy.Header = (T 'm_pic_copy'); $miAbout.Header = (T 'm_about'); if ($script:trayMiHa) { $script:trayMiHa.Text = (T 'tray_ha') }; $miMode.Header = $(if ($state.simple) { T 'm_mode_full' } else { T 'm_mode_simple' }); $miSens.Header = (T 'm_sens'); $miCfg.Header = (T 'm_cfg'); $miUpd.Header = (T 'm_upd'); $miExit.Header = (T 'm_exit'); $miSymbols.Header = (T 'm_symbols'); $miMotion.Header = (T 'm_motion'); $miFaces.Header = (T 'm_faces'); $miClrAl.Header = (T 'm_alerts_clear'); $miReset2.Header = (T 'm_reset2'); Update-AlertHeader
    $ui.RoomName.Text = 'Luftwächter'; $ui.TitleTag.Text = (Get-Tagline)
    $ui.Footer.Text = (Get-FooterText)
    $ui.Copy.Text = $copyright + ' · GitHub'; $ui.Copy.ToolTip = (T 'copy_tip'); $ui.Ver.ToolTip = (T 'ver_tip')
    Set-UpdateButton
    Build-Help
    $script:devSig = ''
    if ($script:last) { Show-Data $script:last }
}

$ui.FamB.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; Open-Guardian 'blattwaechter' })
$ui.FamW.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; Open-Guardian 'wasserwaechter' })
$ui.BtnHelp.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; $script:helpOpen = $true; Build-Help; Apply-View })
$ui.HelpClose.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; $script:helpOpen = $false; Apply-View })
$ui.LangDe.Tag = 'de'; $ui.LangEn.Tag = 'en'
foreach ($k in 'De', 'En') {
    $ui.('Lang' + $k).Cursor = 'Hand'
    $ui.('Lang' + $k).Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; if ($state.lang -ne [string]$s.Tag) { $state.lang = [string]$s.Tag; Apply-Lang; Save-State; Update-Widget } })
}


# ---------- Updates über GitHub ----------
$script:newVer = $null
function Set-UpdateButton {
    if ($script:newVer) { $ui.BtnUpdT.Text = (T 'upd_new' ('v' + $script:newVer)); $ui.BtnUpdT.Foreground = Brush '#FF10281B'; $ui.BtnUpd.Background = Brush '#FFD9D0FF' }
    else { $ui.BtnUpdT.Text = (T 'upd_btn'); $ui.BtnUpdT.Foreground = Brush '#FFFFFFFF'; $ui.BtnUpd.Background = Brush '#FF3B3862' }
    if ($script:newVer) { $ui.BtnUpd.ToolTip = (T 'upd_tip_new' ('v' + $script:newVer)) }
    elseif ($script:lastUpdCheck) { $ui.BtnUpd.ToolTip = (T 'upd_tip' $script:lastUpdCheck.ToString('HH:mm') $updMinutes) }
    else { $ui.BtnUpd.ToolTip = (T 'upd_tip_never') }
    Apply-Simple
}
function Get-LatestRelease {
    $api = 'https://api.github.com/repos/' + $repoOwner + '/' + $repoName + '/releases/latest'
    return (Invoke-RestMethod -Uri $api -Headers @{ 'User-Agent' = 'Luftwaechter-Updater'; 'Accept' = 'application/vnd.github+json' } -TimeoutSec 10)
}
function Test-Newer([string]$remote, [string]$local) {
    try { return ([version]$remote.TrimStart('v')) -gt ([version]$local) } catch { return $false }
}
function Read-Changelog {
    $list = @()
    try {
        $f = Join-Path $dir 'CHANGELOG.md'
        if (-not (Test-Path $f)) { return @() }
        $cur = $null
        foreach ($ln in (Get-Content -Path $f -Encoding UTF8)) {
            if ($ln -match '^##\s+\[(.+?)\]\s*-?\s*(.*)$') {
                $v = $Matches[1]; $mj = ($v -split '[\. ]')[0]
                $cur = [pscustomobject]@{ ver = $v; date = [string]$Matches[2]; major = $mj; lines = @(); de = @() }
                $list += $cur
            } elseif ($cur -and $ln.Trim() -ne '') {
                $t = ($ln.Trim() -replace '^-\s+', '')
                if ($t -match '^DE:\s*(.*)$') { $cur.de += $Matches[1] } else { $cur.lines += $t }
            }
        }
    } catch { Write-Log ('Changelog: ' + $_.Exception.Message) }
    if ($state.lang -ne 'en') { foreach ($e in $list) { if (@($e.de).Count -gt 0) { $e.lines = @($e.de) } } }
    return $list
}
function Show-UpdateDialog($rel, [string]$remote, [bool]$isNew) {
    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Luftwächter" Width="560" SizeToContent="Height" MaxHeight="720" WindowStartupLocation="CenterScreen" Topmost="True" ResizeMode="NoResize" Background="#FF1A1931" FontFamily="Segoe UI">
  <StackPanel Margin="22">
    <TextBlock x:Name="UTitle" Foreground="White" FontSize="21" FontWeight="Bold" TextWrapping="Wrap"/>
    <TextBlock x:Name="USub" Foreground="#FFC8C5E6" FontSize="13" Margin="0,4,0,10"/>
    <Border Background="#33000000" CornerRadius="8" Margin="0,0,0,16" Padding="12"><ScrollViewer MaxHeight="470" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="UBody"/></ScrollViewer></Border>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right"><Button x:Name="UNo" Padding="16,6" Margin="0,0,8,0"/><Button x:Name="UYes" Padding="16,6" IsDefault="True"/></StackPanel>
  </StackPanel>
</Window>
"@
    $d = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$x)))
    Set-DialogLook $d 'UTitle'
    if ($isNew) {
        $d.FindName('UTitle').Text = (T 'upd_title')
        $d.FindName('USub').Text = (T 'upd_sub' ('v' + $appVersion) ('v' + $remote))
    } else {
        $d.FindName('UTitle').Text = (T 'upd_hist')
        $d.FindName('USub').Text = (T 'upd_none' ('v' + $appVersion))
    }
    $body = $d.FindName('UBody')
    $add = { param($txt, $sz, $fg, $bold, $top) $tb = New-Text $txt $sz $fg $bold; $tb.TextWrapping = 'Wrap'; $tb.Margin = New-Object Windows.Thickness(0, $top, 0, 0); [void]$body.Children.Add($tb) }
    if ($isNew) {
        & $add (T 'upd_what') 14 '#FFA9DB62' $true 0
        $nb = ([string]$rel.body).Trim(); $nb = $nb.Replace('**', ''); if (-not $nb) { $nb = (T 'upd_nonotes') }
        & $add $nb 12.5 '#FFFFFFFF' $false 3
    }
    $log = @(Read-Changelog)
    if ($log.Count -gt 0) {
        $curMajor = ($appVersion -split '\.')[0]
        $top = 0; if ($isNew) { $top = 16 }
        & $add (T 'upd_cur' $curMajor) 14 '#FFD9D0FF' $true $top
        foreach ($e in @($log | Where-Object { $_.major -eq $curMajor })) {
            & $add ('v' + $e.ver + '  ·  ' + $e.date) 12.5 '#FFFFFFFF' $true 9
            foreach ($l in @($e.lines)) { & $add ('•  ' + $l) 12 '#FFECEAF8' $false 2 }
        }
        $others = @($log | Where-Object { $_.major -ne $curMajor })
        if ($others.Count -gt 0) {
            & $add (T 'upd_prev') 14 '#FFD9D0FF' $true 18
            $sums = @{ '3' = @('Vom Ein-Raum-Widget zur vollständigen App: mehrere Räume, ausfahrbares Geräte-Fenster (Licht, Steckdosen, Heizung, Jalousien), Wetterzeile, CO₂-Kurve mit Trend und Prognose, Lüftungs-Timer, Raumleiste, Autostart, Nachtmodus, Fehlerprotokoll, Pill-Modus, Tagesbilanz, Hilfe und DE/EN-Umschalter. Mit 3.13 kam die erste öffentliche Version (MIT-Lizenz) mit Update-Button, Konfiguration und n8n-Referenz-Backend; 3.14 brachte Tray-Symbol, Lüftungs-Benachrichtigungen und Startmenü-Eintrag, 3.15 die klickbaren Werte-Kacheln mit eigener Kurve je Messwert.', 'From a single-room widget to a complete app: multiple rooms, slide-out device panel (lights, plugs, heating, blinds), weather row, CO₂ curve with trend and forecast, ventilation timer, room strip, autostart, night dimming, error log, pill mode, daily summary, help and DE/EN toggle. 3.13 was the first public release (MIT License) with the update button, configuration and an n8n reference backend; 3.14 added the tray icon, ventilation notifications and a Start menu entry, 3.15 the clickable value tiles with their own curve per reading.') }
            foreach ($mj in @($others | ForEach-Object { $_.major } | Select-Object -Unique)) {
                $grp = @($others | Where-Object { $_.major -eq $mj })
                $a = ([string]$grp[$grp.Count - 1].ver -split ' ')[0]; $b = ([string]$grp[0].ver -split ' ')[0]
                $range = $a; if ($a -ne $b) { $range = $a + ' – ' + $b }
                & $add ((Lx 'Version ' 'Version ') + $mj + '  (' + $range + ')') 12.5 '#FFFFFFFF' $true 9
                if ($sums.ContainsKey($mj)) { $para = (Lx $sums[$mj][0] $sums[$mj][1]) }
                else { $para = ((@($grp | ForEach-Object { $_.lines }) | ForEach-Object { $_ -replace '^(New|Fix|Improved):\s*', '' }) -join ' ') }
                & $add $para 12 '#FFECEAF8' $false 2
            }
        }
    }
    $d.FindName('UNo').Content = $(if ($isNew) { T 'upd_no' } else { T 'upd_close' }); $d.FindName('UYes').Content = (T 'upd_yes')
    if (-not $isNew) { $d.FindName('UYes').Visibility = 'Collapsed'; $d.FindName('UNo').IsDefault = $true }
    $script:dlg = $d
    $d.FindName('UNo').Add_Click({ $script:dlg.DialogResult = $false })
    $d.FindName('UYes').Add_Click({ $script:dlg.DialogResult = $true })
    $r = $d.ShowDialog()
    return ($r -eq $true)
}
function Start-Update($rel) {
    $fail = $false
    try {
        if ($dir -ne $installDir) { [void][System.Windows.MessageBox]::Show((T 'upd_notinst'), 'Luftwächter', 'OK', 'Information'); return }
        $asset = @($rel.assets | Where-Object { [string]$_.name -like '*.zip' }) | Select-Object -First 1
        if (-not $asset) { throw 'Kein ZIP im Release' }
        $u = [string]$asset.browser_download_url
        if (-not $u.StartsWith('https://github.com/' + $repoOwner + '/' + $repoName + '/releases/download/')) { throw ('Unerwartete Download-Adresse: ' + $u) }
        $tmp = Join-Path $env:TEMP ('luft-update-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $tmp | Out-Null
        $zip = Join-Path $tmp 'update.zip'
        $hdr = @{ 'User-Agent' = 'Luftwaechter-Updater' }
        Invoke-WebRequest -Uri $u -OutFile $zip -UseBasicParsing -TimeoutSec 120 -Headers $hdr
        # Prüfsumme, wenn das Release eine SHA256SUMS.txt mitbringt
        $sumAsset = @($rel.assets | Where-Object { [string]$_.name -eq 'SHA256SUMS.txt' }) | Select-Object -First 1
        if ($sumAsset) {
            $su = [string]$sumAsset.browser_download_url
            if (-not $su.StartsWith('https://github.com/' + $repoOwner + '/' + $repoName + '/releases/download/')) { throw 'Unerwartete Prüfsummen-Adresse' }
            $sums = (Invoke-WebRequest -Uri $su -UseBasicParsing -TimeoutSec 30 -Headers $hdr).Content
            if ($sums -is [byte[]]) { $sums = [System.Text.Encoding]::UTF8.GetString($sums) }
            $want = $null
            foreach ($ln in ([string]$sums -split "`n")) { if ($ln -match '^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$' -and $matches[2] -eq [string]$asset.name) { $want = $matches[1] } }
            if (-not $want) { throw 'Keine Prüfsumme für das ZIP gefunden' }
            $have = (Get-FileHash -Algorithm SHA256 -Path $zip).Hash
            if ($have -ne $want.ToUpper()) { throw 'Prüfsumme stimmt nicht' }
        }
        $ex = Join-Path $tmp 'x'
        Expand-Archive -Path $zip -DestinationPath $ex -Force
        $ps1 = Get-ChildItem -Path $ex -Recurse -Filter 'Luftwaechter.ps1' | Select-Object -First 1
        if (-not $ps1) { throw 'Luftwaechter.ps1 fehlt im ZIP' }
        $perr = $null; $null = [System.Management.Automation.Language.Parser]::ParseFile($ps1.FullName, [ref]$null, [ref]$perr)
        if ($perr -and $perr.Count -gt 0) { throw ('Skript fehlerhaft: ' + $perr[0].Message) }
        $root = $ps1.DirectoryName
        $helper = Join-Path $tmp 'apply-update.ps1'
        $code = @'
param([int]$ProcId, [string]$Src, [string]$Dst)
try { Wait-Process -Id $ProcId -Timeout 30 -ErrorAction SilentlyContinue } catch {}
Start-Sleep -Milliseconds 700
$bak = Join-Path $Dst ('backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Force -Path $bak | Out-Null
$files = 'Luftwaechter.ps1', 'Start.vbs', 'Installieren.bat', 'Deinstallieren.bat', 'config.example.json', 'Schriften-Lizenz.txt', 'LICENSE', 'README.md', 'CHANGELOG.md', 'VERSION'
try {
    foreach ($f in $files) {
        $s = Join-Path $Src $f; $d = Join-Path $Dst $f
        if (Test-Path $s) { if (Test-Path $d) { Copy-Item -Force $d $bak }; Copy-Item -Force $s $d }
    }
} catch {
    foreach ($f in Get-ChildItem $bak -File) { Copy-Item -Force $f.FullName (Join-Path $Dst $f.Name) }
}
Get-ChildItem $Dst -Directory -Filter 'backup-*' | Sort-Object Name -Descending | Select-Object -Skip 2 | ForEach-Object { Remove-Item -Recurse -Force $_.FullName }
Start-Process 'wscript.exe' -ArgumentList ('"' + (Join-Path $Dst 'Start.vbs') + '"')
'@
        Set-Content -Path $helper -Value $code -Encoding UTF8
        Write-Log ('Update gestartet: ' + $appVersion + ' -> ' + [string]$rel.tag_name)
        Start-Process 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $helper + '"'), '-ProcId', [string]$PID, '-Src', ('"' + $root + '"'), '-Dst', ('"' + $dir + '"'))
        $win.Close()
    } catch {
        Write-Log ('Update: ' + $_.Exception.Message)
        [void][System.Windows.MessageBox]::Show((T 'upd_dlfail'), 'Luftwächter', 'OK', 'Warning')
    }
}
function Invoke-UpdateFlow([bool]$manual) {
    try {
        $rel = Get-LatestRelease
        $script:lastUpdCheck = Get-Date
        $remote = ([string]$rel.tag_name).TrimStart('v')
        if (Test-Newer $remote $appVersion) {
            $script:newVer = $remote; Set-UpdateButton
            if (-not $manual -and $script:notifiedVer -ne $remote) {
                $script:notifiedVer = $remote
                try { if ($script:tray -and $state.tray) { $script:tray.ShowBalloonTip(8000, 'Luftwächter', (T 'upd_balloon' ('v' + $remote)), [System.Windows.Forms.ToolTipIcon]::Info) } } catch {}
            }
            if ($manual) { if (Show-UpdateDialog $rel $remote $true) { Start-Update $rel } }
        } else {
            $script:newVer = $null; Set-UpdateButton
            if ($manual) { [void](Show-UpdateDialog $null '' $false) }
        }
    } catch {
        Write-Log ('Update-Suche: ' + $_.Exception.Message)
        if ($manual) { [void][System.Windows.MessageBox]::Show((T 'upd_fail'), 'Luftwächter', 'OK', 'Warning') }
    }
}
$ui.BtnUpd.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; Invoke-UpdateFlow $true })
$ui.TitleBox.Add_MouseLeftButtonDown({ param($s, $e) if ($e.ClickCount -ge 2) { $e.Handled = $true; Toggle-Mode } })
$ui.Copy.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; try { Start-Process $repoUrl } catch {} })
$ui.Ver.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; try { Start-Process ($repoUrl + '/releases') } catch {} })

# ---------- Takt: Aktualisieren, Pulsieren, Nachtmodus, Speichern ----------
$script:pulse = $false
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds($interval)
$script:tickN = 0
function Test-Hidden { return ($win.WindowState -eq 'Minimized' -or -not $win.IsVisible) }
function Step-Poll {
    $script:tickN++
    if ((Test-Hidden) -and ($script:tickN % 3) -ne 0) { return $false }
    Update-Widget; return $true
}
$timer.Add_Tick({ [void](Step-Poll) })
$win.Add_StateChanged({ if ($win.WindowState -ne 'Minimized') { Update-Widget } })

$pulseTimer = New-Object System.Windows.Threading.DispatcherTimer
$pulseTimer.Interval = [TimeSpan]::FromMilliseconds(1000)
$pulseTimer.Add_Tick({
    $h = (Get-Date).Hour
    # Tag-/Nachtdesign: Die Durchsichtigkeit stellt der Nutzer ein (Taste O), die Farbe wechselt
    $win.Opacity = (Get-TargetOpacity $win.IsMouseOver)
    $nt = $false
    switch ([string]$state.theme) { 'night' { $nt = $true } 'day' { $nt = $false } default { $nt = ($h -ge 22 -or $h -lt 7) } }
    if ($nt -ne $script:nightOn) { Apply-Theme }
    if ($script:newVer -and $ui.BtnUpd -and -not [bool]$state.reduceMotion) { $script:updOn = -not $script:updOn; if ($script:updOn) { $ui.BtnUpd.Background = Brush '#FFD9D0FF' } else { $ui.BtnUpd.Background = Brush '#FFB9ADF2' } }
    if ($script:pulse -and -not [bool]$state.reduceMotion) { $script:pulseOn = -not $script:pulseOn; if ($script:pulseOn) { $ui.Glow.Opacity = 0.95 } else { $ui.Glow.Opacity = 0.25 } }
    else { $ui.Glow.Opacity = 0.5 }
})

$saveTimer = New-Object System.Windows.Threading.DispatcherTimer
$saveTimer.Interval = [TimeSpan]::FromMinutes(5)
$saveTimer.Add_Tick({ Save-State })

$firstCheck = New-Object System.Windows.Threading.DispatcherTimer
$firstCheck.Interval = [TimeSpan]::FromSeconds(12)
$firstCheck.Add_Tick({ $firstCheck.Stop(); Invoke-UpdateFlow $false })
$checkTimer = New-Object System.Windows.Threading.DispatcherTimer
$checkTimer.Interval = [TimeSpan]::FromMinutes($updMinutes)
$checkTimer.Add_Tick({ Invoke-UpdateFlow $false })

$win.Add_Closing({ Save-State; $timer.Stop(); $pulseTimer.Stop(); $saveTimer.Stop(); $firstCheck.Stop(); $checkTimer.Stop(); Close-Tray })
if ($dir -eq $installDir -and -not (Test-Path $startMenuLnk)) { New-StartMenuShortcut }
$script:firstRun = $true
$win.Add_ContentRendered({ if ($script:firstRun) { $script:firstRun = $false; if (-not $script:haMode -and $url -notmatch '^https?://') { Show-HaDialog } } })
try { $win.Icon = (Get-Mascot 'neutral') } catch { Write-Log ('Window icon: ' + $_.Exception.Message) }
Init-Tray
Apply-Lang
Apply-View
Write-Log ('Start ' + $version + ' · PowerShell ' + $PSVersionTable.PSVersion.ToString())
Update-Widget
if ($SmokeTest) {
    # Selbsttest ohne Home Assistant: Fenster zeigen, alle Ansichten mit Demo-Daten durchspielen, Fehler melden (für GitHub Actions)
    $script:smokeFail = New-Object System.Collections.ArrayList
    $l0 = 0; if (Test-Path $logFile) { $l0 = @(Get-Content -Path $logFile -Encoding UTF8).Count }
    function Smoke([string]$n, [scriptblock]$b) {
        try { $r = & $b; if ($r -eq $false) { throw 'check returned false' }; Write-Host ('ok    ' + $n) }
        catch { [void]$script:smokeFail.Add($n); Write-Host ('FAIL  ' + $n + ': ' + $_.Exception.Message + ' @line ' + $_.InvocationInfo.ScriptLineNumber) }
    }
    $script:firstRun = $false
    $script:snoozeUntil = (Get-Date).AddDays(1)
    Smoke 'window shows' { $win.Show(); $win.UpdateLayout(); $true }
    Smoke 'demo data, all rooms' { $state.demo = $true; foreach ($k in 'living', 'office', 'bed') { $state.room = $k; Update-Widget }; ($ui.Headline.Text.Length -gt 0) }
    Smoke 'simple view' { $state.simple = $true; Apply-View; Apply-Lang; $win.UpdateLayout(); $true }
    Smoke 'details view' { $state.simple = $false; Apply-View; Apply-Lang; Update-Widget; $win.UpdateLayout(); $true }
    Smoke 'English' { $state.lang = 'en'; Apply-Lang; Update-Widget; $state.lang = 'de'; Apply-Lang; $true }
    Smoke 'themes day/night/auto' { foreach ($t in 'day', 'night', 'auto') { $state.theme = $t; Apply-Theme }; ($null -ne $script:themeBg) }
    Smoke 'sizes S M L XL compact pill' { foreach ($z in 'S', 'M', 'L', 'XL', 'C', 'P', 'M') { $state.size = $z; Apply-View; $win.UpdateLayout() }; $true }
    Smoke 'bigger/smaller' { Step-Size 1; Step-Size -1; $true }
    Smoke 'daily score' {
        $now = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $state.hist['smoke'] = @(for ($i = 0; $i -lt 30; $i++) { '{0}:{1}:5:21.0:45' -f ($now - $i * 60), (700 + $i * 20) })
        $v = Get-DayScore 'smoke'; ($null -eq $v -or ($v -ge 0 -and $v -le 100))
    }
    Smoke 'help' { $script:helpOpen = $true; Apply-View; Build-Help; $script:helpOpen = $false; Apply-View; $true }
    Smoke 'update button states' { $script:newVer = '99.0.0'; Set-UpdateButton; $script:newVer = $null; Set-UpdateButton; $true }
    Smoke 'quiet time' { Apply-Lang; (Test-Snooze) }
    Smoke 'what is new card' { $state.simple = $true; $state.tourDone = $true; $state.seenVer = ''; $script:newsText = $null; Apply-View; $true }
    Smoke 'keyboard room switch' { $state.demo = $true; $state.room = 'living'; Update-Widget; Switch-Room 1; ([string]$state.room -eq 'office') }
    Smoke 'snap to edges' { $wa1 = [System.Windows.SystemParameters]::WorkArea; $state.size = 'M'; Apply-View; $win.UpdateLayout(); $win.Left = $wa1.Left + 7; $win.Top = $wa1.Top + 9; Snap-Edges; ($win.Left -eq $wa1.Left -and $win.Top -eq $wa1.Top) }
    Smoke 'quiet tag' { Show-Data $script:last; ($ui.TitleTag.Text -match '🔕') }
    Smoke 'German changelog' { $state.lang = 'de'; $e1 = @(Read-Changelog) | Select-Object -First 1; $state.lang = 'en'; $e2 = @(Read-Changelog) | Select-Object -First 1; $state.lang = 'de'; ($e1 -and $e2 -and ((@($e1.lines) -join ' ') -ne (@($e2.lines) -join ' '))) }
    Smoke 'offline message' { $script:lastOkAt = (Get-Date).AddMinutes(-6); $t = (T 'stale2' $script:lastOkAt.ToString('HH:mm') 6); ($t -match '6') }
    Smoke 'week score' { $now2 = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); $state.hist7['wk'] = @(for ($i = 0; $i -lt 100; $i++) { '{0}:{1}:5:21.0:45' -f ($now2 - $i * 600), (600 + $i * 10) }); $w = Get-WeekScore 'wk'; ($w -ge 0 -and $w -le 100) }
    Smoke 'copy readings' { Update-Widget; Copy-Readings; ($script:lastCopy -match 'CO') }
    Smoke 'snap multi-monitor' { $win.Left = [System.Windows.SystemParameters]::WorkArea.Left + 6; Snap-Edges; ([Math]::Abs($win.Left - [System.Windows.SystemParameters]::WorkArea.Left) -lt 1) }
    Smoke 'tray menu texts' { Apply-Lang; ((-not $script:tray) -or ($script:trayMiExit.Text -eq (T 'm_exit'))) }
    Smoke 'CSV export' { $state.hist7['smoke'] = $state.hist['smoke']; Export-History; ($script:lastExport -and (Test-Path $script:lastExport)) }
    Smoke 'quiet until morning' { Set-Snooze 'morning'; $ok1 = ($script:snoozeUntil -gt (Get-Date).AddMinutes(25) -and $script:snoozeUntil.Hour -eq 7 -and [string]$state.snooze -ne ''); Set-Snooze 'off'; ($ok1 -and -not (Test-Snooze) -and [string]$state.snooze -eq '') }
    Smoke 'quiet saved' { Set-Snooze 'hour'; $f1 = Get-Content $stateFile -Raw | ConvertFrom-Json; $ok2 = ([string]$f1.snooze -ne ''); Set-Snooze 'off'; $script:snoozeUntil = (Get-Date).AddDays(1); $ok2 }
    Smoke 'window rescue' { $win.Left = 99999; $win.Top = -99999; $r1 = Clamp-ToScreen; $vr1 = [System.Windows.SystemParameters]::VirtualScreenLeft + [System.Windows.SystemParameters]::VirtualScreenWidth; ($r1 -and $win.Left -lt $vr1 -and $win.Top -ge [System.Windows.SystemParameters]::VirtualScreenTop) }
    Smoke 'keyboard shortcuts' { $kw = Build-Help; $state.theme = 'auto'; $script:helpOpen = $true; Apply-View; $script:helpOpen = $false; Apply-View; $true }
    Smoke 'offline tray icon' { $script:fails = 2; $u0 = $url; $state.demo = $false; $script:haMode = $false; $url = 'http://127.0.0.1:9/x'; Update-Widget; $ok3 = ($ui.Level.Text -eq (T 'offline')); $state.demo = $true; $url = $u0; $script:fails = 0; Remove-Item $logFile -Force -ErrorAction SilentlyContinue; $ok3 }
    Smoke 'chart hover' { $state.demo = $true; $nw = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); $state.hist['living'] = @(for ($i = 60; $i -ge 0; $i--) { '{0}:{1}:9:21.5:44' -f ($nw - $i * 120), (700 + $i * 5) }); $state.metric = 0; $state.sparkHours = 3; Show-Spark 'living' '#4CAF50'; $r2 = Get-SparkPoint 100.0; ($r2 -and $r2.text -match 'ppm' -and $r2.px -ge 0 -and $r2.px -le 205) }
    Smoke 'min/max with times' { $state.metric = 1; Show-Spark 'living' '#4CAF50'; $ok4 = ($ui.Peak.Text -match '\d\d:\d\d.*\d\d:\d\d'); $state.metric = 0; Show-Spark 'living' '#4CAF50'; $ok4 }
    Smoke 'tile tooltips' { Apply-Lang; ([string]$ui.C1.ToolTip -match '1000' -and [string]$ui.C4.ToolTip -match '30') }
    Smoke 'worst room in tray' { $w5 = Get-WorstRoom ([pscustomobject]@{ level = 'gut'; rooms = @([pscustomobject]@{ name = 'A'; level = 'gut' }, [pscustomobject]@{ name = 'B'; level = 'schlecht' }) }); $n5 = Get-WorstRoom ([pscustomobject]@{ level = 'schlecht'; rooms = @([pscustomobject]@{ name = 'A'; level = 'mittel' }) }); ($w5.name -eq 'B' -and $null -eq $n5) }
    Smoke 'slow polling when minimized' { $win.WindowState = 'Minimized'; $script:tickN = 0; $r6 = @((Step-Poll), (Step-Poll), (Step-Poll)); $win.WindowState = 'Normal'; ($r6[0] -eq $false -and $r6[1] -eq $false -and $r6[2] -eq $true) }
    Smoke 'room chip tooltips' { $state.demo = $true; $state.room = 'living'; Update-Widget; $tt = @($ui.RoomStrip.Children | ForEach-Object { [string]$_.ToolTip }); ($tt.Count -ge 1 -and ($tt -join ' ') -match 'CO') }
    Smoke 'house title' { Update-Widget; ($win.Title -match 'Luftwächter' -and (Get-HouseText @([pscustomobject]@{ level = 'gut' }, [pscustomobject]@{ level = 'schlecht' })) -match '1') }
    Smoke 'screen reader name' { Update-Widget; ([System.Windows.Automation.AutomationProperties]::GetName($ui.Card) -match 'Luftwächter') }
    Smoke 'copy all rooms' { Update-Widget; Copy-AllRooms; ($script:lastCopyAll -match 'Luftwächter' -and @($script:lastCopyAll -split "`n").Count -ge 2) }
    Smoke 'number key room' { $state.room = 'living'; Update-Widget; $k0 = @($script:rooms).Count; Select-RoomIndex 1; $ok7 = ($k0 -lt 2 -or [string]$state.room -ne 'living'); Select-RoomIndex 0; $ok7 }
    Smoke 'tray tooltip length' { $dd1 = [pscustomobject]@{ color = '#FFE06060'; level = 'gut'; headline = 'Fenster offen lassen bitte jetzt'; room = [pscustomobject]@{ name = 'Büro Demo mit sehr langem Namen' }; values = @([pscustomobject]@{ key = 'CO₂'; value = '918'; unit = 'ppm' }); rooms = @([pscustomobject]@{ name = 'Wohnzimmer mit sehr langem Namen'; level = 'schlecht' }) }; Update-Tray $dd1 ''; ((-not $script:tray) -or $script:tray.Text.Length -le 63) }
    Smoke 'hover glow' { Set-Glow $ui.BtnHelp $true; $g1 = ($null -ne $ui.BtnHelp.Effect); Set-Glow $ui.BtnHelp $false; ($g1 -and $null -eq $ui.BtnHelp.Effect) }
    Smoke 'size picker highlight' { $state.size = 'L'; Apply-View; $okL = ($ui.SzBL.Background.Color.A -gt 0 -and $ui.SzBM.Background.Color.A -eq 0); $state.size = 'M'; Apply-View; ($okL -and $ui.SzBM.Background.Color.A -gt 0 -and $ui.SzBL.Background.Color.A -eq 0) }
    Smoke 'fade on room change' { $state.demo = $true; $script:lastShownRoom = 'zzz'; Update-Widget; Fade-In $ui.Panel; Fade-In $win 50; ($ui.Panel.Opacity -le 1.0) }
    Smoke 'grouped menu' { $nsep = @($menu.Items | Where-Object { $_ -is [System.Windows.Controls.Separator] }).Count; ($nsep -ge 4 -and $miAdv.Items.Count -eq 17 -and $menu.Items.Count -ge 20) }
    Smoke 'diagnostics copy' { Copy-Diagnostics; ($script:lastDiag -match ('Luftwächter ' + [regex]::Escape($appVersion)) -and $script:lastDiag -match 'opacity' -and $script:lastDiag -match 'Files: settings' -and $script:lastDiag -match 'PowerShell' -and $script:lastDiag -notmatch 'Bearer|token') }
    Smoke 'support menu items' { Apply-Lang; $okS = ([string]$miNews.Header -ne '' -and [string]$miBug.Header -ne '' -and [string]$miData.Header -ne ''); $state.lang = 'en'; Apply-Lang; $okE = ([string]$miBug.Header -match 'GitHub'); $state.lang = 'de'; Apply-Lang; ($okS -and $okE -and (Get-Diagnostics) -match 'Autostart') }
    Smoke 'opacity steps' { $state.opacity = 1.0; Step-Opacity; $a1 = [double]$state.opacity; Step-Opacity; $a2 = [double]$state.opacity; Step-Opacity; $a3 = [double]$state.opacity; ($a1 -eq 0.85 -and $a2 -eq 0.7 -and $a3 -eq 1.0 -and [Math]::Abs($win.Opacity - 1.0) -lt 0.01 -and ([string]$miOpacity.Header -match '100')) }
    Smoke 'taskbar and lock' { $state.taskbar = $false; $state.tray = $true; Apply-Window; $a = (-not $win.ShowInTaskbar); $state.tray = $false; Apply-Window; $b = $win.ShowInTaskbar; $state.tray = $true; $state.taskbar = $true; Apply-Window; $state.locked = $true; Save-State; $c = ((Get-Content $stateFile -Raw) -match '"locked":\s*true'); $state.locked = $false; Save-State; ($a -and $b -and $c) }
    Smoke 'settings backup' { $f = Join-Path $stateDir 'backup.json'; $state.theme = 'night'; $state.opacity = 0.85; $state.locked = $true; $ok1 = (Export-Settings $f); $state.theme = 'day'; $state.opacity = 1.0; $state.locked = $false; $ok2 = (Import-Settings $f); $r = ($ok1 -and $ok2 -and $state.theme -eq 'night' -and $state.opacity -eq 0.85 -and $state.locked); Set-Content -Path $f -Value '{"app":"other","opacity":0.6}' -Encoding UTF8; $bad = (Import-Settings $f); Set-Content -Path $f -Value '{"app":"Luftwaechter","opacity":5,"theme":"pink"}' -Encoding UTF8; [void](Import-Settings $f); $state.theme = 'auto'; $state.opacity = 1.0; $state.locked = $false; ($r -and -not $bad) }
    Smoke 'opaque on hover' { $state.opacity = 0.7; $state.hoverFull = $true; $a = (Get-TargetOpacity $true); $b = (Get-TargetOpacity $false); $state.hoverFull = $false; $c = (Get-TargetOpacity $true); $state.hoverFull = $true; $state.opacity = 1.0; ($a -eq 1.0 -and $b -eq 0.7 -and $c -eq 0.7) }
    Smoke 'atomic state save' { Save-State; $ok = ((Test-Path $stateFile) -and -not (Test-Path ($stateFile + '.tmp'))); $j = (Get-Content $stateFile -Raw | ConvertFrom-Json); ($ok -and $null -ne $j.snap -and $null -ne $j.startHidden) }
    Smoke 'damaged file kept as bad' { $f = Join-Path $stateDir 'broken.json'; Set-Content -Path $f -Value '{ not json' -Encoding UTF8; $r = (Backup-BadFile $f); ($r -and -not (Test-Path $f) -and (Test-Path ($f + '.bad'))) }
    Smoke 'log rotation keeps old log' { Set-Content -Path $logFile -Value ('x' * 120000) -Encoding UTF8; Write-Log 'rotation test'; ((Test-Path ($logFile + '.old')) -and ((Get-Item $logFile).Length -lt 1000)) }
    Smoke 'snap and start hidden saved' { $state.snap = $false; $state.startHidden = $true; Save-State; $j = (Get-Content $stateFile -Raw | ConvertFrom-Json); $ok = ($j.snap -eq $false -and $j.startHidden -eq $true); $state.snap = $true; $state.startHidden = $false; Save-State; $ok }
    Smoke 'autostart toggle' { $startupLnk = Join-Path $stateDir 'autostart-test.lnk'; $o1 = (Set-Autostart $true); $y = (Test-Autostart); [void](Set-Autostart $false); $n = (Test-Autostart); (($o1 -and $y -and -not $n) -or (-not $o1 -and -not $n)) }
    Smoke 'config warnings' { $c0 = $cfg; $cfg = [pscustomobject]@{ refreshSeconds = 99; updateCheckMinutes = 5; haUrl = 'ftp://x'; url = '' }; $ww = @(Get-ConfigWarnings); $cfg = $c0; ($ww.Count -ge 3 -and (Get-Diagnostics) -match 'Config warnings') }
    Smoke 'last error is scrubbed' { $script:lastErr = 'The remote name could not be resolved: http://192.168.1.50:8123/api/states'; $dg = Get-Diagnostics; $script:lastErr = $null; ($dg -match '<address>' -and $dg -notmatch '192\.168') }
    Smoke 'offline hint text' { $state.lang = 'de'; $h1 = (T 'offline_hint'); $state.lang = 'en'; $h2 = (T 'offline_hint'); $state.lang = 'de'; ($h1 -match 'Diagnose' -and $h2 -match 'diagnostics') }
    Smoke 'integration advice' { $hs = '{"de":[{"k":"a1","a":"close","h":"Bitte Fenster schließen","d":"x","m":0,"o":12}],"en":[{"k":"a1","a":"wait","h":"Do not ventilate yet","d":"y","m":0,"o":0}]}' | ConvertFrom-Json; $i1 = Get-IntegrationAdvice $hs 'a1' 'de'; $i2 = Get-IntegrationAdvice $hs 'a1' 'en'; ($i1.action -eq 'schliessen' -and $i1.openMin -eq 12 -and $i2.action -eq 'warten' -and $null -eq (Get-IntegrationAdvice $hs 'zz' 'de') -and $null -eq (Get-IntegrationAdvice $null 'a1' 'de') -and $null -eq (Get-IntegrationAdvice $hs 'a1' 'fr')) }
    Smoke 'about text' { $state.lang = 'de'; $a1 = Get-AboutText; $state.lang = 'en'; $a2 = Get-AboutText; $state.lang = 'de'; ($a1 -match [regex]::Escape($appVersion) -and $a1 -match 'Datenschutz' -and $a2 -match 'Privacy' -and $a2 -match 'github\.com/DanStasiak') }
    Smoke 'picture export' { Update-Widget; $pp = Save-WidgetPicture $stateDir; $okP = ($pp -and (Test-Path $pp) -and ((Get-Item $pp).Length -gt 2000)); if ($okP) { $bb = [System.IO.File]::ReadAllBytes($pp); $okP = ($bb[0] -eq 0x89 -and $bb[1] -eq 0x50 -and $bb[2] -eq 0x4E -and $bb[3] -eq 0x47) }; $okP }
    Smoke 'picture to clipboard' { Update-Widget; (Copy-WidgetPicture) }
    Smoke 'ha menu items' { $script:haMode = $true; Update-HaMenu; $a = ($miHaOpen.Visibility -eq 'Visible'); $script:haMode = $false; Update-HaMenu; $b = ($miHaOpen.Visibility -eq 'Collapsed'); $script:haMode = [bool]($script:haUrl -and $script:haTok); ($a -and $b) }
    Smoke 'header tooltips' { Apply-Lang; ([string]$ui.SzBC.ToolTip -ne '' -and [string]$ui.Time.ToolTip -ne '' -and [string]$miAdv.Header -ne '') }
    Smoke 'help explains readings' { $okh = $true; foreach ($q in 19, 20, 21, 22) { $state.lang = 'de'; if ((T ('b' + $q)) -notmatch 'Ursachen' -or (T ('b' + $q)).Length -lt 400) { $okh = $false }; $state.lang = 'en'; if ((T ('b' + $q)) -notmatch 'causes' -or (T ('b' + $q)).Length -lt 400) { $okh = $false } }; $state.lang = 'de'; $okh }
    Smoke 'help sections fold' { $state.demo = $true; Update-Widget; Build-Help; $okf = ($script:helpHeads.Count -eq 23); Set-HelpAll $false; $c1 = ($script:helpBodies[19].Visibility -eq 'Collapsed'); Toggle-HelpSection 19 $true; $o1 = ($script:helpBodies[19].Visibility -eq 'Visible'); Set-HelpAll $true; Set-HelpAll $false; ($okf -and $c1 -and $o1) }
    Smoke 'help live reading' { $state.demo = $true; Update-Widget; Build-Help; ([string]$script:helpTitles[19] -match 'ppm') }
    Smoke 'help jump from tile' { Show-HelpSection 20; $okj = ($script:helpOpen -and $script:helpBodies[20].Visibility -eq 'Visible'); $script:helpOpen = $false; Apply-View; $okj }
    Smoke 'real limits shown' { $state.lang = 'de'; ((T 'chip_tip_1') -match '1500' -and (T 'chip_tip_2') -match '20 ' -and (T 'chip_tip_3') -match '17' -and (T 'chip_tip_4') -match '30' -and (T 'spark_dust' 3) -match '20' -and (T 'spark_hum' 3) -match '30') }
    Smoke 'quiet hours wrap' { $o1 = $state.quietOn; $o2 = $state.quietFrom; $o3 = $state.quietTo; $state.quietOn = $true; $state.quietFrom = 22; $state.quietTo = 7; $r = ((Test-QuietHours ([datetime]'2026-01-01 23:30')) -and (Test-QuietHours ([datetime]'2026-01-01 03:00')) -and -not (Test-QuietHours ([datetime]'2026-01-01 12:00')) -and -not (Test-QuietHours ([datetime]'2026-01-01 07:00'))); $state.quietOn = $false; $r2 = -not (Test-QuietHours ([datetime]'2026-01-01 23:30')); $state.quietOn = $o1; $state.quietFrom = $o2; $state.quietTo = $o3; ($r -and $r2) }
    Smoke 'quiet hours steps' { $o1 = $state.quietOn; $o2 = $state.quietFrom; $o3 = $state.quietTo; $state.quietOn = $false; $seen = @(); for ($i = 0; $i -lt 5; $i++) { Step-Quiet; $seen += ([string]$state.quietOn + ':' + $state.quietFrom) }; $state.quietOn = $o1; $state.quietFrom = $o2; $state.quietTo = $o3; Save-State; ($seen -join ',') -eq 'True:22,True:23,True:21,True:20,False:20' }
    Smoke 'alert list capped' { $keep = $state.alerts; $state.alerts = @(); for ($i = 0; $i -lt 20; $i++) { Add-AlertLog 'oeffnen' ('Test ' + $i) }; $n = @($state.alerts).Count; $first = [string]@($state.alerts)[0]; $state.alerts = $keep; ($n -eq 15 -and $first -match 'Test 19') }
    Smoke 'quiet settings saved' { Save-State; $j = Get-Content $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json; ($null -ne $j.quietOn -and $j.quietFrom -ge 0 -and $j.quietTo -ge 0 -and $null -ne $j.alerts -or @($state.alerts).Count -eq 0) }
    Smoke 'coffee link' { $state.lang = 'de'; $a1 = Get-AboutText; $state.lang = 'en'; $a2 = Get-AboutText; $state.lang = 'de'; ($a1 -match 'buymeacoffee\.com/dstasiak' -and $a2 -match 'buymeacoffee\.com/dstasiak' -and $miCoffee.Header -match 'offee|Kaffee') }
    Smoke 'shapes next to colours' { $state.demo = $true; $state.symbols = $false; $a0 = (Get-LevelText 'gut'); $state.symbols = $true; Update-Widget; $a1 = (Get-LevelText 'schlecht'); $a2 = [string]$ui.Level.Text; $state.symbols = $false; Update-Widget; ($a0 -notmatch '✓' -and $a1 -match '^✕ ' -and $a2 -match '^[✓!✕] ' -and [string]$ui.Level.Text -notmatch '^[✓!✕]') }
    Smoke 'shapes key and backup' { $o = $state.symbols; $state.symbols = $false; Toggle-Symbols; $on1 = [bool]$state.symbols; $f = Join-Path $stateDir 'shapes.json'; [void](Export-Settings $f); $state.symbols = $false; [void](Import-Settings $f); $ok = ($on1 -and [bool]$state.symbols -and $miSymbols.IsChecked); $state.symbols = $o; Save-State; Update-Widget; $ok }
    Smoke 'reduce motion' { $o = $state.reduceMotion; $state.reduceMotion = $true; Fade-In $ui.Panel; $s1 = $script:fadeSkipped; $state.reduceMotion = $false; Fade-In $ui.Panel; $s2 = $script:fadeSkipped; $state.reduceMotion = $o; ($s1 -and -not $s2) }
    Smoke 'face motion' { $o1 = $state.reduceMotion; $o2 = $state.emojiFaces; $state.emojiFaces = $false; $state.reduceMotion = $true; $script:faceBreath = $true; Set-FaceMotion; $off = (-not $script:faceBreath); $c0 = Play-FaceCheer; $state.reduceMotion = $false; Set-FaceMotion; $on = $script:faceBreath; $n = $script:faceCheers; $c1 = Play-FaceCheer; $ok = ($off -and ($c0 -eq $false) -and $on -and ($c1 -eq $true) -and ($script:faceCheers -eq ($n + 1)) -and ($ui.FaceImg.RenderTransform -is [Windows.Media.ScaleTransform])); $state.reduceMotion = $true; Set-FaceMotion; $state.reduceMotion = $o1; $state.emojiFaces = $o2; Set-FaceMotion; $ok }
    Smoke 'face cheer on better air' { $o1 = $state.reduceMotion; $o2 = $state.emojiFaces; $o3 = [string]$state.room; $state.reduceMotion = $false; $state.emojiFaces = $false; $state.room = 'cheer-test'; $script:faceLevels.Remove('cheer-test'); Set-FaceView 'schlecht' 'x'; $n = $script:faceCheers; Set-FaceView 'schlecht' 'x'; $same = ($script:faceCheers -eq $n); Set-FaceView 'gut' 'x'; $up = ($script:faceCheers -eq ($n + 1)); Set-FaceView 'schlecht' 'x'; $down = ($script:faceCheers -eq ($n + 1)); $state.room = 'cheer-test-2'; Set-FaceView 'gut' 'x'; $first = ($script:faceCheers -eq ($n + 1)); $script:faceLevels.Remove('cheer-test'); $script:faceLevels.Remove('cheer-test-2'); $state.room = $o3; $state.reduceMotion = $o1; $state.emojiFaces = $o2; Set-FaceMotion; ($same -and $up -and $down -and $first) }
    Smoke 'mascot faces' { $o = $state.emojiFaces; $state.demo = $true; $state.emojiFaces = $false; Update-Widget; $a1 = ($ui.FaceImg.Visibility -eq 'Visible' -and $ui.Face.Visibility -eq 'Collapsed' -and $null -ne $ui.FaceImg.Source); $state.emojiFaces = $true; Refresh-Faces; $a2 = ($ui.FaceImg.Visibility -eq 'Collapsed' -and $ui.Face.Visibility -eq 'Visible' -and $ui.Face.Text.Length -gt 0); $state.emojiFaces = $o; Refresh-Faces; $k = @('gut', 'mittel', 'schlecht', 'unknown', 'zzz' | ForEach-Object { (Get-Mascot (Get-FaceKey $_)).PixelWidth }); ($a1 -and $a2 -and (@($k | Where-Object { $_ -ne 144 }).Count -eq 0)) }
    Smoke 'mascot tray icon' { $o = $state.emojiFaces; $state.emojiFaces = $false; $i1 = Get-TrayIcon '#7DBB45' 'gut'; $i2 = Get-TrayIcon '#7DBB45' 'schlecht'; $state.emojiFaces = $true; $i3 = Get-TrayIcon '#7DBB45' 'gut'; $state.emojiFaces = $o; ($i1.icon -and $i2.icon -and $i3.icon -and $i1.handle -ne $i2.handle -and $i1.handle -ne $i3.handle -and $win.Icon) }
    Smoke 'mascot key and backup' { $o = $state.emojiFaces; $state.emojiFaces = $false; Toggle-Faces; $on1 = [bool]$state.emojiFaces; $f = Join-Path $stateDir 'faces.json'; [void](Export-Settings $f); $state.emojiFaces = $false; [void](Import-Settings $f); $ok = ($on1 -and [bool]$state.emojiFaces -and $miFaces.IsChecked -and ($script:settingKeys -contains 'emojiFaces')); $state.emojiFaces = $o; Save-State; Refresh-Faces; Sync-MenuChecks; ($ok -and (Get-DefaultSettings).emojiFaces -eq $false) }
    Smoke 'house face in title' { $f1 = Get-HouseFace @([pscustomobject]@{ level = 'gut' }); $f2 = Get-HouseFace @([pscustomobject]@{ level = 'gut' }, [pscustomobject]@{ level = 'schlecht' }); $f3 = Get-HouseFace @([pscustomobject]@{ level = 'mittel' }); Update-Widget; ($f1 -ne $f2 -and $f2 -ne $f3 -and $f1 -ne $f3 -and [string]::IsNullOrEmpty((Get-HouseFace @())) -and $win.Title.Length -gt 10 -and $win.Title -match 'Luftwächter') }
    Smoke 'hide key' { $r = Hide-Widget; $hid = ((-not $win.IsVisible) -or $win.WindowState -eq 'Minimized'); try { $win.Show() } catch {}; $win.WindowState = 'Normal'; $win.UpdateLayout(); ($hid -and $win.IsVisible -and (($r -eq $true) -or ($r -eq $false))) }
    Smoke 'alert count and clear' { $keep = $state.alerts; $state.alerts = @(); Add-AlertLog 'oeffnen' 'A'; Add-AlertLog 'schliessen' 'B'; $h1 = [string]$miAlerts.Header; Clear-Alerts; $h2 = [string]$miAlerts.Header; $n = @($state.alerts).Count; $state.alerts = $keep; Update-AlertHeader; ($h1 -match '\(2\)' -and $h2 -notmatch '\(' -and $n -eq 0) }
    Smoke 'reset settings' { $bk = @{}; foreach ($k in $script:settingKeys) { $bk[$k] = $state[$k] }; $state.theme = 'night'; $state.locked = $true; $state.symbols = $true; $state.quietFrom = 20; $ok = (Reset-Settings); $r1 = ($state.theme -eq 'auto' -and -not $state.locked -and -not $state.symbols -and $state.quietFrom -eq 22 -and $state.opacity -eq 1.0); $bf = Join-Path $stateDir 'settings-before-reset.json'; $r2 = ((Test-Path $bf) -and ((Get-Content $bf -Raw) -match '"night"')); foreach ($k in $script:settingKeys) { $state[$k] = $bk[$k] }; Sync-MenuChecks; $win.Topmost = [bool]$state.topmost; ($ok -and $r1 -and $r2) }
    Smoke 'equal quiet hours warned' { $o1 = $state.quietOn; $o2 = $state.quietFrom; $o3 = $state.quietTo; $state.quietOn = $true; $state.quietFrom = 8; $state.quietTo = 8; $w1 = @(Get-ConfigWarnings); $state.quietTo = 9; $w2 = @(Get-ConfigWarnings); $state.quietOn = $o1; $state.quietFrom = $o2; $state.quietTo = $o3; (($w1 -join ' ') -match 'same hour' -and ($w2 -join ' ') -notmatch 'same hour') }
    Smoke 'diagnostics extras' { $dg = Get-Diagnostics; ($dg -match 'Running: \d+ min' -and $dg -match 'Display options: shapes' -and $dg -match 'reduce motion') }
    Smoke 'new menu texts' { $ok = $true; foreach ($l in 'de', 'en') { $state.lang = $l; Apply-Lang; if ([string]$miSymbols.Header -eq '' -or [string]$miMotion.Header -eq '' -or [string]$miFaces.Header -eq '' -or [string]$miClrAl.Header -eq '' -or [string]$miReset2.Header -eq '' -or (T 'reset_ask').Length -lt 40) { $ok = $false } }; $state.lang = 'de'; Apply-Lang; $ok }
    Smoke 'family levels' {
        $fj = '[{"g":"blattwaechter","e":[{"s":"off","l":null,"r":[]},{"s":"fair","j":true}]},{"g":"wasserwaechter","e":[{"s":"on","l":"poor","r":["dry"]},{"s":"unavailable","l":"good","r":[]}]}]' | ConvertFrom-Json
        $a = Get-FamilyLevels $fj; $b = Get-FamilyLevels ('[{"g":"blattwaechter","e":[{"s":"on","r":["soil_dry"]}]},{"g":"wasserwaechter","e":[]}]' | ConvertFrom-Json); $c = Get-FamilyLevels $null
        ($a.Count -eq 2 -and $a[0].level -eq 'mittel' -and $a[1].level -eq 'schlecht' -and $b[0].level -eq 'schlecht' -and $b[1].level -eq 'neutral' -and @($c).Count -eq 0)
    }
    Smoke 'family faces' { $state.demo = $true; Update-Widget; $a = ($ui.FamB.Visibility -eq 'Visible' -and $ui.FamW.Visibility -eq 'Visible' -and $ui.FamWD.Visibility -eq 'Visible' -and $ui.FamBD.Visibility -eq 'Collapsed' -and $null -ne $ui.FamBI.Source -and $miBlatt.Visibility -eq 'Visible' -and [string]$ui.FamW.ToolTip -match 'Wasserwächter'); Show-Family $null; $b = ($ui.FamB.Visibility -eq 'Collapsed' -and $miWasser.Visibility -eq 'Collapsed'); Update-Widget; ($a -and $b) }
    Smoke 'family faces exist' { $ok = $true; foreach ($g in 'blatt', 'wasser') { foreach ($l in 'gut', 'mittel', 'schlecht', 'neutral') { if (-not $script:mascotB64.ContainsKey($g + '_' + $l)) { $ok = $false } } }; $ok }
    Smoke 'family links' { $h0 = $script:haMode; $u0 = $script:haUrl; $script:haMode = $true; $script:haUrl = 'http://ha.local:8123/'; $a = Get-GuardianUrl 'blattwaechter'; $script:haMode = $false; $b = Get-GuardianUrl 'wasserwaechter'; $script:haMode = $h0; $script:haUrl = $u0; ($a -eq 'http://ha.local:8123/blattwaechter' -and $b -eq 'https://github.com/DanStasiak/wasserwaechter') }
    Smoke 'plain wording' {
        $nb = [string][char]0xA0; $l0b = $state.lang; $state.lang = 'en'; $a = Get-PlainAdvice 'All good' @(600, 5, 24.9, 45) @(0, 0, 1, 0); $b = Get-PlainAdvice 'All good' @(600, 5, 21.0, 22) @(0, 0, 0, 2); $c = Get-PlainAdvice 'All good' @(600, 5, 21, 45) @(0, 0, 0, 0); $n = Get-PlainAdvice 'All good' @(600, $null, 21, 45) @(0, $null, 0, 0)
        $state.lang = 'de'; $e = Get-PlainAdvice 'Alles in Ordnung' @(600, 5, 24.9, 45) @(0, 0, 1, 0); $f = Get-PlainAdvice 'Bitte Fenster öffnen' @(1600, 5, 21, 45) @(2, 0, 0, 0); $state.lang = $l0b
        ($a.headline -eq ('Temperature too high: 24.9' + $nb + '°C') -and $b.headline -eq ('Humidity too low: 22' + $nb + '%') -and $null -eq $c -and $null -eq $n -and $e.headline -eq ('Temperatur zu hoch: 24,9' + $nb + '°C') -and $null -eq $f)
    }
    Smoke 'levels from the integration' { $h = '{"de":[{"k":"a1","l":"fair","v":[0,null,1,0]}]}' | ConvertFrom-Json; $a = Get-IntegrationLevels $h 'a1'; ($a.worst -eq 1 -and @($a.lv).Count -eq 4 -and $null -eq $a.lv[1] -and $a.lv[2] -eq 1 -and $null -eq (Get-IntegrationLevels $h 'zz') -and $null -eq (Get-IntegrationLevels $null 'a1')) }
    Smoke 'inside of a device is no room' {
        $e = { param($i, $n, $x) [pscustomobject]@{ i = $i; n = $n; s = '38'; x = $x } }
        $a = Test-Cand (& $e 'sensor.meter_temperatur' 'Meter' $true) 'temperature'; $b = Test-Cand (& $e 'sensor.h09_core_temperature' 'H09 Core temperature' $false) 'temperature'; $c = Test-Cand (& $e 'sensor.motion_air_temperature' 'Motion Air temperature' $false) 'temperature'; $d = Test-Cand (& $e 'sensor.score_temperature' 'Score temperature' $false) 'temperature'
        $r = Eval-HaRoom ('{"a":"u","n":"Utility","e":[{"i":"sensor.t","d":"sensor","c":"temperature","s":"39","n":"T","lr":0},{"i":"sensor.c","d":"sensor","c":"carbon_dioxide","s":"unavailable","n":"C","lr":0}]}' | ConvertFrom-Json) @() $null
        (-not $a -and -not $b -and $c -and $d -and $r.air -and $null -eq $r.worst)
    }
    Smoke 'same numbers as Home Assistant' {
        $l1 = $state.lang; $r1 = $state.room; $state.lang = 'en'
        $j = '{"r":[{"a":"a1","n":"Office","e":[{"i":"sensor.c","d":"sensor","c":"carbon_dioxide","s":"600","n":"CO2","lr":0,"lc":0}]},{"a":"a2","n":"Utility","e":[{"i":"sensor.d","d":"sensor","c":"pm25","s":"unavailable","n":"P","lr":0,"lc":0}]}],"L":[],"rs":null,"w":null,"f":[],"hs":{"en":[{"k":"a1","a":"open","h":"Please open the window","d":"x","m":5,"o":0,"l":"fair","v":[1,null,0,null],"w":[1090.4,null,21.5,null]},{"k":"a2","a":"unknown","h":"No data","d":"y","m":0,"o":0,"l":"unknown","v":[null,null,2,null],"w":[null,null,39,null]}]}}' | ConvertFrom-Json
        $d = Build-HaData $j 'a1'; $state.lang = $l1; $state.room = $r1
        ($d.values[0].value -eq '1090' -and $d.values[2].value -eq '21.5' -and $d.level -eq 'mittel' -and @($d.rooms)[1].level -eq 'unbekannt')
    }
    Smoke 'label on a sensor keeps the devices' {
        $l1 = $state.lang; $r1 = $state.room
        $j = '{"r":[{"a":"a1","n":"Office","e":[{"i":"sensor.c","d":"sensor","c":"carbon_dioxide","s":"600","n":"CO2","lr":0,"lc":0},{"i":"sensor.t2","d":"sensor","c":"carbon_dioxide","s":"1200","n":"Tent","lr":0,"lc":0},{"i":"light.a","d":"light","s":"on","n":"Lamp A","lr":0,"lc":0},{"i":"light.b","d":"light","s":"on","n":"Lamp B","lr":0,"lc":0}]}],"L":["sensor.c"],"rs":null,"w":null,"f":[],"hs":null}' | ConvertFrom-Json
        $a = Build-HaData $j 'a1'; $j.L = @('sensor.c', 'light.b'); $b = Build-HaData $j 'a1'; $state.lang = $l1; $state.room = $r1
        ($a.values[0].value -eq '600' -and @($a.devices).Count -eq 2 -and @($b.devices).Count -eq 1 -and $b.devices[0].entity -eq 'light.b')
    }
    Smoke 'name fits next to the faces' { $state.demo = $true; $o = $script:snoozeUntil; $script:snoozeUntil = $null; $z0 = $state.size; $ok = $true; foreach ($l in 'de', 'en') { $state.lang = $l; $state.size = 'L'; Apply-Lang; Update-Widget; $ui.RoomSub.Text = "Martina's Office"; $win.UpdateLayout(); $ui.TitleTag.Measure((New-Object System.Windows.Size 1000, 100)); $want = $ui.TitleTag.DesiredSize.Width; $win.UpdateLayout(); $ui.TitleTag.InvalidateMeasure(); $win.UpdateLayout(); if ($ui.TitleTag.Text -notmatch 'Dan Stasiak$' -or ($ui.TitleTag.ActualWidth + 9) -lt $want) { $ok = $false } }; $state.lang = 'de'; $state.size = $z0; $script:snoozeUntil = $o; Apply-Lang; Update-Widget; $ok }
    Smoke 'a whole answer from Home Assistant' {
        $l1 = $state.lang; $r1 = $state.room; $state.lang = 'en'
        $j = '{"r":[{"a":"a1","n":"Office","e":[{"i":"sensor.c","d":"sensor","c":"carbon_dioxide","s":"600","n":"CO2","lr":0,"lc":0},{"i":"sensor.t","d":"sensor","c":"temperature","s":"24.9","n":"T","lr":0,"lc":0},{"i":"light.l","d":"light","s":"on","n":"Lamp","lr":0,"lc":0}]}],"L":[],"rs":null,"w":null,"f":[{"g":"wasserwaechter","e":[{"s":"off","l":"good","r":[]}]}],"hs":{"en":[{"k":"a1","a":"keep_closed","h":"All good","d":"x","m":0,"o":0,"l":"fair","v":[0,null,1,null]}]}}' | ConvertFrom-Json
        $d = Build-HaData $j 'a1'; $state.demo = $true; Show-Data $d
        $ok = ($d.headline -match '^Temperature too high: 24\.9.°C$' -and $d.level -eq 'mittel' -and $ui.FamW.Visibility -eq 'Visible' -and $ui.FamB.Visibility -eq 'Collapsed' -and $ui.DevPanel.Children.Count -ge 2)
        $state.lang = $l1; $state.room = $r1; Update-Widget; $ok
    }
    Smoke 'family fonts' { $fs = @([Windows.Media.Fonts]::GetFontFamilies((Join-Path $stateDir 'fonts') + '\') | ForEach-Object { [string]$_.Source }); (($fs -join ' ') -match 'Figtree' -and ($fs -join ' ') -match 'Gabarito' -and [string]$win.FontFamily.Source -match 'Figtree') }
    Smoke 'colours of an own server' { ((Convert-Color '#2e9e5b') -eq '#7DBB45' -and (Convert-Color '#123456') -eq '#123456') }
    Smoke 'waits while Home Assistant starts' {
        $k = @($script:haSeen, $script:haStarting, $script:haStartAt, $script:haRunAt, $script:haDown); $script:haSeen = $null; $script:haStarting = $false; $script:haStartAt = $null; $script:haRunAt = $null; $script:haDown = $false
        $script:asked = 0
        $full = '{"hs":{"de":[]},"f":[{"g":"blattwaechter","e":[]}],"w":{"t":4},"r":[{"a":"a1","e":[{"d":"sensor","c":"pm25","s":"5"}]},{"a":"a2","e":[{"d":"sensor","c":"carbon_dioxide","s":"600"}]}]}' | ConvertFrom-Json
        $half = '{"hs":null,"f":[],"w":null,"r":[{"a":"a1","e":[{"d":"sensor","c":"pm25","s":"5"}]},{"a":"a2","e":[{"d":"sensor","c":"carbon_dioxide","s":"unavailable"}]}]}' | ConvertFrom-Json
        $run = { $script:asked++; 'RUNNING' }; $sta = { $script:asked++; 'STARTING' }
        $a = Test-HaStarting $full $run; $n1 = $script:asked; $b = Test-HaStarting $full $run; $n2 = $script:asked       # all there: asked once, then never
        $c = Test-HaStarting $half $sta; $d = Test-HaStarting $half $run; $e = Test-HaStarting $full $run                # starting, running but incomplete, complete
        $f = Test-HaStarting $half $run; $g = Test-HaStarting $half $run                                                 # a sensor that fails while it runs is no restart
        $script:haSeen = $null; $h = Test-HaStarting $half $sta; $script:haStartAt = (Get-Date).AddMinutes(-16); $i = Test-HaStarting $half $sta   # never waits for ever
        [void](Test-HaStarting $full $run); [void](Test-HaStarting $half $sta); [void](Test-HaStarting $half $run); $script:haRunAt = (Get-Date).AddMinutes(-6); $j = Test-HaStarting $half $run
        [void](Test-HaStarting $full $run); $q = Test-HaStarting $half { '' }
        $script:haSeen = $k[0]; $script:haStarting = $k[1]; $script:haStartAt = $k[2]; $script:haRunAt = $k[3]; $script:haDown = $k[4]
        (-not $a -and $n1 -eq 1 -and -not $b -and $n2 -eq 1 -and $c -and $d -and -not $e -and -not $f -and -not $g -and $h -and -not $i -and -not $j -and -not $q)
    }
    Smoke 'restart notice' {
        $l1 = $state.lang; $state.lang = 'en'; $state.demo = $true; Update-Widget; $v = $ui.V1.Text; $rm = [string]$state.room; $script:lastOkAt = Get-Date
        Show-Starting; $a = ($ui.Headline.Text -eq 'Home Assistant is starting' -and $ui.Detail.Text -match '\d\d:\d\d' -and $ui.V1.Text -eq $v -and -not $script:pulse)
        $state.demo = $false; $script:haStarting = $true; Show-Data $script:last; $b = ($ui.Headline.Text -eq 'Home Assistant is starting'); $script:haStarting = $false
        $l2 = $script:last; $script:last = $null; Show-Starting; $c = ($ui.Detail.Text -match 'few minutes' -and $ui.Level.Text -eq '–'); $script:last = $l2
        $state.demo = $true; $state.lang = $l1; Update-Widget; ($a -and $b -and $c -and $ui.Headline.Text -notmatch 'Home Assistant' -and [string]$state.room -eq $rm)
    }
    Smoke 'no old weather' { $state.demo = $true; Update-Widget; $d = $script:last; $o = $d.outside; $d.outside = $null; Show-Data $d; $r = ($ui.WTemp.Text -eq '–' -and $ui.WV1.Text -eq '–' -and $ui.WTip.Text -ne ''); $d.outside = $o; Update-Widget; $r }
    if ($env:LUFT_SHOTS) {
        # Bilder jeder Ansicht für die Sichtprüfung und die GitHub-Seite
        function Shot([string]$n) { [System.Windows.Forms.Cursor]::Position = New-Object System.Drawing.Point(2, 2); $win.Left = 60; $win.Top = 10; $win.Topmost = $true; foreach ($q in 1, 2, 3) { $win.UpdateLayout(); $win.Dispatcher.Invoke([Action] {}, 'ApplicationIdle'); Start-Sleep -Milliseconds 120 }
            $sc = New-Object System.Drawing.Bitmap(1000, 740); $gr = [System.Drawing.Graphics]::FromImage($sc); $gr.CopyFromScreen(0, 0, 0, 0, $sc.Size); $sc.Save((Join-Path $env:LUFT_SHOTS ($n + '-screen.png'))); $gr.Dispose(); $sc.Dispose(); $en = New-Object System.Windows.Media.Imaging.PngBitmapEncoder; $en.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create((Get-WidgetBitmap))); $fs = [System.IO.File]::Create((Join-Path $env:LUFT_SHOTS ($n + '.png'))); $en.Save($fs); $fs.Close() }
        $state.reduceMotion = $true; Set-FaceMotion; $state.tourDone = $true; $state.seenVer = $appVersion; $state.quietOn = $false; $script:snoozeUntil = $null; $state.drawerOpen = $false; $state.weatherOpen = $false; $script:lastAction = $null; $state.size = 'M'
        $state.hist = @{}; $nw = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $nmOffice = "Martina's Office"
        $mk = { param($co, $t, $hu, $lvs, $l, $act, $hl, $dt, $win0, $g) $hist = @(for ($i = 90; $i -ge 1; $i--) { '{0}:{1}:7:{2}:{3}' -f ($nw - $i * 120), [int]($co - 260 * [Math]::Sin($i / 28.0)), ($t - $i / 90.0).ToString('0.0', $inv), $hu }); $state.hist['a1'] = $hist
            $wc = @('#7DBB45', '#E0A93B', '#E06060'); $ln = @('gut', 'mittel', 'schlecht')
            [pscustomobject]@{ room = [pscustomobject]@{ key = 'a1'; name = (Lx 'Büro' $nmOffice) }; rooms = @([pscustomobject]@{ key = 'a1'; name = (Lx 'Büro' 'Office'); level = $ln[$l]; color = $wc[$l]; co2 = [string]$co }, [pscustomobject]@{ key = 'a2'; name = (Lx 'Wohnzimmer' 'Living room'); level = 'gut'; color = $wc[0]; co2 = '640' }, [pscustomobject]@{ key = 'a3'; name = (Lx 'Schlafzimmer' 'Bedroom'); level = 'mittel'; color = $wc[1]; co2 = '1130' }); level = $ln[$l]; color = $wc[$l]; headline = $hl; detail = $dt; action = $act; window = $win0; hasWindow = $true; ventMin = 5
                values = @([pscustomobject]@{ key = 'CO₂'; value = [string]$co; unit = 'ppm'; level = $lvs[0] }, [pscustomobject]@{ key = 'PM'; value = '7'; unit = 'µg'; level = $lvs[1] }, [pscustomobject]@{ key = 'T'; value = (Fmt $t 1); unit = '°C'; level = $lvs[2] }, [pscustomobject]@{ key = 'H'; value = [string]$hu; unit = '%'; level = $lvs[3] }); colors = $wc; mold = $false; guardians = $g
                outside = [pscustomobject]@{ temp = '4'; cond = (Lx 'bewölkt' 'cloudy'); icon = [string][char]0x2601; wind = '12'; windDir = 'SW'; hum = '80'; cloud = '90'; press = '1012'; tip = (Lx 'Es ist kalt: lieber kurz und ganz öffnen, das spart Heizenergie.' 'It is cold: better open fully for a short time, it saves heating energy.'); out = @() }
                devices = @([pscustomobject]@{ group = 'Licht'; entity = 'light.a'; name = (Lx 'Deckenlampe' 'Ceiling lamp'); type = 'switch'; state = 'on'; detail = ''; target = $null; value = '' }, [pscustomobject]@{ group = 'Strom'; entity = 'switch.b'; name = (Lx 'Steckdose' 'Plug'); type = 'switch'; state = 'off'; detail = '12 W'; target = $null; value = '' }, [pscustomobject]@{ group = 'Heizung'; entity = 'climate.c'; name = (Lx 'Heizung' 'Heating'); type = 'climate'; state = 'heat'; detail = ''; target = 21; value = '' }, [pscustomobject]@{ group = 'Rollo'; entity = 'cover.d'; name = (Lx 'Rollo' 'Blind'); type = 'cover'; state = 'open'; detail = (Lx 'offen' 'open'); target = $null; value = '' }); updated = '16:55:00' } }
        $gg = @([pscustomobject]@{ app = 'blattwaechter'; level = 'gut' }, [pscustomobject]@{ app = 'wasserwaechter'; level = 'mittel' }); $gb = @([pscustomobject]@{ app = 'blattwaechter'; level = 'schlecht' }, [pscustomobject]@{ app = 'wasserwaechter'; level = 'gut' })
        foreach ($lg in 'en', 'de') {
            $state.lang = $lg; $state.room = 'a1'; $state.theme = 'day'; Apply-Theme; $script:last = $null; Apply-Lang
            $good = & $mk 612 21.4 47 @(0, 0, 0, 0) 0 'zu_lassen' (Lx 'Alles in Ordnung' 'All good') (Lx 'Das Fenster kann zu bleiben.' 'The window can stay closed.') 'zu' $gg
            $state.simple = $true; Show-Data $good; Shot ($lg + '-simple-good')
            $state.size = 'C'; Show-Data $good; Shot ($lg + '-compact'); $state.size = 'P'; Show-Data $good; Shot ($lg + '-pill'); $state.size = 'XL'; Show-Data $good; Shot ($lg + '-xl'); $state.size = 'M'
            $warm = & $mk 640 24.9 45 @(0, 0, 1, 0) 1 'zu_lassen' ((Lx 'Temperatur zu hoch: 24,9 °C' 'Temperature too high: 24.9 °C').Replace(' °', [char]0xA0 + '°')) (Lx 'Die Luft selbst ist in Ordnung, ein Fenster muss nicht auf.' 'The air itself is fine, no window needs to be opened.') 'zu' $gg
            Show-Data $warm; Shot ($lg + '-simple-warm'); $state.simple = $false; Show-Data $warm; Shot ($lg + '-details')
            $bad = & $mk 1640 22.5 58 @(2, 0, 0, 0) 2 'oeffnen' (Lx 'Bitte Fenster öffnen' 'Please open the window') (Lx 'Ganz öffnen, 5 Minuten lüften. Die Luft ist verbraucht.' 'Open fully, ventilate for 5 minutes. The air is stale.') 'zu' $gb
            $script:lastOkAt = Get-Date; $script:last = $warm; Show-Data $warm; Show-Starting; Shot ($lg + '-starting'); $script:last = $null; Show-Starting; Shot ($lg + '-starting-first'); $script:last = $warm
            $state.theme = 'night'; Apply-Theme; $state.weatherOpen = $true; $state.drawerOpen = $true; $c1 = $script:canSwitch; $script:canSwitch = $true; $script:devSig = ''; Show-Data $bad; Shot ($lg + '-night-devices'); $script:canSwitch = $c1; $state.weatherOpen = $false; $state.drawerOpen = $false
            $state.simple = $true; $script:last = $bad; $state.theme = 'day'; Apply-Theme; $script:newVer = '9.9.9'; Set-UpdateButton; $state.seenVer = ''; $script:newsText = $null; Show-Data $bad; Shot ($lg + '-update-news'); $script:newVer = $null; Set-UpdateButton; $state.seenVer = $appVersion
            $script:helpOpen = $true; Build-Help; Toggle-HelpSection 23 $true; Apply-View; Shot ($lg + '-help'); $script:helpOpen = $false; Apply-View
        }
        $state.demo = $true; Update-Widget
    }
    Smoke 'no errors logged' {
        $new = @(); if (Test-Path $logFile) { $new = @(Get-Content -Path $logFile -Encoding UTF8 | Select-Object -Skip $l0 | Where-Object { $_ -notmatch 'Start v' }) }
        foreach ($x in $new) { Write-Host ('      log: ' + $x) }
        ($new.Count -eq 0)
    }
    try { if ($script:lastExport) { Remove-Item $script:lastExport -Force } } catch {}
    try { $win.Close() } catch {}
    try { Close-Tray } catch {}
    try { $mutex.ReleaseMutex() } catch {}
    if ($script:smokeFail.Count -gt 0) { Write-Host ($script:smokeFail.Count.ToString() + ' smoke step(s) failed'); [Environment]::Exit(1) }
    Write-Host 'Smoke test passed'; [Environment]::Exit(0)
}
$timer.Start(); $pulseTimer.Start(); $saveTimer.Start(); $firstCheck.Start(); $checkTimer.Start()
Apply-Window
$script:startHiddenDone = $false
$win.Add_ContentRendered({ if ($script:startHiddenDone) { return }; $script:startHiddenDone = $true; if ($state.startHidden -and $state.tray -and $script:tray) { try { $win.Hide() } catch {} } })
[void]$win.ShowDialog()
Exit-App
