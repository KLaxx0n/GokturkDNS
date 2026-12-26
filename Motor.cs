using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

// Engel aşma motoru: yalnızca bu bilgisayardan erişilen HTTP/HTTPS vekili.
// Listedeki sitelerde ilk TLS paketini (ClientHello) site adının ortasından böler; içeriği çözmez, değiştirmez.
public sealed class Engine {
    static readonly string[] Domains = {
        "discord.com", "discord.gg", "discordapp.com", "discordapp.net", "discord.media", "discord.dev", "discord.new",
        "discord.gift", "discordstatus.com", "discordcdn.com", "dis.gd",
        "roblox.com", "rbxcdn.com", "rbx.com", "robloxlabs.com", "rbxtrk.com", "rbxinfra.com"
    };
    // Roblox programı Windows vekil ayarına uymuyor. Adresleri NRPT kuralıyla buraya yönlendirilir:
    // yerel DNS "Roblox = Here" der, Here:443 bağlantıyı bölüp gerçek sunucuya iletir.
    public static readonly string[] Redirected = { "roblox.com", "rbxcdn.com", "rbx.com", "robloxlabs.com", "rbxtrk.com", "rbxinfra.com" };
    public const string Here = "127.48.65.1";
    public int Port { get; private set; }
    TcpListener listener, tls, web;
    UdpClient dns;

    static bool IsTarget(string host) {
        host = host.TrimEnd('.');
        foreach (var d in Domains)
            if (host.Equals(d, StringComparison.OrdinalIgnoreCase) || host.EndsWith("." + d, StringComparison.OrdinalIgnoreCase)) return true;
        return false;
    }

    public void Start(int port) {
        var l = new TcpListener(IPAddress.Loopback, port);
        try { l.Start(200); }
        catch (SocketException) { l = new TcpListener(IPAddress.Loopback, 0); l.Start(200); } // port doluysa boş bir tane al
        Port = ((IPEndPoint)l.LocalEndpoint).Port;
        listener = l;
        Task.Run(() => AcceptLoop(l, Handle));
    }
    public void StartRedirect() {
        var ip = IPAddress.Parse(Here);
        tls = new TcpListener(ip, 443); tls.Start(200);
        web = new TcpListener(ip, 80); web.Start(50);
        dns = new UdpClient(new IPEndPoint(ip, 53));
        var t = tls; var w = web; var d = dns;
        Task.Run(() => AcceptLoop(t, HandleTls));
        Task.Run(() => AcceptLoop(w, HandleWeb));
        Task.Run(() => DnsLoop(d));
    }
    public void Stop() {
        var all = new[] { listener, tls, web }; var d = dns;
        listener = tls = web = null; dns = null;
        foreach (var l in all) if (l != null) l.Stop();
        if (d != null) d.Close();
    }

    bool Alive(TcpListener l) { return l == listener || l == tls || l == web; }
    async Task AcceptLoop(TcpListener l, Func<TcpClient, Task> handler) {
        while (Alive(l)) {
            TcpClient c = null;
            try { c = await l.AcceptTcpClientAsync().ConfigureAwait(false); }
            catch { if (!Alive(l)) return; }
            if (c == null) { await Task.Delay(50).ConfigureAwait(false); continue; }
            var ignore = Task.Run(() => handler(c));
        }
    }

