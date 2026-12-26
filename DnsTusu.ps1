param(
    [string]$Screenshot,      # test: pencereyi PNG olarak kaydet ve çık (hiçbir ayarı değiştirmez)
    [string]$Page = 'Home'    # test: Home, Servers, Analytics, Security, Settings
)
$ErrorActionPreference = 'Stop'
$AppName = 'GöktürkDNS'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# DNS değiştirmek yönetici izni ister
$me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $Screenshot -and -not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    try {
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList `
            "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    } catch {
        [void][Windows.MessageBox]::Show('DNS değiştirmek için yönetici izni gerekiyor.', $AppName)
    }
    exit
}

. "$PSScriptRoot\DnsCore.ps1"

# Ölçümler arka planda çalışır ki pencere donmasın. Hata / zaman aşımı = -1
Add-Type -TypeDefinition @'
using System; using System.Diagnostics; using System.Net; using System.Net.Sockets; using System.Threading.Tasks;
public static class Probe {
    static readonly byte[] Query = { 0x12,0x34, 1,0, 0,1, 0,0, 0,0, 0,0, 7,101,120,97,109,112,108,101, 3,99,111,109, 0, 0,1, 0,1 };
    static readonly object Gate = new object();
    static double Once(string ip) {
        try {
            using (var u = new UdpClient()) {
                u.Client.ReceiveTimeout = 1500;
                u.Connect(ip, 53);
                var sw = Stopwatch.StartNew();
                u.Send(Query, Query.Length);
                var ep = new IPEndPoint(IPAddress.Any, 0);
                u.Receive(ref ep);
                return sw.Elapsed.TotalMilliseconds;
            }
        } catch { return -1.0; }
    }
    public static Task<double> Dns(string ip) { return Task.Run(() => Once(ip)); }
    // Sunucu karşılaştırması: sırayla ölç (birbirini etkilemesin), 3 denemenin en iyisini al
    public static Task<double> Best(string ip) {
        return Task.Run(() => {
            lock (Gate) {
                double best = -1;
                for (int i = 0; i < 3; i++) { var v = Once(ip); if (v >= 0 && (best < 0 || v < best)) best = v; }
                return best;
            }
        });
    }
    public static Task<double> Ping(string ip) {
        return Task.Run(() => {
            try {
                using (var p = new System.Net.NetworkInformation.Ping()) {
                    var r = p.Send(ip, 2000);
                    return r.Status == System.Net.NetworkInformation.IPStatus.Success ? (double)r.RoundtripTime : -1.0;
                }
            } catch { return -1.0; }
        });
    }
}
'@

$xaml = [IO.File]::ReadAllText("$PSScriptRoot\Arayuz.xaml", [Text.Encoding]::UTF8)
$win = [Windows.Markup.XamlReader]::Parse($xaml)
$ui = @{}
[regex]::Matches($xaml, 'x:Name="(\w+)"') | ForEach-Object {
    $n = $_.Groups[1].Value
    if ($win.FindName($n)) { $ui[$n] = $win.FindName($n) }
}
function Brush($Hex) { [Windows.Media.BrushConverter]::new().ConvertFromString($Hex) }
$Accent = Brush '#2DE0C4'; $Muted = Brush '#93A1B3'; $Good = Brush '#4ADE94'; $Warn = Brush '#FFB454'; $Bad = Brush '#FF7B7B'

$adapter = $null; $active = $null; $target = $null
$selected = Get-Server (Get-Pref 'Selected' 'cloudflare')
if (-not $selected) { $selected = $Servers[0] }
$useDoh = $DohSupported -and [bool](Get-Pref 'UseDoh' 1)
$samples = New-Object Collections.ArrayList
$pending = New-Object Collections.ArrayList
$latText = @{}; $markText = @{}; $rows = @{}

# ---------- Sunucu satırları ----------
function New-Text($Text, $Size, $Color) {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text; $t.FontSize = $Size; $t.TextTrimming = 'CharacterEllipsis'
    if ($Color) { $t.Foreground = $Color }
    $t
}
function Add-ServerRow($Panel, $Server, [bool]$Detailed) {
    $b = New-Object Windows.Controls.Button
    $b.Style = $win.FindResource('Row'); $b.Tag = $Server.Id
    $d = New-Object Windows.Controls.DockPanel

    $lat = New-Text '...' 13 $Muted
    $lat.VerticalAlignment = 'Center'; $lat.Margin = '8,0,0,0'
    [Windows.Controls.DockPanel]::SetDock($lat, 'Right'); [void]$d.Children.Add($lat)
    $latText[$Server.Id] += @($lat)

    $badge = New-Object Windows.Controls.Border
    $badge.Width = 22; $badge.Height = 22; $badge.CornerRadius = '6'; $badge.Margin = '0,0,10,0'
    $badge.Background = Brush $Server.Color; $badge.VerticalAlignment = 'Center'
    $l = New-Text $Server.Name.Substring(0, 1) 12 ([Windows.Media.Brushes]::White)
    $l.FontWeight = 'Bold'; $l.HorizontalAlignment = 'Center'; $l.VerticalAlignment = 'Center'
    $badge.Child = $l; [void]$d.Children.Add($badge)

    $s = New-Object Windows.Controls.StackPanel
    $s.VerticalAlignment = 'Center'
    [void]$s.Children.Add((New-Text $Server.Name 13 $null))
    if ($Detailed) { [void]$s.Children.Add((New-Text "$($Server.V4 -join ', ')  •  $($Server.Note)" 12 $Muted)) }
    $m = New-Text '' 11 $Good
    [void]$s.Children.Add($m); $markText[$Server.Id] += @($m)
    [void]$d.Children.Add($s)

    $b.Content = $d
    $b.Add_Click({ Select-Server $this.Tag })
    [void]$Panel.Children.Add($b)
    if ($Detailed) { $rows[$Server.Id] = $b }
}
foreach ($s in $Servers) {
    Add-ServerRow $ui.HomeServers $s $false
    Add-ServerRow $ui.AllServers $s $true
}

# ---------- Durum ----------
function Update-State {
    try {
        $script:adapter = Get-ActiveAdapter
        $script:active = Get-ActiveServer $adapter
    } catch { $script:adapter = $null; $script:active = $null }

    if ($active) {
        $script:selected = $active
        $script:useDoh = Test-DohOn $active
        $t = $active.V4[0]
    } elseif ($adapter) {
        $t = (Get-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex -AddressFamily IPv4).ServerAddresses | Select-Object -First 1
    } else { $t = $null }
    if ($t -ne $target) {
        $script:target = $t
        $samples.Clear(); $ui.ValResolve.Text = '—'
        Update-Stats
    }
    Update-View
}

function Update-View {
    $on = [bool]$active
    $enc = $on -and $useDoh
    $ui.AdapterName.Text = $(if ($adapter) { $adapter.Name } else { 'Bağlantı yok' })
    $ui.BtnPower.IsEnabled = $ui.BtnConnect.IsEnabled = [bool]$adapter
    $ui.BtnPower.Foreground = $ui.BigState.Foreground = $(if ($on) { $Accent } else { $Muted })
    $ui.BigState.Text = $(if ($on) { 'BAĞLI' } elseif ($adapter) { 'KAPALI' } else { 'İNTERNET YOK' })
    $ui.BigNote.Text = $(if ($enc) { 'DNS sorguların şifreleniyor' } elseif ($on) { 'DNS değiştirildi, sorgular şifresiz' } else { 'Kendi DNS ayarın kullanılıyor' })
    $ui.SideState.Text = $(if ($on) { '●  Bağlı' } else { '●  Kapalı' })
    $ui.SideState.Foreground = $(if ($on) { $Good } else { $Muted })
    $ui.SidePill.Background = Brush $(if ($on) { '#1A3A33' } else { '#232E3C' })
    $ui.SidePill.BorderBrush = Brush $(if ($on) { '#2E7D5B' } else { '#3B4959' })
    $ui.PillStateBox.BorderBrush = Brush $(if ($enc) { '#2E7D5B' } else { '#3B4959' })
    $ui.PillState.Text = $(if ($enc) { 'ŞİFRELİ DNS' } elseif ($on) { 'ŞİFRESİZ DNS' } else { 'DNS KAPALI' })
    $ui.PillState.Foreground = $(if ($enc) { $Good } elseif ($on) { $Warn } else { $Muted })
    $ui.PillProto.Text = "Protokol: $(if ($enc) { 'DoH' } else { 'UDP' })"
    $ui.ValDns.Text = $(if ($target) { $target } else { '—' })
    $ui.ValEnc.Text = $(if ($enc) { 'HTTPS (DoH)' } else { 'Yok' })
    $ui.CardServer.Text = $selected.Name
    $ui.CardAddr.Text = $selected.V4 -join ', '
    $ui.BtnConnect.Content = $(if ($on) { 'Kes' } else { 'Bağlan' })

    $ui.TgAds.IsChecked = $selected.Ads
    $ui.TgMal.IsChecked = $selected.Malware
    $ui.TgDoh.IsChecked = $useDoh
    $ui.TgDoh.IsEnabled = $DohSupported
    foreach ($p in @(@('StAds', ($on -and $selected.Ads)), @('StMal', ($on -and $selected.Malware)), @('StDoh', $enc))) {
        $ui[$p[0]].Text = $(if ($p[1]) { 'Aktif' } else { 'Kapalı' })
        $ui[$p[0]].Foreground = $(if ($p[1]) { $Accent } else { $Muted })
    }
    $what = @($(if ($selected.Ads) { 'reklam engelleme' }), $(if ($selected.Malware) { 'zararlı site koruması' }), $(if ($enc) { 'şifreli DNS' })) | Where-Object { $_ }
    $ui.SecNow.Text = $(if (-not $on) { 'Şu an hiçbir koruma çalışmıyor, DNS kapalı.' } elseif ($what) { "Şu an aktif: $($what -join ', ')." } else { 'Bağlısın, ama seçili sunucu filtresiz ve DNS şifresiz.' })

    foreach ($s in $Servers) {
        foreach ($m in $markText[$s.Id]) {
            $m.Text = $(if ($s.Id -ne $selected.Id) { '' } elseif ($on) { '✓ Kullanılıyor' } else { '✓ Seçili' })
            $m.Visibility = $(if ($m.Text) { 'Visible' } else { 'Collapsed' })
        }
    }
}

# ---------- İşlemler ----------
function Invoke-Busy($Text, [scriptblock]$Action) {
    $ui.BigState.Text = $Text; $ui.BigNote.Text = 'Birkaç saniye sürebilir'
    $win.Cursor = [Windows.Input.Cursors]::Wait
    $win.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::Loaded)
    try { & $Action }
    catch { [void][Windows.MessageBox]::Show($win, "İşlem tamamlanamadı:`n$($_.Exception.Message)", $AppName) }
    finally { $win.Cursor = $null }
    Update-State
}
function Connect-Selected {
    Invoke-Busy 'BAĞLANIYOR' {
        if (-not $adapter) { throw 'Aktif internet bağlantısı bulunamadı.' }
        Connect-Dns $adapter $selected $useDoh
        Set-Pref 'Selected' $selected.Id
        Set-Pref 'UseDoh' ([int]$useDoh)
    }
}
function Switch-Power {
    if ($active) { Invoke-Busy 'KESİLİYOR' { Disconnect-Dns $adapter } } else { Connect-Selected }
}
function Select-Server($Id) {
    $script:selected = Get-Server $Id
    if ($active) { if ($active.Id -ne $Id) { Connect-Selected } }
    else { Set-Pref 'Selected' $Id; Update-View }
}
function Show-Page($Name) {
    foreach ($p in 'Home', 'Servers', 'Analytics', 'Security', 'Settings') {
        $ui["Page$p"].Visibility = $(if ($p -eq $Name) { 'Visible' } else { 'Collapsed' })
    }
    $ui["Nav$Name"].IsChecked = $true
    $win.UpdateLayout()
    Show-Chart $ui.Chart; Show-Chart $ui.Chart2
}

