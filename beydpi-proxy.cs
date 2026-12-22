// BEYDPI yerel SNI proxy
// https://github.com/skeeyee404/BEYDPI  (MIT)
//
// Seçilen servislerin alan adları 127.0.0.1'e yönlendirilir. Bu proxy 127.0.0.1:443'te dinler, gelen TLS
// ClientHello'dan alan adını (SNI) okur, gerçek IP'yi şifreli DNS (DoH, önce Cloudflare) ile bulur ve
// ClientHello'yu operatörün DPI cihazının alan adını okuyamayacağı şekilde gönderir.
// TLS çözülmez; şifreli trafik olduğu gibi aktarılır.
//
// Otomatik mod: operatörlerin DPI cihazları farklıdır. Proxy tüm yöntemleri aynı anda dener ("ayar"),
// gerçek ve sertifikası doğrulanmış bir bağlantı kurabilen en hızlısını seçip kaydeder.
//
// İnternet kesintisi engelle karıştırılmaz: sunucuya TCP bağlantısı hiç kurulamıyorsa sorun ağdadır,
// yöntem değiştirilmez.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Security;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Security.Authentication;
using System.Text;
using System.Threading;

public static class BeyProxy
{
    public const string Version = "2.4.0";

    static readonly object LogLock = new object();
    static string LogPath, StatePath, DnsPath;
    static string Mode = "auto";

    // ================= yöntemler =================
    // Yöntemler (en hızlıdan en agresife):
    // oob2        : ByeDPI -o1 (1. bayt + 'a' tek MSG_OOB paketi). En hızlısı; Kaspersky ile uyumlu.
    // oob         : ByeDPI -o1+s (alan adının 1. harfi + 'a' tek MSG_OOB paketi).
    // oobmid      : ByeDPI -o(mid) (alan adının ortası + 'a' tek MSG_OOB paketi).
    // oobdis      : ByeDPI -o1+s -d3+s (Vodafone profili: SNI+1 OOB, ardından 2 bayt TTL=1 disorder).
    // disoob      : ByeDPI -q1 (TTL=1 + tek MSG_OOB paketi 1. baytta).
    // disoobsni   : ByeDPI -q1+s (TTL=1 + tek MSG_OOB paketi SNI+1'de).
    // splitdis    : ByeDPI -s1 -d2+s (1 bayt bölme + SNI+2'ye kadar TTL=1 disorder).
    // oobtls      : ByeDPI --tlsrec 1+s --oob 1+s (iki TLS kaydı + ilk kayıtta OOB).
    // split2      : Zapret multisplit pos=2 (ilk 2 bayt ayrı TCP parçası).
    // splitsni    : 2. bayt ve alan adının ortasından 3 TCP parçası.
    // disordersni : alan adının 1. harfine kadar TTL=1 ile düşürülür; devamı DPI'ya önce ulaşır.
    // disordertls : tlsrec + disordersni (iki TLS kaydı, ilk kayıt TTL=1 ile düşürülüp ters sırayla gider).
    // disorder    : ilk 2 bayt TTL=1 ile düşürülüp ters sırayla gider.
    // tlsrec      : ClientHello alan adının 1. harfinden iki TLS kaydına bölünür.
    // recfrag     : tlsrec + alan adı bitene kadar 1 baytlık TCP parçaları.
    // multi       : alan adı 3 baytlık çok sayıda TLS kaydına bölünür.
    // frag        : alan adı bitene kadar 1 baytlık TCP parçaları.
    static readonly string[] Strategies = {
        "splitsni", "split2", "tlsrec", "tlsrecmid", "tlsrec2",
        "oob2", "oob", "oobmid", "oobdis", "disoob", "disoobsni", "splitdis", "oobtls",
        "disordersni", "disordertls", "disorder",
        "recfrag", "multi", "frag"
    };
    const string StateVersion = "v9:";
    const int ConnectTimeoutMs = 3000;
    const int ReplyTimeoutMs = 3000;

    static volatile int Learned = 0;
    static readonly Dictionary<string, int> HostLearned = new Dictionary<string, int>();
    static readonly Dictionary<string, HashSet<int>> HostDead = new Dictionary<string, HashSet<int>>();
    static readonly Dictionary<string, DateTime> HostDeadUntil = new Dictionary<string, DateTime>();
    static readonly int[] FailStreak = new int[Strategies.Length];

    // Sadece bu servislerin alan adlarına aracılık edilir (proxy başka bir amaçla kullanılamaz)
    static readonly string[] AllowedSuffixes = {
        "discord.com", "discord.gg", "discord.media", "discord.co", "discord.new", "discord.gift",
        "discord.dev", "discordapp.com", "discordapp.net", "discordcdn.com", "roblox.com", "blox.com",
        "discord-attachments-uploads-prd.storage.googleapis.com"   // eski sürüm kurulumlarının hosts kaydı
    };

    // ================= log =================
    // [+] başarılı   [i] bilgi   [!] sorun
    public static void Log(string msg)
    {
        string line = DateTime.Now.ToString("HH:mm:ss") + " " + msg;
        if (LogPath == null) return;
        lock (LogLock)
        {
            try
            {
                FileInfo fi = new FileInfo(LogPath);
                if (fi.Exists && fi.Length > 512 * 1024)
                {
                    // son yarısını sakla, tamamen silme
                    string old = File.ReadAllText(LogPath, Encoding.UTF8);
                    int cut = old.IndexOf('\n', old.Length / 2);
                    File.WriteAllText(LogPath, cut > 0 ? old.Substring(cut + 1) : "", new UTF8Encoding(false));
                }
                File.AppendAllText(LogPath, line + Environment.NewLine, new UTF8Encoding(false));
            }
            catch { }
        }
    }

    // Aynı sorun art arda yüzlerce kez yazılmasın
    static readonly Dictionary<string, DateTime> LastLog = new Dictionary<string, DateTime>();
    static void LogOnce(string key, int seconds, string msg)
    {
        lock (LastLog)
        {
            DateTime t;
            if (LastLog.TryGetValue(key, out t) && (DateTime.Now - t).TotalSeconds < seconds) return;
            LastLog[key] = DateTime.Now;
        }
        Log(msg);
    }

    static string ServiceOf(string host) { return host.EndsWith("roblox.com") || host.EndsWith("blox.com") ? "Roblox" : "Discord"; }

    static void Init(string mode, string logPath)
    {
        Mode = mode;
        LogPath = logPath;
        string dir = Path.GetDirectoryName(logPath);
        StatePath = Path.Combine(dir, "beydpi-strategy.txt");
        DnsPath = Path.Combine(dir, "beydpi-dns.txt");
        // .NET Framework 4.7+ SystemDefault. DNS ve tanı istekleri için işletim sistemi seçer.
        ServicePointManager.SecurityProtocol = (SecurityProtocolType)0;
        ServicePointManager.DefaultConnectionLimit = 32;
        ThreadPool.SetMinThreads(32, 32);
        LoadLearned();
        // Önceki ağdan kalmış disk kayıtlarını kullanma.
    }

    // ================= çalıştırma =================
    public static void Run(int port, string mode, string logPath, string dnsIp)
    {
        Init(mode, logPath);
        TcpListener listener = new TcpListener(IPAddress.Loopback, port);
        try { listener.Start(256); }
        catch (Exception e)
        {
            LogOnce("listen", 60, "[!] 127.0.0.1:" + port + " açılamadı, başka bir program kullanıyor olabilir: " + e.Message);
            throw;
        }
        NetworkChange.NetworkAddressChanged += delegate { OnNetworkChanged(); };
        NetworkChange.NetworkAvailabilityChanged += delegate { OnNetworkChanged(); };

        Log("[+] BEYDPI " + Version + " başladı · yöntem: " + (mode == "auto" ? "otomatik (son: " + Strategies[Learned] + ")" : mode + " (elle)"));
        if (!string.IsNullOrEmpty(dnsIp)) StartDns(dnsIp);
        if (mode == "auto") ThreadPool.QueueUserWorkItem(delegate { Tune(false); });

        while (true)
        {
            TcpClient c;
            try { c = listener.AcceptTcpClient(); }
            catch (Exception e) { LogOnce("accept", 60, "[!] Bağlantı kabul hatası: " + e.Message); Thread.Sleep(200); continue; }
            Thread t = new Thread(Handle, 256 * 1024);
            t.IsBackground = true;
            t.Start(c);
        }
    }

    static int netVersion = 0;
    static void OnNetworkChanged()
    {
        // aynı değişiklik için art arda birçok olay gelir: sonuncusundan 2 sn sonra bir kez işle
        int my;
        lock (Cache)
        {
            my = Interlocked.Increment(ref netVersion);
            Cache.Clear();
            GoodResolver = 0;
        }
        ThreadPool.QueueUserWorkItem(delegate
        {
            Thread.Sleep(2000);
            if (my != netVersion) return;
            lock (HostLearned)
            {
                HostLearned.Clear();
                HostDead.Clear();
                HostDeadUntil.Clear();
                UpdateAddress.Clear();
                for (int i = 0; i < FailStreak.Length; i++) FailStreak[i] = 0;
            }
            GoodResolver = 0;
            LogOnce("net", 10, "[i] Ağ değişti (Wi-Fi, modem veya VPN). Bağlantı yeniden kontrol ediliyor.");
            if (Mode == "auto") Tune(false);
        });
    }

