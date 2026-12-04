# Standalone PowerShell checks; no .env reads or real service startup/shutdown.
param([switch]$Integration)

$ErrorActionPreference = 'Stop'
$launcherPath = Join-Path $PSScriptRoot '..\run-renthub.ps1'
$tokens = $null
$parseErrors = $null
$tree = [System.Management.Automation.Language.Parser]::ParseFile(
    (Resolve-Path -LiteralPath $launcherPath).Path, [ref]$tokens, [ref]$parseErrors
)
if ($parseErrors.Count) { throw "Launcher syntax errors: $($parseErrors.Count)" }

# Load only these pure/testable helpers, not the launcher's executable body.
$helperNames = @('Resolve-RentHubStorageProvider', 'Assert-RentHubStorageSelection', 'Test-RentHubAiCompatible', 'Test-RentHubApiReady', 'Get-RentHubAiArguments', 'Get-RentHubGeminiWarning', 'Get-RentHubApiGeminiWarning', 'Stop-RentHubOwnedAiProcess', 'Get-RentHubFirebaseDefines', 'Get-RentHubApiArguments', 'Stop-RentHubOwnedApiProcess', 'Test-RentHubKeepServicesRunning', 'Get-RentHubMongoTarget', 'Get-RentHubAdbPath', 'Test-RentHubApiPortAvailable', 'Resolve-RentHubApiPort', 'Get-RentHubApiClientArguments')
$helpers = $tree.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -in $helperNames
}, $true)
if ($helpers.Count -ne $helperNames.Count) { throw 'Missing launcher helpers' }
foreach ($helper in $helpers) { . ([scriptblock]::Create($helper.Extent.Text)) }

