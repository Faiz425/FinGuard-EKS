[CmdletBinding()]
param([switch]$NoBrowser)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$port = 8080
$previousDb = $env:FINGUARD_DB
$previousBrowser = $env:FINGUARD_NO_BROWSER

Push-Location -LiteralPath $repo
try {
    # A wildcard listener can own localhost even when no loopback listener is listed.
    $listeners = @(netstat.exe -ano | ForEach-Object {
        if ($_ -match '^\s*TCP\s+(\S+):8080\s+(?:0\.0\.0\.0|\[::\]):0\s+\S+\s+(\d+)\s*$') {
            [int]$Matches[2]
        }
    } | Sort-Object -Unique)
    if ($listeners) {
        $owners = foreach ($processId in $listeners) {
            $owner = Get-Process -Id $processId -ErrorAction SilentlyContinue
            if ($owner) { "$($owner.ProcessName) (PID $processId)" } else { "PID $processId" }
        }
        throw "Port $port is already in use by $($owners -join ', '). If FinGuard is already running, open http://localhost:$port. To free the port, stop the service from the terminal or application that started it, then retry."
    }

    $venv = Join-Path $repo '.venv'
    $python = Join-Path $venv 'Scripts\python.exe'
    $versionCheck = 'import sys; sys.exit(0 if sys.version_info >= (3, 12) else 1)'
    if (-not (Test-Path -LiteralPath $python -PathType Leaf)) {
        $launcher = Get-Command py.exe -ErrorAction SilentlyContinue
        $installed = Get-Command python.exe -ErrorAction SilentlyContinue
        if ($launcher) {
            & $launcher.Source -3 -c $versionCheck
            if ($LASTEXITCODE -eq 0) {
                & $launcher.Source -3 -m venv $venv
                if ($LASTEXITCODE -ne 0) { throw 'Python could not create .venv.' }
            }
        }
        if (-not (Test-Path -LiteralPath $python -PathType Leaf) -and $installed) {
            & $installed.Source -c $versionCheck
            if ($LASTEXITCODE -eq 0) {
                & $installed.Source -m venv $venv
                if ($LASTEXITCODE -ne 0) { throw 'Python could not create .venv.' }
            }
        }
    }
    if (-not (Test-Path -LiteralPath $python -PathType Leaf)) { throw 'Install Python 3.12 or later and retry.' }
    & $python -B -c $versionCheck
    if ($LASTEXITCODE -ne 0) { throw 'The existing .venv needs a working Python 3.12 or later interpreter.' }

    $requirements = Join-Path $repo 'app\requirements.txt'
    $dependencyCheck = @'
from importlib.metadata import version
from pathlib import Path
import sys

try:
    import flask
    import gunicorn
    import prometheus_client

    for requirement in Path("app/requirements.txt").read_text().splitlines():
        requirement = requirement.partition("#")[0].strip()
        if requirement:
            name, expected = requirement.split("==", 1)
            if version(name.strip()) != expected.strip():
                sys.exit(1)
except ImportError:
    sys.exit(1)
'@
    $dependencyCheck | & $python -B -
    if ($LASTEXITCODE -ne 0) {
        & $python -m pip install --disable-pip-version-check -r $requirements
        if ($LASTEXITCODE -ne 0) { throw 'Dependency installation failed. Check your Python package index connection and retry.' }
    }

    if (-not $env:FINGUARD_DB) {
        $dataDirectory = Join-Path $repo '.finguard'
        [void][IO.Directory]::CreateDirectory($dataDirectory)
        $env:FINGUARD_DB = Join-Path $dataDirectory 'workspace.sqlite3'
    }
    $env:FINGUARD_NO_BROWSER = if ($NoBrowser) { '1' } else { '0' }

    @'
import json
import os
import sys
import threading
import webbrowser
from urllib.request import ProxyHandler, build_opener

try:
    from app.app import app
    from werkzeug.serving import make_server
except Exception as error:
    sys.exit(f"FinGuard could not initialise. Check the dependencies and database path: {error}")

url = "http://localhost:8080"

with make_server("127.0.0.1", 8080, app, threaded=True) as server:
    worker = threading.Thread(target=server.serve_forever, daemon=True)
    worker.start()
    try:
        opener = build_opener(ProxyHandler({}))
        try:
            with opener.open("http://127.0.0.1:8080/health", timeout=5) as response:
                health = json.load(response)
        except (OSError, ValueError) as error:
            sys.exit(f"FinGuard's localhost health check failed: {error}")
        if health != {"status": "healthy", "service": "finguard"}:
            sys.exit("The localhost listener did not return the FinGuard health response.")
        print(f"FinGuard is ready at {url}. Press Ctrl+C to stop.", flush=True)
        if os.environ["FINGUARD_NO_BROWSER"] != "1" and not webbrowser.open(url):
            print(f"Open {url} in your browser.", flush=True)
        while worker.is_alive():
            worker.join(timeout=0.5)
    except KeyboardInterrupt:
        print("FinGuard stopped.", flush=True)
    finally:
        server.shutdown()
'@ | & $python -B -
    if ($LASTEXITCODE -ne 0) { throw "FinGuard stopped with exit code $LASTEXITCODE." }
} finally {
    $env:FINGUARD_DB = $previousDb
    $env:FINGUARD_NO_BROWSER = $previousBrowser
    Pop-Location
}
