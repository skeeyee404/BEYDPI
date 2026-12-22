# Optional network integration test for Windows PowerShell. No hosts or adapter changes.
$ErrorActionPreference = 'Stop'
Add-Type -Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'beydpi-proxy.cs')
Add-Type -TypeDefinition @'
using System;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Threading;
public class LiveManifest {
    public static TcpClient Connect(Type proxy, string log, int method) {
        const BindingFlags flags = BindingFlags.Static | BindingFlags.NonPublic;
        proxy.GetMethod("Init",flags).Invoke(null,new object[]{"auto",log});
        var learned=(System.Collections.IDictionary)proxy.GetField("HostLearned",flags).GetValue(null);
        learned["updates.discord.com"]=method;
        var listener=new TcpListener(IPAddress.Loopback,0);
        listener.Start();
        try {
            var socket=new TcpClient("127.0.0.1",((IPEndPoint)listener.LocalEndpoint).Port);
            var incoming=listener.AcceptTcpClient();
            ThreadPool.QueueUserWorkItem(delegate {proxy.GetMethod("Handle",flags).Invoke(null,new object[]{incoming});});
            socket.ReceiveTimeout=30000;
            return socket;
        } finally {listener.Stop();}
    }
}
'@
$folder = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString()))
$log = Join-Path $folder.FullName 'test.log'
foreach ($method in 2,0) {
    foreach ($app in 'app','phoenix') {
        "Initial preference $method (2=tlsrec, 0=splitsni)"
        $server = 'updates.discord.com'
        $socket = [LiveManifest]::Connect([BeyProxy],$log,$method)
        $ssl = [Net.Security.SslStream]::new($socket.GetStream())
        try {
            $protocol = [Security.Authentication.SslProtocols]::Tls12
            if ($app -eq 'phoenix' -and [Environment]::OSVersion.Version.Build -ge 20348) { $protocol = [Security.Authentication.SslProtocols]12288 }
            $ssl.AuthenticateAsClient($server,$null,$protocol,$true)
            $path = "/distributions/$app/manifests/latest?install_id=0&channel=stable&platform=win&arch=x64"
            $req = [Text.Encoding]::ASCII.GetBytes("GET $path HTTP/1.0|Host: $server|Accept: application/json|Connection: close||".Replace('|',[Environment]::NewLine))
            $ssl.Write($req)
            $reader = [IO.StreamReader]::new($ssl)
            $status = $reader.ReadLine()
            if ($status -notmatch '^HTTP/1\.[01] 200 ') { throw $status }
            while ($reader.ReadLine()) {}
            $json = $reader.ReadToEnd() | ConvertFrom-Json
            if (!$json.full.host_version -or $json.full.url -notlike 'https://*') {throw 'Invalid update list'}
            "PASS $app $($ssl.SslProtocol) $status"
            $learned = [BeyProxy].GetField('HostLearned',[Reflection.BindingFlags]'Static,NonPublic').GetValue($null)
            if (!$learned.ContainsKey([string]$server)) {throw 'No successful route'}
        } finally {
            $ssl.Dispose()
            $socket.Dispose()
            if (Test-Path $log) { Get-Content $log -Encoding UTF8 -Tail 2 }
        }
    }
}
