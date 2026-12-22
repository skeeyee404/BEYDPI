# BEYDPI v2.4.0 - Discord ve Roblox için yerel DPI/DNS atlatma
# https://github.com/skeeyee404/BEYDPI  (MIT)
# 1) hosts     : seçilen servislerin alan adları -> 127.0.0.1
# 2) DNS kuralı: sadece bu servislerin DNS sorguları BEYDPI'ye gelir, cevap şifreli DNS'ten (önce Cloudflare) verilir
# 3) sistem DNS: yalnızca kullanıcı Ayarlar bölümünden seçerse Cloudflare kullanır
# 4) proxy     : 127.0.0.1:443'te dinler, ClientHello'yu operatörün okuyamayacağı şekilde gönderir

param(
    [ValidateSet('install', 'uninstall', 'start', 'stop', 'status', 'statusjson', 'test', 'log', 'cfdns', 'resetdns')]
    [string]$Action = 'status',
    # auto: hattına uyan yöntemi kendisi bulur. Diğerleri tek yöntemi zorlar.
    [ValidateSet('auto', 'splitsni', 'split2', 'tlsrec', 'tlsrecmid', 'tlsrec2', 'oob2', 'oob', 'oobmid', 'oobdis', 'disoob', 'disoobsni', 'splitdis', 'oobtls', 'disordersni', 'disordertls', 'disorder', 'recfrag', 'multi', 'frag')]
    [string]$Mode = 'auto',
    # Virgülle ayrılmış: Discord,Roblox. Boş bırakılırsa mevcut kurulum (yoksa hepsi) kullanılır.
    [string]$Services = '',
    # Çakışan program bulunursa soru sorma
    [switch]$NoPrompt,
    # Çakışan programları sormadan durdur (arayüz onay aldıktan sonra kullanır)
    [switch]$StopConflicts,
    # Önceki sürümlerle komut satırı uyumluluğu. Kurulum zaten sistem DNS ayarını korur.
    [switch]$SkipSystemDns
)

# Çıkış kodları: 0 tamam, 1 beklenmeyen hata, 2 hosts engellendi, 3 desteklenmeyen Windows, 4 port dolu,
#                5 internet yok, 6 engel aşılamadı, 7 proxy başlamadı
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }
$Dir        = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProxyPs1   = Join-Path $Dir 'beydpi-proxy.ps1'
$ProxyCs    = Join-Path $Dir 'beydpi-proxy.cs'
$LogFile    = Join-Path $Dir 'beydpi.log'
$StateFile  = Join-Path $Dir 'beydpi-strategy.txt'
$DnsCache   = Join-Path $Dir 'beydpi-dns.txt'
$DnsBackup  = Join-Path $Dir 'beydpi-sysdns.json'
$ReportFile = Join-Path $Dir 'beydpi-rapor.txt'
$TaskName   = 'BEYDPI'
$DnsIp      = '127.53.53.53'      # yerel DNS adresi (127.0.0.1:53 kullanan programlarla çakışmasın diye)
$HostsPath  = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$HostsEnc   = [Text.Encoding]::GetEncoding(28591)   # baytları olduğu gibi korur
$Begin = '# >>> BEYDPI BASLANGIC (otomatik - elle duzenlemeyin)'
$End   = '# <<< BEYDPI BITIS'

function Ok([string]$t)   { Write-Host "[+] $t" -ForegroundColor Green }
function Info([string]$t) { Write-Host "[i] $t" -ForegroundColor Yellow }
function Bad([string]$t)  { Write-Host "[!] $t" -ForegroundColor Red }
function Step([string]$t) { Write-Host "# $t" -ForegroundColor Cyan }

