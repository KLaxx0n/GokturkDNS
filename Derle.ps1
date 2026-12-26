# GöktürkDNS.exe'yi derler. Windows'un kendi C# derleyicisi yeterli, kurulum gerekmez.
param([string]$Out = "$PSScriptRoot\GöktürkDNS.exe", [switch]$Test)   # -Test: yönetici istemeyen deneme sürümü
$ErrorActionPreference = 'Stop'
$csc = "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$manifest = "$PSScriptRoot\Uygulama.manifest"
if ($Test) {
    $manifest = "$Out.manifest"
    (Get-Content "$PSScriptRoot\Uygulama.manifest" -Raw) -replace 'requireAdministrator', 'asInvoker' | Set-Content $manifest -Encoding UTF8
}
$res = 'Arayuz.xaml', 'DnsCore.ps1', 'DnsTusu.ps1' | ForEach-Object { "/resource:$PSScriptRoot\$_,$_" }
& $csc /nologo /codepage:65001 /utf8output /optimize+ /target:winexe "/out:$Out" "/win32icon:$PSScriptRoot\GokturkDNS.ico" "/win32manifest:$manifest" `
    "/reference:$([psobject].Assembly.Location)" /reference:System.Windows.Forms.dll /reference:System.Net.Http.dll $res "$PSScriptRoot\Motor.cs" "$PSScriptRoot\Uygulama.cs"
if ($LASTEXITCODE) { throw 'Derleme başarısız.' }
"Hazır: $Out"