# ---------- Ölçümler ----------
function Start-ServerTest {
    foreach ($s in $Servers) {
        foreach ($t in $latText[$s.Id]) { $t.Text = '...'; $t.Foreground = $Muted }
        [void]$pending.Add(@{ Kind = 'server'; Key = $s.Id; Task = [Probe]::Best($s.V4[0]) })
    }
}
function Start-Sample {
    if (-not $target -or @($pending | Where-Object { $_.Kind -eq 'ping' }).Count) { return }
    [void]$pending.Add(@{ Kind = 'ping'; Key = $target; Task = [Probe]::Ping($target) })
    [void]$pending.Add(@{ Kind = 'dns'; Key = $target; Task = [Probe]::Dns($target) })
}
function Receive-Results {
    foreach ($p in @($pending | Where-Object { $_.Task.IsCompleted })) {
        $pending.Remove($p)
        $v = $p.Task.Result
        if ($p.Kind -eq 'server') {
            foreach ($t in $latText[$p.Key]) {
                $t.Text = $(if ($v -lt 0) { 'yanıt yok' } else { '{0:0} ms' -f $v })
                $t.Foreground = $(if ($v -lt 0) { $Bad } elseif ($v -lt 60) { $Good } else { $Warn })
            }
        } elseif ($p.Key -eq $target) {
            if ($p.Kind -eq 'dns') { $ui.ValResolve.Text = $(if ($v -lt 0) { 'yok' } else { '{0:0} ms' -f $v }) }
            else {
                [void]$samples.Add($v)
                if ($samples.Count -gt 60) { $samples.RemoveAt(0) }
                Update-Stats
            }
        }
    }
}
function Update-Stats {
    $ok = @($samples | Where-Object { $_ -ge 0 })
    $lost = $samples.Count - $ok.Count
    foreach ($n in 'ValPing', 'ValLoss', 'ValJitter', 'AnMin', 'AnAvg', 'AnMax', 'AnCount') { $ui[$n].Text = '—' }
    $ui.PillPing.Text = '— ms'
    $note = 'Ölçülüyor...'
    if ($samples.Count) {
        $ui.ValLoss.Text = '%{0:0.#}' -f (100 * $lost / $samples.Count)
        $ui.AnCount.Text = "$($samples.Count) / $lost"
        $last = $samples[$samples.Count - 1]
        $ui.ValPing.Text = $ui.PillPing.Text = $(if ($last -lt 0) { 'yanıt yok' } else { '{0:0} ms' -f $last })
        $note = "$target pinge yanıt vermiyor"
    }
    if ($ok.Count) {
        $m = $ok | Measure-Object -Average -Minimum -Maximum
        $ui.AnMin.Text = '{0:0} ms' -f $m.Minimum; $ui.AnAvg.Text = '{0:0} ms' -f $m.Average; $ui.AnMax.Text = '{0:0} ms' -f $m.Maximum
        $note = 'Canlı  •  ortalama {0:0} ms  •  {1}' -f $m.Average, $target
        if ($ok.Count -gt 1) {
            $sum = 0; for ($i = 1; $i -lt $ok.Count; $i++) { $sum += [Math]::Abs($ok[$i] - $ok[$i - 1]) }
            $ui.ValJitter.Text = '{0:0.0} ms' -f ($sum / ($ok.Count - 1))
        }
    }
    $ui.ChartNote.Text = $ui.ChartNote2.Text = $note
    Show-Chart $ui.Chart; Show-Chart $ui.Chart2
}