    // Yalnızca NRPT ile yönlendirilen adlar sorulur: A = Here, diğer türler boş (IPv6 ile kaçmasın)
    async Task DnsLoop(UdpClient u) {
        while (dns == u) {
            try {
                var q = await u.ReceiveAsync().ConfigureAwait(false);
                var b = q.Buffer; int p = 12;
                while (p < b.Length && b[p] != 0) p += b[p] + 1;
                p += 5;
                if (p > b.Length) continue;
                bool a = b[p - 4] == 0 && b[p - 3] == 1;
                var r = new byte[a ? p + 16 : p];
                Buffer.BlockCopy(b, 0, r, 0, p);
                r[2] = 0x81; r[3] = 0x80; r[4] = 0; r[5] = 1; r[6] = 0; r[7] = (byte)(a ? 1 : 0);
                r[8] = r[9] = r[10] = r[11] = 0;
                if (a) {
                    new byte[] { 0xC0, 12, 0, 1, 0, 1, 0, 0, 0, 30, 0, 4 }.CopyTo(r, p);
                    IPAddress.Parse(Here).GetAddressBytes().CopyTo(r, p + 12);
                }
                await u.SendAsync(r, r.Length, q.RemoteEndPoint).ConfigureAwait(false);
            } catch { if (dns != u) return; }
        }
    }
    static async Task HandleTls(TcpClient client) {
        TcpClient server = null;
        try {
            client.NoDelay = true;
            var cs = client.GetStream();
            var hello = await ReadHello(cs).ConfigureAwait(false);
            int s, l;
            if (!FindSni(hello, out s, out l)) return;
            var host = Encoding.ASCII.GetString(hello, s, l);
            if (!IsTarget(host) || (server = await Connect(host, 443).ConfigureAwait(false)) == null) return;
            server.NoDelay = true;
            await SendHello(server.GetStream(), hello).ConfigureAwait(false);
            await Relay(client, server).ConfigureAwait(false);
        } catch { }
        finally { client.Close(); if (server != null) server.Close(); }
    }
    static async Task HandleWeb(TcpClient client) {
        try {
            var cs = client.GetStream();
            await RedirectToHttps(cs, await ReadHead(cs).ConfigureAwait(false)).ConfigureAwait(false);
        } catch { }
        finally { client.Close(); }
    }
    // Şifresiz http de engelleniyor ve bölmek işe yaramaz: https adresine gönder
    static Task RedirectToHttps(Stream s, string head) {
        var host = Regex.Match(head ?? "", @"^Host:\s*([\w.-]+)", RegexOptions.IgnoreCase | RegexOptions.Multiline).Groups[1].Value;
        var path = Regex.Match(head ?? "", @"^\S+ (?:http://[^/\s]+)?(/\S*)?").Groups[1].Value;
        return Reply(s, IsTarget(host) ? "307 Temporary Redirect\r\nLocation: https://" + host + path + "\r\nContent-Length: 0\r\nConnection: close" : "400 Bad Request");
    }
    static Task Relay(TcpClient a, TcpClient b) {
        return Task.WhenAll(Pump(a.GetStream(), b.GetStream(), b), Pump(b.GetStream(), a.GetStream(), a));
    }
    static async Task SendHello(Stream to, byte[] hello) {
        foreach (var piece in Split(hello)) {
            await to.WriteAsync(piece, 0, piece.Length).ConfigureAwait(false);
            await Task.Delay(15).ConfigureAwait(false);
        }
    }

    // Gerçek adres: Windows'a sorulmaz (kural yüzünden Here döner), şifreli DNS ile doğrudan sorulur
    static readonly Dictionary<string, KeyValuePair<DateTime, IPAddress[]>> cache = new Dictionary<string, KeyValuePair<DateTime, IPAddress[]>>(StringComparer.OrdinalIgnoreCase);
    static async Task<IPAddress[]> Resolve(string host) {
        IPAddress ip;
        if (IPAddress.TryParse(host, out ip)) return new[] { ip };
        if (!IsTarget(host)) return await Dns.GetHostAddressesAsync(host).ConfigureAwait(false);
        KeyValuePair<DateTime, IPAddress[]> hit;
        lock (cache) if (cache.TryGetValue(host, out hit) && hit.Key > DateTime.UtcNow) return hit.Value;
        foreach (var url in new[] { "https://1.1.1.1/dns-query?type=A&name=", "https://8.8.8.8/resolve?type=A&name=" }) {
            var list = await Doh(url + Uri.EscapeDataString(host)).ConfigureAwait(false);
            if (list.Length == 0) continue;
            lock (cache) cache[host] = new KeyValuePair<DateTime, IPAddress[]>(DateTime.UtcNow.AddMinutes(1), list);
            return list;
        }
        return Array.FindAll(await Dns.GetHostAddressesAsync(host).ConfigureAwait(false), a => !IPAddress.IsLoopback(a));
    }
    static readonly System.Net.Http.HttpClient http = NewHttp();
    static System.Net.Http.HttpClient NewHttp() {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        ServicePointManager.DefaultConnectionLimit = 32;
        var c = new System.Net.Http.HttpClient(new System.Net.Http.HttpClientHandler { UseProxy = false }) { Timeout = TimeSpan.FromSeconds(4) };
        c.DefaultRequestHeaders.Add("Accept", "application/dns-json");
        return c;
    }
    static async Task<IPAddress[]> Doh(string url) {
        var o = new List<IPAddress>();
        try {
            var json = await http.GetStringAsync(url).ConfigureAwait(false);
            foreach (Match m in Regex.Matches(json, "\"data\":\\s*\"(\\d+\\.\\d+\\.\\d+\\.\\d+)\"")) o.Add(IPAddress.Parse(m.Groups[1].Value));
        } catch { }
        return o.ToArray();
    }