function Assert-Launcher {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

Assert-Launcher ((Resolve-RentHubStorageProvider) -eq 'local') 'Default storage stays local.'
Assert-Launcher ((Resolve-RentHubStorageProvider -LegacyMode supabase) -eq 'supabase') 'Legacy cloud settings remain supported.'
Assert-Launcher ((Resolve-RentHubStorageProvider -ConfiguredProvider local -LegacyMode supabase) -eq 'local') 'New configuration overrides legacy mode.'
Assert-Launcher ((Resolve-RentHubStorageProvider -ExplicitProvider supabase -ConfiguredProvider local) -eq 'supabase') 'Explicit launcher choice takes precedence.'
Assert-RentHubStorageSelection -ExpectedProvider local -Health @{storage=@{provider='local'}; capabilities=@('provider-aware-protected-storage-v1')}
foreach ($health in @(@{storage=@{provider='supabase'};capabilities=@('provider-aware-protected-storage-v1')}, @{storage=@{provider='local'}}, @{})) {
    $caught = $false
    try { Assert-RentHubStorageSelection -ExpectedProvider local -Health $health } catch { $caught = $true }
    Assert-Launcher $caught 'A mismatched or older running API must require restart without being stopped.'
}

$localMongo = Get-RentHubMongoTarget 'mongodb://localhost:27017/renthub'
Assert-Launcher ($localMongo.IsLocal -and $localMongo.Port -eq 27017) 'Local MongoDB remains supported.'
$customMongo = Get-RentHubMongoTarget 'mongodb://user:private-test-value@127.0.0.1:27018/renthub'
Assert-Launcher ($customMongo.IsLocal -and $customMongo.Port -eq 27018) 'Read the configured local port.'
Assert-Launcher ((Get-RentHubMongoTarget 'mongodb://[::1]:27019/renthub').HostName -eq '::1') 'IPv6 loopback is supported.'
Assert-Launcher (-not (Get-RentHubMongoTarget 'mongodb+srv://user:private-test-value@cluster.example.test/renthub').IsLocal) 'Atlas must not require local MongoDB.'
Assert-Launcher (-not (Get-RentHubMongoTarget 'mongodb://db.example.test:27017/renthub').IsLocal) 'Remote databases use API readiness.'
Assert-Launcher (-not (Get-RentHubMongoTarget 'mongodb://localhost:27017,localhost:27018/renthub?replicaSet=test').IsLocal) 'Multi-host selection belongs to the driver.'
foreach ($badUri in @('https://private-test-value@example.test', 'mongodb://', 'mongodb://localhost:0/renthub', 'mongodb://localhost:99999/renthub')) {
    $caught = $false
    try { Get-RentHubMongoTarget $badUri | Out-Null }
    catch {
        $caught = $true
        Assert-Launcher (-not $_.Exception.Message.Contains('private-test-value')) 'Database errors must not expose credentials.'
    }
    Assert-Launcher $caught 'Malformed database configuration fails clearly.'
}
Assert-Launcher (-not ((Get-RentHubMongoTarget 'mongodb+srv://user:private-test-value@cluster.example.test/renthub') | Out-String).Contains('private-test-value')) 'MongoDB targets never retain credentials.'

Assert-Launcher (Test-RentHubKeepServicesRunning -TargetDevice 'android-device' -StartedApi $true -StartedAi $false -StartedBlockchain $false) 'An Android debug disconnect must retain its owned API.'
Assert-Launcher (Test-RentHubKeepServicesRunning -TargetDevice 'android-device' -StartedApi $false -StartedAi $true -StartedBlockchain $false) 'An Android debug disconnect must retain its owned AI.'
Assert-Launcher (-not (Test-RentHubKeepServicesRunning -TargetDevice 'windows' -StartedApi $true -StartedAi $true -StartedBlockchain $true)) 'Desktop cleanup must remain unchanged.'
Assert-Launcher (-not (Test-RentHubKeepServicesRunning -TargetDevice 'android-device' -StartedApi $false -StartedAi $false -StartedBlockchain $false)) 'A launcher that owns no services must not keep another launcher open.'
Assert-Launcher ($tree.Extent.Text.Contains('if ($ServicesOnly)')) 'Installed Android app testing needs a services-only entry point.'
Assert-Launcher ((Get-RentHubAdbPath -CandidatePaths @($launcherPath) -SkipPathLookup) -eq (Resolve-Path -LiteralPath $launcherPath).Path) 'ADB discovery accepts an installed SDK candidate outside PATH.'
Assert-Launcher ($null -eq (Get-RentHubAdbPath -CandidatePaths @((Join-Path $PSScriptRoot 'missing-adb.exe')) -SkipPathLookup)) 'ADB discovery rejects missing SDK candidates.'
Assert-Launcher ($tree.Extent.Text.Contains("'Android\Sdk\platform-tools\adb.exe'")) 'Launcher checks the standard per-user Android SDK location.'

$googleFixture = [pscustomobject]@{
    project_info = [pscustomobject]@{ project_number = '123456'; project_id = 'demo-renthub' }
    client = @([pscustomobject]@{
        client_info = [pscustomobject]@{ mobilesdk_app_id = '1:123456:android:test'; android_client_info = [pscustomobject]@{ package_name = 'com.weith.renthub' } }
        api_key = @([pscustomobject]@{ current_key = 'public-test-client-key' })
    })
}
$firebaseArguments = @(Get-RentHubFirebaseDefines -FcmMode firebase -TargetDevice phone -Settings @{} -GoogleConfiguration $googleFixture)
Assert-Launcher ($firebaseArguments -contains '--dart-define=FIREBASE_ENABLED=true') 'Android FCM should be enabled with complete public settings'
Assert-Launcher ($firebaseArguments -contains '--dart-define=FIREBASE_PROJECT_ID=demo-renthub') 'Android config project'
$placeholderArguments = @(Get-RentHubFirebaseDefines -FcmMode firebase -TargetDevice phone -Settings @{ FIREBASE_ANDROID_API_KEY = 'YOUR_API_KEY'; FIREBASE_ANDROID_APP_ID = 'YOUR_APP_ID'; FIREBASE_MESSAGING_SENDER_ID = 'YOUR_SENDER_ID'; FIREBASE_PROJECT_ID = 'your-project-id' } -GoogleConfiguration $googleFixture)
Assert-Launcher ($placeholderArguments -contains '--dart-define=FIREBASE_APP_ID=1:123456:android:test') 'Android JSON replaces example client placeholders'
Assert-Launcher (-not (($firebaseArguments -join ' ') -match 'private_key|GOOGLE_APPLICATION_CREDENTIALS')) 'No server credentials in Flutter flags'
Assert-Launcher (@(Get-RentHubFirebaseDefines -FcmMode firebase -TargetDevice windows -Settings @{}).Count -eq 1) 'Windows FCM disabled'
Assert-Launcher (@(Get-RentHubFirebaseDefines -FcmMode disabled -TargetDevice phone -Settings @{})[0] -eq '--dart-define=FIREBASE_ENABLED=false') 'Explicit disabled FCM remains disabled'
$caught = $false
try { Get-RentHubFirebaseDefines -FcmMode firebase -TargetDevice phone -Settings @{} | Out-Null } catch { $caught = $true }
Assert-Launcher $caught 'Missing Android configuration should produce setup guidance'
$caught = $false
try { Get-RentHubFirebaseDefines -FcmMode firebase -TargetDevice phone -Settings @{ FIREBASE_PROJECT_ID = 'different-project' } -GoogleConfiguration $googleFixture | Out-Null } catch { $caught = $true }
Assert-Launcher $caught 'Mismatched Firebase project must fail clearly'

Assert-Launcher (-not (Test-RentHubAiCompatible $null)) 'Null health must fail'
Assert-Launcher (-not (Test-RentHubAiCompatible @{ status = 'ok' })) 'Old health must fail'
Assert-Launcher (-not (Test-RentHubAiCompatible @{
    status = 'ok'; document_frame_contract = 'opencv-document-yolo-v1'
})) 'Old contract must fail'
Assert-Launcher (-not (Test-RentHubAiCompatible @{
    status = 'error'; document_frame_contract = 'opencv-document-yolo-v6'
})) 'Unhealthy service must fail'
Assert-Launcher (Test-RentHubAiCompatible @{
    status = 'ok'; document_frame_contract = 'opencv-document-yolo-v6'; driving_licence_contract = 'malaysian-driving-ocr-v1'; recommendation_contract = 'hybrid-profile-v2'; item_verification_contract = 'renthub-item-evidence-v4'
}) 'Current contract must pass'

Assert-Launcher (-not (Test-RentHubAiCompatible @{
    status = 'ok'; document_frame_contract = 'opencv-document-yolo-v3'
})) 'Old heading-only scanner contract must fail'
Assert-Launcher (-not (Test-RentHubAiCompatible @{
    status = 'ok'; document_frame_contract = 'opencv-document-yolo-v4'
})) 'Scanner without enclosing-phone checks must fail'
Assert-Launcher (-not (Test-RentHubAiCompatible @{
    status = 'ok'; document_frame_contract = 'opencv-document-yolo-v5'
})) 'Scanner without replacement-front comparison must fail'

# Verify compatibility against the actual service constant, without importing models.
$contractSource = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot '..\..\..\services\ai\app\services\image_intelligence.py')
$serviceContract = [regex]::Match($contractSource, "DOCUMENT_FRAME_CONTRACT = '([^']+)'").Groups[1].Value
Assert-Launcher (-not [string]::IsNullOrWhiteSpace($serviceContract)) 'Service scanner contract must be discoverable'
$licenceSource = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot '..\..\..\services\ai\app\services\driving_licence.py')
$licenceContract = [regex]::Match($licenceSource, "CONTRACT = '([^']+)'").Groups[1].Value
$recommendationSource = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot '..\..\..\services\ai\app\services\recommendation.py')
$recommendationContract = [regex]::Match($recommendationSource, "CONTRACT = '([^']+)'").Groups[1].Value
$itemSource = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot '..\..\..\services\ai\app\services\item_verification.py')
$itemContract = [regex]::Match($itemSource, "CONTRACT = '([^']+)'").Groups[1].Value
Assert-Launcher (-not [string]::IsNullOrWhiteSpace($itemContract)) 'Item evidence contract must be discoverable'
Assert-Launcher (Test-RentHubAiCompatible @{ status = 'ok'; document_frame_contract = $serviceContract; driving_licence_contract = $licenceContract; recommendation_contract = $recommendationContract; item_verification_contract = $itemContract }) 'Launcher must accept current Python scanner, licence, recommendation and item contracts'
Assert-Launcher (-not (Test-RentHubAiCompatible @{ status = 'ok'; document_frame_contract = $serviceContract; driving_licence_contract = $licenceContract; recommendation_contract = $recommendationContract })) 'Missing item evidence contract must fail'
Assert-Launcher (-not (Test-RentHubAiCompatible @{ status = 'ok'; document_frame_contract = $serviceContract; driving_licence_contract = $licenceContract; recommendation_contract = $recommendationContract; item_verification_contract = 'renthub-item-evidence-v3' })) 'Old item evidence without advisory World handling must fail'
Assert-Launcher (-not (Test-RentHubAiCompatible @{ status = 'ok'; document_frame_contract = $serviceContract; driving_licence_contract = $licenceContract })) 'Missing profile-aware recommendation service must fail'
Assert-Launcher (-not (Test-RentHubAiCompatible @{ status = 'ok'; document_frame_contract = $serviceContract })) 'Missing licence contract must fail'
Assert-Launcher (-not (Test-RentHubAiCompatible @{ status = 'ok'; document_frame_contract = $serviceContract; driving_licence_contract = 'old' })) 'Old licence contract must fail'

