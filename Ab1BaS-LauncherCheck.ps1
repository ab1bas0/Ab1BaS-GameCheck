<#
  Ab1BaS LauncherCheck v1.0
  Диагностика лаунчеров Steam, Epic Games и Battle.net: не качает, ошибка диска, не запускается, не входит.

  Скрипт ТОЛЬКО ЧИТАЕТ данные и ничего не меняет в системе.
  Права администратора НЕ нужны и НЕ запрашиваются.

  Что он смотрит:
   - где установлены лаунчеры, их библиотеки игр и сколько места на этих дисках;
   - последние ошибки в логах лаунчеров (коды ошибок, сбои загрузки, проблемы с диском и сетью);
   - антивирус, прокси, VPN-адаптеры, записи лаунчеров в файле hosts, время на ПК;
   - ошибки диска и файловой системы в журнале Windows за 14 дней.

  Чего он НЕ делает:
   - не читает пароли, токены, куки и данные аккаунтов лаунчеров;
   - ничего не скачивает и не устанавливает;
   - не меняет настройки Windows, лаунчеров и игр, ничего не удаляет;
   - никуда не отправляет данные: отчет сохраняется на рабочий стол и копируется в буфер обмена;
   - не собирает имя ПК, имя пользователя, логины, MAC-адреса и IP. Пути вида C:\Users\Имя заменяются на <user>.

  Запуск: правой кнопкой по файлу -> "Выполнить с помощью PowerShell",
  или в окне PowerShell: powershell -ExecutionPolicy Bypass -File "$HOME\Downloads\Ab1BaS-LauncherCheck.ps1"

  Автор: Ab1BaS. Перепродажа запрещена.
#>

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$Version = '1.0'

function Hide-Private([string]$s) {
    if (-not $s) { return $s }
    $s = $s -replace '(?i)([a-z]:\\users\\)[^\\\s"]+', '$1<user>'
    if ($env:COMPUTERNAME -and $env:COMPUTERNAME.Length -ge 4) { $s = $s -replace [regex]::Escape($env:COMPUTERNAME), '<pc>' }
    if ($env:USERNAME -and $env:USERNAME.Length -ge 4) { $s = $s -replace [regex]::Escape($env:USERNAME), '<user>' }
    $s = $s -replace '\b\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}\b', '<ip>'
    $s = $s -replace '7656119\d{10}', '<steamid>'
    $s = $s -replace '(?i)[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}', '<email>'
    return ($s -replace '([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}', 'XX-XX-XX-XX-XX-XX')
}

function Get-Reg($path, $name) {
    try { return (Get-ItemProperty -Path $path -Name $name -ErrorAction Stop).$name } catch { return $null }
}

function Short([string]$s, [int]$n) {
    if (-not $s) { return '' }
    $s = ($s -replace '\s+', ' ').Trim()
    if ($s.Length -gt $n) { $s = $s.Substring(0, $n) }
    return $s
}

function Free-Of([string]$path) {
    if (-not $path) { return '?' }
    $q = (Split-Path -Qualifier $path) -replace ':', ''
    $d = Get-PSDrive -Name $q -ErrorAction SilentlyContinue
    if ($d -and ($d.Free + $d.Used) -gt 0) { return "$([math]::Round($d.Free / 1GB)) ГБ свободно из $([math]::Round(($d.Free + $d.Used) / 1GB))" }
    return '?'
}

function Tail-Errors([string]$file, [string]$pattern, [int]$max) {
    if (-not $file -or -not (Test-Path -LiteralPath $file)) { return @() }
    $lines = Get-Content -LiteralPath $file -Tail 4000 -ErrorAction SilentlyContinue
    $hits = @($lines | Where-Object { $_ -match $pattern })
    $uniq = @()
    $seen = @{}
    for ($i = $hits.Count - 1; $i -ge 0 -and $uniq.Count -lt $max; $i--) {
        $l = Short ($hits[$i] -replace '^\[?[\d\-\.:T ,/]+\]?\s*', '') 160
        $key = ($l -replace '\d+', '#')
        if (-not $seen[$key]) { $seen[$key] = $true; $uniq += $l }
    }
    return $uniq
}

Clear-Host
Write-Host ''
Write-Host "  Ab1BaS LauncherCheck v$Version" -ForegroundColor Cyan
Write-Host '  Диагностика Steam, Epic Games и Battle.net. Скрипт только читает данные, права администратора не нужны.' -ForegroundColor Gray
Write-Host ''
$which = Read-Host '  С каким лаунчером проблема? Напиши steam, epic или battlenet и нажми Enter. Не знаешь, просто Enter'
$which = $which.Trim().ToLower()
Write-Host ''
Write-Host '  Собираю данные, это займет до минуты...' -ForegroundColor Yellow