    static async Task Handle(TcpClient client) {
        TcpClient server = null;
        try {
            client.NoDelay = true;
            var cs = client.GetStream();
            var head = await ReadHead(cs).ConfigureAwait(false);
            if (head == null) return;
            var parts = head.Split('\n')[0].Trim().Split(' ');
            string host; int port; byte[] plain = null; Uri uri;
            if (parts.Length == 3 && parts[0] != "CONNECT" && Uri.TryCreate(parts[1], UriKind.Absolute, out uri) && uri.Scheme == "http") {
                host = uri.DnsSafeHost; port = uri.Port; plain = PlainHead(head, parts, uri);
            } else if (parts.Length < 2 || parts[0] != "CONNECT" || !ParseHost(parts[1], out host, out port)) {
                await Reply(cs, "400 Bad Request").ConfigureAwait(false); return;
            }
            if (plain != null && IsTarget(host)) { await RedirectToHttps(cs, head).ConfigureAwait(false); return; }
            server = await Connect(host, port).ConfigureAwait(false);
            if (server == null) { await Reply(cs, "502 Bad Gateway").ConfigureAwait(false); return; }
            server.NoDelay = true;
            var ss = server.GetStream();
            if (plain != null) await ss.WriteAsync(plain, 0, plain.Length).ConfigureAwait(false);
            else await Reply(cs, "200 Connection established").ConfigureAwait(false);

            if (plain == null && IsTarget(host)) {
                var hello = await ReadHello(cs).ConfigureAwait(false);
                if (hello.Length == 0) return;
                await SendHello(ss, hello).ConfigureAwait(false);
            }
            await Relay(client, server).ConfigureAwait(false);
        } catch { } // tek bağlantının kopması uygulamayı etkilemez
        finally { client.Close(); if (server != null) server.Close(); }
    }

    // Siteye gerçekten güvenli bağlantı kurulabiliyor mu? port > 0 ise motor üzerinden dener. 1 = açık, -1 = kapalı
    public static Task<double> Check(string host, int port) {
        return Task.Run(() => {
            try {
                using (var c = new TcpClient(AddressFamily.InterNetwork)) {
                    if (!c.ConnectAsync(port > 0 ? "127.0.0.1" : host, port > 0 ? port : 443).Wait(6000)) return -1.0;
                    c.ReceiveTimeout = c.SendTimeout = 8000;
                    var s = c.GetStream();
                    if (port > 0) {
                        var b = Encoding.ASCII.GetBytes("CONNECT " + host + ":443 HTTP/1.1\r\n\r\n");
                        s.Write(b, 0, b.Length);
                        var head = ReadHead(s);
                        if (!head.Wait(12000) || head.Result == null || !head.Result.Contains(" 200 ")) return -1.0;
                    }
                    using (var tls = new SslStream(s)) {
                        tls.AuthenticateAsClient(host, null, SslProtocols.Tls12, false);
                        return 1.0;
                    }
                }
            } catch { return -1.0; }
        });
    }