Assert-Launcher (-not (Test-RentHubAiCompatible @{
    status = 'ok'; document_frame_contract = 'opencv-document-yolo-v2'
})) 'Geometry-only contract must fail'

# Mock readiness: these checks do not call the running API or read credentials.
$script:apiHealthFixture = @{ success = $true; data = @{ capabilities = @('product-catalog-v1') } }
function Invoke-RestMethod { param($Uri, $TimeoutSec); $script:lastReadyUri = $Uri; return $script:apiHealthFixture }
Assert-Launcher (-not (Test-RentHubApiReady)) 'Old API without capture validation must fail'
$script:apiHealthFixture.data.capabilities += 'mykad-capture-validation-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'Old API without mandatory identity must fail'
$script:apiHealthFixture.data.capabilities += 'mandatory-identity-access-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'Old API without listing maps and push status must fail'
$script:apiHealthFixture.data.capabilities += 'listing-maps-push-status-v1'
$script:apiHealthFixture.data.capabilities += 'precise-locations-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without mandatory MyKad readability/pair checks must fail'
$script:apiHealthFixture.data.capabilities += 'mykad-readability-pair-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without account binding and visual screening must fail'
$script:apiHealthFixture.data.capabilities += 'mykad-screen-account-binding-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without current uploaded-pair checks must fail'
$script:apiHealthFixture.data.capabilities += 'mykad-current-draft-pair-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without replacement-front scanner comparison must fail'
$script:apiHealthFixture.data.capabilities += 'mykad-bidirectional-capture-pair-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without licence OCR review must fail'
$script:apiHealthFixture.data.capabilities += 'driving-licence-ocr-review-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without recommendation feed must fail'
$script:apiHealthFixture.data.capabilities += 'recommendation-feed-v2'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without saved listing delivery fees must fail'
$script:apiHealthFixture.data.capabilities += 'listing-delivery-fees-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without authorized notification targets must fail'
$script:apiHealthFixture.data.capabilities += 'notification-targets-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without multi-day pricing baseline support must fail'
$script:apiHealthFixture.data.capabilities += 'pricing-daily-baseline-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without reviewed product suitability checks must fail'
$script:apiHealthFixture.data.capabilities += 'pricing-suitability-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without local evidence product selection must fail'
$script:apiHealthFixture.data.capabilities += 'evidence-led-product-selection-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without administrator record details must fail'
$script:apiHealthFixture.data.capabilities += 'admin-record-details-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without calculated trust summaries must fail'
$script:apiHealthFixture.data.capabilities += 'trust-profile-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without grouped conversations and user record paging must fail'
$script:apiHealthFixture.data.capabilities += 'user-records-messaging-v2'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without renter-confirmed handover must not be reused.'
$script:apiHealthFixture.data.capabilities += 'renter-handover-ack-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without appointment and private review-photo support must not be reused.'
$script:apiHealthFixture.data.capabilities += 'review-evidence-appointments-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'Old photo-review API cannot pass readiness'
$script:apiHealthFixture.data.capabilities += @('admin-item-photo-assessment-v3', 'conditional-listing-deletion-v1', 'admin-case-workspace-v1')
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without service agreement proof cannot be reused.'
$script:apiHealthFixture.data.capabilities += 'service-agreement-proof-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without saved return-time deadlines cannot be reused.'
$script:apiHealthFixture.data.capabilities += 'return-appointment-deadline-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without authoritative delivery quotes cannot be reused.'
$script:apiHealthFixture.data.capabilities += 'distance-delivery-quotes-v1'
Assert-Launcher (-not (Test-RentHubApiReady)) 'API without explicit Gemini fallback choices cannot be reused.'
$script:apiHealthFixture.data.capabilities += 'item-gemini-opt-in-v1'
Assert-Launcher (Test-RentHubApiReady) 'Current API must pass'
Assert-Launcher (Test-RentHubApiReady -Port 4321) 'Current API can run on a custom port'
Assert-Launcher ($script:lastReadyUri -eq 'http://localhost:4321/api/v1/ready') 'Readiness uses the selected port'