    static DateTime stateTime = DateTime.MinValue, stateChecked = DateTime.MinValue;
    static void LoadLearned()
    {
        try
        {
            stateChecked = DateTime.Now;
            if (!File.Exists(StatePath)) return;
            DateTime w = File.GetLastWriteTimeUtc(StatePath);
            if (w == stateTime) return;
            stateTime = w;
            string s = File.ReadAllText(StatePath).Trim();
            if (!s.StartsWith(StateVersion)) return;      // eski sürümün kaydı geçersiz
            int i = Array.IndexOf(Strategies, s.Substring(StateVersion.Length));
            if (i >= 0) Learned = i;
        }
        catch { }
    }

    static void SaveLearned(int i)
    {
        bool changed = Learned != i;
        Learned = i;
        try
        {
            File.WriteAllText(StatePath, StateVersion + Strategies[i]);
            stateTime = File.GetLastWriteTimeUtc(StatePath);
        }
        catch { }
        if (changed) Log("[i] Bu hatta işe yarayan yöntem kaydedildi: " + Strategies[i]);
    }

    static bool ReadExact(Stream s, byte[] buf, int off, int len)
    {
        while (len > 0)
        {
            int n = s.Read(buf, off, len);
            if (n <= 0) return false;
            off += n; len -= n;
        }
        return true;
    }

    static bool IsAllowed(string host)
    {
        foreach (string s in AllowedSuffixes)
            if (host == s || host.EndsWith("." + s)) return true;
        return false;
    }

    // ClientHello içinde SNI adının konumunu (kayıt gövdesine göre), uzunluğunu ve adı döndürür
    static string ParseSni(byte[] body, out int nameOffset, out int nameLen)
    {
        nameOffset = -1; nameLen = 0;
        try
        {
            int p = 0;
            if (body[p] != 0x01) return null;        // ClientHello
            p += 4;                                  // handshake başlığı
            p += 2 + 32;                             // sürüm + random
            p += 1 + body[p];                        // session id
            p += 2 + ((body[p] << 8) | body[p + 1]); // cipher suites
            p += 1 + body[p];                        // compression
            int extEnd = Math.Min(body.Length, p + 2 + ((body[p] << 8) | body[p + 1]));
            p += 2;
            while (p + 4 <= extEnd)
            {
                int type = (body[p] << 8) | body[p + 1];
                int len = (body[p + 2] << 8) | body[p + 3];
                p += 4;
                if (type == 0)
                {
                    int q = p + 2;                   // server_name_list uzunluğu
                    if (body[q] == 0)                // host_name
                    {
                        nameLen = (body[q + 1] << 8) | body[q + 2];
                        nameOffset = q + 3;
                        if (nameLen <= 0 || nameLen > 253 || nameOffset + nameLen > body.Length) return null;
                        string name = Encoding.ASCII.GetString(body, nameOffset, nameLen).ToLowerInvariant();
                        foreach (char ch in name)
                            if (!((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '-' || ch == '.')) return null;
                        return name;
                    }
                }
                p += len;
            }
        }
        catch { }
        return null;
    }

    // ================= şifreli DNS =================
    // Önce Cloudflare. 0,4 sn içinde cevap gelmezse beklemeden yedekler de sorulur, ilk doğru cevap kullanılır.
    // (Bazı operatörler 1.1.1.1'i engelliyor; bu yüzden Cloudflare'in birden fazla adresi var.)
    // https: RFC 8484 DoH. udp: 53 dışındaki porttan Quad9, DoH'un tamamen kapalı olduğu hatlar için.
    static readonly string[] Resolvers = {
        "https://1.1.1.1/dns-query", "https://1.0.0.1/dns-query", "https://162.159.36.1/dns-query", "https://162.159.46.1/dns-query",
        "https://8.8.8.8/dns-query", "https://8.8.4.4/dns-query", "https://94.140.14.140/dns-query",
        "udp://9.9.9.10:9953", "udp://149.112.112.10:9953"
    };
    static readonly string[] ResolverNames = {
        "Cloudflare 1.1.1.1", "Cloudflare 1.0.0.1", "Cloudflare 162.159.36.1", "Cloudflare 162.159.46.1",
        "Google 8.8.8.8", "Google 8.8.4.4", "AdGuard 94.140.14.140", "Quad9 9.9.9.10 (port 9953)", "Quad9 149.112.112.10 (port 9953)"
    };
    const int CloudflareCount = 4;
    static volatile int GoodResolver = 0;

    // Hiçbir DNS sunucusuna ulaşılamazsa: Discord'un Cloudflare üzerindeki sabit (anycast) adresleri
    static readonly string[] DiscordFallback = { "162.159.128.233", "162.159.135.232", "162.159.136.232", "162.159.137.232", "162.159.138.232" };

    class CacheEntry { public string[] Ips; public DateTime Expires; public bool Refreshing; }
    static readonly Dictionary<string, CacheEntry> Cache = new Dictionary<string, CacheEntry>();

    static byte[] BuildQuery(string host, int type, int id)
    {
        List<byte> q = new List<byte>(new byte[] { (byte)(id >> 8), (byte)id, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0 });
        foreach (string label in host.TrimEnd('.').Split('.'))
        {
            byte[] b = Encoding.ASCII.GetBytes(label);
            q.Add((byte)b.Length); q.AddRange(b);
        }
        q.AddRange(new byte[] { 0, (byte)(type >> 8), (byte)type, 0, 1 });
        return q.ToArray();
    }

    static int SkipName(byte[] m, int p)
    {
        while (p < m.Length)
        {
            int l = m[p];
            if (l == 0) return p + 1;
            if ((l & 0xC0) == 0xC0) return p + 2;
            p += 1 + l;
        }
        return p;
    }

    // Yerel ağ adresleri ve operatör engel sayfası gerçek sunucu olamaz (sahte DNS cevabı)
    static bool IsPublic(byte a, byte b, byte c)
    {
        if (a == 0 || a == 10 || a == 127 || a >= 224) return false;
        if (a == 169 && b == 254) return false;
        if (a == 172 && b >= 16 && b <= 31) return false;
        if (a == 192 && b == 168) return false;
        if (a == 100 && b >= 64 && b <= 127) return false;
        if (a == 195 && b == 175 && c == 254) return false;
        return true;
    }

    // want 1: IP listesi, want 16: TXT metinleri
    static string[] ParseAnswer(byte[] m, int want, out int ttl)
    {
        ttl = 300;
        List<string> res = new List<string>();
        int rcode = m.Length < 12 || (m[2] & 0x80) == 0 ? 2 : m[3] & 0x0F;
        if (rcode == 3) return res.ToArray();                              // böyle bir ad yok
        if (rcode != 0) throw new IOException("DNS hatası " + rcode);
        int qd = (m[4] << 8) | m[5], an = (m[6] << 8) | m[7];
        int p = 12;
        for (int i = 0; i < qd; i++) p = SkipName(m, p) + 4;
        bool first = true;
        for (int i = 0; i < an; i++)
        {
            p = SkipName(m, p);
            if (p + 10 > m.Length) break;
            int type = (m[p] << 8) | m[p + 1];
            int t = (m[p + 4] << 24) | (m[p + 5] << 16) | (m[p + 6] << 8) | m[p + 7];
            int rdlen = (m[p + 8] << 8) | m[p + 9];
            p += 10;
            if (p + rdlen > m.Length) break;
            if (type == want)
            {
                if (type == 1 && rdlen == 4 && IsPublic(m[p], m[p + 1], m[p + 2]))
                    res.Add(m[p] + "." + m[p + 1] + "." + m[p + 2] + "." + m[p + 3]);
                if (type == 16 && rdlen > 1) res.Add(Encoding.ASCII.GetString(m, p + 1, Math.Min(m[p], rdlen - 1)));
                if (first) { ttl = t; first = false; }
            }
            p += rdlen;
        }
        return res.ToArray();
    }

    static int dnsId = new Random().Next(1, 60000);
    static string[] QueryOne(int r, string host, int type, out int ttl)
    {
        string url = Resolvers[r];
        if (url.StartsWith("udp://"))
        {
            string[] hp = url.Substring(6).Split(':');
            int id = Interlocked.Increment(ref dnsId) & 0xFFFF;
            byte[] q = BuildQuery(host, type, id);
            using (UdpClient u = new UdpClient(AddressFamily.InterNetwork))
            {
                u.Client.ReceiveTimeout = 2500;
                u.Connect(hp[0], int.Parse(hp[1]));
                u.Send(q, q.Length);
                IPEndPoint ep = null;
                byte[] a = u.Receive(ref ep);
                if (a.Length < 12 || a[0] != q[0] || a[1] != q[1]) throw new IOException("dns id");
                return ParseAnswer(a, type, out ttl);
            }
        }
        string dns = Convert.ToBase64String(BuildQuery(host, type, 0)).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url + "?dns=" + dns);
        req.Accept = "application/dns-message";
        req.Timeout = 2500;
        req.ReadWriteTimeout = 2500;
        req.Proxy = null;
        using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
        using (Stream s = resp.GetResponseStream())
        using (MemoryStream ms = new MemoryStream())
        {
            s.CopyTo(ms);
            return ParseAnswer(ms.ToArray(), type, out ttl);
        }
    }