$ServiceDomains = [ordered]@{
    Discord = @(
        'discord.com', 'www.discord.com', 'canary.discord.com', 'ptb.discord.com',
        'status.discord.com', 'support.discord.com', 'updates.discord.com', 'click.discord.com',
        'discord.gg', 'gateway.discord.gg', 'remote-auth-gateway.discord.gg',
        'discord.media', 'latency.discord.media',
        'discord.co', 'discord.new', 'discord.gift', 'discord.dev',
        'discordapp.com', 'www.discordapp.com', 'cdn.discordapp.com',
        'dl.discordapp.net', 'dl2.discordapp.net', 'stable.dl2.discordapp.net',
        'canary.dl2.discordapp.net', 'ptb.dl2.discordapp.net',
        'media.discordapp.net', 'router.discordapp.net',
        'images-ext-1.discordapp.net', 'images-ext-2.discordapp.net',
        'discordcdn.com'
        # Resim/dosya yükleme sunucusu (storage.googleapis.com) engelli değil: doğrudan gider, daha hızlı
    )
    # rbxcdn.com engelli değil, eklenmedi. Oyun sunucuları (UDP) IP ile bağlanır, engelli değil.
    Roblox = @('roblox.com', 'ro.blox.com') + (@(
        'www', 'web', 'apis', 'apis.rcs', 'auth', 'users', 'accountsettings', 'accountinformation',
        'avatar', 'badges', 'catalog', 'chat', 'clientsettings', 'clientsettingscdn', 'contacts',
        'develop', 'economy', 'ecsv2', 'ephemeralcounters.api', 'friends', 'gamejoin', 'games',
        'groups', 'inventory', 'itemconfiguration', 'locale', 'notifications', 'premiumfeatures',
        'presence', 'privatemessages', 'realtime', 'realtime-signalr', 'thumbnails', 'trades',
        'translations', 'twostepverification', 'assetdelivery', 'assetgame', 'data', 'search',
        'followings', 'publish', 'metrics', 'lms', 'client-telemetry',
        'abtesting', 'adconfiguration', 'billing', 'setup', 'create', 'devforum', 'en.help',
        'voice', 'captcha', 'usermoderation', 'gamepersistence', 'share', 'talent', 'corp', 'blog',
        'pulsar', 'silver', 'contentstore', 'chatmoderation', 'groupsmoderation', 'textfilter',
        'gameinternationalization', 'engagementpayouts', 'economycreatorstats', 'midas', 'edge', 'events'
    ) | ForEach-Object { "$_.roblox.com" })
}
# DNS kuralı: bu adlar ve tüm alt alan adları
$ServiceZones = @{
    Discord = @('discord.com', 'discord.gg', 'discord.media', 'discord.co', 'discord.new', 'discord.gift',
                'discord.dev', 'discordapp.com', 'discordapp.net', 'discordcdn.com')
    Roblox  = @('roblox.com', 'ro.blox.com')
}
$AllServices = @($ServiceDomains.Keys)

# ---------------- DNS kuralı (NRPT) ----------------
function Get-DnsRules { @(Get-DnsClientNrptRule -ErrorAction SilentlyContinue | Where-Object { $_.Comment -eq 'BEYDPI' }) }

function Remove-DnsRules {
    Get-DnsRules | ForEach-Object { try { Remove-DnsClientNrptRule -Name $_.Name -Force -ErrorAction Stop } catch { } }
}

function Set-DnsRules([string[]]$svc) {
    Remove-DnsRules
    $ns = @($svc | ForEach-Object { $ServiceZones[$_] } | ForEach-Object { $_; ".$_" })
    Add-DnsClientNrptRule -Namespace $ns -NameServers $DnsIp -Comment 'BEYDPI' -DisplayName ('BEYDPI:' + ($svc -join ',')) | Out-Null
}

# Kural gerçekten çalışıyor mu? hosts'ta olmayan bir alt alan adı sorulur.
function Test-DnsRules([string[]]$svc) {
    $name = 'beydpi-' + (Get-Random -Maximum 999999) + '.' + $ServiceZones[$svc[0]][0]
    for ($i = 0; $i -lt 6; $i++) {
        try { if (([Net.Dns]::GetHostAddresses($name) | ForEach-Object { "$_" }) -contains '127.0.0.1') { return $true } } catch { }
        Start-Sleep -Milliseconds 500
        Clear-DnsClientCache -ErrorAction SilentlyContinue
    }
    return $false
}

# ---------------- sistem DNS (Cloudflare 1.1.1.1 + şifreli DoH) ----------------
function Get-ActiveAdapters {
    @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object {
        $_.Status -eq 'Up' -and
        ($_.HardwareInterface -eq $true -or $_.InterfaceDescription -match 'Wi-Fi|Wireless|Ethernet|Realtek|Intel|Killer') -and
        $_.Name -notmatch 'Loopback|vEthernet|WSL|Hyper-V|TAP|TUN|VPN|WARP|ZeroTier|Tailscale'
    })
}

function SystemDns-IsCloudflare {
    $adapters = @(Get-ActiveAdapters)
    if ($adapters.Count -eq 0) { return $false }
    foreach ($a in $adapters) {
        $v4 = @(Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                ForEach-Object { $_.ServerAddresses })
        if ($v4 -contains '1.1.1.1') { return $true }
    }
    return $false
}

