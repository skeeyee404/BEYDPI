# Local integration test. Requires PowerShell 7 and a TLS 1.3-capable OS.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Add-Type -Path (Join-Path $root 'beydpi-proxy.cs') -CompilerOptions '/nowarn:SYSLIB0014,SYSLIB0039'
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Net.Security;
using System.Reflection;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Threading;

public static class LiveTlsFlight {
    public static void CheckRetry(Type proxy, X509Certificate2 cert, int failures) {
        const string host = "updates.discord.com";
        const BindingFlags flags = BindingFlags.NonPublic | BindingFlags.Static;
        var cache = (System.Collections.IDictionary)proxy.GetField("Cache", flags).GetValue(null);
        Type entryType = proxy.GetNestedType("CacheEntry", BindingFlags.NonPublic);
        object entry = Activator.CreateInstance(entryType);
        string[] ips = new string[failures + 1];
        for (int i = 0; i < failures; ++i) ips[i] = "127.0.0." + (i + 2);
        ips[failures] = "127.0.0.1";
        entryType.GetField("Ips").SetValue(entry, ips);
        ((System.Collections.IDictionary)proxy.GetField("UpdateAddress", flags).GetValue(null)).Clear();
        ((System.Collections.IDictionary)proxy.GetField("HostLearned", flags).GetValue(null)).Clear();
        entryType.GetField("Expires").SetValue(entry, DateTime.Now.AddMinutes(1));
        cache[host] = entry;
        var backend = new TcpListener(IPAddress.Loopback, 0);
        var front = new TcpListener(IPAddress.Loopback, 0);
        backend.Start();
        int port = ((IPEndPoint)backend.LocalEndpoint).Port;
        var broken = new TcpListener[failures];
        for (int i = 0; i < failures; ++i) broken[i] = new TcpListener(IPAddress.Parse("127.0.0." + (i+2)), port);
        string[] strategies = (string[])proxy.GetField("Strategies", flags).GetValue(null);
        int preferred = Array.IndexOf(strategies, "tlsrec");
        proxy.GetField("Learned", flags).SetValue(null, preferred);
        try {
            foreach (var listener in broken) listener.Start();
            front.Start();
            proxy.GetField("TargetPort").SetValue(null, port);
            var worker = System.Threading.Tasks.Task.Run(delegate {
                proxy.GetMethod("Handle", flags).Invoke(null, new object[] {front.AcceptTcpClient()});
            });
            var upstream = System.Threading.Tasks.Task.Run(delegate {
                foreach (var listener in broken) using (var first = listener.AcceptTcpClient()) {
                    first.ReceiveTimeout = 4000;
                    if (first.GetStream().ReadByte() != 22) throw new IOException("Missing hello");
                    first.Client.LingerState = new LingerOption(true, 0);
                }
                using (var second = backend.AcceptTcpClient())
                using (var tls = new SslStream(second.GetStream())) {
                    second.ReceiveTimeout = 5000;
                    tls.AuthenticateAsServer(cert, false, SslProtocols.Tls12, false);
                    if (tls.ReadByte() != 42) throw new IOException("Missing request");
                    tls.WriteByte(43);
                }
            });
            using (var client = new TcpClient("127.0.0.1", ((IPEndPoint)front.LocalEndpoint).Port))
            using (var tls = new SslStream(client.GetStream(), false, delegate { return true; })) {
                client.ReceiveTimeout = 10000;
                tls.AuthenticateAsClient(host, null, SslProtocols.Tls12, false);
                tls.WriteByte(42);
                if (tls.ReadByte() != 43) throw new IOException("Missing response");
            }
            if (!upstream.Wait(6000) || !worker.Wait(6000)) throw new TimeoutException();
            var addresses = (System.Collections.IDictionary)proxy.GetField("UpdateAddress", flags).GetValue(null);
            if ((string)addresses[host] != "127.0.0.1") throw new Exception("Address not learned");
            var learned = (System.Collections.IDictionary)proxy.GetField("HostLearned", flags).GetValue(null);
            if ((int)learned[host] != preferred) throw new Exception("Changed working method before last address");
            Console.WriteLine("PASS original method and payload after resets: " + failures);
        } finally {
            front.Stop();
            foreach (var listener in broken) listener.Stop();
            backend.Stop();
            cache.Remove(host);
        }
    }
    sealed class Bridge : Stream {
        readonly Type proxy; readonly string strategy;
        Socket socket; NetworkStream stream; byte[] buffered; int offset;
        public Bridge(Type p, string s) { proxy = p; strategy = s; }
        public override void Write(byte[] b, int start, int count) {
            if (stream != null) { stream.Write(b, start, count); return; }
            if (count < 6 || b[start] != 22 || ((b[start+3] << 8) | b[start+4]) != count - 5)
                throw new Exception("Unexpected ClientHello");
            byte[] hdr = new byte[5], body = new byte[count-5];
            Array.Copy(b, start, hdr, 0, 5); Array.Copy(b, start+5, body, 0, body.Length);
            byte[] name = Encoding.ASCII.GetBytes("test.local");
            int pos = -1;
            for (int i=0; i+name.Length<=body.Length && pos<0; i++) {
                int j=0; while (j<name.Length && body[i+j]==name[j]) j++;
                if (j==name.Length) pos=i;
            }
            if (pos<0) throw new Exception("SNI missing");
            object[] args = {"127.0.0.1", strategy, hdr, body, pos, name.Length, true, null, null, 0, "test.local"};
            object result = proxy.GetMethod("TryStrategy", BindingFlags.NonPublic|BindingFlags.Static).Invoke(null,args);
            if (result.ToString() != "Ok") throw new IOException("Strategy failed: " + strategy);
            socket = (Socket)args[7]; buffered = (byte[])args[8];
            stream = new NetworkStream(socket, true);
        }
        public override int Read(byte[] b, int start, int count) {
            if (offset < buffered.Length) {
                int n=Math.Min(count,buffered.Length-offset); Array.Copy(buffered,offset,b,start,n); offset+=n; return n;
            }
            return stream.Read(b,start,count);
        }
        public override bool CanRead { get { return true; } }
        public override bool CanWrite { get { return true; } }
        public override bool CanSeek { get { return false; } }
        public override long Length { get { throw new NotSupportedException(); } }
        public override long Position { get { throw new NotSupportedException(); } set { throw new NotSupportedException(); } }
        public override void Flush() { if (stream != null) stream.Flush(); }
        public override long Seek(long x, SeekOrigin o) { throw new NotSupportedException(); }
        public override void SetLength(long x) { throw new NotSupportedException(); }
        protected override void Dispose(bool d) { if (d && stream != null) stream.Dispose(); base.Dispose(d); }
    }
    public static void Check(Type proxy, X509Certificate2 cert, SslProtocols protocol, string strategy) {
        TcpListener listener = new TcpListener(IPAddress.Loopback, 0); listener.Start();
        proxy.GetField("TargetPort").SetValue(null, ((IPEndPoint)listener.LocalEndpoint).Port);
        Exception serverError = null;
        Thread server = new Thread(delegate() {
            try {
                using (TcpClient c=listener.AcceptTcpClient())
                using (SslStream ssl=new SslStream(c.GetStream())) {
                    c.ReceiveTimeout=c.SendTimeout=10000;
                    ssl.AuthenticateAsServer(cert, false, protocol, false);
                    int v=ssl.ReadByte(); if (v!=42) throw new IOException("Bad request");
                    ssl.WriteByte(43);
                }
            } catch (Exception e) { serverError=e; }
        });
        server.IsBackground=true; server.Start();
        try {
            using (Bridge bridge=new Bridge(proxy,strategy))
            using (SslStream ssl=new SslStream(bridge,false,delegate { return true; })) {
                ssl.AuthenticateAsClient("test.local",null,protocol,false);
                ssl.WriteByte(42); if (ssl.ReadByte()!=43) throw new IOException("Bad response");
            }
        } catch (Exception e) {
            listener.Stop(); server.Join(2000);
            throw new Exception("Client: " + e + " Server: " + serverError, e);
        } finally { listener.Stop(); server.Join(12000); }
        if (serverError!=null) throw serverError;
        Console.WriteLine("PASS " + protocol + " " + strategy);
    }
}
'@
$log = [IO.Path]::GetTempFileName()
[BeyProxy].GetField('LogPath', [Reflection.BindingFlags]'NonPublic,Static').SetValue($null, $log)
$rsa = [Security.Cryptography.RSA]::Create(2048)
try {
    $request = [Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=test.local', $rsa, [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $temporary = $request.CreateSelfSigned([DateTimeOffset]::Now.AddMinutes(-1), [DateTimeOffset]::Now.AddHours(1))
    try {
        $pfx = $temporary.Export([Security.Cryptography.X509Certificates.X509ContentType]::Pfx, 'local-test')
        $cert = [Security.Cryptography.X509Certificates.X509Certificate2]::new($pfx, 'local-test', [Security.Cryptography.X509Certificates.X509KeyStorageFlags]::UserKeySet)
    } finally { $temporary.Dispose() }
    try {
        foreach ($count in 1,4) { [LiveTlsFlight]::CheckRetry([BeyProxy], $cert, $count) }
        foreach ($protocol in [Security.Authentication.SslProtocols]::Tls12, [Security.Authentication.SslProtocols]::Tls13) {
            foreach ($strategy in 'plain', 'packed', 'tlsrec', 'tlsrecmid', 'split2') {
                [LiveTlsFlight]::Check([BeyProxy], $cert, $protocol, $strategy)
            }
        }
    } finally { $cert.Dispose() }
} finally {
    $rsa.Dispose()
    Get-Content -LiteralPath $log | Write-Output
    Remove-Item -LiteralPath $log -Force
}