function Show-Chart($Canvas) {
    $w = $Canvas.ActualWidth; $h = $Canvas.ActualHeight
    if (-not $Canvas.IsVisible -or $w -lt 80 -or $h -lt 60) { return }
    $Canvas.Children.Clear()
    $left = 30; $right = $w - 8; $top = 8; $bottom = $h - 22
    $peak = ($samples | Measure-Object -Maximum).Maximum
    $step = 5; foreach ($c in 5, 10, 25, 50, 100, 250, 500) { $step = $c; if ($c * 4 -ge $peak * 1.1) { break } }
    $max = $step * 4
    for ($i = 0; $i -le 4; $i++) {
        $y = $bottom - ($bottom - $top) * $i / 4
        $ln = New-Object Windows.Shapes.Line
        $ln.X1 = $left; $ln.X2 = $right; $ln.Y1 = $ln.Y2 = $y; $ln.Stroke = Brush '#2B3747'; $ln.StrokeThickness = 1
        [void]$Canvas.Children.Add($ln)
        $t = New-Text "$($step * $i)" 11 $Muted
        [Windows.Controls.Canvas]::SetTop($t, $y - 8); [void]$Canvas.Children.Add($t)
    }
    foreach ($x in @(@($left, '2 dk önce'), @((($left + $right) / 2 - 20), '1 dk önce'), @(($right - 32), 'şimdi'))) {
        $t = New-Text $x[1] 11 $Muted
        [Windows.Controls.Canvas]::SetLeft($t, $x[0]); [Windows.Controls.Canvas]::SetTop($t, $h - 17)
        [void]$Canvas.Children.Add($t)
    }
    $pts = @()
    $gap = ($right - $left - 4) / 59
    for ($i = 0; $i -lt $samples.Count; $i++) {
        if ($samples[$i] -lt 0) { continue }
        $v = [Math]::Min($samples[$i], $max)
        $pts += , @(($right - 4 - ($samples.Count - 1 - $i) * $gap), ($bottom - ($bottom - $top) * $v / $max))
    }
    if (-not $pts.Count) { return }
    if ($pts.Count -gt 1) {
        $inv = [Globalization.CultureInfo]::InvariantCulture
        $path = [string]::Format($inv, 'M {0},{1}', $pts[0][0], $pts[0][1])
        for ($i = 1; $i -lt $pts.Count; $i++) {
            $mid = ($pts[$i - 1][0] + $pts[$i][0]) / 2
            $path += [string]::Format($inv, ' C {0},{1} {0},{2} {3},{2}', $mid, $pts[$i - 1][1], $pts[$i][1], $pts[$i][0])
        }
        $area = New-Object Windows.Shapes.Path
        $area.Data = [Windows.Media.Geometry]::Parse($path + [string]::Format($inv, ' L {0},{1} L {2},{1} Z', $pts[-1][0], $bottom, $pts[0][0]))
        $area.Fill = New-Object Windows.Media.LinearGradientBrush ([Windows.Media.Color]::FromArgb(110, 45, 224, 196)), ([Windows.Media.Color]::FromArgb(5, 45, 224, 196)), 90
        [void]$Canvas.Children.Add($area)
        $line = New-Object Windows.Shapes.Path
        $line.Data = [Windows.Media.Geometry]::Parse($path); $line.Stroke = $Accent; $line.StrokeThickness = 2
        [void]$Canvas.Children.Add($line)
    }
    $dot = New-Object Windows.Shapes.Ellipse
    $dot.Width = $dot.Height = 8; $dot.Fill = $Accent
    [Windows.Controls.Canvas]::SetLeft($dot, $pts[-1][0] - 4); [Windows.Controls.Canvas]::SetTop($dot, $pts[-1][1] - 4)
    [void]$Canvas.Children.Add($dot)
}

