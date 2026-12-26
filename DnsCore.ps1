# DNS okuma / değiştirme mantığı (arayüzden bağımsız)

function New-Server($Id, $Name, $Note, $V4, $V6, $Doh, $Ads, $Malware, $Color) {
    [pscustomobject]@{ Id = $Id; Name = $Name; Note = $Note; V4 = $V4; V6 = $V6; Doh = $Doh; Ads = $Ads; Malware = $Malware; Color = $Color }
}
$Servers = @(
    New-Server 'cloudflare' 'Cloudflare' 'Filtresiz' @('1.1.1.1', '1.0.0.1') @('2606:4700:4700::1111', '2606:4700:4700::1001') 'https://cloudflare-dns.com/dns-query' $false $false '#F48120'
    New-Server 'google' 'Google' 'Filtresiz' @('8.8.8.8', '8.8.4.4') @('2001:4860:4860::8888', '2001:4860:4860::8844') 'https://dns.google/dns-query' $false $false '#4285F4'
    New-Server 'cf-security' 'Cloudflare Güvenlik' 'Zararlı site koruması' @('1.1.1.2', '1.0.0.2') @('2606:4700:4700::1112', '2606:4700:4700::1002') 'https://security.cloudflare-dns.com/dns-query' $false $true '#E0559B'
    New-Server 'quad9' 'Quad9' 'Zararlı site koruması' @('9.9.9.9', '149.112.112.112') @('2620:fe::fe', '2620:fe::9') 'https://dns.quad9.net/dns-query' $false $true '#8B7CF6'
    New-Server 'adguard' 'AdGuard' 'Reklam ve zararlı site engelleme' @('94.140.14.14', '94.140.15.15') @('2a10:50c0::ad1:ff', '2a10:50c0::ad2:ff') 'https://dns.adguard-dns.com/dns-query' $true $true '#67B279'
)

$RegV4      = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
$RegV6      = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\Interfaces'
$BackupRoot = 'HKLM:\SOFTWARE\DnsTusu'
$DohSupported = [bool](Get-Command Set-DnsClientDohServerAddress -ErrorAction SilentlyContinue)

function Get-Server($Id) { $Servers | Where-Object { $_.Id -eq $Id } | Select-Object -First 1 }

function Get-Pref($Name, $Default) {
    $item = Get-ItemProperty $BackupRoot -ErrorAction SilentlyContinue
    if ($item -and $null -ne $item.$Name) { $item.$Name } else { $Default }
}
function Set-Pref($Name, $Value) {
    if (-not (Test-Path $BackupRoot)) { New-Item $BackupRoot -Force | Out-Null }
    Set-ItemProperty $BackupRoot -Name $Name -Value $Value
}

function Get-ActiveAdapter {
    # İnternete çıkan bağdaştırıcı: en düşük metrikli varsayılan rota
    $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -First 1
    if (-not $route) { throw 'Aktif internet bağlantısı bulunamadı.' }
    Get-NetAdapter -InterfaceIndex $route.InterfaceIndex
}

function Get-StaticDns($Root, $Guid) {
    # Boş sonuç = DNS otomatik (DHCP) alınıyor
    $item = Get-ItemProperty -Path "$Root\$Guid" -ErrorAction SilentlyContinue
    if ($item -and $item.NameServer) { @($item.NameServer -split '[,\s]+' | Where-Object { $_ }) }
}

function Get-ActiveServer($Adapter) {
    $now = @(Get-StaticDns $RegV4 $Adapter.InterfaceGuid) -join ','
    $Servers | Where-Object { ($_.V4 -join ',') -eq $now } | Select-Object -First 1
}

function Get-DohEntry($Address) {
    Get-DnsClientDohServerAddress -ErrorAction SilentlyContinue | Where-Object { "$($_.ServerAddress)" -eq $Address } | Select-Object -First 1
}
function Test-DohOn($Server) {
    if (-not $DohSupported) { return $false }
    $e = Get-DohEntry $Server.V4[0]
    [bool]($e -and $e.AutoUpgrade)
}

function Restore-Doh {
    $json = Get-Pref 'Doh' ''
    if (-not $json) { return }
    $records = ConvertFrom-Json $json
    foreach ($r in $records) {
        if ($r.Existed) {
            Set-DnsClientDohServerAddress -ServerAddress $r.Address -DohTemplate $r.Template -AutoUpgrade $r.Auto -AllowFallbackToUdp $r.Fallback | Out-Null
        } elseif (Get-DohEntry $r.Address) {
            Remove-DnsClientDohServerAddress -ServerAddress $r.Address -Confirm:$false
        }
    }
    Set-Pref 'Doh' ''
}

