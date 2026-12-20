<#
  Ab1BaS AntiCheatCheck v1.2
  Диагностика античитов: FACEIT, Riot Vanguard, EA Javelin, Ricochet, Easy Anti-Cheat, BattlEye.

  Скрипт ТОЛЬКО ЧИТАЕТ данные и ничего не меняет в системе.
  Права администратора НЕ нужны и НЕ запрашиваются.

  Что он смотрит:
   - версию Windows, регион и как давно приходили обновления безопасности;
   - модель платы и дату BIOS, процессор и версию микрокода;
   - режим загрузки (UEFI или Legacy), Secure Boot и его сертификаты 2023, TPM 2.0;
   - изоляцию ядра (VBS, HVCI), защиту DMA (IOMMU) и виртуализацию;
   - параметры загрузки Windows (тестовый режим подписи и т.п.) и быстрый запуск;
   - установлены ли и запущены ли службы античитов;
   - драйверы и программы, которые конфликтуют с античитами, VPN-адаптеры;
   - ошибки античитов и заблокированные драйверы в журналах Windows за 14 дней.

  Чего он НЕ делает:
   - ничего не скачивает и не устанавливает;
   - не меняет настройки Windows, BIOS, реестра, игр и античитов;
   - никуда не отправляет данные: отчет сохраняется на рабочий стол и копируется в буфер обмена;
   - не собирает пароли, имя ПК, имя пользователя, серийные номера, MAC-адреса и IP.

  Запуск: правой кнопкой по файлу -> "Выполнить с помощью PowerShell",
  или в окне PowerShell: powershell -ExecutionPolicy Bypass -File "$HOME\Downloads\Ab1BaS-AntiCheatCheck.ps1"

  Автор: Ab1BaS. Перепродажа запрещена.
#>

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$Version = '1.2'

function Hide-Private([string]$s) {
    if (-not $s) { return $s }
    $s = $s -replace '(?i)([a-z]:\\users\\)[^\\\s"]+', '$1<user>'
    if ($env:COMPUTERNAME -and $env:COMPUTERNAME.Length -ge 4) { $s = $s -replace [regex]::Escape($env:COMPUTERNAME), '<pc>' }
    if ($env:USERNAME -and $env:USERNAME.Length -ge 4) { $s = $s -replace [regex]::Escape($env:USERNAME), '<user>' }
    return ($s -replace '([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}', 'XX-XX-XX-XX-XX-XX')
}

function Get-Reg($path, $name) {
    try { return (Get-ItemProperty -Path $path -Name $name -ErrorAction Stop).$name } catch { return $null }
}

Clear-Host
Write-Host ''
Write-Host "  Ab1BaS AntiCheatCheck v$Version" -ForegroundColor Cyan
Write-Host '  Проверка античитов. Скрипт только читает данные, права администратора не нужны.' -ForegroundColor Gray
Write-Host ''
Write-Host '  Собираю данные, это займет до минуты...' -ForegroundColor Yellow

# --- Windows и обновления ---
$os = Get-CimInstance Win32_OperatingSystem
$cv = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$disp = Get-Reg $cv 'DisplayVersion'
$ubr = Get-Reg $cv 'UBR'
$edition = Get-Reg $cv 'EditionID'
$build = [int]$os.BuildNumber
$isWin11 = $build -ge 22000
$osLine = "$($os.Caption) $disp ($edition), сборка $build.$ubr"
$hfAll = @(Get-HotFix | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending)
$hf = @($hfAll | Select-Object -First 3 | ForEach-Object { "$($_.HotFixID) $($_.InstalledOn.ToString('yyyy-MM-dd'))" })
$lastHfDays = if ($hfAll.Count) { [int](((Get-Date) - $hfAll[0].InstalledOn).TotalDays) } else { $null }
$hfLine = if ($hf.Count) { "$($hf -join ', ') (последнее $lastHfDays дн. назад)" } else { 'не удалось получить' }