    class Race { public string[] Ips; public int Ttl; public volatile int Winner = -1; public int Left; public ManualResetEvent Done = new ManualResetEvent(false); }

    // Çözümleyicileri kademeli olarak yarıştırır; ilk geçerli cevap kazanır
    static string[] Lookup(string host, int type)
    {
        int generation = Volatile.Read(ref netVersion);
        List<int> order = new List<int>();
        order.Add(GoodResolver);
        for (int i = 0; i < Resolvers.Length; i++) if (!order.Contains(i)) order.Add(i);
        Race race = new Race();
        race.Left = order.Count;
        int next = 0;
        int[] waves = { 1, 2, 2, 4 };
        for (int w = 0; w < waves.Length && race.Winner < 0; w++)
        {
            for (int k = 0; k < waves[w] && next < order.Count; k++)
            {
                int r = order[next++];
                ThreadPool.QueueUserWorkItem(delegate
                {
                    try
                    {
                        int ttl;
                        string[] ips = QueryOne(r, host, type, out ttl);
                        // şifreli DNS "böyle bir ad yok" derse buna güvenilir, diğerleri beklenmez
                        if (ips.Length > 0 || Resolvers[r].StartsWith("https"))
                            lock (race) { if (race.Winner < 0) { race.Ips = ips; race.Ttl = ttl; race.Winner = r; race.Done.Set(); } }
                    }
                    catch { }
                    if (Interlocked.Decrement(ref race.Left) == 0) race.Done.Set();
                });
            }
            race.Done.WaitOne(w == waves.Length - 1 ? 3000 : 400);
        }
        if (race.Winner < 0) return null;
        if (GoodResolver != race.Winner)
        {
            GoodResolver = race.Winner;
            LogOnce("dns" + race.Winner, 600, "[i] DNS sunucusu: " + ResolverNames[race.Winner] +
                (race.Winner >= CloudflareCount ? " (Cloudflare bu hatta cevap vermedi)" : ""));
        }
        if (type == 1 && race.Ips.Length > 0)
        {
            int ttl = Math.Max(60, Math.Min(race.Ttl, 1800));
            lock (Cache)
            {
                if (generation != netVersion) return null;
                Cache[host] = new CacheEntry { Ips = race.Ips, Expires = DateTime.Now.AddSeconds(ttl) };
            }
            SaveDns();
        }
        return race.Ips;
    }

    static string[] Resolve(string host)
    {
        CacheEntry e;
        lock (Cache)
        {
            if (Cache.TryGetValue(host, out e) && (!IsUpdateHost(host) || e.Expires > DateTime.Now))
            {
                if (e.Expires > DateTime.Now) return e.Ips;
                // süresi dolmuş kayıt: beklemeden eski IP ile devam et, arka planda yenile
                if (!e.Refreshing)
                {
                    e.Refreshing = true;
                    CacheEntry ce = e;
                    ThreadPool.QueueUserWorkItem(delegate { if (Lookup(host, 1) == null) ce.Refreshing = false; });
                }
                return e.Ips;
            }
        }
        string[] ips = Lookup(host, 1);
        if (ips == null && ServiceOf(host) == "Discord" && !host.EndsWith(".discord.media"))
        {
            LogOnce("dnsfallback", 120, "[!] Hiçbir DNS sunucusu cevap vermedi. Discord'un bilinen adresleri kullanılıyor.");
            return DiscordFallback;
        }
        return ips;
    }

    static DateTime lastDnsSave = DateTime.MinValue;
    static void SaveDns()
    {
        try
        {
            StringBuilder sb = new StringBuilder();
            lock (Cache)
            {
                if ((DateTime.Now - lastDnsSave).TotalSeconds < 20) return;
                lastDnsSave = DateTime.Now;
                foreach (KeyValuePair<string, CacheEntry> kv in Cache)
                    if (IsAllowed(kv.Key)) sb.Append(kv.Key).Append(' ').Append(string.Join(",", kv.Value.Ips)).Append("\r\n");
            }
            File.WriteAllText(DnsPath, sb.ToString());
        }
        catch { }
    }

    static void LoadDns()
    {
        try
        {
            if (!File.Exists(DnsPath)) return;
            foreach (string line in File.ReadAllLines(DnsPath))
            {
                string[] p = line.Split(' ');
                if (p.Length != 2 || !IsAllowed(p[0])) continue;
                List<string> ips = new List<string>();
                foreach (string ip in p[1].Split(','))
                {
                    IPAddress a;
                    if (!IPAddress.TryParse(ip, out a) || a.AddressFamily != AddressFamily.InterNetwork) continue;
                    byte[] b = a.GetAddressBytes();
                    if (IsPublic(b[0], b[1], b[2])) ips.Add(ip);
                }
                // süresi dolmuş kabul edilir: ilk kullanımda arka planda yenilenir
                if (ips.Count > 0) Cache[p[0]] = new CacheEntry { Ips = ips.ToArray(), Expires = DateTime.MinValue };
            }
        }
        catch { }
    }

    // ================= yerel DNS (sadece Discord / Roblox adları) =================
    // Windows'un NRPT kuralı yalnızca bu alan adlarının sorgularını buraya yollar. Cevaplar şifreli DNS'ten
    // (önce Cloudflare) gelir. hosts dosyasında olmayan alt alan adları da böylece çalışır.
    static void StartDns(string ip)
    {
        try
        {
            Socket s = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
            s.IOControl(unchecked((int)0x9800000C), new byte[] { 0, 0, 0, 0 }, null);   // SIO_UDP_CONNRESET kapalı
            s.Bind(new IPEndPoint(IPAddress.Parse(ip), 53));
            Thread t = new Thread(delegate ()
            {
                while (true)
                {
                    try
                    {
                        byte[] buf = new byte[1500];
                        EndPoint from = new IPEndPoint(IPAddress.Any, 0);
                        int n = s.ReceiveFrom(buf, ref from);
                        EndPoint to = from;
                        ThreadPool.QueueUserWorkItem(delegate
                        {
                            try { byte[] a = AnswerDns(buf, n); if (a != null) s.SendTo(a, to); } catch { }
                        });
                    }
                    catch { Thread.Sleep(50); }
                }
            });
            t.IsBackground = true;
            t.Start();
        }
        catch (Exception e) { Log("[i] Yerel DNS açılamadı (" + e.Message + "). Bağlantılar hosts kayıtlarıyla devam eder."); }
    }

    static byte[] AnswerDns(byte[] q, int n)
    {
        if (n < 17 || (q[2] & 0x80) != 0) return null;
        StringBuilder name = new StringBuilder();
        int p = 12;
        while (p < n && q[p] != 0)
        {
            int l = q[p];
            if (l > 63 || p + 1 + l >= n) return null;
            if (name.Length > 0) name.Append('.');
            name.Append(Encoding.ASCII.GetString(q, p + 1, l));
            p += 1 + l;
        }
        int qEnd = p + 5;
        if (qEnd > n) return null;
        int type = (q[p + 1] << 8) | q[p + 2];
        string host = name.ToString().ToLowerInvariant();

        byte rcode = 0;
        string[] ips = new string[0];
        if (!IsAllowed(host)) rcode = 5;                          // REFUSED
        else if (type == 1)
        {
            // Ses sunucuları (*.discord.media) farklı portlar kullanabildiği için gerçek adresleri verilir
            if (host.EndsWith(".discord.media") && host != "latency.discord.media")
            {
                ips = Resolve(host);
                if (ips == null) { ips = new string[0]; rcode = 2; }
                else if (ips.Length == 0) rcode = 3;
            }
            else ips = new string[] { "127.0.0.1" };
        }
        List<byte> a = new List<byte>(qEnd + 16 * ips.Length);
        for (int i = 0; i < qEnd; i++) a.Add(q[i]);
        a[2] = (byte)(0x80 | (q[2] & 0x01)); a[3] = (byte)(0x80 | rcode);
        a[4] = 0; a[5] = 1; a[6] = 0; a[7] = (byte)ips.Length; a[8] = a[9] = a[10] = a[11] = 0;
        foreach (string ip in ips)
        {
            a.AddRange(new byte[] { 0xC0, 0x0C, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4 });
            a.AddRange(IPAddress.Parse(ip).GetAddressBytes());
        }
        return a.ToArray();
    }

    // ================= gönderim =================
    static byte[] Record(byte[] hdr, byte[] body, int off, int len)
    {
        byte[] r = new byte[5 + len];
        r[0] = hdr[0]; r[1] = hdr[1]; r[2] = hdr[2];
        r[3] = (byte)(len >> 8); r[4] = (byte)len;
        Array.Copy(body, off, r, 5, len);
        return r;
    }

    static byte[] Join(byte[] a, byte[] b)
    {
        byte[] r = new byte[a.Length + b.Length];
        Array.Copy(a, r, a.Length); Array.Copy(b, 0, r, a.Length, b.Length);
        return r;
    }