$blocks = @()
$verdict = @()
$errPattern = '(?i)error|fail|denied|corrupt|disk write|disk read|timeout|timed out|unable|cannot|could not|missing|invalid|code[:= ]|\bLS-\d|\bIS-\d|\bSU-\d|\bAS-\d|\bBLZ\w*\d'

# ---------- Steam ----------
if (-not $which -or $which -match 'steam') {
    $steamPath = Get-Reg 'HKCU:\Software\Valve\Steam' 'SteamPath'
    if ($steamPath) { $steamPath = $steamPath -replace '/', '\' }
    if ($steamPath -and (Test-Path -LiteralPath $steamPath)) {
        $libs = @($steamPath)
        $vdf = Join-Path $steamPath 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"')) { $libs += ($m.Groups[1].Value -replace '\\\\', '\') }
        }
        $libs = @($libs | Select-Object -Unique)
        $libLine = ($libs | ForEach-Object { "$_ ($(Free-Of $_))" }) -join '; '
        $dl = @()
        foreach ($l in $libs) { $dl += @(Get-ChildItem -LiteralPath (Join-Path $l 'steamapps\downloading') -Directory -ErrorAction SilentlyContinue) }
        $logsDir = Join-Path $steamPath 'logs'
        $content = Tail-Errors (Join-Path $logsDir 'content_log.txt') $errPattern 8
        $conn = Tail-Errors (Join-Path $logsDir 'connection_log.txt') '(?i)fail|timeout|timed out|error|unable|disconnect' 4
        $boot = Tail-Errors (Join-Path $logsDir 'bootstrap_log.txt') $errPattern 4
        $verLine = if (Test-Path (Join-Path $steamPath 'package\beta')) { "бета-клиент: $(Short (Get-Content (Join-Path $steamPath 'package\beta') -Raw) 30)" } else { 'обычный клиент' }
        $running = @(Get-Process steam, steamwebhelper -ErrorAction SilentlyContinue).Count
        $b = "--- Steam ---`nПапка: $steamPath | $verLine | процессов сейчас: $running`nБиблиотеки: $libLine`nНезавершенные загрузки: $($dl.Count)"
        $b += "`nОшибки загрузки (content_log):`n" + $(if ($content.Count) { ($content | ForEach-Object { "  $_" }) -join "`n" } else { '  нет' })
        $b += "`nСоединение (connection_log):`n" + $(if ($conn.Count) { ($conn | ForEach-Object { "  $_" }) -join "`n" } else { '  нет' })
        if ($boot.Count) { $b += "`nЗапуск клиента (bootstrap_log):`n" + (($boot | ForEach-Object { "  $_" }) -join "`n") }
        $blocks += $b
        if ($content -match '(?i)disk write|disk read|corrupt') { $verdict += 'Steam: ошибки записи/чтения диска или повреждение файлов' }
        if ($content -match '(?i)denied') { $verdict += 'Steam: нет прав на папку библиотеки' }
        foreach ($l in $libs) { $f = Free-Of $l; if ($f -match '^(\d+) ГБ' -and [int]$Matches[1] -lt 20) { $verdict += "Steam: мало места на диске библиотеки $l" } }
    } else { $blocks += '--- Steam --- не найден'; if ($which -match 'steam') { $verdict += 'Steam не найден в реестре пользователя' } }
}