# A disposable socket verifies occupied-port detection without touching real services.
$portFixture = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::IPv6Any, 0)
try {
    $portFixture.Server.DualMode = $true
    $portFixture.ExclusiveAddressUse = $true
    $portFixture.Start()
    $fixturePort = $portFixture.LocalEndpoint.Port
    Assert-Launcher (-not (Test-RentHubApiPortAvailable -Port $fixturePort)) 'An existing listener cannot be selected'
}
finally { $portFixture.Stop() }
Assert-Launcher (Test-RentHubApiPortAvailable -Port $fixturePort) 'A released port is available'

$script:availableApiPorts = @()
function Test-RentHubApiPortAvailable { param([int]$Port); return $Port -in $script:availableApiPorts }
Assert-Launcher ((Resolve-RentHubApiPort -PreferredPort 3000) -eq 3000) 'A compatible existing API is reused'
$script:apiHealthFixture.success = $false
$script:availableApiPorts = @(3000, 3002)
Assert-Launcher ((Resolve-RentHubApiPort -PreferredPort 3000) -eq 3000) 'The default port is retained when free'
$script:availableApiPorts = @(3003)
Assert-Launcher ((Resolve-RentHubApiPort -PreferredPort 3000) -eq 3003) 'An unhealthy occupied API and busy fallback are skipped'
$script:availableApiPorts = @(4321, 3002)
Assert-Launcher ((Resolve-RentHubApiPort -PreferredPort 4321) -eq 4321) 'A free configured port takes priority'
$script:availableApiPorts = @(3001, 8001, 8080, 8545, 3002)
foreach ($reservedPort in @(3001, 8001, 8080, 8545)) {
    Assert-Launcher ((Resolve-RentHubApiPort -PreferredPort $reservedPort) -eq 3002) 'Service and browser ports remain reserved'
}
$script:availableApiPorts = @()
$caught = $false
try { Resolve-RentHubApiPort -PreferredPort 3000 | Out-Null } catch { $caught = $true }
Assert-Launcher $caught 'An exhausted port range fails clearly'
Remove-Item Function:\Test-RentHubApiPortAvailable
. ([scriptblock]::Create(($helpers | Where-Object Name -eq 'Test-RentHubApiPortAvailable').Extent.Text))
$clientArguments = @(Get-RentHubApiClientArguments -Port 4321)
Assert-Launcher ($clientArguments -contains '--dart-define=API_BASE_URL=http://localhost:4321/api/v1') 'Flutter HTTP uses the selected API port'
Assert-Launcher ($clientArguments -contains '--dart-define=SOCKET_URL=http://localhost:4321') 'Flutter sockets use the selected API port'