    static void Send(Socket s, byte[] b, int off, int len)
    {
        while (len > 0) { int n = s.Send(b, off, len, SocketFlags.None); off += n; len -= n; }
    }

    static void SendChunked(Socket s, byte[] b, int until, int chunk, int delayMs)
    {
        until = Math.Min(until, b.Length);
        int i = 0;
        for (; i < until; i += chunk) { Send(s, b, i, Math.Min(chunk, until - i)); Thread.Sleep(delayMs); }
        if (i < b.Length) Send(s, b, i, b.Length - i);
    }

    // Parça TTL=1 ile gider, ilk yönlendiricide ölür. TTL geri alınınca Windows onu normal şekilde tekrar yollar.
    static void SendLost(Socket s, byte[] b, int off, int len)
    {
        short ttl = s.Ttl;
        s.Ttl = 1;
        Send(s, b, off, len);
        Thread.Sleep(5);
        s.Ttl = ttl;
    }

    // Gerçek ByeDPI send_oob: verinin sonuna 1 bayt ('a') ekleyip TEK bir MSG_OOB TCP segmentiyle gönderir.
    // Sunucu URG işaretçisindeki 'a' baytını akıştan atar; DPI ise URG'yi yoksayıp bozuk alan adı okur.
    static void SendByeOob(Socket s, byte[] b, int off, int len)
    {
        byte[] tmp = new byte[len + 1];
        Array.Copy(b, off, tmp, 0, len);
        tmp[len] = (byte)'a';
        s.Send(tmp, 0, len + 1, SocketFlags.OutOfBand);
    }

    // ByeDPI disoob (-q): TTL=1 + tek parça MSG_OOB bir arada.
    static void SendDisOob(Socket s, byte[] b, int off, int len)
    {
        short ttl = s.Ttl;
        s.Ttl = 1;
        SendByeOob(s, b, off, len);
        Thread.Sleep(5);
        s.Ttl = ttl;
    }

    // Güncelleme için yerel seçenekler. Genel yöntem dizinine veya diske yazılmaz.
    const int NativeUpdate = -2, PackedUpdate = -3;
    static string MethodName(int id)
    {
        return id == NativeUpdate ? "plain" : id == PackedUpdate ? "packed" : Strategies[id];
    }

    // RFC 5246 §6.2.1 ve RFC 8446 §5.1. ClientHello içeriğine dokunma.
    // İki TLS kaydını zamanlayıcı beklemeden aynı yazma işleminde ilet.
    static byte[] PackedHello(byte[] hdr, byte[] body, int nameOff, int nameLen)
    {
        int cut = nameOff + Math.Max(1, nameLen / 2);
        if (cut >= body.Length) return Record(hdr, body, 0, body.Length);
        return Join(Record(hdr, body, 0, cut), Record(hdr, body, cut, body.Length - cut));
    }

    static void SendHello(Socket ss, string strategy, byte[] hdr, byte[] body, int nameOff, int nameLen)
    {
        int recLen = body.Length;
        int a = nameOff + 1;
        int mid = nameOff + Math.Max(1, nameLen / 2);
        byte[] all = new byte[5 + recLen];
        Array.Copy(hdr, all, 5); Array.Copy(body, 0, all, 5, recLen);

        switch (strategy)
        {
            case "packed":
                byte[] packed = PackedHello(hdr, body, nameOff, nameLen);
                Send(ss, packed, 0, packed.Length);
                break;
            case "plain":
                Send(ss, all, 0, all.Length);
                break;
            case "oob2":
                SendByeOob(ss, all, 0, 1);
                Thread.Sleep(5);
                Send(ss, all, 1, all.Length - 1);
                break;
            case "oob":
                SendByeOob(ss, all, 0, 5 + a);
                Thread.Sleep(5);
                Send(ss, all, 5 + a, all.Length - (5 + a));
                break;
            case "oobmid":
                SendByeOob(ss, all, 0, 5 + mid);
                Thread.Sleep(5);
                Send(ss, all, 5 + mid, all.Length - (5 + mid));
                break;
            case "oobdis": // ByeDPI Vodafone profili: -o1+s -d3+s
                {
                    int cut1 = 5 + a;
                    int dlen = Math.Min(2, all.Length - cut1 - 1);
                    SendByeOob(ss, all, 0, cut1);
                    Thread.Sleep(4);
                    if (dlen > 0) SendLost(ss, all, cut1, dlen);
                    Send(ss, all, cut1 + dlen, all.Length - (cut1 + dlen));
                    break;
                }
            case "disoob": // ByeDPI -q1
                SendDisOob(ss, all, 0, 1);
                Send(ss, all, 1, all.Length - 1);
                break;
            case "disoobsni": // ByeDPI -q1+s
                SendDisOob(ss, all, 0, 5 + a);
                Send(ss, all, 5 + a, all.Length - (5 + a));
                break;
            case "splitdis": // ByeDPI -s1 -d2+s
                {
                    int cut2 = Math.Min(all.Length - 1, 5 + nameOff + 2);
                    Send(ss, all, 0, 1);
                    Thread.Sleep(4);
                    SendLost(ss, all, 1, cut2 - 1);
                    Send(ss, all, cut2, all.Length - cut2);
                    break;
                }
            case "oobtls": // ByeDPI --tlsrec 1+s --oob 1+s
                {
                    byte[] r1 = Record(hdr, body, 0, a);
                    byte[] r2 = Record(hdr, body, a, recLen - a);
                    SendByeOob(ss, r1, 0, r1.Length);
                    Thread.Sleep(5);
                    Send(ss, r2, 0, r2.Length);
                    break;
                }
            case "disorder":
                SendLost(ss, all, 0, 2);
                Send(ss, all, 2, all.Length - 2);
                break;
            case "disordersni":
                SendLost(ss, all, 0, 5 + a);
                Send(ss, all, 5 + a, all.Length - (5 + a));
                break;
            case "disordertls":
                {
                    byte[] r1 = Record(hdr, body, 0, a);
                    byte[] r2 = Record(hdr, body, a, recLen - a);
                    SendLost(ss, r1, 0, r1.Length);
                    Send(ss, r2, 0, r2.Length);
                    break;
                }
            case "split2":
                Send(ss, all, 0, 2);
                Thread.Sleep(5);
                Send(ss, all, 2, all.Length - 2);
                break;
            case "splitsni":
                Send(ss, all, 0, 2);
                Thread.Sleep(4);
                Send(ss, all, 2, 5 + mid - 2);
                Thread.Sleep(4);
                Send(ss, all, 5 + mid, all.Length - (5 + mid));
                break;
            case "tlsrec":
                Send(ss, Record(hdr, body, 0, a), 0, 5 + a);
                Thread.Sleep(5);
                Send(ss, Record(hdr, body, a, recLen - a), 0, 5 + recLen - a);
                break;
            case "tlsrecmid":
                Send(ss, Record(hdr, body, 0, mid), 0, 5 + mid);
                Thread.Sleep(5);
                Send(ss, Record(hdr, body, mid, recLen - mid), 0, 5 + recLen - mid);
                break;
            case "tlsrec2":
                {
                    int c2 = Math.Min(5, recLen - 1);
                    Send(ss, Record(hdr, body, 0, c2), 0, 5 + c2);
                    Thread.Sleep(5);
                    Send(ss, Record(hdr, body, c2, recLen - c2), 0, 5 + recLen - c2);
                    break;
                }
            case "recfrag":
                {
                    byte[] two = Join(Record(hdr, body, 0, a), Record(hdr, body, a, recLen - a));
                    int from = Math.Max(0, 5 + a - 8);
                    Send(ss, two, 0, from);
                    Thread.Sleep(2);
                    byte[] rest = new byte[two.Length - from];
                    Array.Copy(two, from, rest, 0, rest.Length);
                    SendChunked(ss, rest, (5 + nameOff + nameLen + 5) - from + 4, 1, 1);
                    break;
                }
            case "multi":
                {
                    List<int> cuts = new List<int>();
                    for (int c = a; c < nameOff + nameLen; c += 3) cuts.Add(c);
                    cuts.Add(nameOff + nameLen);
                    cuts.Add(recLen);
                    int prev = 0;
                    foreach (int c in cuts)
                    {
                        if (c <= prev) continue;
                        Send(ss, Record(hdr, body, prev, c - prev), 0, 5 + c - prev);
                        Thread.Sleep(2);
                        prev = c;
                    }
                    break;
                }
            default: // frag
                SendChunked(ss, all, 5 + nameOff + nameLen + 4, 1, 2);
                break;
        }
    }

