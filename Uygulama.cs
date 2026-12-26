using System;
using System.Diagnostics;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("GöktürkDNS")]
[assembly: AssemblyProduct("GöktürkDNS")]
[assembly: AssemblyVersion("2.0.0.0")]
[assembly: System.Runtime.Versioning.TargetFramework(".NETFramework,Version=v4.8", FrameworkDisplayName = ".NET Framework 4.8")]

// Windows vekil ayarı. Yalnızca başka bir vekil yokken açılır, kapanınca eski haline döner.
public static class SystemProxy {
    const string Inet = @"Software\Microsoft\Windows\CurrentVersion\Internet Settings";
    const string Own = @"Software\GokturkDNS";
    const string Once = @"Software\Microsoft\Windows\CurrentVersion\RunOnce";
    [DllImport("wininet.dll")] static extern bool InternetSetOption(IntPtr h, int option, IntPtr buffer, int length);

    public static void Enable(int port) {
        Restore();
        using (var inet = Registry.CurrentUser.CreateSubKey(Inet))
        using (var own = Registry.CurrentUser.CreateSubKey(Own)) {
            if (Convert.ToInt32(inet.GetValue("ProxyEnable", 0)) != 0 || !string.IsNullOrEmpty(inet.GetValue("AutoConfigURL") as string))
                throw new InvalidOperationException("Windows'ta başka bir vekil (proxy) ayarı açık. Önce onu kapat.");
            // "https=..." biçimi olmaz: Discord güncelleyicisi onu ayrıştıramıyor
            var mine = "127.0.0.1:" + port;
            own.SetValue("OldServer", inet.GetValue("ProxyServer") as string ?? "");
            own.SetValue("Mine", mine);
            // Elektrik kesilirse bir sonraki oturumda internet vekilsiz açılsın
            using (var once = Registry.CurrentUser.CreateSubKey(Once))
                once.SetValue("GokturkDNS", "reg.exe add \"HKCU\\" + Inet + "\" /v ProxyEnable /t REG_DWORD /d 0 /f");
            inet.SetValue("ProxyServer", mine);
            inet.SetValue("ProxyEnable", 1, RegistryValueKind.DWord);
        }
        Notify();
    }
    public static void Restore() {
        using (var own = Registry.CurrentUser.OpenSubKey(Own, true)) {
            var mine = own == null ? null : own.GetValue("Mine") as string;
            if (mine == null) return;
            using (var inet = Registry.CurrentUser.CreateSubKey(Inet)) {
                if (inet.GetValue("ProxyServer") as string == mine) { // başkası değiştirdiyse dokunma
                    inet.SetValue("ProxyEnable", 0, RegistryValueKind.DWord);
                    var old = own.GetValue("OldServer") as string;
                    if (string.IsNullOrEmpty(old)) inet.DeleteValue("ProxyServer", false); else inet.SetValue("ProxyServer", old);
                }
            }
            own.DeleteValue("Mine", false); own.DeleteValue("OldServer", false);
        }
        using (var once = Registry.CurrentUser.CreateSubKey(Once)) once.DeleteValue("GokturkDNS", false);
        Notify();
    }
    static void Notify() {
        InternetSetOption(IntPtr.Zero, 39, IntPtr.Zero, 0);
        InternetSetOption(IntPtr.Zero, 37, IntPtr.Zero, 0);
    }
}