$geoId = Get-Reg 'HKCU:\Control Panel\International\Geo' 'Nation'
$geoName = Get-Reg 'HKCU:\Control Panel\International\Geo' 'Name'
$geoLine = if ($geoName) { "$geoName ($geoId)" } elseif ($geoId) { "$geoId" } else { 'н/д' }
$geoRuBy = ($geoId -eq 203 -or $geoId -eq 29 -or $geoName -eq 'RU' -or $geoName -eq 'BY')

$svcParts = @()
$defMissing = $false
$wuDisabled = $false
foreach ($n in 'WinDefend', 'wuauserv', 'UsoSvc') {
    $s = Get-Service -Name $n
    if ($s) {
        $svcParts += "$n=$($s.Status)/$($s.StartType)"
        if ($n -ne 'WinDefend' -and "$($s.StartType)" -eq 'Disabled') { $wuDisabled = $true }
    } else {
        $svcParts += "$n=НЕТ"
        if ($n -eq 'WinDefend') { $defMissing = $true } else { $wuDisabled = $true }
    }
}
$svcLine = $svcParts -join ', '

# --- Плата, BIOS, процессор ---
$bb = Get-CimInstance Win32_BaseBoard | Select-Object -First 1
$bios = Get-CimInstance Win32_BIOS | Select-Object -First 1
$biosDate = $null
if ($bios.ReleaseDate) { $biosDate = $bios.ReleaseDate }
$biosAgeY = if ($biosDate) { [math]::Round(((Get-Date) - $biosDate).TotalDays / 365, 1) } else { $null }
$boardLine = "$($bb.Manufacturer) $($bb.Product), BIOS $($bios.SMBIOSBIOSVersion)$(if ($biosDate) { ' от ' + $biosDate.ToString('yyyy-MM-dd') + " ($biosAgeY г.)" })"

$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$cpuName = "$($cpu.Name)".Trim()
$mcRev = $null
$mcBytes = Get-Reg 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' 'Update Revision'
if ($mcBytes -and $mcBytes.Length -ge 8) { $mcRev = [BitConverter]::ToUInt32([byte[]]$mcBytes, 4) }
$mcLine = if ($mcRev) { ' | микрокод 0x{0:X}' -f $mcRev } else { '' }
$intelRpl = $cpuName -match 'Intel' -and $cpuName -match 'i[579]-1[34]\d{3}'

# --- Загрузка, Secure Boot, TPM ---
$fw = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control' 'PEFirmwareType'
$fwLine = switch ($fw) { 1 { 'Legacy BIOS (CSM)' } 2 { 'UEFI' } default { 'н/д' } }

$sb = $null
try { $sb = Confirm-SecureBootUEFI -ErrorAction Stop } catch {}
if ($null -eq $sb) {
    $v = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' 'UEFISecureBootEnabled'
    if ($null -ne $v) { $sb = ($v -eq 1) }
}
$sbLine = if ($sb -eq $true) { 'ВКЛ' } elseif ($sb -eq $false) { 'ВЫКЛ' } else { 'н/д (не поддерживается или Legacy)' }

$sbsPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\Servicing'
$ca23 = Get-Reg $sbsPath 'UEFICA2023Status'
$ca23Err = Get-Reg $sbsPath 'UEFICA2023Error'
$ca23Line = if ($ca23) { "$ca23$(if ($ca23Err) { ', ошибка ' + $ca23Err })" } else { 'н/д' }

$tpmDev = @(Get-PnpDevice -PresentOnly | Where-Object { $_.FriendlyName -match 'Trusted Platform Module|TPM' })
$tpmLine = if ($tpmDev.Count) { ($tpmDev | ForEach-Object { "$($_.FriendlyName) [$($_.Status)]$(if ($_.Manufacturer) { ' ' + $_.Manufacturer })" }) -join ', ' } else { 'НЕ НАЙДЕН (выключен в BIOS или отсутствует)' }