# Execute the actual startup block with a mocked process launcher.
$startupBlock = $tree.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.TryStatementAst] -and
        $node.Finally -and $node.Finally.Extent.Text.Contains('$env:PORT = $previousApiPort')
}, $true) | Select-Object -First 1
Assert-Launcher ($null -ne $startupBlock) 'API startup restores the caller environment'
$savedPort = $env:PORT
$ApiPort = 4321
$nodePath = 'fixture-node'
$apiDirectory = 'fixture-directory'
$standardLog = 'fixture-output'
$errorLog = 'fixture-errors'
$script:failStartup = $false
function Start-Process {
    param($FilePath, $ArgumentList, $WorkingDirectory, $WindowStyle, $RedirectStandardInput, $RedirectStandardOutput, $RedirectStandardError, [switch]$PassThru)
    $script:inheritedApiPort = $env:PORT
    if ($script:failStartup) { throw 'Fixture startup failure' }
    return [pscustomobject]@{ Id = 123 }
}
try {
    foreach ($callerPort in @('9876', $null)) {
        $env:PORT = $callerPort
        $previousApiPort = $env:PORT
        . ([scriptblock]::Create($startupBlock.Extent.Text))
        Assert-Launcher ($script:inheritedApiPort -eq '4321') 'The child process inherits the selected port'
        Assert-Launcher ($env:PORT -eq $callerPort) 'Successful startup restores the caller port'
        $script:failStartup = $true
        $caught = $false
        try { . ([scriptblock]::Create($startupBlock.Extent.Text)) } catch { $caught = $true }
        Assert-Launcher $caught 'Startup errors remain visible'
        Assert-Launcher ($env:PORT -eq $callerPort) 'Failed startup also restores the caller port'
        $script:failStartup = $false
    }
}
finally {
    $env:PORT = $savedPort
    Remove-Item Function:\Start-Process
}