function Set-Doh($Server, [bool]$On) {
    # Önce bizim önceki değişikliğimizi geri al, sonra gerekiyorsa yenisini kaydedip uygula
    if (-not $DohSupported) { return }
    Restore-Doh
    $todo = @()
    foreach ($a in @($Server.V4) + @($Server.V6)) {
        $e = Get-DohEntry $a
        if ([bool]($e -and $e.AutoUpgrade) -eq $On) { continue }
        $todo += [pscustomobject]@{
            Address = $a; Existed = [bool]$e
            Template = $(if ($e) { "$($e.DohTemplate)" } else { $Server.Doh })
            Auto = [bool]($e -and $e.AutoUpgrade); Fallback = [bool]($e -and $e.AllowFallbackToUdp)
        }
    }
    if (-not $todo.Count) { return }
    Set-Pref 'Doh' (ConvertTo-Json -InputObject $todo -Compress)
    foreach ($t in $todo) {
        $p = @{ ServerAddress = $t.Address; DohTemplate = $t.Template; AutoUpgrade = $On; AllowFallbackToUdp = $false }
        if ($t.Existed) { Set-DnsClientDohServerAddress @p | Out-Null } else { Add-DnsClientDohServerAddress @p | Out-Null }
    }
}

function Set-ServerDns($Adapter, $Server, [bool]$Doh) {
    Set-Doh $Server $Doh
    $list = @($Server.V4)
    $ipv6 = Get-NetAdapterBinding -Name $Adapter.Name -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue
    if ($ipv6 -and $ipv6.Enabled) { $list += $Server.V6 }
    Set-DnsClientServerAddress -InterfaceIndex $Adapter.InterfaceIndex -ServerAddresses $list
    Clear-DnsClientCache
}

function Test-Resolve {
    # Yeni DNS gerçekten çalışıyor mu?
    foreach ($name in 'example.com', 'www.microsoft.com', 'www.wikipedia.org') {
        try {
            $t = [Net.Dns]::GetHostAddressesAsync($name)
            if ($t.Wait(5000) -and $t.Result.Count) { return $true }
        } catch { Start-Sleep -Milliseconds 700 }
    }
    $false
}

function Disconnect-Dns($Adapter) {
    $key = "$BackupRoot\$($Adapter.InterfaceGuid)"
    $saved = @()
    if (Test-Path $key) {
        $b = Get-ItemProperty $key
        $saved = @("$($b.V4),$($b.V6)" -split ',' | Where-Object { $_ })
    }
    Set-DnsClientServerAddress -InterfaceIndex $Adapter.InterfaceIndex -ResetServerAddresses
    if ($saved.Count) {
        Set-DnsClientServerAddress -InterfaceIndex $Adapter.InterfaceIndex -ServerAddresses $saved
    }
    if (Test-Path $key) { Remove-Item $key }
    Restore-Doh
    Clear-DnsClientCache
}

function Connect-Dns($Adapter, $Server, [bool]$Doh) {
    $key = "$BackupRoot\$($Adapter.InterfaceGuid)"
    $prev = Get-ActiveServer $Adapter
    $prevDoh = [bool]($prev -and (Test-DohOn $prev))
    if (-not $prev) {
        # Kullanıcının kendi ayarını yedekle
        $v4 = @(Get-StaticDns $RegV4 $Adapter.InterfaceGuid) -join ','
        $v6 = @(Get-StaticDns $RegV6 $Adapter.InterfaceGuid) -join ','
        if (-not (Test-Path $key)) { New-Item $key -Force | Out-Null }
        Set-ItemProperty $key -Name V4 -Value $v4
        Set-ItemProperty $key -Name V6 -Value $v6
    }
    try {
        Set-ServerDns $Adapter $Server $Doh
        if (-not (Test-Resolve)) { throw "$($Server.Name) yanıt vermedi$(if ($Doh) { '. DoH bu ağda engelleniyor olabilir' }). Önceki ayara dönüldü." }
    } catch {
        $err = $_
        if ($prev) { Set-ServerDns $Adapter $prev $prevDoh } else { Disconnect-Dns $Adapter }
        throw $err
    }
}

function Reset-Dns($Adapter) {
    $key = "$BackupRoot\$($Adapter.InterfaceGuid)"
    if (Test-Path $key) { Remove-Item $key }
    Disconnect-Dns $Adapter
}