# --- VBS, HVCI, DMA, виртуализация ---
$dg = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard
$vbsMap = @{ 0 = 'выкл'; 1 = 'включена, но не работает'; 2 = 'работает' }
$vbsLine = 'н/д'
$hvciLine = 'н/д'
$dmaOk = $null
if ($dg) {
    $vbsLine = $vbsMap[[int]$dg.VirtualizationBasedSecurityStatus]
    $hvciLine = if (@($dg.SecurityServicesRunning) -contains 2) { 'работает' } elseif (@($dg.SecurityServicesConfigured) -contains 2) { 'настроена, но не работает' } else { 'выкл' }
    $dmaOk = @($dg.AvailableSecurityProperties) -contains 3
}
$hvciReg = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled'
if ($null -ne $hvciReg) { $hvciLine += " (параметр Целостность памяти: $hvciReg)" }
$dmaLine = if ($dmaOk -eq $true) { 'доступна (IOMMU работает)' } elseif ($dmaOk -eq $false) { 'НЕТ (IOMMU / VT-d выключен в BIOS или не поддерживается)' } else { 'н/д' }

$cs = Get-CimInstance Win32_ComputerSystem
$virtLine = "виртуализация в BIOS: $(if ($cpu.VirtualizationFirmwareEnabled) { 'ВКЛ' } else { 'выкл или скрыта гипервизором' }), гипервизор Windows: $(if ($cs.HypervisorPresent) { 'работает' } else { 'нет' })"
$vdb = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config' 'VulnerableDriverBlocklistEnable'
$vdbLine = if ($null -eq $vdb) { 'по умолчанию' } elseif ($vdb -eq 1) { 'ВКЛ' } else { 'ВЫКЛ' }

# --- Параметры загрузки и быстрый запуск ---
$sso = "$(Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control' 'SystemStartOptions')".Trim()
$bootFlags = @()
foreach ($f in 'TESTSIGNING', 'NOINTEGRITYCHECKS', 'DISABLE_INTEGRITY_CHECKS', 'DEBUG') { if ($sso -match "(^|\s)$f(\s|=|$)") { $bootFlags += $f } }
if ($sso -match 'NOEXECUTE=ALWAYSOFF') { $bootFlags += 'DEP ВЫКЛ (NOEXECUTE=ALWAYSOFF)' }
$ssoLine = if ($sso) { $sso -replace '\s+', ' ' } else { 'н/д' }
$hiberboot = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled'
$hibernate = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled'
$powerLine = "быстрый запуск: $(if ($hiberboot -eq 1) { 'ВКЛ' } elseif ($hiberboot -eq 0) { 'выкл' } else { 'н/д' }), гибернация: $(if ($hibernate -eq 1) { 'ВКЛ' } elseif ($hibernate -eq 0) { 'выкл' } else { 'н/д' }), без перезагрузки $([int](((Get-Date) - $os.LastBootUpTime).TotalHours)) ч"

# --- Античиты ---
$acNames = 'vgc', 'vgk', 'FACEIT', 'FACEITService', 'EasyAntiCheat', 'EasyAntiCheat_EOS', 'EasyAntiCheat_EOSSys', 'BEService', 'BEDaisy'
$acParts = @()
foreach ($n in $acNames) {
    $s = Get-Service -Name $n
    if ($s) { $acParts += "$n=$($s.Status)/$($s.StartType)"; continue }
    $d = Get-CimInstance Win32_SystemDriver -Filter "Name='$n'"
    if ($d) { $acParts += "$n(драйвер)=$($d.State)/$($d.StartMode)" }
}
$acRe2 = 'EAAntiCheat|Javelin|randgrid|atvi'
$acParts += @(Get-Service | Where-Object { $_.Name -match $acRe2 -or $_.DisplayName -match 'EA ?AntiCheat|Javelin|RICOCHET' } | ForEach-Object { "$($_.Name)=$($_.Status)/$($_.StartType)" })
$acParts += @(Get-CimInstance Win32_SystemDriver | Where-Object { $_.Name -match $acRe2 } | ForEach-Object { "$($_.Name)(драйвер)=$($_.State)/$($_.StartMode)" })
$acParts = @($acParts | Sort-Object -Unique)
$acLine = if ($acParts.Count) { $acParts -join '; ' } else { 'ни один античит не найден' }