$script:apiHealthFixture.success = $false
Assert-Launcher (-not (Test-RentHubApiReady)) 'Unready API must fail'
Remove-Item Function:\Invoke-RestMethod

$apiSource = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot '..\..\..\services\api\src\app.js')
Assert-Launcher ($apiSource.Contains("apiCapabilities.push('pricing-daily-baseline-v1')")) 'API and launcher pricing capability must stay aligned'
Assert-Launcher ((@(Get-RentHubApiArguments) -join ' ') -eq '--watch --watch-path=src src/server.js') 'API watches source only by default'
Assert-Launcher ((@(Get-RentHubApiArguments -DisableReload) -join ' ') -eq 'src/server.js') 'Stable API opt-out'
Assert-Launcher ($tree.Extent.Text.Contains('Stop-RentHubOwnedApiProcess -OwnedProcess $apiProcess -StartedAt $apiProcessStartedAt')) 'API watch tree cleanup uses owned-process guard'

$reloadArguments = @(Get-RentHubAiArguments)
Assert-Launcher ((Get-RentHubGeminiWarning -Health ([pscustomobject]@{}) -Requested $false) -eq '') 'Optional Gemini cannot block normal startup'
Assert-Launcher ((Get-RentHubGeminiWarning -Health ([pscustomobject]@{ item_vision_status = [pscustomobject]@{ enabled = $false; configured = $false } }) -Requested $true) -match 'switched off') 'Warn when a reused AI process still has disabled Gemini settings'
Assert-Launcher ((Get-RentHubGeminiWarning -Health ([pscustomobject]@{ item_vision_status = [pscustomobject]@{ enabled = $true; configured = $false } }) -Requested $true) -match 'setup needs attention') 'Separate disabled service from missing key or unsupported model'
Assert-Launcher ((Get-RentHubGeminiWarning -Health ([pscustomobject]@{ item_vision_status = [pscustomobject]@{ enabled = $true; configured = $true; contract = 'renthub-item-vision-v3' } }) -Requested $true) -eq '') 'Configured Gemini has no startup warning'
Assert-Launcher ((@(Get-RentHubAiArguments -UseEnvironmentFile) -join ' ').EndsWith('--env-file .env')) 'Optional AI configuration is passed by filename only'
Assert-Launcher (-not ($reloadArguments -contains '--env-file')) 'Missing AI configuration does not become mandatory'
Assert-Launcher (($reloadArguments -join ' ') -eq
    '-m uvicorn app.main:app --host 127.0.0.1 --port 8001 --reload --reload-dir app') 'Default reload arguments'