    static Socket ConnectWithTimeout(string ip, int ms)
    {
        Socket s = new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp);
        s.NoDelay = true;
        try
        {
            IAsyncResult ar = s.BeginConnect(IPAddress.Parse(ip), TargetPort, null, null);
            if (!ar.AsyncWaitHandle.WaitOne(ms)) throw new IOException("zaman aşımı");
            s.EndConnect(ar);
            return s;
        }
        catch { try { s.Close(); } catch { } return null; }
    }
    public static int TargetPort = 443;      // sadece otomatik testler değiştirir

    enum TryResult { Ok, NoConnect, Blocked }

    // Güncelleme bağlantılarında yalnızca ilk TLS kaydını görmek yeterli değil.
    // İstemciye veri göndermeden önce sunucunun ilk el sıkışma yanıtını bekle.
    static void ReadSocketExact(Socket s, byte[] b, int count, Stopwatch elapsed, int timeoutMs)
    {
        int off = 0;
        while (off < count)
        {
            int left = timeoutMs - (int)elapsed.ElapsedMilliseconds;
            if (left <= 0) throw new IOException("TLS yanıtı zaman aşımı");
            s.ReceiveTimeout = left;
            int n = s.Receive(b, off, count - off, SocketFlags.None);
            if (n <= 0) throw new IOException("TLS yanıtı yarıda kesildi");
            off += n;
        }
    }

    // 12: TLS 1.2, 13: TLS 1.3, 14: TLS 1.3 HelloRetryRequest.
    static int ServerHelloKind(byte[] b, int start, int len)
    {
        if (len < 38) throw new IOException("eksik ServerHello");
        int end = start + len;
        int p = start + 34;
        int sessionLen = b[p++];
        if (p + sessionLen + 3 > end) throw new IOException("geçersiz ServerHello");
        p += sessionLen + 3;
        if (p == end) return 12;
        if (p + 2 > end) throw new IOException("geçersiz TLS uzantıları");
        int extEnd = p + 2 + ((b[p] << 8) | b[p + 1]); p += 2;
        if (extEnd != end) throw new IOException("geçersiz TLS uzantı uzunluğu");
        bool tls13 = false;
        while (p + 4 <= extEnd)
        {
            int type = (b[p] << 8) | b[p + 1];
            int size = (b[p + 2] << 8) | b[p + 3]; p += 4;
            if (p + size > extEnd) throw new IOException("geçersiz TLS uzantısı");
            if (type == 43 && size == 2 && b[p] == 3 && b[p + 1] == 4) tls13 = true;
            p += size;
        }
        if (p != extEnd) throw new IOException("eksik TLS uzantısı");
        if (!tls13) return 12;
        byte[] retry = { 0xcf,0x21,0xad,0x74,0xe5,0x9a,0x61,0x11,0xbe,0x1d,0x8c,0x02,0x1e,0x65,0xb8,0x91,
                         0xc2,0xa2,0x11,0x16,0x7a,0xbb,0x8c,0x5e,0x07,0x9e,0x09,0xe2,0xc8,0xa8,0x33,0x9c };
        for (int i = 0; i < retry.Length; i++) if (b[start + 2 + i] != retry[i]) return 13;
        return 14;
    }

    static byte[] ReadServerFlight(Socket s)
    {
        return ReadFlightWithin(s, 6000);
    }

    static byte[] ReadFlightWithin(Socket s, int timeoutMs)
    {
        const int maxBytes = 256 * 1024;
        Stopwatch elapsed = Stopwatch.StartNew();
        int hello = 0, parsed = 0;
        bool changeCipher = false;
        using (MemoryStream flight = new MemoryStream())
        using (MemoryStream handshake = new MemoryStream())
        {
            for (int records = 0; records < 64; records++)
            {
                byte[] hdr = new byte[5]; ReadSocketExact(s, hdr, 5, elapsed, timeoutMs);
                int size = (hdr[3] << 8) | hdr[4];
                if (hdr[1] != 3 || size == 0 || size > 18432 || flight.Length + size + 5 > maxBytes)
                    throw new IOException("geçersiz TLS kaydı");
                byte[] data = new byte[size]; ReadSocketExact(s, data, size, elapsed, timeoutMs);
                flight.Write(hdr, 0, 5); flight.Write(data, 0, size);
                if (hdr[0] == 0x15) throw new IOException("TLS uyarısı");
                if (hdr[0] == 0x14)
                {
                    if (hello == 0) throw new IOException("erken ChangeCipherSpec");
                    changeCipher = true; continue;
                }
                if (hdr[0] == 0x17 && hello == 13) return flight.ToArray();
                if (hdr[0] != 0x16) throw new IOException("beklenmeyen TLS kaydı");
                if (changeCipher && hello == 12) return flight.ToArray(); // kısaltılmış TLS 1.2
                handshake.Write(data, 0, size);
                byte[] pending = handshake.GetBuffer();
                while (parsed + 4 <= handshake.Length)
                {
                    int length = (pending[parsed + 1] << 16) | (pending[parsed + 2] << 8) | pending[parsed + 3];
                    if (length > maxBytes) throw new IOException("TLS mesajı çok büyük");
                    if (parsed + 4 + length > handshake.Length) break;
                    int kind = pending[parsed];
                    if (hello == 0)
                    {
                        if (kind != 2) throw new IOException("ServerHello bekleniyordu");
                        hello = ServerHelloKind(pending, parsed + 4, length);
                        if (hello == 14) return flight.ToArray(); // istemci yeni ClientHello göndermeli
                    }
                    else if (hello == 12 && kind == 14) return flight.ToArray();
                    parsed += 4 + length;
                }
            }
        }
        throw new IOException("TLS kayıt sınırı aşıldı");
    }

    // NoConnect: sunucuya hiç ulaşılamadı (internet / IP sorunu). Blocked: bağlantı kuruldu ama geçerli cevap yok (DPI).
    static TryResult TryStrategy(string ip, string strategy, byte[] hdr, byte[] body, int nameOff, int nameLen, bool verifyFlight,
                                 out Socket server, out byte[] first, out int firstLen, string host)
    {
        first = null; firstLen = 0;
        bool automatic = verifyFlight && Mode == "auto" && IsUpdateHost(host);
        server = ConnectWithTimeout(ip, automatic ? 1500 : ConnectTimeoutMs);
        if (server == null) return TryResult.NoConnect;
        string phase = "gönderim";
        try
        {
            SendHello(server, strategy, hdr, body, nameOff, nameLen);
            if (verifyFlight)
            {
                phase = "sunucu yanıtı";
                first = ReadFlightWithin(server, automatic ? 2200 : 6000); firstLen = first.Length;
                server.ReceiveTimeout = 0;
                return TryResult.Ok;
            }
            server.ReceiveTimeout = ReplyTimeoutMs;
            byte[] buf = new byte[64 * 1024];
            int n = server.Receive(buf);
            // 0x16: TLS el sıkışması. 0x15 (hata) gelirse yöntem bu hatta veriyi bozuyor demektir, sıradakine geç.
            if (n <= 0 || buf[0] != 0x16) throw new IOException("geçerli TLS cevabı yok");
            server.ReceiveTimeout = 0;
            first = buf; firstLen = n;
            return TryResult.Ok;
        }
        catch (Exception e)
        {
            if (verifyFlight)
            {
                SocketException socketError = e as SocketException;
                string reason = socketError == null ? e.Message
                    : socketError.SocketErrorCode + " (" + socketError.NativeErrorCode + ")";
                LogOnce("flight" + host + strategy, 30, "[!] " + host + " TLS denemesi başarısız (" + strategy + ") · " + phase + " · " + reason);
            }
            try { server.Close(); } catch { }
            server = null;
            return TryResult.Blocked;
        }
    }

    // ================= otomatik ayar =================
    // SslStream'in gönderdiği ilk veriyi (ClientHello) seçilen yöntemle yollayan ara akış
    class HelloStream : Stream
    {
        readonly Socket s; readonly NetworkStream ns; readonly string strategy; bool sent;
        public HelloStream(Socket s, string strategy) { this.s = s; this.strategy = strategy; ns = new NetworkStream(s, true); }
        public override void Write(byte[] b, int off, int n)
        {
            if (!sent && n > 5 && b[off] == 0x16)
            {
                sent = true;
                byte[] hdr = new byte[5]; Array.Copy(b, off, hdr, 0, 5);
                byte[] body = new byte[n - 5]; Array.Copy(b, off + 5, body, 0, n - 5);
                int no, nl;
                if (((hdr[3] << 8) | hdr[4]) == body.Length && ParseSni(body, out no, out nl) != null) { SendHello(s, strategy, hdr, body, no, nl); return; }
            }
            ns.Write(b, off, n);
        }
        public override int Read(byte[] b, int off, int n) { return ns.Read(b, off, n); }
        public override void Flush() { ns.Flush(); }
        public override bool CanRead { get { return true; } }
        public override bool CanWrite { get { return true; } }
        public override bool CanSeek { get { return false; } }
        public override bool CanTimeout { get { return true; } }
        public override int ReadTimeout { get { return ns.ReadTimeout; } set { ns.ReadTimeout = value; } }
        public override int WriteTimeout { get { return ns.WriteTimeout; } set { ns.WriteTimeout = value; } }
        public override long Length { get { throw new NotSupportedException(); } }
        public override long Position { get { throw new NotSupportedException(); } set { throw new NotSupportedException(); } }
        public override long Seek(long o, SeekOrigin w) { throw new NotSupportedException(); }
        public override void SetLength(long v) { throw new NotSupportedException(); }
        protected override void Dispose(bool d) { if (d) ns.Dispose(); base.Dispose(d); }
    }

    // Gerçek bir TLS bağlantısı kurar, sertifikayı doğrular ve küçük bir istek gönderip cevap bekler.
    // Döner: geçen süre (ms), -1: engellendi / hata, -2: sunucuya ulaşılamadı
    static int Probe(string host, string ip, string strategy)
    {
        return ProbeWithProtocol(host, ip, strategy, ProbeProtocols);
    }

    static int ProbeWithProtocol(string host, string ip, string strategy, SslProtocols protocols)
    {
        Stopwatch sw = Stopwatch.StartNew();
        Socket s = ConnectWithTimeout(ip, ConnectTimeoutMs);
        if (s == null) return -2;
        try
        {
            s.ReceiveTimeout = s.SendTimeout = ReplyTimeoutMs + 500;
            using (HelloStream hs = new HelloStream(s, strategy))
            using (SslStream ssl = new SslStream(hs))
            {
                ssl.AuthenticateAsClient(host, null, protocols, false);
                byte[] req = Encoding.ASCII.GetBytes("HEAD / HTTP/1.1\r\nHost: " + host + "\r\nUser-Agent: BEYDPI\r\nConnection: close\r\n\r\n");
                ssl.Write(req);
                byte[] b = new byte[64];
                int n = ssl.Read(b, 0, b.Length);
                return n > 0 && b[0] == 'H' ? (int)sw.ElapsedMilliseconds : -1;
            }
        }
        catch { return -1; }
        finally { try { s.Close(); } catch { } }
    }

    // Schannel TLS 1.3 desteği Windows Server 2022 ve Windows 11 ile başlar.
    static readonly SslProtocols ProbeProtocols = Environment.OSVersion.Version.Build >= 20348
        ? SslProtocols.Tls12 | (SslProtocols)12288 : SslProtocols.Tls12;

    static int[] ProbeAll(string host, string ip, string[] strategies)
    {
        int[] res = new int[strategies.Length];
        Thread[] ts = new Thread[strategies.Length];
        for (int i = 0; i < strategies.Length; i++)
        {
            int k = i;
            ts[i] = new Thread(delegate () { res[k] = Probe(host, ip, strategies[k]); }, 256 * 1024);
            ts[i].IsBackground = true;
            ts[i].Start();
        }
        foreach (Thread t in ts) t.Join();
        return res;
    }

    static int StrategyScore(int idx, int ms)
    {
        int pen = idx * 15;
        if (Strategies[idx].Contains("oob")) pen += 200;   // OOB'siz yöntem çalışıyorsa her zaman onu seç
        if (Strategies[idx] == "frag") pen += 400;         // son çare
        return ms + pen;
    }

    static bool IsDeadForHost(string host, int idx)
    {
        lock (HostLearned)
        {
            ExpireHostFailures(host);
            HashSet<int> dead;
            return HostDead.TryGetValue(host, out dead) && dead.Contains(idx);
        }
    }

    // HostLearned kilidi altında çağrılır. Geçici hatalar yeniden denenebilsin.
    static void ExpireHostFailures(string host)
    {
        DateTime until;
        if (HostDeadUntil.TryGetValue(host, out until) && until <= DateTime.UtcNow)
        {
            HostDead.Remove(host);
            HostDeadUntil.Remove(host);
        }
    }

    // Çalışan en iyi yöntemi seçer; seçileni ikinci bir bağlantıyla doğrular. Yoksa -1.
    static int PickBest(int[] ms, string host, string ip)
    {
        List<int> ok = new List<int>();
        for (int i = 0; i < ms.Length; i++) if (ms[i] >= 0) ok.Add(i);
        // OOB'siz ve hızlı yöntemleri tercih et (hem Cloudflare hem Google Cloud uyumu)
        ok.Sort(delegate (int x, int y) { return StrategyScore(x, ms[x]).CompareTo(StrategyScore(y, ms[y])); });
        foreach (int i in ok) if (Probe(host, ip, Strategies[i]) >= 0) return i;
        return -1;
    }

    static string TestHost = "discord.com";
    static readonly object TuneLock = new object();
    static DateTime lastTune = DateTime.MinValue;

    // Son çalışan adresi yalnızca güncel DNS yanıtında hâlâ varsa kullan.
    static readonly Dictionary<string, string> UpdateAddress = new Dictionary<string, string>();

    static bool IsUpdateHost(string host)
    {
        return host == "updates.discord.com" || host.EndsWith(".dl2.discordapp.net");
    }

    static int UpdateStartIndex(string host, string[] ips)
    {
        lock (HostLearned)
        {
            string preferred;
            if (!UpdateAddress.TryGetValue(host, out preferred)) return 0;
            return Math.Max(0, Array.IndexOf(ips, preferred));
        }
    }

    // force=false: kayıtlı yöntem hâlâ çalışıyorsa dokunmaz
    static void Tune(bool force)
    {
        DateTime asked = DateTime.Now;
        lock (TuneLock)
        {
            if (lastTune > asked) return;                                           // beklerken başkası yaptı
            if (force && (DateTime.Now - lastTune).TotalSeconds < 20) return;       // çok sık deneme
            string host = TestHost;
            string[] ips = Resolve(host);
            if (ips == null) { LogOnce("tunedns", 60, "[!] " + host + " adresi bulunamadı. İnternet bağlantısı var mı?"); return; }
            string ip = ips[0];
            if (!force)
            {
                for (int t = 0; t < 2; t++)
                {
                    int r = Probe(host, ips[t % ips.Length], Strategies[Learned]);
                    if (r >= 0)
                    {
                        SaveLearned(Learned);
                        Log("[+] Bağlantı hazır · yöntem: " + Strategies[Learned] + " · " + r + " ms");
                        lastTune = DateTime.Now;
                        return;
                    }
                    if (r == -1) break;        // engellendi: aşağıda hepsi aynı anda denenir
                    if (t == 1) { LogOnce("tunenet", 60, "[!] İnternete ulaşılamıyor. Bağlantı gelince kendiliğinden devam edecek."); return; }
                }
            }
            Log("[i] " + Strategies[Learned] + " yöntemi bu hatta geçemedi. Tüm yöntemler deneniyor...");
            int[] ms = ProbeAll(host, ip, Strategies);
            int best = PickBest(ms, host, ip);
            if (best < 0 && ips.Length > 1)
            {
                ms = ProbeAll(host, ips[1], Strategies);
                best = PickBest(ms, host, ips[1]);
            }
            lastTune = DateTime.Now;
            if (best >= 0) { SaveLearned(best); Log("[+] Bağlantı hazır · yöntem: " + Strategies[best] + " · " + ms[best] + " ms"); }
            else LogOnce("tunefail", 60, "[!] Hiçbir yöntem bu hatta geçemedi. Arayüzden \"Bağlantıyı test et\" ile rapor alıp bize gönder.");
        }
    }

    static List<int> BuildOrder(string host)
    {
        List<int> order = new List<int>();
        if (Mode != "auto")
        {
            int i = Array.IndexOf(Strategies, Mode);
            order.Add(i < 0 ? 0 : i);
            return order;
        }
        if ((DateTime.Now - stateChecked).TotalSeconds > 10) LoadLearned();   // bağlantı testi yeni yöntem yazmış olabilir
        lock (HostLearned)
        {
            ExpireHostFailures(host);
            HashSet<int> dead;
            HostDead.TryGetValue(host, out dead);
            int h;
            if (HostLearned.TryGetValue(host, out h) && (dead == null || !dead.Contains(h))) order.Add(h);
            // Google Cloud (*.dl2.discordapp.net) TCP URG/OOB baytını reddettiği için önce OOB'siz yöntemler denenir
            if (host.EndsWith(".dl2.discordapp.net") && Strategies[Learned].Contains("oob"))
            {
                foreach (string fb in new string[] { "splitsni", "split2", "tlsrec", "tlsrecmid", "tlsrec2", "splitdis", "disordertls", "recfrag", "multi" })
                {
                    int fi = Array.IndexOf(Strategies, fb);
                    if (fi >= 0 && (dead == null || !dead.Contains(fi)) && !order.Contains(fi)) order.Add(fi);
                }
            }
            if (dead == null || !dead.Contains(Learned)) { if (!order.Contains(Learned)) order.Add(Learned); }
            // RedBox için bildirilen iki baytlık bölmeyi güncelleme uçlarında
            // çalışan ilk tercihin hemen ardından dene.
            if (IsUpdateHost(host))
            {
                int split = Array.IndexOf(Strategies, "split2");
                if (split >= 0 && (dead == null || !dead.Contains(split)) && order.IndexOf(split) != 0)
                {
                    order.Remove(split);
                    order.Insert(Math.Min(1, order.Count), split);
                }
            }
            if (order.Count == 0)
            {
                if (dead != null)
                {
                    for (int idx = 0; idx < Strategies.Length; idx++)
                        if (!dead.Contains(idx)) { order.Add(idx); break; }
                    if (order.Count == 0) { dead.Clear(); order.Add(Learned); }
                }
                else order.Add(Learned);
            }
            if (IsUpdateHost(host))
            {
                int insertAt = Math.Min(2, order.Count);
                foreach (int id in new int[] { NativeUpdate, PackedUpdate })
                    if (!order.Contains(id) && (dead == null || !dead.Contains(id)))
                        order.Insert(insertAt++, id);
            }
        }
        return order;
    }

    // TCP okuma sınırı, TLS kayıt sınırı ve el sıkışma mesajı sınırı farklıdır.
    // Yalnızca tam bir ClientHello kabul et; eksik/taşan iletileri aktarma.
    static byte[] ReadClientHello(Stream input, byte[] hdr)
    {
        const int limit = 16384;
        using (MemoryStream hello = new MemoryStream())
        {
            for (int record = 0; record < 32; record++)
            {
                byte[] h = record == 0 ? hdr : new byte[5];
                if (!ReadExact(input, h, 0, 5) || h[0] != 22 || h[1] != 3) return null;
                int n = (h[3] << 8) | h[4];
                if (n == 0 || n + hello.Length > limit) return null;
                byte[] part = new byte[n];
                if (!ReadExact(input, part, 0, n)) return null;
                hello.Write(part, 0, n);
                if (hello.Length < 4) continue;
                byte[] data = hello.GetBuffer();
                int expected = 4 + (data[1] << 16) + (data[2] << 8) + data[3];
                if (data[0] != 1 || expected < 40 || expected > limit || hello.Length > expected) return null;
                if (hello.Length == expected)
                {
                    hdr[3] = (byte)(expected >> 8); hdr[4] = (byte)expected;
                    return hello.ToArray();
                }
            }
        }
        return null;
    }

    // ================= bağlantı =================
    static void Handle(object o)
    {
        TcpClient client = (TcpClient)o;
        Socket server = null;
        string host = "?";
        try
        {
            client.NoDelay = true;
            client.ReceiveTimeout = 10000;
            NetworkStream cs = client.GetStream();
            byte[] hdr = new byte[5];
            byte[] body = ReadClientHello(cs, hdr);
            if (body == null) { client.Close(); return; }
            int recLen = body.Length;
            client.ReceiveTimeout = 0;

            int nameOff, nameLen;
            host = ParseSni(body, out nameOff, out nameLen);
            if (host == null) { client.Close(); return; }
            if (!IsAllowed(host)) { LogOnce("deny" + host, 600, "[i] " + host + " Discord/Roblox adresi değil, geri çevrildi."); client.Close(); return; }
            string svc = ServiceOf(host);
            Stopwatch sw = Stopwatch.StartNew();

            string[] ips = Resolve(host);
            if (ips == null || ips.Length == 0)
            {
                LogOnce("res" + host, 60, "[!] " + svc + ": " + host + " adresi bulunamadı (DNS). İnternet bağlantını kontrol et.");
                client.Close(); return;
            }

            if (IsUpdateHost(host))
                LogOnce("hello" + host + recLen, 15, "[i] " + host + " · TLS ClientHello " + recLen + " bayt · DNS adres sayısı " + ips.Length);
            List<int> order = BuildOrder(host);
            bool updateHost = Mode == "auto" && IsUpdateHost(host);
            byte[] first = null; int firstLen = 0;
            int used = -1, ipIdx = updateHost ? UpdateStartIndex(host, ips) : 0, noConnect = 0;
            int attempts = 0;
            int addressAttempts = 0;
            bool relooked = false, tuned = false;
            List<int> blocked = new List<int>();
            for (int k = 0; server == null; )
            {
                if (k >= order.Count)
                {
                    if (Mode != "auto") break;
                    if (!tuned)
                    {
                        // bilinen yöntem geçemedi: hepsini aynı anda dene, kazananı kullan
                        tuned = true;
                        if (!updateHost) Tune(true);
                        if (!order.Contains(Learned) && !IsDeadForHost(host, Learned)) { order.Add(Learned); continue; }
                    }
                    int nextIdx = -1;
                    for (int i = 0; i < Strategies.Length && nextIdx < 0; i++) if (!order.Contains(i) && !IsDeadForHost(host, i)) nextIdx = i;
                    if (nextIdx < 0 || sw.ElapsedMilliseconds > 20000) break;
                    order.Add(nextIdx);
                }
                if (noConnect >= Math.Min(ips.Length, updateHost ? 5 : 3))
                {
                    // kayıtlı IP'lere ulaşılamadı: IP değişmiş olabilir, bir kez taze DNS sorgusuyla tekrar dene
                    if (relooked) break;
                    relooked = true;
                    string[] fresh = Lookup(host, 1);
                    if (fresh == null || fresh.Length == 0 || string.Join(",", fresh) == string.Join(",", ips)) break;
                    ips = fresh; ipIdx = 0; noConnect = 0; addressAttempts = 0;
                }
                if (updateHost && attempts > 0)
                {
                    if (client.Client.Poll(0, SelectMode.SelectRead) && client.Client.Available == 0)
                    {
                        LogOnce("gone" + host, 10, "[i] " + host + " · istemci beklemeyi bıraktı · " + sw.ElapsedMilliseconds + " ms");
                        client.Close();
                        return;
                    }
                    if (sw.ElapsedMilliseconds >= 11000) break;
                }
                attempts++;
                TryResult r = TryStrategy(ips[ipIdx % ips.Length], MethodName(order[k]), hdr, body, nameOff, nameLen, IsUpdateHost(host), out server, out first, out firstLen, host);
                if (r == TryResult.Ok) {
                    used = order[k];
                    if (updateHost) LogOnce("winner" + host, 10, "[i] " + host + " · adres " + (ipIdx % ips.Length + 1) + "/" + ips.Length + " · deneme " + attempts);
                    break;
                }
                ipIdx++;
                addressAttempts++;
                if (r == TryResult.NoConnect) noConnect++;
                else noConnect = 0;
                // Güncellemede ilk yöntemi en fazla beş farklı adreste doğrula.
                if (updateHost && k == 0 && addressAttempts < Math.Min(5, ips.Length)
                    && sw.ElapsedMilliseconds < 2100) continue;
                if (r == TryResult.NoConnect) continue;
                blocked.Add(order[k]);
                k++;
            }
            if (server == null)
            {
                // Sonraki istekte güncel DNS yanıtı al. Başka bağlantının yenilediği kaydı silme.
                if (updateHost)
                {
                    lock (Cache)
                    {
                        CacheEntry entry;
                        if (Cache.TryGetValue(host, out entry) && Object.ReferenceEquals(entry.Ips, ips))
                            Cache.Remove(host);
                    }
                }
                if (blocked.Count == 0) LogOnce("down" + host, 30, "[!] " + svc + ": " + host + " sunucusuna ulaşılamıyor. İnternet kesik olabilir.");
                else LogOnce("blk" + host, 30, "[!] " + svc + ": " + host + " istemci bağlantısı kurulamadı (" + attempts + " deneme).");
                client.Close();
                return;
            }
            if (Mode == "auto")
            {
                bool switchGlobal;
                lock (HostLearned)
                {
                    HostLearned[host] = used;
                    switchGlobal = false;
                    if (updateHost) UpdateAddress[host] = ips[ipIdx % ips.Length];
                    else
                    {
                        FailStreak[used] = 0;
                        foreach (int b in blocked) FailStreak[b]++;
                        switchGlobal = blocked.Contains(Learned) && FailStreak[Learned] >= 2;
                    }
                }
                if (switchGlobal) SaveLearned(used);
            }

            Log("[+] " + svc + ": " + host + " bağlandı · " + MethodName(used) + " · " + sw.ElapsedMilliseconds + " ms");
            server.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.KeepAlive, true);
            client.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.KeepAlive, true);
            NetworkStream ss = new NetworkStream(server, true);
            cs.Write(first, 0, firstLen);
            Socket cliSock = client.Client;
            Socket srvSock = server;
            Thread up = new Thread(delegate () { Pump(cs, ss, srvSock, cliSock); }, 256 * 1024);
            up.IsBackground = true;
            up.Start();
            long downBytes = Pump(ss, cs, cliSock, srvSock);
            up.Join(2000);
            if (Mode == "auto" && downBytes <= 0 && (updateHost || sw.ElapsedMilliseconds < 2000))
            {
                lock (HostLearned)
                {
                    if (HostLearned.ContainsKey(host) && HostLearned[host] == used) HostLearned.Remove(host);
                    HashSet<int> dead;
                    if (!HostDead.TryGetValue(host, out dead)) { dead = new HashSet<int>(); HostDead[host] = dead; }
                    dead.Add(used);
                    if (!HostDeadUntil.ContainsKey(host)) HostDeadUntil[host] = DateTime.UtcNow.AddSeconds(60);
                    if (updateHost)
                    {
                        string current;
                        if (UpdateAddress.TryGetValue(host, out current) && current == ips[ipIdx % ips.Length])
                            UpdateAddress[host] = ips[(ipIdx + 1) % ips.Length];
                    }
                    else FailStreak[used]++;
                }
                LogOnce("rst" + host + used, 30, "[!] " + svc + ": " + host + " bağlantı sonrası kesildi (" + MethodName(used) + "), sıradaki yöntem denenecek.");
            }
        }
        catch (Exception ex)
        {
            if (host != null && IsUpdateHost(host))
                LogOnce("handle" + host, 15, "[!] " + host + " · aktarım kesildi · " + ex.GetType().Name);
        }
        try { client.Close(); } catch { }
        try { if (server != null) server.Close(); } catch { }
    }

    static long Pump(Stream from, Stream to, Socket toSock, Socket fromSock)
    {
        byte[] buf = new byte[64 * 1024];
        long total = 0;
        bool clean = false;
        try
        {
            int n;
            while ((n = from.Read(buf, 0, buf.Length)) > 0) { to.Write(buf, 0, n); total += n; }
            clean = true;
        }
        catch { }
        if (clean)
        {
            try { toSock.Shutdown(SocketShutdown.Send); } catch { }
        }
        else
        {
            try { toSock.Close(); } catch { }
            try { fromSock.Close(); } catch { }
        }
        return total;
    }

    // ================= bağlantı testi (rapor) =================
    static void Out(string s) { Console.WriteLine(s); Console.Out.Flush(); }

    static string ResultText(int ms) { return ms >= 0 ? "çalışıyor · " + ms + " ms" : ms == -2 ? "sunucuya ulaşılamadı" : "geçemedi"; }

    // Operatör adı: Cloudflare'in trace sayfası + DNS üzerinden AS adı. IP adresi rapora yazılmaz.
    static string FindIsp()
    {
        try
        {
            string trace = null;
            foreach (string ip in new string[] { "1.1.1.1", "1.0.0.1" })
            {
                try
                {
                    HttpWebRequest req = (HttpWebRequest)WebRequest.Create("https://" + ip + "/cdn-cgi/trace");
                    req.Timeout = 2500; req.Proxy = null;
                    using (WebResponse resp = req.GetResponse())
                    using (StreamReader sr = new StreamReader(resp.GetResponseStream())) trace = sr.ReadToEnd();
                    break;
                }
                catch { }
            }
            if (trace == null) return null;
            string my = null;
            foreach (string l in trace.Split('\n')) if (l.StartsWith("ip=")) my = l.Substring(3).Trim();
            IPAddress a;
            if (my == null || !IPAddress.TryParse(my, out a) || a.AddressFamily != AddressFamily.InterNetwork) return null;
            byte[] b = a.GetAddressBytes();
            string[] t = Lookup(b[3] + "." + b[2] + "." + b[1] + "." + b[0] + ".origin.asn.cymru.com", 16);
            if (t == null || t.Length == 0) return null;
            string asn = t[0].Split('|')[0].Trim().Split(' ')[0];
            string[] d = Lookup("AS" + asn + ".asn.cymru.com", 16);
            if (d == null || d.Length == 0) return "AS" + asn;
            string[] f = d[0].Split('|');
            return f[f.Length - 1].Trim() + " (AS" + asn + ")";
        }
        catch { return null; }
    }

    // Dönüş: 0 sorun yok, 5 internet yok, 6 engel aşılamadı / eksik
    public static string[] CompareUpdateTls()
    {
        const string host = "updates.discord.com";
        string[] ips = Resolve(host);
        List<string> rows = new List<string>();
        if (ips == null || ips.Length == 0) return new string[] { "DNS yanıtı alınamadı." };
        foreach (SslProtocols protocol in new SslProtocols[] { SslProtocols.Tls12, (SslProtocols)12288 })
        {
            if ((ProbeProtocols & protocol) == 0) continue;
            string label = protocol == SslProtocols.Tls12 ? "TLS 1.2" : "TLS 1.3";
            int direct = ProbeWithProtocol(host, ips[0], Strategies[Learned], protocol);
            int local = ProbeWithProtocol(host, "127.0.0.1", "plain", protocol);
            rows.Add(label + " HEAD · doğrudan test (" + Strategies[Learned] + ", adres 1): " + ResultText(direct)
                + " · yerel proxy: " + ResultText(local));
        }
        return rows.ToArray();
    }

    public static int Diagnose(string logPath, string services)
    {
        Init("auto", logPath);
        LogPath = null;      // test satırları bağlantı geçmişine karışmasın
        bool discord = services.Contains("Discord"), roblox = services.Contains("Roblox");
        if (!discord && !roblox) discord = roblox = true;

        Out("# İnternet ve DNS");
        int n = Resolvers.Length;
        int[] dns = new int[n];
        Thread[] ts = new Thread[n];
        for (int i = 0; i < n; i++)
        {
            int k = i;
            ts[i] = new Thread(delegate ()
            {
                Stopwatch sw = Stopwatch.StartNew();
                try { int ttl; dns[k] = QueryOne(k, "discord.com", 1, out ttl).Length > 0 ? (int)sw.ElapsedMilliseconds : -1; }
                catch { dns[k] = -1; }
            });
            ts[i].IsBackground = true; ts[i].Start();
        }
        foreach (Thread t in ts) t.Join();
        int dnsOk = 0, cfOk = 0;
        for (int i = 0; i < n; i++)
        {
            if (dns[i] >= 0) { dnsOk++; if (i < CloudflareCount) cfOk++; }
            Out((dns[i] >= 0 ? "[+] " : "[i] ") + ResolverNames[i] + ": " + (dns[i] >= 0 ? dns[i] + " ms" : "cevap yok"));
        }
        for (int i = 0; i < n; i++) if (dns[i] >= 0) { GoodResolver = i; break; }
        string isp = dnsOk > 0 ? FindIsp() : null;
        Out("[i] Operatör: " + (isp ?? "öğrenilemedi"));
        if (dnsOk > 0 && cfOk == 0) Out("[i] Cloudflare DNS bu hatta kapalı. Sorun değil, yedek DNS kullanılıyor.");

        string host = discord ? "discord.com" : "www.roblox.com";
        string[] ips = Resolve(host);
        if (ips == null || ips.Length == 0) { Out("[!] " + host + " adresi bulunamadı. İnternet bağlantını kontrol et."); return 5; }

        Out("# Engel kontrolü");
        Out("[i] Windows test protokolleri: " + (ProbeProtocols == SslProtocols.Tls12 ? "TLS 1.2" : "TLS 1.2 / 1.3"));
        int plain = Probe(host, ips[0], "plain");
        if (plain == -2 && ips.Length == 1) { Out("[!] " + host + " sunucusuna ulaşılamıyor."); return 5; }
        Out(plain >= 0 ? "[i] Bu hatta " + host + " şu an engelli görünmüyor (" + plain + " ms)."
                       : "[i] " + host + " doğrudan HTTPS denemesi başarısız. Yöntemler deneniyor.");

        Out("# Yöntemler");
        int[] ms = ProbeAll(host, ips[0], Strategies);
        int best = PickBest(ms, host, ips[0]);
        if (best < 0 && ips.Length > 1)
        {
            Out("[i] İlk adreste doğrulama başarısız. İkinci adresin sonuçları gösteriliyor.");
            ms = ProbeAll(host, ips[1], Strategies);
            best = PickBest(ms, host, ips[1]);
        }
        for (int i = 0; i < Strategies.Length; i++) Out((ms[i] >= 0 ? "[+] " : "[i] ") + Strategies[i] + ": " + ResultText(ms[i]));
        if (best < 0)
        {
            Out("# Sonuç");
            Out("[!] Hiçbir yöntem bu hatta geçemedi. Raporu kopyalayıp GitHub'da bize gönder, hattın için yöntem ekleyelim.");
            return 6;
        }

        Out("# HTTPS erişim testleri (" + Strategies[best] + " ile)");
        List<string> hosts = new List<string>();
        if (discord) hosts.AddRange(new string[] { "discord.com", "updates.discord.com", "stable.dl2.discordapp.net", "gateway.discord.gg", "cdn.discordapp.com", "media.discordapp.net" });
        if (roblox) hosts.AddRange(new string[] { "www.roblox.com", "auth.roblox.com", "gamejoin.roblox.com" });
        int bad = 0;
        foreach (string h in hosts)
        {
            string[] hi = Resolve(h);
            if (hi != null && hi.Length == 0) hi = null;
            string used = Strategies[best];
            int r = hi == null ? -2 : Probe(h, hi[0], used);
            if (r < 0 && hi != null && hi.Length > 1) r = Probe(h, hi[hi.Length - 1], used);
            string note = "";
            if (r < 0 && hi != null && used.Contains("oob"))
            {
                foreach (string fb in new string[] { "splitsni", "split2", "tlsrec", "tlsrecmid", "tlsrec2", "splitdis", "disordertls", "disordersni", "disorder", "recfrag", "multi", "frag", "plain" })
                {
                    int rf = Probe(h, hi[0], fb);
                    if (rf >= 0) { r = rf; note = " (" + fb + ")"; break; }
                }
            }
            if (r < 0) bad++;
            Out((r >= 0 ? "[+] " : "[!] ") + ServiceOf(h) + " · " + h + ": " + ResultText(r) + note);
        }
        Out("# Sonuç");
        SaveLearned(best);
        if (bad == 0) Out("[+] HTTPS erişim testleri geçti. Testte seçilen yöntem: " + Strategies[best]);
        else Out("[!] " + bad + " adrese bağlanılamadı. Birkaç dakika sonra tekrar dene; sürerse raporu bize gönder.");
        if (discord) Out("[i] Test, Discord masaüstü istemcisinin açılışını ve güncellemesini doğrulamaz. Canlı bağlantı hataları günlükte yer alır.");
        return bad == 0 ? 0 : 6;
    }
}