# --- Драйверы ---
$drvAll = @(Get-CimInstance Win32_SystemDriver)
$storRe = '^(secnvme|solidnvm|mtinvme|asstahci64|mvs91xx|amd_sata|amdsata|iaStorVD|iaStorAC|iaStorAVC|mtkwl\w*)$'
$stor = @($drvAll | Where-Object { $_.State -eq 'Running' -and $_.Name -match $storRe } | ForEach-Object { $_.Name } | Sort-Object -Unique)
$storLine = if ($stor.Count) { $stor -join ', ' } else { 'нет' }

$riskRe = 'PawnIO|WinRing0|RTCore|edevmon|EpfwLWF|ambakdrv|EPMVolFl|fusbhub|spbus|FastBoot|WinDivert|inpoutx|HwRwDrv|KProcessHacker|^gdrv|amifldrv|amigendrv|^AsIO|HWiNFO|cpuz|GLCKIO|NTIOLib|EneTechIo|vboxdrv|VBoxSup|vmx86|SbieDrv|navagio|sysdiag|hrwfpdrv|Huorong|shdboot|ProcessGovernor'
$risk = @($drvAll | Where-Object { $_.Name -match $riskRe -or ("$($_.PathName)" -match $riskRe) } | ForEach-Object { "$($_.Name)[$($_.State)]" } | Sort-Object -Unique)
$drvDir = Join-Path $env:windir 'System32\drivers'
foreach ($f in 'keyboard.sys', 'mouse.sys') { if (Test-Path (Join-Path $drvDir $f)) { $risk += "$f (Interception)" } }
$riskSvc = @(Get-Service | Where-Object { $_.Name -match 'SECOMN|LenovoPcManager|WinDivert|GoodbyeDPI|zapret|ProcessGovernor|Sandboxie' } | ForEach-Object { "$($_.Name)[$($_.Status)]" })
$risk += $riskSvc
$riskLine = if ($risk.Count) { ($risk | Select-Object -First 15) -join ', ' } else { 'нет' }

# --- Программы ---
$conflictRe = 'MSI Afterburner|RivaTuner|Cheat Engine|Process Hacker|System Informer|VirtualBox|VMware|BlueStacks|LDPlayer|Nox|MEmu|Sandboxie|Razer Synapse|iCUE|Armoury Crate|G HUB|FanControl|Fan Control|OpenRGB|SignalRGB|LibreHardwareMonitor|ThrottleStop|HWiNFO|AIDA64|CPU-Z|Ryzen Master|GPU Tweak|Precision X|Wallpaper Engine|NZXT CAM|MSI Center|Dragon Center|EasyTune|AI Suite|Process Lasso|Smart Game Booster|Win 10 Tweaker|Win10Tweaker|\bWPD\b|ShutUp10|AOMEI|EaseUS|Acronis|Lenovo PC Manager|USB Network Gate|Virtual Serial Port|Secret Folder|Reboot Restore|EasyFix|Huorong|GoodbyeDPI|zapret|Interception|AutoHotkey|Riot Vanguard|Hamachi|Radmin VPN|Cloudflare WARP|Proton VPN|NordVPN|Avast|AVG|Kaspersky|ESET|Dr\.Web|360 Total|McAfee|Norton|Bitdefender'
$uninst = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
$apps = @(Get-ItemProperty $uninst | Where-Object { $_.DisplayName -match $conflictRe } | ForEach-Object { $_.DisplayName.Trim() } | Sort-Object -Unique)
$appsLine = if ($apps.Count) { ($apps | Select-Object -First 20) -join ', ' } else { 'нет' }
$runRe = 'MSIAfterburner|RTSS|cheatengine|ProcessHacker|SystemInformer|VBoxSVC|vmware|HD-Player|dnplayer|RazerCentral|iCUE|ArmouryCrate|lghub|FanControl|OpenRGB|SignalRGB|ThrottleStop|HWiNFO|aida64|wallpaper32|wallpaper64|NZXT|MSI.CentralServer|ProcessLasso|SmartGameBooster|AutoHotkey|winws|goodbyedpi|Discord|Medal|Overwolf|obs64|PRACC'
$runs = @(Get-Process | Where-Object { $_.ProcessName -match $runRe } | ForEach-Object { $_.ProcessName } | Sort-Object -Unique)
$runLine = if ($runs.Count) { $runs -join ', ' } else { 'нет' }