$stableArguments = @(Get-RentHubAiArguments -DisableReload)
Assert-Launcher (($stableArguments -join ' ') -eq
    '-m uvicorn app.main:app --host 127.0.0.1 --port 8001') 'No-reload arguments'

if ($Integration) {
    # Disposable sleeping Python tree; never launches RentHub or binds its ports.
    $fixturePython = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..\..\services\ai\.venv\Scripts\python.exe')).Path
    $ownedTree = Start-Process -FilePath $fixturePython -ArgumentList @(
        '-c', '"import subprocess,sys,time; subprocess.Popen([sys.executable, ''-c'', ''import time; time.sleep(90)'']); time.sleep(90)"'
    ) -WindowStyle Hidden -PassThru
    $ownedTreeStartedAt = $ownedTree.StartTime
    try {
        $fixtureIds = @($ownedTree.Id)
        for ($attempt = 0; $attempt -lt 20; $attempt++) {
            foreach ($parentId in @($fixtureIds)) {
                $children = Get-CimInstance Win32_Process -Filter "ParentProcessId = $parentId"
                foreach ($child in $children) {
                    if ($child.ProcessId -notin $fixtureIds) { $fixtureIds += $child.ProcessId }
                }
            }
            if ($fixtureIds.Count -ge 3) { break }
            Start-Sleep -Milliseconds 250
        }
        Assert-Launcher ($fixtureIds.Count -ge 3) 'Expected venv root, Python supervisor and child worker'
        Stop-RentHubOwnedAiProcess -OwnedProcess $ownedTree -StartedAt $ownedTreeStartedAt
        for ($attempt = 0; $attempt -lt 20; $attempt++) {
            $remaining = @(Get-Process -Id $fixtureIds -ErrorAction SilentlyContinue)
            if (-not $remaining.Count) { break }
            Start-Sleep -Milliseconds 250
        }
        Assert-Launcher (-not $remaining.Count) 'Owned supervisor/worker processes must all exit'
        Write-Host 'PASS: disposable owned Python process tree fully stopped.'
    }
    finally {
        Stop-RentHubOwnedAiProcess -OwnedProcess $ownedTree -StartedAt $ownedTreeStartedAt
    }
}

# Mock both process lookup and native tree termination. Never kill any real PID.
$ownedFixture = [System.Diagnostics.Process]::GetCurrentProcess()
$fixtureStartedAt = $ownedFixture.StartTime
$script:fixtureLookup = [pscustomobject]@{ StartTime = $fixtureStartedAt }
$script:killCalls = 0
$script:killArguments = @()
function Get-Process {
    [CmdletBinding()]
    param([int]$Id)
    Assert-Launcher ($Id -eq $ownedFixture.Id) 'Cleanup must target only its owned root'
    return $script:fixtureLookup
}
function taskkill.exe {
    $script:killCalls++
    $script:killArguments = @($args)
    $global:LASTEXITCODE = 0
}
Assert-Launcher ((Get-Command taskkill.exe).CommandType -eq 'Function') 'Native termination must be mocked'
Stop-RentHubOwnedAiProcess -OwnedProcess $ownedFixture -StartedAt $fixtureStartedAt
Assert-Launcher ($script:killCalls -eq 1) 'Owned tree must be terminated once'
Assert-Launcher (($script:killArguments -join ' ') -eq
    "/PID $($ownedFixture.Id) /T /F") 'Must terminate the verified root tree, never by image name'

$script:fixtureLookup = [pscustomobject]@{ StartTime = $fixtureStartedAt.AddMinutes(1) }
Stop-RentHubOwnedAiProcess -OwnedProcess $ownedFixture -StartedAt $fixtureStartedAt -WarningAction SilentlyContinue
Assert-Launcher ($script:killCalls -eq 1) 'Reused PID must never be stopped'
$script:fixtureLookup = $null
Stop-RentHubOwnedAiProcess -OwnedProcess $ownedFixture -StartedAt $fixtureStartedAt
Assert-Launcher ($script:killCalls -eq 1) 'Missing process must never be stopped'

