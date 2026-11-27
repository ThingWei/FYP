# Offline startup regression tests; no .env, Atlas access or application services.
param([switch]$Integration)
$ErrorActionPreference = 'Stop'
$launcherPath = (Resolve-Path (Join-Path $PSScriptRoot '..\run-renthub.ps1')).Path
$tokens = $null; $errors = $null
$tree = [Management.Automation.Language.Parser]::ParseFile($launcherPath, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'Launcher syntax errors.' }
foreach ($helper in $tree.FindAll({ param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst]
}, $true)) { . ([scriptblock]::Create($helper.Extent.Text)) }
function Assert-Startup { param([bool]$Condition, [string]$Message); if (-not $Condition) { throw $Message } }

$fixtureDirectory = Join-Path ([IO.Path]::GetTempPath()) ('RentHubStartup-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $fixtureDirectory
$errorLog = Join-Path $fixtureDirectory 'error.log'
$ownedProcess = $null
$startedAt = $null
try {
    Assert-Startup ($null -eq (Get-RentHubApiStartupFailure $errorLog)) 'An unopened log is still warming.'
    foreach ($fixture in @(
        @{ Log = 'MongooseServerSelectionError: private-test-value SSL routines ERR_SSL_TLSV1_ALERT_INTERNAL_ERROR'; Expected = 'TLS connection' },
        @{ Log = 'MongoServerSelectionError: private-test-value ECONNREFUSED'; Expected = 'server selection failed' },
        @{ Log = 'MongoServerError: bad auth : Authentication failed private-test-value'; Expected = 'authentication failed' },
        @{ Log = "Error [ERR_MODULE_NOT_FOUND]: Cannot find package 'private-test-value'"; Expected = 'required module' }
    )) {
        Set-Content -LiteralPath $errorLog -Value $fixture.Log
        $message = Get-RentHubApiStartupFailure $errorLog
        Assert-Startup ($message.Contains($fixture.Expected)) 'Startup failures need specific recovery guidance.'
        Assert-Startup (-not $message.Contains('private-test-value')) 'Raw errors must stay private.'
    }
    Set-Content -LiteralPath $errorLog -Value 'ExperimentalWarning: watch mode is experimental'
    Assert-Startup ($null -eq (Get-RentHubApiStartupFailure $errorLog)) 'Warnings must not stop startup.'
    $script:probeCount = 0
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $caught = $false
    try {
        Wait-RentHubReadiness -Name 'API/database' -TimeoutSeconds 90 -ErrorLogPath $errorLog -Probe {
            $script:probeCount++
            Set-Content -LiteralPath $errorLog -Value 'MongooseServerSelectionError: SSL routines ERR_SSL_TLSV1_ALERT_INTERNAL_ERROR private-test-value'
            return $false
        } -FailureProbe { Get-RentHubApiStartupFailure $errorLog } | Out-Null
    } catch {
        $caught = $_.Exception.Message.Contains('TLS connection') -and -not $_.Exception.Message.Contains('private-test-value')
    }
    Assert-Startup ($caught -and $script:probeCount -eq 1 -and $clock.Elapsed.TotalSeconds -lt 5) 'A failed server must stop promptly instead of waiting 90 seconds.'

    if ($Integration) {
        # A disposable real Node watcher remains alive after its fixture crashes.
        $node = (Get-Command node -CommandType Application | Select-Object -First 1).Source
        $source = Join-Path $fixtureDirectory 'server.cjs'
        Set-Content -LiteralPath $source -Value 'const error = new Error("SSL routines ERR_SSL_TLSV1_ALERT_INTERNAL_ERROR private-test-value"); error.name = "MongooseServerSelectionError"; throw error;'
        $stdout = Join-Path $fixtureDirectory 'output.log'
        $stdin = Join-Path $fixtureDirectory 'input.txt'
        Set-Content -LiteralPath $stdin -Value '' -NoNewline
        $ownedProcess = Start-Process -FilePath $node -ArgumentList (ConvertTo-RentHubProcessArguments @('--watch', "--watch-path=$source", $source)) -WindowStyle Hidden -RedirectStandardInput $stdin -RedirectStandardOutput $stdout -RedirectStandardError $errorLog -PassThru
        $startedAt = $ownedProcess.StartTime
        $clock.Restart()
        $caught = $false
        try {
            Wait-RentHubReadiness -Name 'API/database' -TimeoutSeconds 10 -OwnedProcess $ownedProcess -ErrorLogPath $errorLog -Probe { $false } -FailureProbe { Get-RentHubApiStartupFailure $errorLog } | Out-Null
        } catch { $caught = $_.Exception.Message.Contains('TLS connection') }
        Assert-Startup ($caught -and -not $ownedProcess.HasExited -and $clock.Elapsed.TotalSeconds -lt 8) 'A surviving real watcher cannot hide the child startup crash.'
    }
} finally {
    if ($null -ne $ownedProcess) {
        Stop-RentHubOwnedApiProcess -OwnedProcess $ownedProcess -StartedAt $startedAt
        $null = $ownedProcess.WaitForExit(5000)
    }
    # Only files created by this test, with explicit literal paths.
    foreach ($name in @('error.log', 'output.log', 'input.txt', 'server.cjs')) {
        $fixturePath = Join-Path $fixtureDirectory $name
        if (Test-Path -LiteralPath $fixturePath) { Remove-Item -LiteralPath $fixturePath -Force }
    }
    Remove-Item -LiteralPath $fixtureDirectory
}
Write-Host 'PASS: API startup failure classification, private diagnostics and watch-mode fail-fast readiness.'