function Enable-CloudflareDoh {
    if (-not (Get-Command Add-DnsClientDohServerAddress -ErrorAction SilentlyContinue)) { return $false }
    $ok = $false
    foreach ($ip in @('1.1.1.1', '1.0.0.1', '2606:4700:4700::1111', '2606:4700:4700::1001')) {
        try {
            $ex = Get-DnsClientDohServerAddress -ServerAddress $ip -ErrorAction SilentlyContinue
            if ($ex) {
                Set-DnsClientDohServerAddress -ServerAddress $ip -DohTemplate 'https://cloudflare-dns.com/dns-query' -AllowFallbackToUdp $true -AutoUpgrade $true -ErrorAction Stop | Out-Null
            } else {
                Add-DnsClientDohServerAddress -ServerAddress $ip -DohTemplate 'https://cloudflare-dns.com/dns-query' -AllowFallbackToUdp $true -AutoUpgrade $true -ErrorAction Stop | Out-Null
            }
            $ok = $true
        } catch { }
    }
    return $ok
}

function Restore-SystemDns {
    if (Test-Path $DnsBackup) {
        try {
            $items = @(Get-Content $DnsBackup -Raw -Encoding UTF8 | ConvertFrom-Json)
            foreach ($it in $items) {
                $id = [int]$it.ifIndex
                $v4 = @($it.v4 | Where-Object { $_ })
                $v6 = @($it.v6 | Where-Object { $_ })
                if ($v4.Count -gt 0) { Set-DnsClientServerAddress -InterfaceIndex $id -ServerAddresses $v4 -ErrorAction SilentlyContinue }
                else { Set-DnsClientServerAddress -InterfaceIndex $id -ResetServerAddresses -ErrorAction SilentlyContinue }
                if ($v6.Count -gt 0) { Set-DnsClientServerAddress -InterfaceIndex $id -ServerAddresses $v6 -ErrorAction SilentlyContinue }
            }
        } catch { }
        Remove-Item $DnsBackup -Force -ErrorAction SilentlyContinue
    } else {
        foreach ($a in @(Get-ActiveAdapters)) {
            $v4 = @(Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                    ForEach-Object { $_.ServerAddresses })
            if ($v4 -contains '1.1.1.1') {
                Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses -ErrorAction SilentlyContinue
            }
        }
    }
    Clear-DnsClientCache -ErrorAction SilentlyContinue
}

function Set-CloudflareSystemDns {
    $adapters = @(Get-ActiveAdapters)
    if ($adapters.Count -eq 0) {
        Info 'Aktif ağ bağdaştırıcısı bulunamadı; sistem DNS değiştirilmedi.'
        return $false
    }
    if (-not (Test-Path $DnsBackup)) {
        $bak = @()
        foreach ($a in $adapters) {
            $v4 = @(Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                    ForEach-Object { $_.ServerAddresses })
            $v6 = @(Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv6 -ErrorAction SilentlyContinue |
                    ForEach-Object { $_.ServerAddresses })
            $bak += [pscustomobject]@{ ifIndex = $a.ifIndex; name = $a.Name; v4 = $v4; v6 = $v6 }
        }
        try { [IO.File]::WriteAllText($DnsBackup, ($bak | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false)) } catch { }
    }
    $dohOk = Enable-CloudflareDoh
    foreach ($a in $adapters) {
        try {
            $hasV6 = [bool](Get-NetIPAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv6 -ErrorAction SilentlyContinue |
                            Where-Object { $_.PrefixOrigin -ne 'WellKnown' -and $_.IPAddress -notlike 'fe80*' })
            $servers = @('1.1.1.1', '1.0.0.1')
            if ($hasV6) { $servers += @('2606:4700:4700::1111', '2606:4700:4700::1001') }
            Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $servers -ErrorAction Stop
        } catch {
            Info "$($a.Name) DNS ayarı güncellenemedi: $($_.Exception.Message)"
        }
    }
    Clear-DnsClientCache -ErrorAction SilentlyContinue
    $verified = $false
    for ($i = 0; $i -lt 2 -and -not $verified; $i++) {
        foreach ($testName in @('cloudflare.com', 'google.com')) {
            try {
                $r = Resolve-DnsName -Name $testName -Type A -DnsOnly -ErrorAction Stop
                if ($r) { $verified = $true; break }
            } catch { }
        }
        if (-not $verified) { Start-Sleep -Milliseconds 500 }
    }
    if (-not $verified) {
        Restore-SystemDns
        Info 'Cloudflare sistem DNS bu hatta yanıt vermedi; internet kesilmesin diye eski DNS ayarına dönüldü.'
        return $false
    }
    if ($dohOk) { Ok 'Sistem DNS Cloudflare (1.1.1.1 / 1.0.0.1 + şifreli DoH) olarak ayarlandı.' }
    else { Ok 'Sistem DNS Cloudflare (1.1.1.1 / 1.0.0.1) olarak ayarlandı.' }
    return $true
}