$script:fixtureLookup = [pscustomobject]@{ StartTime = $fixtureStartedAt }
Stop-RentHubOwnedApiProcess -OwnedProcess $ownedFixture -StartedAt $fixtureStartedAt
Assert-Launcher ($script:killCalls -eq 2) 'Owned API tree uses the same guarded cleanup'
$script:fixtureLookup = [pscustomobject]@{ StartTime = $fixtureStartedAt.AddMinutes(1) }
Stop-RentHubOwnedApiProcess -OwnedProcess $ownedFixture -StartedAt $fixtureStartedAt -WarningAction SilentlyContinue
Assert-Launcher ($script:killCalls -eq 2) 'Reused API PID must never be stopped'
$script:fixtureLookup = $null
Stop-RentHubOwnedApiProcess -OwnedProcess $ownedFixture -StartedAt $fixtureStartedAt
Assert-Launcher ($script:killCalls -eq 2) 'Missing API process must never be stopped'
Remove-Item Function:\Get-Process
Remove-Item Function:\taskkill.exe

if ($Integration) {
    # Disposable Node parent/child, no RentHub startup and no bound ports.
    $fixtureNode = (Get-Command node -ErrorAction Stop | Select-Object -First 1).Source
    $nodeTree = Start-Process -FilePath $fixtureNode -ArgumentList @(
        '-e', '"require(''node:child_process'').spawn(process.execPath,[''-e'',''setInterval(()=>{},1000)'']);setInterval(()=>{},1000)"'
    ) -WindowStyle Hidden -PassThru
    $nodeTreeStartedAt = $nodeTree.StartTime
    try {
        $nodeFixtureIds = @($nodeTree.Id)
        for ($attempt = 0; $attempt -lt 20; $attempt++) {
            $children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $($nodeTree.Id)")
            foreach ($child in $children) {
                if ($child.ProcessId -notin $nodeFixtureIds) { $nodeFixtureIds += $child.ProcessId }
            }
            if ($nodeFixtureIds.Count -ge 2) { break }
            Start-Sleep -Milliseconds 250
        }
        Assert-Launcher ($nodeFixtureIds.Count -ge 2) 'Expected disposable Node watch-style parent and child'
        Stop-RentHubOwnedApiProcess -OwnedProcess $nodeTree -StartedAt $nodeTreeStartedAt
        for ($attempt = 0; $attempt -lt 20; $attempt++) {
            $remainingNode = @(Get-Process -Id $nodeFixtureIds -ErrorAction SilentlyContinue)
            if (-not $remainingNode.Count) { break }
            Start-Sleep -Milliseconds 250
        }
        Assert-Launcher (-not @(Get-Process -Id $nodeFixtureIds -ErrorAction SilentlyContinue).Count) 'Owned Node parent and child must both stop'
    }
    finally {
        Stop-RentHubOwnedApiProcess -OwnedProcess $nodeTree -StartedAt $nodeTreeStartedAt
    }
}

Write-Host 'PASS: launcher syntax, AI/API compatibility, automatic port selection, client URLs, child environment, source-watch arguments and owned-tree cleanup guards.'

Assert-Launcher ((Get-RentHubGeminiWarning -Health ([pscustomobject]@{ item_vision_status = [pscustomobject]@{ enabled = $true; configured = $true; contract = 'renthub-item-vision-v1' } }) -Requested $true) -match 'older photo-review contract') 'Old AI review contracts require a restart'
Assert-Launcher ((Get-RentHubGeminiWarning -Health ([pscustomobject]@{ item_vision_status = [pscustomobject]@{ enabled = $true; configured = $true } }) -Requested $false) -match 'switched off in services/api') 'Explain the API flag when AI alone is enabled'

Assert-Launcher ((Get-RentHubApiGeminiWarning -Health ([pscustomobject]@{ itemPhotoReview = [pscustomobject]@{ enabled = $false } }) -Requested $true) -match 'different photo-review settings') 'Detect a reused API with a stale disabled flag'
Assert-Launcher ((Get-RentHubApiGeminiWarning -Health ([pscustomobject]@{ itemPhotoReview = [pscustomobject]@{ enabled = $true } }) -Requested $true) -eq '') 'Matching running API settings have no warning'
