[CmdletBinding(DefaultParameterSetName = 'Access')]
param(
    [Parameter(ParameterSetName = 'Access')]
    [switch]$NoBrowser,

    [Parameter(Mandatory, ParameterSetName = 'Stop')]
    [switch]$Stop,

    [Parameter(Mandatory, ParameterSetName = 'Credential')]
    [ValidateSet('Grafana', 'ArgoCD')]
    [string]$Credential
)

$ErrorActionPreference = 'Stop'
$stopEventName = 'Local\FinGuard.EKS.Stop'
if ($Stop) {
    try {
        $event = [Threading.EventWaitHandle]::OpenExisting($stopEventName)
    } catch [Threading.WaitHandleCannotBeOpenedException] {
        Write-Host 'No FinGuard access session is running.'
        return
    }
    try {
        [void]$event.Set()
        Write-Host 'FinGuard shutdown requested.'
    } finally { $event.Dispose() }
    return
}

$kubectl = Join-Path $env:USERPROFILE 'kube-tools\kubectl.exe'
$kubeconfig = Join-Path $env:USERPROFILE '.kube\finguard-local'
$env:AWS_REGION = 'eu-west-2'
$env:AWS_DEFAULT_REGION = 'eu-west-2'
$env:AWS_PAGER = ''
$transient = 'TLS handshake timeout|timed? ?out|timeout|deadline exceeded|connection reset|forcibly closed|connection refused|could not connect|unable to connect|unexpected EOF|lost connection|error forwarding port|unable to upgrade connection'
$stopEvent = $null
$attempts = 4

function Invoke-Kube {
    param([string[]]$Arguments, [switch]$Secret)

    # Windows PowerShell wraps native stderr in ErrorRecord objects.
    $ErrorActionPreference = 'Continue'
    $result = & $kubectl --kubeconfig $kubeconfig --request-timeout=12s @Arguments 2>&1
    $status = $LASTEXITCODE
    if ($status -ne 0) {
        $detail = ($result | Where-Object { $_ -is [Management.Automation.ErrorRecord] } | ForEach-Object { $_.ToString() }) -join ' '
        if ($Secret -and $detail -notmatch $transient -and $detail -notmatch '\(NotFound\)') {
            throw 'Could not read the requested Secret field. Check Kubernetes permissions.'
        }
        throw "kubectl exited $status. $detail"
    }
    return ($result | Where-Object { $_ -isnot [Management.Automation.ErrorRecord] } | Out-String).Trim()
}

function Invoke-WithRetry {
    param([string]$Operation, [scriptblock]$Action)

    for ($attempt = 1; $attempt -le $attempts; $attempt++) {
        if ($stopEvent -and $stopEvent.WaitOne(0)) { throw [OperationCanceledException]::new('FinGuard shutdown requested.') }
        try {
            return & $Action
        } catch [OperationCanceledException] {
            throw
        } catch {
            $detail = $_.Exception.Message
            if ($detail -notmatch $transient -or $attempt -eq $attempts) {
                throw "$Operation failed after $attempt attempt(s). $detail"
            }
            $delay = [int][Math]::Pow(2, $attempt - 1)
            Write-Warning "$Operation attempt $attempt failed. $detail Retrying in $delay seconds."
            if ($stopEvent) {
                if ($stopEvent.WaitOne($delay * 1000)) { throw [OperationCanceledException]::new('FinGuard shutdown requested.') }
            } else { Start-Sleep -Seconds $delay }
        }
    }
}

function Get-SecretField {
    param([string]$Namespace, [string]$Name, [string]$Field)
    $selector = 'jsonpath={.data.' + $Field.Replace('.', '\.') + '}'
    return Invoke-Kube -Arguments @('-n', $Namespace, 'get', 'secret', $Name, '-o', $selector) -Secret
}

if (-not (Test-Path -LiteralPath $kubectl -PathType Leaf)) { throw "Verified kubectl is missing at $kubectl." }
if (-not (Test-Path -LiteralPath $kubeconfig -PathType Leaf)) { throw "FinGuard kubeconfig is missing at $kubeconfig." }
$client = & $kubectl version --client -o json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or $client.clientVersion.gitVersion -ne 'v1.32.0') { throw "Expected kubectl v1.32.0 at $kubectl." }