$vpnRe = 'TAP-|WireGuard|Wintun|WARP|OpenVPN|Nord|Proton|Hamachi|Radmin|ZeroTier|Tailscale|Outline|Amnezia|v2ray|Hiddify|sing-box|Clash|WinTUN|Kaspersky VPN|Windscribe|Surfshark|Express'
$vpn = @(Get-CimInstance Win32_NetworkAdapter | Where-Object { $_.NetEnabled -and ("$($_.Name) $($_.Description)" -match $vpnRe) } | ForEach-Object { "$($_.Name)".Trim() } | Sort-Object -Unique)
$vpnLine = if ($vpn.Count) { $vpn -join ', ' } else { 'нет' }

# --- Журналы ---
$since = (Get-Date).AddDays(-14)
$acRe = 'vgk|vgc|Vanguard|FACEIT|EasyAntiCheat|BEService|BEDaisy|BattlEye|EAAntiCheat|Javelin|randgrid|RICOCHET'
$evParts = @()
foreach ($log in 'Application', 'System') {
    Get-WinEvent -FilterHashtable @{ LogName = $log; Level = 1, 2, 3; StartTime = $since } -MaxEvents 3000 |
        Where-Object { $_.ProviderName -match $acRe -or $_.Message -match $acRe } |
        Group-Object { "$($_.ProviderName) id$($_.Id)" } | Sort-Object Count -Descending | Select-Object -First 6 |
        ForEach-Object {
            $m = ($_.Group[0].Message -replace '\s+', ' ')
            if ($m.Length -gt 160) { $m = $m.Substring(0, 160) }
            $evParts += "[$log] $($_.Name) x$($_.Count), последний $($_.Group[0].TimeCreated.ToString('MM-dd HH:mm')): $m"
        }
}
$evLine = if ($evParts.Count) { $evParts -join ' | ' } else { 'ошибок античитов в журналах нет' }

$ciParts = @()
$ciLine = 'нет'
try {
    $ciEv = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-CodeIntegrity/Operational'; Id = 3033, 3063, 3077, 3089; StartTime = $since } -MaxEvents 500 -ErrorAction Stop)
    $ciParts = @($ciEv | ForEach-Object { if ($_.Message -match '([\w\-\.]+\.(sys|dll|exe))') { $Matches[1] } } | Group-Object | Sort-Object Count -Descending | Select-Object -First 8 |
        ForEach-Object { "$($_.Name) x$($_.Count)" })
    if ($ciParts.Count) { $ciLine = $ciParts -join ', ' }
} catch {
    if ($_.Exception.Message -notmatch 'No events|не найдено|Не найдено|не удается найти') { $ciLine = 'журнал недоступен без прав администратора' }
}

$gpu = @(Get-CimInstance Win32_VideoController | ForEach-Object { "$($_.Name) драйвер $($_.DriverVersion)" }) -join '; '