# ---------- Epic ----------
if (-not $which -or $which -match 'epic') {
    $epicLogDir = "$env:LOCALAPPDATA\EpicGamesLauncher\Saved\Logs"
    $epicLog = Join-Path $epicLogDir 'EpicGamesLauncher.log'
    $manDir = "$env:ProgramData\Epic\EpicGamesLauncher\Data\Manifests"
    if ((Test-Path $epicLogDir) -or (Test-Path $manDir)) {
        $games = @()
        foreach ($mf in (Get-ChildItem "$manDir\*.item" -ErrorAction SilentlyContinue)) {
            try { $j = Get-Content -LiteralPath $mf.FullName -Raw | ConvertFrom-Json; $games += "$($j.DisplayName) [$($j.InstallLocation)] ($(Free-Of $j.InstallLocation))" } catch {}
        }
        $errs = Tail-Errors $epicLog $errPattern 10
        $codes = @([regex]::Matches(((Get-Content -LiteralPath $epicLog -Tail 4000 -ErrorAction SilentlyContinue) -join "`n"), '\b(LS|IS|SU|AS|DP|MD|PI|II|LC|CR)-\d{4}\b') | ForEach-Object { $_.Value } | Select-Object -Unique)
        $webCache = @(Get-ChildItem "$env:LOCALAPPDATA\EpicGamesLauncher\Saved\webcache*" -Directory -ErrorAction SilentlyContinue)
        $cacheMb = 0; foreach ($w in $webCache) { $cacheMb += [math]::Round(((Get-ChildItem -LiteralPath $w.FullName -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum) / 1MB) }
        $running = @(Get-Process EpicGamesLauncher, EpicWebHelper -ErrorAction SilentlyContinue).Count
        $b = "--- Epic Games ---`nИгры: $(if ($games.Count) { $games -join '; ' } else { 'нет установленных' }) | процессов сейчас: $running`nКоды ошибок в логе: $(if ($codes.Count) { $codes -join ', ' } else { 'нет' }) | веб-кеш: $cacheMb МБ"
        $b += "`nПоследние ошибки:`n" + $(if ($errs.Count) { ($errs | ForEach-Object { "  $_" }) -join "`n" } else { '  нет' })
        $blocks += $b
        if ($codes.Count) { $verdict += "Epic: коды $($codes -join ', ')" }
        if ($cacheMb -gt 500) { $verdict += 'Epic: большой веб-кеш, частая причина белого/черного окна' }
    } else { $blocks += '--- Epic Games --- не найден'; if ($which -match 'epic') { $verdict += 'Epic Games Launcher не найден' } }
}

# ---------- Battle.net ----------
if (-not $which -or $which -match 'battle|bnet|blizzard') {
    $bnetLogs = @()
    $bnetLogs += @(Get-ChildItem "$env:LOCALAPPDATA\Battle.net\Logs\*.log" -ErrorAction SilentlyContinue)
    $bnetLogs += @(Get-ChildItem "$env:ProgramData\Battle.net\Agent\Agent.*\Logs\*.log" -ErrorAction SilentlyContinue)
    $bnetLogs += @(Get-ChildItem "$env:ProgramData\Battle.net\Agent\Logs\*.log" -ErrorAction SilentlyContinue)
    $bnetLogs = @($bnetLogs | Sort-Object LastWriteTime -Descending | Select-Object -First 4)
    $bnetExe = Get-Reg 'HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\Battle.net\Capabilities' 'ApplicationIcon'
    if ($bnetLogs.Count -or $bnetExe -or (Test-Path "$env:ProgramData\Battle.net")) {
        $errs = @(); $codes = @()
        foreach ($lf in $bnetLogs) {
            $errs += Tail-Errors $lf.FullName $errPattern 4
            $codes += @([regex]::Matches(((Get-Content -LiteralPath $lf.FullName -Tail 4000 -ErrorAction SilentlyContinue) -join "`n"), '\bBLZ[A-Z]*\d{6,}\b') | ForEach-Object { $_.Value })
        }
        $codes = @($codes | Select-Object -Unique)
        $agents = @(Get-Process Agent -ErrorAction SilentlyContinue).Count
        $running = @(Get-Process Battle.net -ErrorAction SilentlyContinue).Count
        $b = "--- Battle.net ---`nПроцессов Battle.net: $running | Agent: $agents`nКоды ошибок: $(if ($codes.Count) { $codes -join ', ' } else { 'нет' })"
        $b += "`nПоследние ошибки:`n" + $(if ($errs.Count) { ($errs | Select-Object -First 10 | ForEach-Object { "  $_" }) -join "`n" } else { '  нет' })
        $blocks += $b
        if ($codes.Count) { $verdict += "Battle.net: коды $($codes -join ', ')" }
        if ($agents -gt 1) { $verdict += 'Battle.net: висит несколько процессов Agent' }
    } else { $blocks += '--- Battle.net --- не найден'; if ($which -match 'battle|bnet|blizzard') { $verdict += 'Battle.net не найден' } }
}

# ---------- общие причины ----------
$av = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue | Select-Object -ExpandProperty displayName -Unique)
$avLine = if ($av.Count) { $av -join ', ' } else { 'не определен' }
if (@($av | Where-Object { $_ -notmatch 'Defender' }).Count) { $verdict += "сторонний антивирус ($(@($av | Where-Object { $_ -notmatch 'Defender' }) -join ', ')): может блокировать загрузку и запуск" }

$proxyOn = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' 'ProxyEnable'
$proxySrv = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' 'ProxyServer'
$pac = Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' 'AutoConfigURL'
$proxyLine = if ($proxyOn -eq 1) { "ВКЛЮЧЕН ($(Short ($proxySrv -replace '\d{1,3}(\.\d{1,3}){3}', '<ip>') 40))" } elseif ($pac) { 'автоконфигурация (PAC)' } else { 'нет' }
if ($proxyOn -eq 1 -or $pac) { $verdict += 'включен прокси в Windows' }