# ---------------- servisler ----------------
function Get-InstalledServices {
    $m = [regex]::Match((Read-Hosts), '# Servisler: ([A-Za-z, ]+)')
    if ($m.Success) { return @($m.Groups[1].Value -split '\s*,\s*' | Where-Object { $_ }) }
    if (Hosts-Active) { return @('Discord') }   # v1.0.0 kurulumu
    $r = Get-DnsRules | Select-Object -First 1
    if ($r -and $r.DisplayName -match '^BEYDPI:(.+)$') { return @($Matches[1] -split ',') }
    return @()
}

function Resolve-Services {
    if ($Services) {
        $list = @($Services -split '\s*,\s*' | Where-Object { $_ })
    } else {
        $list = Get-InstalledServices
        if ($list.Count -eq 0) { $list = $AllServices }
    }
    $wrong = $list | Where-Object { $AllServices -notcontains $_ }
    if ($wrong) { throw "Bilinmeyen servis: $($wrong -join ', '). Geçerli: $($AllServices -join ', ')" }
    return @($AllServices | Where-Object { $list -contains $_ })
}

# ---------------- hosts ----------------
function Read-Hosts { if (Test-Path $HostsPath) { [IO.File]::ReadAllText($HostsPath, $HostsEnc) } else { '' } }
function Hosts-Active { (Read-Hosts) -match [regex]::Escape($Begin) }

function Remove-Block([string]$text) {
    $pattern = '(?s)\r?\n?' + [regex]::Escape($Begin) + '.*?' + [regex]::Escape($End) + '\r?\n?'
    return [regex]::Replace($text, $pattern, "`r`n").TrimEnd() + "`r`n"
}

# Yazabildiyse $true. Antivirüs engellerse $false.
function Write-Hosts([string]$text) {
    $backup = "$HostsPath.beydpi.bak"
    try { if ((Test-Path $HostsPath) -and -not (Test-Path $backup)) { Copy-Item $HostsPath $backup -Force } } catch { }
    try { (Get-Item $HostsPath).IsReadOnly = $false } catch { }
    for ($i = 0; $i -lt 3; $i++) {
        try { [IO.File]::WriteAllText($HostsPath, $text, $HostsEnc); return $true }
        catch [UnauthorizedAccessException] { return $false }
        catch [IO.IOException] { Start-Sleep -Milliseconds 400 }      # dosya o an kullanımda
    }
    return $false
}

function Show-HostsBlocked {
    Bad 'Windows hosts dosyasına yazılamadı.'
    $av = @()
    try { $av = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct |
                  Where-Object { $_.displayName -ne 'Windows Defender' } | ForEach-Object { $_.displayName } | Select-Object -Unique) } catch { }
    if ($av.Count) { Info ('Antivirüsün bu dosyayı koruyor: ' + ($av -join ', ')) }
}

# hosts'ta BEYDPI bloğu dışında aynı alan adları için kayıt (eski araçlardan) varsa BEYDPI'yi ezer
function Remove-ForeignEntries([string]$text, [string[]]$domains) {
    $set = @{}
    $domains | ForEach-Object { $set[$_.ToLower()] = 1 }
    $removed = 0
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($l in ($text -split "`r?`n")) {
        $t = $l.Trim()
        if ($t -and -not $t.StartsWith('#')) {
            $names = @(($t -split '#')[0].Trim() -split '\s+' | Select-Object -Skip 1)
            if (@($names | Where-Object { $set.ContainsKey($_.ToLower()) }).Count -gt 0) { $removed++; continue }
        }
        $out.Add($l)
    }
    return @{ Text = ($out -join "`r`n"); Removed = $removed }
}

# ---------------- proxy ----------------
function Get-ProxyProcs {
    @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
      Where-Object { $_.CommandLine -like '*beydpi-proxy.ps1*' })
}
function Proxy-Running { @(Get-ProxyProcs).Count -gt 0 }

function Stop-Proxy {
    try { Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue } catch { }
    Get-ProxyProcs | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch { } }
}

# conhost --headless: Windows Terminal varsayılan olsa bile hiç pencere açılmaz
function Get-ProxyArgs {
    "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$ProxyPs1`" -Mode $Mode"
}