# --- Предварительный вывод ---
$verdict = @()
if (-not $isWin11) {
    if ($build -lt 19045) { $verdict += 'Windows 10 старше 22H2: FACEIT пускает только 22H2 с ESU (до октября 2027) или Windows 11' }
    elseif ($null -ne $lastHfDays -and $lastHfDays -gt 45) { $verdict += "Windows 10 без свежих обновлений ($lastHfDays дн.): похоже, ESU не подключен, FACEIT покажет missing security updates" }
    if ($geoRuBy) { $verdict += 'регион Windows РФ/РБ: ESU там не регистрируется, рабочий путь Windows 11' }
} else {
    if ($build -lt 22631) { $verdict += 'Windows 11 старше 23H2: нужно обновить версию' }
    elseif ($null -ne $lastHfDays -and $lastHfDays -gt 60) { $verdict += "Windows 11 давно не обновлялась ($lastHfDays дн.)" }
    if (($acLine -match 'vgk') -and $build -lt 26200) { $verdict += 'Vanguard On-Demand недоступен: нужна Windows 11 25H2 или новее' }
}
if ($defMissing -or $wuDisabled) { $verdict += 'нет Защитника или отключены обновления: похоже на урезанную сборку Windows или твикер' }
if ($fw -eq 1) { $verdict += 'Legacy BIOS: Secure Boot невозможен без перехода на UEFI' }
if ($sb -eq $false) { $verdict += 'Secure Boot выключен' }
if ($ca23 -and $ca23 -notmatch 'Updated') { $verdict += "сертификаты Secure Boot 2023 не установлены ($ca23): при ошибке Secure Boot сначала обновить BIOS" }
if (-not $tpmDev.Count) { $verdict += 'TPM не виден в системе' }
if ($dmaOk -eq $false) { $verdict += 'защита DMA недоступна: если FACEIT просит IOMMU/DMA, включать IOMMU или VT-d в BIOS' }
if ($stor.Count) { $verdict += "драйверы дисков/Wi-Fi, конфликтующие с IOMMU у FACEIT: $($stor -join ', ')" }
if ($risk.Count) { $verdict += 'найдены драйверы или службы из блок-листов античитов (см. строку Рискованные драйверы)' }
if ($bootFlags.Count) { $verdict += "в загрузке Windows включено: $($bootFlags -join ', ')" }
if ($intelRpl -and $mcRev -and $mcRev -lt 0x12B) { $verdict += 'Intel 13/14 поколения со старым микрокодом: возможна нестабильность, нужен свежий BIOS' }
if ($null -ne $biosAgeY -and $biosAgeY -ge 3) { $verdict += "BIOS старше 3 лет: при проблемах TPM, Secure Boot или IOMMU сначала обновить BIOS" }
if ($vpn.Count) { $verdict += 'активен VPN или туннель: при перезапусках античита выключить' }
if ($ciParts.Count) { $verdict += 'Windows блокирует драйверы (см. строку Заблокированные драйверы)' }
if ($apps.Count -or $runs.Count) { $verdict += 'есть программы, которые часто конфликтуют с античитами' }
$verdictLine = if ($verdict.Count) { $verdict -join '; ' } else { 'базовые требования выполнены, смотрим ошибки и коды из игры' }

$report = @"
=== Ab1BaS AntiCheatCheck v$Version ===
Дата: $((Get-Date).ToString('yyyy-MM-dd HH:mm'))
Система: $osLine
Последние обновления: $hfLine
Регион Windows: $geoLine | Службы: $svcLine
Плата: $boardLine
Процессор: $cpuName$mcLine
Загрузка: $fwLine | Secure Boot: $sbLine | сертификаты 2023: $ca23Line
TPM: $tpmLine
Изоляция ядра: VBS $vbsLine, HVCI $hvciLine
Защита DMA (IOMMU): $dmaLine
Виртуализация: $virtLine
Блок уязвимых драйверов: $vdbLine
Параметры загрузки: $ssoLine
Питание: $powerLine
Видеокарта: $gpu
Античиты: $acLine
Драйверы дисков/Wi-Fi под вопросом: $storLine
Рискованные драйверы и службы: $riskLine
VPN и туннели: $vpnLine
Программы-конфликты (установлены): $appsLine
Программы-конфликты (запущены): $runLine
Заблокированные драйверы за 14 дней: $ciLine
Ошибки античитов за 14 дней: $evLine
Предварительно: $verdictLine
"@

$report = Hide-Private $report

$file = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Ab1BaS-AntiCheatCheck.txt'
$report | Out-File -FilePath $file -Encoding utf8
$copied = $false
try { Set-Clipboard -Value $report; $copied = $true } catch {}

Write-Host ''
Write-Host $report
Write-Host ''
if ($copied) { Write-Host '  Готово. Отчет уже скопирован: вставь его (Ctrl+V) в чат FunPay и напиши точный текст ошибки из игры.' -ForegroundColor Green }
else { Write-Host '  Готово. Скопируй отчет из файла на рабочем столе и вставь в чат FunPay.' -ForegroundColor Green }
Write-Host '  Копия отчета: файл Ab1BaS-AntiCheatCheck.txt на рабочем столе.' -ForegroundColor Gray
Write-Host ''
Read-Host '  Нажми Enter, чтобы закрыть'