# ---------- Olaylar ----------
$ui.TitleBar.Add_MouseLeftButtonDown({ if ($_.ButtonState -eq 'Pressed') { $win.DragMove() } })
$ui.BtnClose.Add_Click({ $win.Close() })
$ui.BtnMin.Add_Click({ $win.WindowState = 'Minimized' })
$ui.BtnMax.Add_Click({
    $win.MaxHeight = [Windows.SystemParameters]::WorkArea.Height
    $win.WindowState = $(if ($win.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' })
})
foreach ($p in 'Home', 'Servers', 'Analytics', 'Security', 'Settings') {
    $ui["Nav$p"].Add_Click({ Show-Page ($this.Name -replace '^Nav') })
}
$ui.BtnPower.Add_Click({ Switch-Power })
$ui.BtnConnect.Add_Click({ Switch-Power })
$ui.BtnAll.Add_Click({ Show-Page 'Servers' })
$ui.BtnRetest.Add_Click({ Start-ServerTest })
$ui.TgAds.Add_Click({ Select-Server $(if ($ui.TgAds.IsChecked) { 'adguard' } else { 'cf-security' }) })
$ui.TgMal.Add_Click({ Select-Server $(if ($ui.TgMal.IsChecked) { 'cf-security' } else { 'cloudflare' }) })
$ui.TgDoh.Add_Click({
    $script:useDoh = [bool]$ui.TgDoh.IsChecked
    if ($active) { Connect-Selected } else { Set-Pref 'UseDoh' ([int]$useDoh); Update-View }
})
$ui.TgAuto.IsChecked = [bool](Get-Pref 'AutoConnect' 0)
$ui.TgAuto.Add_Click({ Set-Pref 'AutoConnect' ([int][bool]$ui.TgAuto.IsChecked) })
$ui.TgTop.Add_Click({ $win.Topmost = [bool]$ui.TgTop.IsChecked })
$ui.BtnReset.Add_Click({
    if (-not $adapter) { return }
    $a = [Windows.MessageBox]::Show($win, "DNS otomatiğe dönecek ve kayıtlı eski DNS ayarın silinecek. Devam edilsin mi?", $AppName, 'YesNo')
    if ($a -eq 'Yes') { Invoke-Busy 'SIFIRLANIYOR' { Reset-Dns $adapter } }
})
$ui.Search.Add_TextChanged({
    $q = $ui.Search.Text.Trim()
    $ui.SearchHint.Visibility = $(if ($ui.Search.Text) { 'Collapsed' } else { 'Visible' })
    $hits = 0
    foreach ($s in $Servers) {
        $hit = "$($s.Name) $($s.V4) $($s.Note)".IndexOf($q, [StringComparison]::CurrentCultureIgnoreCase) -ge 0
        if ($hit) { $hits++ }
        $rows[$s.Id].Visibility = $(if ($hit) { 'Visible' } else { 'Collapsed' })
    }
    $ui.NoResult.Visibility = $(if ($hits) { 'Collapsed' } else { 'Visible' })
    if ($q) { Show-Page 'Servers' }
})
$win.Add_SizeChanged({ Show-Chart $ui.Chart; Show-Chart $ui.Chart2 })

if ($Screenshot) { $win.IsHitTestVisible = $false; $win.ShowActivated = $false }
$tick = 0
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(250)
$timer.Add_Tick({
    Receive-Results
    if ($tick % 8 -eq 0) { Start-Sample }                        # 2 sn'de bir ölçüm
    if ($tick % 60 -eq 59) { Update-State }                      # 15 sn'de bir ağ değişti mi bak
    $script:tick++
    if ($Screenshot -and $tick -eq 48) {
        $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$win.ActualWidth), ([int]$win.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($win)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [IO.File]::Create($Screenshot); $enc.Save($fs); $fs.Close()
        $win.Close()
    }
})
$win.Add_ContentRendered({
    Show-Page $Page
    Update-State
    Start-ServerTest
    $timer.Start()
    if (-not $Screenshot -and $ui.TgAuto.IsChecked -and $adapter -and -not $active) { Connect-Selected }
})
$win.Add_Closed({ $timer.Stop() })
[void]$win.ShowDialog()