// Roblox adreslerini yerel motora yönlendiren Windows DNS kuralı (NRPT). Yönetici izni ister.
public static class Redirect {
    const string Key = @"SOFTWARE\DnsTusu";
    const string Clear = "Get-DnsClientNrptRule | Where-Object Comment -eq 'GokturkDNS' | Remove-DnsClientNrptRule -Force; Clear-DnsClientCache";
    public static void Enable() {
        Restore();
        using (var k = Registry.LocalMachine.CreateSubKey(Key)) k.SetValue("Nrpt", 1);
        var names = "'" + string.Join("','", Engine.Redirected) + "','." + string.Join("','.", Engine.Redirected) + "'";
        Shell("Add-DnsClientNrptRule -Namespace " + names + " -NameServers '" + Engine.Here + "' -Comment 'GokturkDNS'; Clear-DnsClientCache");
    }
    public static void Restore() {
        using (var k = Registry.LocalMachine.OpenSubKey(Key)) if (k == null || k.GetValue("Nrpt") == null) return;
        Shell(Clear);
        using (var k = Registry.LocalMachine.OpenSubKey(Key, true)) k.DeleteValue("Nrpt", false);
    }
    static void Shell(string script) {
        var iss = InitialSessionState.CreateDefault();
        iss.ExecutionPolicy = Microsoft.PowerShell.ExecutionPolicy.Bypass;
        using (var rs = RunspaceFactory.CreateRunspace(iss)) {
            rs.Open();
            using (var ps = PowerShell.Create()) { ps.Runspace = rs; ps.AddScript("$ErrorActionPreference='Stop';" + script).Invoke(); }
        }
    }
}

static class Program {
    static void RestoreAll() { try { SystemProxy.Restore(); } finally { Redirect.Restore(); } }

    [STAThread]
    static void Main(string[] args) {
        // Bekçi: ana uygulama çökerse vekil ayarını geri alır
        if (args.Length == 2 && args[0] == "--bekci") {
            try { Process.GetProcessById(int.Parse(args[1])).WaitForExit(); } catch (ArgumentException) { }
            RestoreAll();
            return;
        }
        // Test: --ekran dosya.png [Sayfa] pencereyi kaydedip çıkar, hiçbir ayarı değiştirmez
        string shot = args.Length >= 2 && args[0] == "--ekran" ? Path.GetFullPath(args[1]) : null;
        if (shot != null) { Run(shot, args.Length > 2 ? args[2] : "Home", null); return; }

        bool first;
        using (var signal = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\GokturkDNS.Goster", out first)) {
            if (!first) { signal.Set(); return; }
            RestoreAll();
            Process.Start(new ProcessStartInfo(Application.ExecutablePath, "--bekci " + Process.GetCurrentProcess().Id) { UseShellExecute = false });
            try { Run(null, "Home", signal); }
            finally { RestoreAll(); }
        }
    }

    static void Run(string shot, string page, EventWaitHandle signal) {
        try {
            var iss = InitialSessionState.CreateDefault();
            iss.ExecutionPolicy = Microsoft.PowerShell.ExecutionPolicy.Bypass; // yalnızca bu işlem için
            using (var rs = RunspaceFactory.CreateRunspace(iss)) {
                rs.ApartmentState = ApartmentState.STA;
                rs.ThreadOptions = PSThreadOptions.UseCurrentThread;
                rs.Open();
                rs.SessionStateProxy.SetVariable("AppXaml", Read("Arayuz.xaml"));
                rs.SessionStateProxy.SetVariable("ShowSignal", signal);
                using (var ps = PowerShell.Create()) {
                    ps.Runspace = rs;
                    ps.AddScript(Read("DnsCore.ps1"), false).Invoke();
                    ps.Commands.Clear();
                    ps.AddScript(Read("DnsTusu.ps1"), false).AddParameter("Screenshot", shot).AddParameter("Page", page).Invoke();
                }
            }
        } catch (Exception e) {
            var r = e as RuntimeException;
            var text = e.Message + (r != null && r.ErrorRecord != null ? "\n" + r.ErrorRecord.InvocationInfo.PositionMessage + "\n" + r.ErrorRecord.ScriptStackTrace : "");
            if (shot != null) { File.WriteAllText(shot + ".hata.txt", text); Environment.Exit(1); }
            MessageBox.Show(text, "GöktürkDNS", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }
    static string Read(string name) {
        using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
        using (var r = new StreamReader(s, Encoding.UTF8)) return r.ReadToEnd();
    }
}