    // Düz http isteği: adresi kısalt, bağlantı başına tek istek olsun (sonraki istek başka siteye gidebilir)
    static byte[] PlainHead(string head, string[] parts, Uri uri) {
        var sb = new StringBuilder(parts[0] + " " + uri.PathAndQuery + " " + parts[2] + "\r\n");
        var lines = head.Split(new[] { "\r\n" }, StringSplitOptions.RemoveEmptyEntries);
        for (int i = 1; i < lines.Length; i++)
            if (!lines[i].StartsWith("Connection:", StringComparison.OrdinalIgnoreCase) && !lines[i].StartsWith("Proxy-", StringComparison.OrdinalIgnoreCase))
                sb.Append(lines[i]).Append("\r\n");
        return Encoding.GetEncoding(28591).GetBytes(sb.Append("Connection: close\r\n\r\n").ToString());
    }
    static bool ParseHost(string s, out string host, out int port) {
        host = null; port = 0;
        int i = s.LastIndexOf(':');
        if (i < 1 || !int.TryParse(s.Substring(i + 1), out port) || port < 1 || port > 65535) return false;
        host = s.Substring(0, i).Trim('[', ']');
        return true;
    }
    static Task Reply(Stream s, string status) {
        var b = Encoding.ASCII.GetBytes("HTTP/1.1 " + status + "\r\n\r\n");
        return s.WriteAsync(b, 0, b.Length);
    }
    static async Task<string> ReadHead(Stream s) {
        // Bayt bayt oku: başlıktan sonraki TLS verisini yutma
        var sb = new StringBuilder(); var one = new byte[1];
        while (sb.Length < 16384) {
            if (await s.ReadAsync(one, 0, 1).ConfigureAwait(false) == 0) return null;
            sb.Append((char)one[0]);
            int n = sb.Length;
            if (n >= 4 && sb[n - 1] == '\n' && sb[n - 2] == '\r' && sb[n - 3] == '\n') return sb.ToString();
        }
        return null;
    }
    static async Task<TcpClient> Connect(string host, int port) {
        IPAddress[] list;
        try { list = await Resolve(host).ConfigureAwait(false); } catch { return null; }
        Array.Sort(list, (a, b) => a.AddressFamily.CompareTo(b.AddressFamily)); // önce IPv4
        for (int i = 0; i < list.Length && i < 4; i++) {
            var c = new TcpClient(list[i].AddressFamily);
            try {
                var t = c.ConnectAsync(list[i], port);
                if (await Task.WhenAny(t, Task.Delay(5000)).ConfigureAwait(false) == t && t.Status == TaskStatus.RanToCompletion) return c;
            } catch { }
            c.Close();
        }
        return null;
    }
    static async Task<byte[]> ReadHello(Stream s) {
        var buf = new byte[16384 + 5]; int n = 0, need = 5;
        while (n < need) {
            int r = await s.ReadAsync(buf, n, need - n).ConfigureAwait(false);
            if (r == 0) break;
            n += r;
            if (n == 5) {
                if (buf[0] != 0x16) break;
                need = Math.Min(buf.Length, 5 + (buf[3] << 8 | buf[4]));
            }
        }
        Array.Resize(ref buf, n);
        return buf;
    }
    static async Task Pump(Stream from, Stream to, TcpClient dest) {
        var b = new byte[32768];
        try {
            int n;
            while ((n = await from.ReadAsync(b, 0, b.Length).ConfigureAwait(false)) > 0)
                await to.WriteAsync(b, 0, n).ConfigureAwait(false);
            dest.Client.Shutdown(SocketShutdown.Send);
        } catch { dest.Close(); }
    }

    // ClientHello içindeki site adının (SNI) yeri
    static bool FindSni(byte[] d, out int start, out int len) {
        start = len = 0;
        try {
            if (d[0] != 0x16 || d[5] != 1) return false;
            int p = 43; p += 1 + d[p]; p += 2 + (d[p] << 8 | d[p + 1]); p += 1 + d[p];
            int end = p + 2 + (d[p] << 8 | d[p + 1]); p += 2;
            while (p + 4 <= end) {
                if (d[p] == 0 && d[p + 1] == 0) { len = d[p + 7] << 8 | d[p + 8]; start = p + 9; return len > 1 && start + len <= d.Length; }
                p += 4 + (d[p + 2] << 8 | d[p + 3]);
            }
        } catch (IndexOutOfRangeException) { }
        return false;
    }
    // Site adı iki ayrı TLS kaydına düşer. Yalnız TCP bölmek yetmiyor (denendi), kayıt bölmek yetiyor.
    static List<byte[]> Split(byte[] d) {
        int s, l; var o = new List<byte[]>();
        if (!FindSni(d, out s, out l)) { o.Add(d); return o; }
        o.Add(Record(d, 5, s + l / 2));
        o.Add(Record(d, s + l / 2, d.Length));
        return o;
    }
    static byte[] Record(byte[] d, int from, int to) {
        var r = new byte[5 + to - from]; r[0] = d[0]; r[1] = d[1]; r[2] = d[2];
        r[3] = (byte)((to - from) >> 8); r[4] = (byte)(to - from);
        Buffer.BlockCopy(d, from, r, 5, to - from); return r;
    }
}

// Gecikme ölçümleri arka planda çalışır ki pencere donmasın. Hata / zaman aşımı = -1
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