$vpn = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.InterfaceDescription -match 'TAP|TUN|WireGuard|Wintun|VPN|Radmin|ZeroTier|Hamachi|Outline|Proton|Nord|Kaspersky|Amnezia' } | ForEach-Object { Short $_.InterfaceDescription 40 })
$vpnLine = if ($vpn.Count) { $vpn -join ', ' } else { 'нет активных' }
if ($vpn.Count) { $verdict += "активен VPN/виртуальный адаптер: $($vpn -join ', ')" }

$hostsFile = "$env:windir\System32\drivers\etc\hosts"
$hosts = @(Get-Content -LiteralPath $hostsFile -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch '^\s*#' -and $_ -match '(?i)steam|valve|epicgames|unrealengine|battle\.net|blizzard|akamai' } | ForEach-Object { Short (($_ -split '\s+') | Select-Object -Skip 1 | Select-Object -First 1) 40 })
$hostsLine = if ($hosts.Count) { "есть записи: $($hosts -join ', ')" } else { 'чисто' }
if ($hosts.Count) { $verdict += 'в hosts есть записи для лаунчеров: могут блокировать вход или загрузку' }

$tz = (Get-TimeZone).Id
$w32 = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters' 'Type'
$timeLine = "часовой пояс $tz, синхронизация $(if ($w32 -eq 'NoSync') { 'ВЫКЛЮЧЕНА' } else { 'включена' })"
if ($w32 -eq 'NoSync') { $verdict += 'выключена синхронизация времени: ломает вход и SSL' }

$since = (Get-Date).AddDays(-14)
$diskEv = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'disk', 'Ntfs', 'stornvme', 'storahci', 'volmgr'; Level = 1, 2, 3; StartTime = $since } -MaxEvents 200 -ErrorAction SilentlyContinue)
$diskLine = if ($diskEv.Count) { ($diskEv | Group-Object ProviderName, Id | Sort-Object Count -Descending | Select-Object -First 4 | ForEach-Object { "$($_.Name -replace ', ', ' id ') x$($_.Count)" }) -join '; ' } else { 'нет' }
if ($diskEv.Count) { $verdict += 'в журнале есть ошибки диска: проверить диск с играми' }

$os = Get-CimInstance Win32_OperatingSystem
$build = Get-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'DisplayVersion'
$osLine = "$($os.Caption) $build (сборка $($os.BuildNumber))"
$sysFree = Free-Of $env:SystemDrive
$ctrl = Get-Reg 'HKLM:\SOFTWARE\Microsoft\Windows Defender\Windows Defender Exploit Guard\Controlled Folder Access' 'EnableControlledFolderAccess'
$cfaLine = if ($ctrl -eq 1) { 'ВКЛЮЧЕН' } else { 'выключен или неизвестно' }
if ($ctrl -eq 1) { $verdict += 'включен контролируемый доступ к папкам: Windows может запрещать лаунчеру запись' }

$verdictLine = if ($verdict.Count) { $verdict -join '; ' } else { 'явных системных причин не видно, нужен скрин ошибки и точный текст' }

$report = @"
=== Ab1BaS LauncherCheck v$Version ===
Дата: $((Get-Date).ToString('yyyy-MM-dd HH:mm')) | лаунчер: $(if ($which) { $which } else { 'не указан' })
Система: $osLine | системный диск: $sysFree
$($blocks -join "`n")
--- Общее ---
Антивирус: $avLine | контролируемый доступ к папкам: $cfaLine
Прокси: $proxyLine | VPN: $vpnLine | hosts: $hostsLine
Время: $timeLine
Ошибки диска (14 дн): $diskLine
Предварительно: $verdictLine
"@

$report = Hide-Private $report

$file = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Ab1BaS-LauncherCheck.txt'
$report | Out-File -FilePath $file -Encoding utf8
$copied = $false
try { Set-Clipboard -Value $report; $copied = $true } catch {}

Write-Host ''
Write-Host $report
Write-Host ''
if ($copied) { Write-Host '  Готово. Отчет уже скопирован: вставь его (Ctrl+V) в чат FunPay и пришли скрин ошибки, если она есть.' -ForegroundColor Green }
else { Write-Host '  Готово. Скопируй отчет из файла на рабочем столе и вставь в чат FunPay.' -ForegroundColor Green }
Write-Host '  Копия отчета: файл Ab1BaS-LauncherCheck.txt на рабочем столе.' -ForegroundColor Gray
Write-Host ''
Read-Host '  Нажми Enter, чтобы закрыть'
