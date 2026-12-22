# BEYDPI proxy başlatıcı: beydpi-proxy.cs dosyasını derleyip çalıştırır
param(
    [int]$Port = 443,
    [ValidateSet('auto', 'splitsni', 'split2', 'tlsrec', 'tlsrecmid', 'tlsrec2', 'oob2', 'oob', 'oobmid', 'oobdis', 'disoob', 'disoobsni', 'splitdis', 'oobtls', 'disordersni', 'disordertls', 'disorder', 'recfrag', 'multi', 'frag')]
    [string]$Mode = 'auto',
    [string]$DnsIp = '127.53.53.53'
)
$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
try { $host.UI.RawUI.WindowTitle = 'BEYDPI proxy' } catch { }
Add-Type -Path (Join-Path $dir 'beydpi-proxy.cs')
# Port geçici olarak meşgulse (ör. uykudan dönüş) birkaç kez tekrar dene
for ($i = 0; $i -lt 20; $i++) {
    try { [BeyProxy]::Run($Port, $Mode, (Join-Path $dir 'beydpi.log'), $DnsIp) } catch { Start-Sleep -Seconds 3 }
}
exit 1