function Start-Proxy {
    Stop-Proxy
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) { Start-ScheduledTask -TaskName $TaskName }
    else { Start-Process conhost.exe -WindowStyle Hidden -ArgumentList (Get-ProxyArgs) }
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Milliseconds 500
        if (Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort 443 -State Listen -ErrorAction SilentlyContinue) {
            Ok 'Proxy çalışıyor.'
            return $true
        }
    }
    Bad 'Proxy başlamadı.'
    Info 'Antivirüsün PowerShell''i engelliyor olabilir. BEYDPI klasörünü antivirüsün güvenilenler listesine ekleyip tekrar dene.'
    return $false
}

function Register-Task {
    $act       = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument (Get-ProxyArgs) -WorkingDirectory $Dir
    $user      = "$env:USERDOMAIN\$env:USERNAME"
    $trigger   = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    $settings  = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries `
                   -DontStopIfGoingOnBatteries -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $TaskName -Action $act -Trigger $trigger -Principal $principal `
        -Settings $settings -Description 'BEYDPI - Discord/Roblox erişim proxy''si' -Force | Out-Null
    Ok 'Bilgisayar açılınca kendiliğinden başlayacak.'
}

# ---------------- uygulamalar ----------------
function Restart-Discord {
    $folder = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Discord Inc'
    $running = @(Get-Process -Name 'Discord', 'DiscordCanary', 'DiscordPTB' -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessName } | Select-Object -Unique)
    Get-Process -Name 'Discord', 'DiscordCanary', 'DiscordPTB', 'Update' -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -like '*Discord*' } | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch { } }
    if ($running.Count -eq 0) { $running = @('Discord') }
    Start-Sleep 1
    $started = $false
    foreach ($n in $running) {
        $lnk = Join-Path $folder ((@{ Discord = 'Discord'; DiscordCanary = 'Discord Canary'; DiscordPTB = 'Discord PTB' }[$n]) + '.lnk')
        # explorer üzerinden: Discord yönetici olarak değil, normal kullanıcı olarak açılsın
        if (Test-Path $lnk) { Start-Process explorer.exe -ArgumentList "`"$lnk`""; $started = $true }
    }
    if ($started) { Ok 'Discord yeniden açılıyor.' } else { Info 'Discord uygulaması bulunamadı. Kuruluysa kendin aç, tarayıcıdan da girebilirsin.' }
}

function Restart-Apps([string[]]$svc) {
    if ($svc -contains 'Discord') { Restart-Discord }
    if ($svc -contains 'Roblox') {
        if (@(Get-Process -Name 'RobloxPlayerBeta', 'RobloxStudioBeta' -ErrorAction SilentlyContinue).Count) {
            Info 'Roblox açık: kapatıp yeniden aç.'
        } else { Ok 'Roblox hazır, açabilirsin.' }
    }
}

# ---------------- ön kontroller ----------------
function Test-Windows {
    $v = [Environment]::OSVersion.Version
    if ($v.Major -lt 10 -or $v.Build -lt 17763) {
        Bad "Bu Windows sürümü desteklenmiyor ($v). Windows 10 (1809 ve sonrası) veya Windows 11 gerekli."
        exit 3
    }
    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
        Bad 'PowerShell bu bilgisayarda kısıtlanmış (şirket/okul kuralı). BEYDPI burada çalışamaz.'
        exit 3
    }
}

# GoodbyeDPI, zapret vb. aynı anda çalışırsa trafiği ikisi birden değiştirir ve bağlantı bozulur
$ConflictPattern = 'goodbyedpi|zapret|winws|spoofdpi|byedpi|ciadpi|greentunnel|powertunnel|dpiscord|nodpi|splitwire|dpi-?tunnel|windivert'

function Get-Conflicts {
    $list = @()
    Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match $ConflictPattern } |
        ForEach-Object { $list += [pscustomobject]@{ Kind = 'program'; Name = $_.ProcessName; Info = $_.Id } }
    Get-CimInstance Win32_Service -ErrorAction SilentlyContinue |
        Where-Object { ($_.Name -match $ConflictPattern -or $_.DisplayName -match $ConflictPattern) -and ($_.State -eq 'Running' -or $_.StartMode -ne 'Disabled') } |
        ForEach-Object { $list += [pscustomobject]@{ Kind = 'servis'; Name = $_.Name; Info = $_.State } }
    Get-CimInstance Win32_SystemDriver -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match 'windivert' -and $_.State -eq 'Running' } |
        ForEach-Object { $list += [pscustomobject]@{ Kind = 'sürücü'; Name = $_.Name; Info = $_.State } }
    return @($list)
}

function Resolve-Conflicts {
    $c = @(Get-Conflicts)
    if ($c.Count -eq 0) { Ok 'Çakışan program yok.'; return }
    Bad ('Aynı işi yapan başka program çalışıyor: ' + (@($c | ForEach-Object { $_.Name } | Select-Object -Unique) -join ', '))
    Info 'BEYDPI bunlarla aynı anda çalışamaz. Kalıcı çözüm onları kaldırmak.'
    if (-not $StopConflicts) {
        if ($NoPrompt) { Info 'Dokunulmadı, bağlantı sorunu yaşayabilirsin.'; return }
        $ans = Read-Host '    Şimdi durdurup otomatik başlamalarını kapatayım mı? (E/H)'
        if ($ans -notmatch '^[EeYy]') { Info 'Dokunulmadı, bağlantı sorunu yaşayabilirsin.'; return }
    }
    foreach ($x in $c) {
        try {
            switch ($x.Kind) {
                'program' { if (Get-Process -Id $x.Info -ErrorAction SilentlyContinue) { Stop-Process -Id $x.Info -Force -ErrorAction Stop } }
                'servis'  { Stop-Service -Name $x.Name -Force -ErrorAction SilentlyContinue
                            Set-Service -Name $x.Name -StartupType Disabled -ErrorAction Stop }
                'sürücü'  { sc.exe stop $x.Name | Out-Null }
            }
            Ok "$($x.Name) durduruldu."
        } catch { Bad "$($x.Name) durdurulamadı: $($_.Exception.Message)" }
    }
}

function Test-Port443 {
    $own = @(Get-ProxyProcs | ForEach-Object { $_.ProcessId })
    $busy = @(Get-NetTCPConnection -LocalPort 443 -State Listen -ErrorAction SilentlyContinue |
              Where-Object { @('127.0.0.1', '0.0.0.0', '::') -contains $_.LocalAddress -and $own -notcontains $_.OwningProcess })
    if ($busy.Count -eq 0) { return $true }
    $pn = (Get-Process -Id $busy[0].OwningProcess -ErrorAction SilentlyContinue).ProcessName
    Bad "443 portunu başka bir program kullanıyor: $pn (PID $($busy[0].OwningProcess))"
    Info 'Bu programı kapat veya portunu değiştir, sonra tekrar dene. (XAMPP/Apache, IIS, VMware gibi programlar yapar.)'
    return $false
}

# ---------------- bağlantı testi ----------------
function Test-DiscordManifest {
    Step 'Discord masaüstü güncellemesi'
    $proxyIds = @(Get-ProxyProcs | ForEach-Object { $_.ProcessId })
    if (!$proxyIds.Count) {
        Bad 'BEYDPI proxy çalışmıyor. Durum ekranından Kur veya Başlat seçeneğini kullan.'
        return $false
    }
    $listener = Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort 443 -State Listen -ErrorAction SilentlyContinue
    if (!$listener -or $proxyIds -notcontains $listener.OwningProcess) {
        Bad 'BEYDPI işlemi açık ancak yerel 443 portunu dinlemiyor. Günlükteki başlangıç hatasını kontrol et.'
        return $false
    }
    if ([Net.Dns]::GetHostAddresses('updates.discord.com') -notcontains [Net.IPAddress]::Loopback) {
        Bad 'Discord güncelleme adresi BEYDPI''ye yönlenmiyor. Durum ekranında Discord seçimini kontrol edip Onar seçeneğini kullan.'
        return $false
    }
    foreach ($line in [BeyProxy]::CompareUpdateTls()) { Info $line }
    Info 'Güncelleme listesi isteği · Windows HTTP · sistem TLS ayarı'
    $app = if (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Discord\phoenix\logs\discord-desktop.log')) { 'phoenix' } else { 'app' }
    $arch = if ([Environment]::Is64BitOperatingSystem) { 'x64' } else { 'x86' }
    $request = [Net.HttpWebRequest]::Create("https://updates.discord.com/distributions/$app/manifests/latest?install_id=0&channel=stable&platform=win&arch=$arch")
    $request.Proxy = $null
    $request.AllowAutoRedirect = $false
    $request.Timeout = 15000
    $request.ReadWriteTimeout = 8000
    $request.KeepAlive = $false
    $response = $null
    try {
        $response = $request.GetResponse()
        $reader = [IO.StreamReader]::new($response.GetResponseStream())
        try { $manifest = $reader.ReadToEnd() | ConvertFrom-Json }
        finally { $reader.Dispose() }
        if ($response.StatusCode -eq 200 -and $manifest.full.host_version -and $manifest.full.url -like 'https://*') {
            Ok "Yerel proxy üzerinden Discord güncelleme listesi alındı ($app, $arch)."
            return $true
        }
        Bad "Discord geçerli bir güncelleme listesi döndürmedi ($app, $arch)."
    } catch [Net.WebException] {
        $reason = $_.Exception.Status
        if ($_.Exception.Response) {
            $reason = 'HTTP ' + [int]$_.Exception.Response.StatusCode
            $_.Exception.Response.Dispose()
        }
        Bad "Discord güncelleme isteği başarısız ($app, $arch) · $reason"
    } catch {
        Bad 'Discord güncelleme yanıtı okunamadı.'
    } finally { if ($response) { $response.Dispose() } }
    return $false
}

function Invoke-LineTest([string[]]$svc) {
    Add-Type -Path $ProxyCs
    $result = [BeyProxy]::Diagnose($LogFile, ($svc -join ','))
    if ($svc -contains 'Discord') {
        try { $ok = Test-DiscordManifest }
        catch { Bad 'Discord güncelleme adresi kontrol edilemedi.'; $ok = $false }
        if (-not $ok -and $result -eq 0) { $result = 6 }
    }
    return $result
}

# ---------------- işlemler ----------------
switch ($Action) {
    'install' {
        Test-Windows
        $svc = Resolve-Services
        $domains = @($svc | ForEach-Object { $ServiceDomains[$_] })

        Step 'Kontroller'
        Resolve-Conflicts
        Stop-Proxy
        for ($i = 0; $i -lt 10 -and (Proxy-Running); $i++) { Start-Sleep -Milliseconds 300 }
        if (-not (Test-Port443)) { exit 4 }

        Step ('Yönlendirme: ' + ($svc -join ' ve '))
        $lines = @($domains | ForEach-Object { "127.0.0.1`t$_" })
        $cur = Read-Hosts
        $outside = Remove-ForeignEntries (Remove-Block $cur) $domains
        $m = [regex]::Match($cur, '(?s)' + [regex]::Escape($Begin) + '(.*?)' + [regex]::Escape($End))
        $curLines = @()
        if ($m.Success) { $curLines = @($m.Groups[1].Value -split "`r?`n" | Where-Object { $_ -like '127.0.0.1*' }) }
        $sameSvc = $m.Success -and ([regex]::Match($cur, '# Servisler: ([A-Za-z,]+)').Groups[1].Value -eq ($svc -join ','))
        $hostsOk = $true
        if ($sameSvc -and $outside.Removed -eq 0 -and (($curLines -join "`n") -eq ($lines -join "`n"))) {
            Ok 'hosts kayıtları zaten doğru, dokunulmadı.'
        } else {
            $block = @($Begin, ('# Servisler: ' + ($svc -join ',')), ('# Kurulum: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm'))) + $lines + @($End)
            $hostsOk = Write-Hosts ($outside.Text.TrimEnd() + "`r`n`r`n" + ($block -join "`r`n") + "`r`n")
            if ($hostsOk) {
                if ($outside.Removed) { Ok "Başka araçlardan kalan $($outside.Removed) eski hosts kaydı temizlendi." }
                Ok "$($domains.Count) adres yönlendirildi."
            }
        }

        Step 'Proxy'
        Register-Task
        if ($Mode -ne 'auto') { Info "Yöntem elle seçildi: $Mode. Sorun yaşarsan Otomatik'e dön." }
        if (-not (Start-Proxy)) { if (-not $hostsOk) { Show-HostsBlocked }; exit 7 }

        Step 'Servis DNS kuralları'
        $dnsOk = $false
        try { Set-DnsRules $svc; Clear-DnsClientCache -ErrorAction SilentlyContinue; $dnsOk = Test-DnsRules $svc } catch { }
        if ($dnsOk) { Ok 'Seçilen servislerin DNS sorguları BEYDPI üzerinden çözülecek.' }
        else { Remove-DnsRules; Info 'DNS kuralı bu bilgisayarda kullanılamadı, hosts kayıtlarıyla devam ediliyor.' }
        Info 'Mevcut sistem DNS ayarı korundu. Cloudflare seçeneği Ayarlar bölümünde.'
        ipconfig /flushdns | Out-Null

        if (-not $hostsOk) {
            Show-HostsBlocked
            # Eski sürümden kalan hosts bloğu farklı servis seçimi içeriyorsa DNS kuralı onu tamamlar
            if (-not $dnsOk) { exit 2 }
            Ok 'Sorun değil: yönlendirme DNS kuralıyla yapıldı, hosts dosyası gerekmedi.'
        }

        Step 'Uygulamalar'
        Restart-Apps $svc
        Ok 'Kurulum tamam.'
    }

    'uninstall' {
        Step 'Kaldırma'
        Stop-Proxy
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
        Ok 'Proxy ve otomatik başlatma kaldırıldı.'
        Remove-DnsRules
        Ok 'DNS kuralı kaldırıldı.'
        if (Test-Path $DnsBackup) { Restore-SystemDns }
        else { Info 'Sistem DNS ayarı korundu.' }
        Remove-Item $StateFile, $DnsCache, $ReportFile -ErrorAction SilentlyContinue
        $blocked = $false
        if (Hosts-Active) { $blocked = -not (Write-Hosts (Remove-Block (Read-Hosts))) }
        ipconfig /flushdns | Out-Null
        if ($blocked) {
            Show-HostsBlocked
            Info 'hosts kayıtları durduğu sürece Discord/Roblox açılmaz. Antivirüsü kısa süre duraklatıp tekrar kaldır.'
            exit 2
        }
        Ok 'hosts kayıtları silindi. BEYDPI tamamen kaldırıldı.'
    }

    'start' {
        Step 'Başlatma'
        if (-not (Test-Port443)) { exit 4 }
        if (-not (Start-Proxy)) { exit 7 }
        Restart-Apps (Get-InstalledServices)
    }

    'stop' {
        Step 'Durdurma'
        Stop-Proxy
        Ok 'Proxy durduruldu.'
        if ((Hosts-Active) -or (Get-DnsRules).Count) { Info 'Proxy kapalıyken Discord/Roblox bağlanamaz. Tekrar açmak için Başlat''a bas.' }
    }

    'test' {
        $svc = Get-InstalledServices
        if ($svc.Count -eq 0) { $svc = $AllServices }
        $code = Invoke-LineTest $svc
        exit ([int]($code | Select-Object -Last 1))
    }

    'cfdns' {
        Step 'Cloudflare DNS'
        Set-CloudflareSystemDns | Out-Null
        ipconfig /flushdns | Out-Null
    }

    'resetdns' {
        Step 'Cloudflare DNS'
        Restore-SystemDns
        ipconfig /flushdns | Out-Null
        Ok 'Sistem DNS ayarı eski (otomatik/DHCP) haline döndürüldü.'
    }

    'status' {
        $h = Hosts-Active; $d = (Get-DnsRules).Count -gt 0; $p = Proxy-Running; $sd = SystemDns-IsCloudflare
        $t = [bool](Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)
        $s = @(Get-InstalledServices)
        function Row($name, $ok, $text) {
            Write-Host ('  {0,-25}: {1}' -f $name, $text) -ForegroundColor $(if ($ok) { 'Green' } else { 'Yellow' })
        }
        function OnOff($v) { if ($v) { 'AÇIK' } else { 'KAPALI' } }
        Row 'Servisler' ($s.Count) $(if ($s.Count) { $s -join ' + ' } else { '-' })
        Row 'Proxy' $p (OnOff $p)
        Row 'Yönlendirme (hosts)' $h (OnOff $h)
        Row 'Cloudflare DNS kuralı' $d (OnOff $d)
        Row 'Sistem DNS (Cloudflare)' $sd (OnOff $sd)
        Row 'Açılışta başlama' $t (OnOff $t)
        $c = @(Get-Conflicts)
        if ($c.Count) { Bad ('Çakışan program çalışıyor: ' + (@($c | ForEach-Object { $_.Name } | Select-Object -Unique) -join ', ')) }
        if (($h -or $d) -and -not $p) { Bad 'Proxy kapalı: Discord/Roblox bağlanamaz. [3] ile başlat.' }
    }

    'statusjson' {
        # arayüz (beydpi-gui.ps1) için
        $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        $taskMode = ''
        if ($task) { $mm = [regex]::Match([string]$task.Actions[0].Arguments, '-Mode (\w+)'); if ($mm.Success) { $taskMode = $mm.Groups[1].Value } }
        $learned = ''
        if (Test-Path $StateFile) { $learned = ([IO.File]::ReadAllText($StateFile)).Trim() -replace '^v\d+:', '' }
        [pscustomobject]@{
            services  = @(Get-InstalledServices)
            hosts     = [bool](Hosts-Active)
            dns       = [bool]((Get-DnsRules).Count)
            sysdns    = [bool](SystemDns-IsCloudflare)
            proxy     = [bool](Proxy-Running)
            task      = [bool]$task
            mode      = $taskMode
            learned   = $learned
            conflicts = @(@(Get-Conflicts) | ForEach-Object { $_.Name } | Select-Object -Unique)
        } | ConvertTo-Json -Compress
    }

    'log' {
        if (Test-Path $LogFile) { Get-Content $LogFile -Tail 40 -Encoding UTF8 } else { Info 'Henüz kayıt yok.' }
    }
}