$cluster = & aws eks describe-cluster --name finguard-dev --region $env:AWS_REGION --query 'cluster.{status:status,endpoint:endpoint,ca:certificateAuthority.data}' --output json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or $cluster.status -ne 'ACTIVE') { throw 'AWS could not confirm an ACTIVE finguard-dev cluster. Check your AWS session.' }
$configuration = Invoke-Kube -Arguments @('config', 'view', '--minify', '-o', 'json') | ConvertFrom-Json
$contextCluster = $configuration.clusters[0].cluster
$localCa = Invoke-Kube -Arguments @('config', 'view', '--minify', '--raw', '-o', 'jsonpath={.clusters[0].cluster.certificate-authority-data}')
if ($contextCluster.server -ne $cluster.endpoint -or $localCa -ne $cluster.ca -or
    $contextCluster.'insecure-skip-tls-verify' -or $contextCluster.'tls-server-name' -or $contextCluster.'proxy-url') {
    throw ('Refresh the FinGuard kubeconfig from AWS: aws eks update-kubeconfig --name finguard-dev --region eu-west-2 --kubeconfig "{0}"' -f $kubeconfig)
}

if ($Credential) {
    if ($Credential -eq 'Grafana') {
        $user = Invoke-WithRetry 'Read Grafana username' { Get-SecretField monitoring kube-prometheus-stack-grafana admin-user }
        $username = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($user))
        $password = Invoke-WithRetry 'Read Grafana password' { Get-SecretField monitoring kube-prometheus-stack-grafana admin-password }
    } else {
        $username = 'admin'
        $password = Invoke-WithRetry 'Read Argo CD initial admin password' { Get-SecretField argocd argocd-initial-admin-secret password }
    }
    if (-not $username -or -not $password) { throw "$Credential admin credentials are missing from the Kubernetes Secret." }
    $secure = ConvertTo-SecureString ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($password))) -AsPlainText -Force
    return [PSCredential]::new($username, $secure)
}

function Get-ArgoCertificate {
    foreach ($name in @('argocd-server-tls', 'argocd-secret')) {
        try { $encoded = Get-SecretField argocd $name 'tls.crt' }
        catch {
            if ($_.Exception.Message -notmatch '\(NotFound\)') { throw }
            continue
        }
        if ($encoded) {
            $pem = [Text.Encoding]::ASCII.GetString([Convert]::FromBase64String($encoded))
            $leaf = [regex]::Match($pem, '-----BEGIN CERTIFICATE-----\s*([A-Za-z0-9+/=\s]+?)-----END CERTIFICATE-----')
            if (-not $leaf.Success) { throw "The Argo CD TLS certificate in $name is not valid PEM." }
            return ,([Convert]::FromBase64String($leaf.Groups[1].Value))
        }
    }
    throw 'No Argo CD server TLS certificate was found.'
}

# Pin the exact certificate fetched through verified Kubernetes TLS. An unknown
# root is expected for a self-signed leaf. Hostname and validity still apply.
if (-not ('FinGuardLoopbackTls' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Linq;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Cryptography.X509Certificates;
using System.Text;

public static class FinGuardLoopbackTls
{
    public static int GetStatus(int port, string path, byte[] expected)
    {
        using (var client = new TcpClient("127.0.0.1", port))
        {
            client.ReceiveTimeout = 4000;
            client.SendTimeout = 4000;
            RemoteCertificateValidationCallback validate = (sender, certificate, chain, errors) =>
            {
                if (certificate == null || !certificate.GetRawCertData().SequenceEqual(expected) ||
                    (errors & ~SslPolicyErrors.RemoteCertificateChainErrors) != SslPolicyErrors.None)
                    return false;
                using (var leaf = new X509Certificate2(certificate))
                {
                    if (DateTime.Now < leaf.NotBefore || DateTime.Now > leaf.NotAfter)
                        return false;
                }
                if (errors == SslPolicyErrors.None)
                    return true;
                return chain != null && chain.ChainStatus.All(status =>
                    (status.Status & ~(X509ChainStatusFlags.UntrustedRoot | X509ChainStatusFlags.PartialChain))
                        == X509ChainStatusFlags.NoError);
            };
            using (var tls = new SslStream(client.GetStream(), false, validate))
            {
                tls.AuthenticateAsClient("localhost");
                var request = Encoding.ASCII.GetBytes("GET " + path + " HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n");
                tls.Write(request, 0, request.Length);
                using (var reader = new StreamReader(tls, Encoding.ASCII))
                {
                    var line = reader.ReadLine();
                    if (String.IsNullOrEmpty(line) || !line.StartsWith("HTTP/"))
                        throw new IOException("Argo CD did not return an HTTP status over TLS.");
                    return Int32.Parse(line.Split(' ')[1]);
                }
            }
        }
    }
}
'@
}

$services = @(
    [pscustomobject]@{ Name = 'FinGuard'; Namespace = 'finguard'; Service = 'finguard'; Port = 8080; Remote = 80; Probe = '/health'; Url = 'http://localhost:8080' },
    [pscustomobject]@{ Name = 'Grafana'; Namespace = 'monitoring'; Service = 'kube-prometheus-stack-grafana'; Port = 3000; Remote = 80; Probe = '/api/health'; Url = 'http://localhost:3000' },
    [pscustomobject]@{ Name = 'Prometheus'; Namespace = 'monitoring'; Service = 'kube-prometheus-stack-prometheus'; Port = 9090; Remote = 9090; Probe = '/-/ready'; Url = 'http://localhost:9090' },
    [pscustomobject]@{ Name = 'Argo CD'; Namespace = 'argocd'; Service = 'argocd-server'; Port = 8081; Remote = 443; Probe = '/healthz'; Url = 'https://localhost:8081' }
)

function Assert-FreePorts {
    param([int[]]$Ports)
    $occupied = @([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() |
        Where-Object Port -in $Ports | Select-Object -ExpandProperty Port -Unique)
    if ($occupied.Count) { throw "Local port(s) occupied: $($occupied -join ', '). Close the listener you own and retry." }
}

function Test-Forward {
    param($Service)
    if ($Service.Port -eq 8081) {
        $status = [FinGuardLoopbackTls]::GetStatus($Service.Port, $Service.Probe, $argoCertificate)
    } else {
        $request = [Net.HttpWebRequest]::Create("http://127.0.0.1:$($Service.Port)$($Service.Probe)")
        $request.Proxy = $null
        $request.Timeout = 4000
        $request.ReadWriteTimeout = 4000
        $request.AllowAutoRedirect = $false
        $response = $request.GetResponse()
        try {
            $status = [int]$response.StatusCode
            if ($status -eq 200 -and $Service.Port -in 8080, 3000) {
                $reader = [IO.StreamReader]::new($response.GetResponseStream())
                try {
                    $body = $reader.ReadToEnd() | ConvertFrom-Json
                    if (($Service.Port -eq 8080 -and $body.status -ne 'healthy') -or
                        ($Service.Port -eq 3000 -and $body.database -ne 'ok')) {
                        throw "$($Service.Name) reported unhealthy."
                    }
                } finally { $reader.Dispose() }
            }
        } finally { $response.Dispose() }
    }
    if ($status -ne 200) { throw "$($Service.Name) probe returned HTTP $status." }
}

function Get-ForwardError {
    param($Forward)
    return (@(Get-Content -LiteralPath $Forward.Stderr -Tail 4 -ErrorAction SilentlyContinue) -join ' ').Trim()
}

function Stop-Forward {
    param($Forward)
    if (-not $Forward.Process.HasExited) {
        try { $Forward.Process.Kill() } catch [InvalidOperationException] { }
        [void]$Forward.Process.WaitForExit(3000)
    }
    $Forward.Process.Dispose()
}

function Start-Forward {
    param($Service)

    Assert-FreePorts @($Service.Port)
    $stdout = Join-Path $logDirectory "$($Service.Port).out"
    $stderr = Join-Path $logDirectory "$($Service.Port).err"
    $arguments = @(
        '--kubeconfig', ('"' + $kubeconfig + '"'), '-n', $Service.Namespace, 'port-forward',
        '--address', '127.0.0.1', '--pod-running-timeout=20s', "svc/$($Service.Service)", "$($Service.Port):$($Service.Remote)"
    )
    $process = Start-Process -FilePath $kubectl -ArgumentList $arguments -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $forward = [pscustomobject]@{ Process = $process; Stderr = $stderr; Started = [DateTime]::UtcNow; Restarts = 0; FailedProbes = 0 }

    try {
        $deadline = [DateTime]::UtcNow.AddSeconds(25)
        while ([DateTime]::UtcNow -lt $deadline) {
            if ($stopEvent.WaitOne(250)) { throw [OperationCanceledException]::new('FinGuard shutdown requested.') }
            if ($process.HasExited) { throw "kubectl exited ($($process.ExitCode)). $(Get-ForwardError $forward)" }
            if (Select-String -LiteralPath $stdout -SimpleMatch "Forwarding from 127.0.0.1:$($Service.Port)" -Quiet) {
                Test-Forward $Service
                return $forward
            }
        }
        throw "Port-forward startup timed out. $(Get-ForwardError $forward)"
    } catch {
        Stop-Forward $forward
        throw
    }
}

$mutex = [Threading.Mutex]::new($false, 'Local\FinGuard.EKS.Access')
$owned = $false
$logDirectory = $null
$forwards = @{}
try {
    try { $owned = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
    if (-not $owned) { throw 'FinGuard access is already running. Use .\scripts\access-finguard.ps1 -Stop to stop it.' }
    $stopEvent = [Threading.EventWaitHandle]::new($false, [Threading.EventResetMode]::ManualReset, $stopEventName)
    Assert-FreePorts $services.Port
    $logDirectory = Join-Path ([IO.Path]::GetTempPath()) ('finguard-access-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($logDirectory)

    $version = Invoke-WithRetry 'Check EKS connectivity' { Invoke-Kube -Arguments @('get', '--raw', '/version') | ConvertFrom-Json }
    Write-Host "EKS API verified ($($version.gitVersion))."
    [byte[]]$argoCertificate = Invoke-WithRetry 'Read Argo CD TLS certificate' { Get-ArgoCertificate }

    foreach ($service in $services) {
        $forwards[$service.Port] = Invoke-WithRetry "Start $($service.Name)" { Start-Forward $service }
        Write-Host "$($service.Name) $($service.Url)"
    }
    Write-Host 'All four endpoints passed. Press Ctrl+C or run .\scripts\access-finguard.ps1 -Stop.'
    if (-not $NoBrowser) {
        foreach ($service in $services) {
            try { Start-Process $service.Url } catch { Write-Warning "Could not open $($service.Url) in your browser." }
        }
    }

    while (-not $stopEvent.WaitOne(5000)) {
        foreach ($service in $services) {
            $forward = $forwards[$service.Port]
            $failure = $null
            if ($forward.Process.HasExited) {
                $failure = "kubectl exited ($($forward.Process.ExitCode)). $(Get-ForwardError $forward)"
            } else {
                try {
                    Test-Forward $service
                    $forward.FailedProbes = 0
                    if (([DateTime]::UtcNow - $forward.Started).TotalSeconds -ge 60) { $forward.Restarts = 0 }
                } catch {
                    $forward.FailedProbes++
                    if ($forward.FailedProbes -ge 2) { $failure = $_.Exception.Message }
                }
            }
            if (-not $failure) { continue }
            $restart = $forward.Restarts + 1
            if ($restart -gt $attempts -or $failure -match 'Forbidden|Unauthorized|certificate|authentication failed') {
                throw "$($service.Name) forwarding failed persistently. $failure"
            }
            $delay = [int][Math]::Pow(2, $restart - 1)
            Write-Warning "$($service.Name) forwarding failed. $failure Restarting in $delay seconds."
            Stop-Forward $forward
            $forwards.Remove($service.Port)
            if ($stopEvent.WaitOne($delay * 1000)) { break }
            $forwards[$service.Port] = Invoke-WithRetry "Reconnect $($service.Name)" { Start-Forward $service }
            $forwards[$service.Port].Restarts = $restart
        }
    }
} catch [OperationCanceledException] {
    Write-Host 'FinGuard shutdown requested.'
} finally {
    foreach ($forward in $forwards.Values) { Stop-Forward $forward }
    if ($logDirectory) {
        foreach ($service in $services) {
            foreach ($suffix in @('out', 'err')) {
                $path = Join-Path $logDirectory "$($service.Port).$suffix"
                if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
            }
        }
        Remove-Item -LiteralPath $logDirectory
    }
    if ($stopEvent) { $stopEvent.Dispose() }
    if ($owned) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
