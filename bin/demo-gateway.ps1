[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('Prepare', 'Upgrade', 'Rollback', 'Verify', 'Forward', 'Watch')]
    [string]$Action,
    [string]$Context = 'docker-desktop',
    [string]$Namespace = 'default',
    [string]$ImagesFile = (Join-Path (Split-Path $PSScriptRoot -Parent) 'output/demo/gateway-images.json'),
    [string]$StateFile = (Join-Path (Split-Path $PSScriptRoot -Parent) 'output/demo/gateway-rollback.json'),
    [int]$Port = 18080
)
$ErrorActionPreference = 'Stop'
$kubeOptions = @('--context', $Context, '--namespace', $Namespace)
function Invoke-Kube {
    param([string[]]$Arguments)
    $result = & kubectl @kubeOptions @Arguments
    if ($LASTEXITCODE -ne 0) { throw "kubectl failed: $($Arguments -join ' ')" }
    return ($result -join "`n")
}
function Get-Gateway {
    return (Invoke-Kube -Arguments @('get','deployment','gateway','-o','json') | ConvertFrom-Json)
}
function Get-GatewayImage($deployment) {
    return @($deployment.spec.template.spec.containers | Where-Object name -eq 'gateway')[0].image
}
function Wait-Gateway {
    Write-Host (Invoke-Kube -Arguments @('rollout','status','deployment/gateway','--timeout=300s'))
}
function Test-GatewayPods([string]$ExpectedImage, [string]$Version) {
    $deployment = Get-Gateway
    if ((Get-GatewayImage $deployment) -ne $ExpectedImage) { throw 'Deployment image does not match expected version.' }
    $pods = Invoke-Kube -Arguments @('get','pods','-l','app=gateway','-o','json') | ConvertFrom-Json
    $active = @($pods.items | Where-Object { -not $_.metadata.deletionTimestamp })
    if ($active.Count -ne $deployment.spec.replicas) { throw 'Gateway pod count has not converged.' }
    foreach ($pod in $active) {
        $ready = @($pod.status.conditions | Where-Object { $_.type -eq 'Ready' -and $_.status -eq 'True' })
        $container = @($pod.spec.containers | Where-Object name -eq 'gateway')[0]
        if (-not $ready.Count -or $container.image -ne $ExpectedImage) { throw "Pod $($pod.metadata.name) is not ready on expected image." }
        $marker = Invoke-Kube -Arguments @('exec',$pod.metadata.name,'-c','gateway','--','wget','-qO-','http://localhost:8100/demo-version.txt')
        if ($marker.Trim() -ne $Version) { throw "Wrong version marker on $($pod.metadata.name): $marker" }
        Write-Host "$($pod.metadata.name)  Ready  $Version  $ExpectedImage" -ForegroundColor Green
    }
}
if ($Action -eq 'Forward') {
    Write-Host "Keep this window open: http://localhost:$Port"
    & kubectl @kubeOptions port-forward service/demo-gateway-access "${Port}:80"
    if ($LASTEXITCODE -ne 0) { throw 'Port-forward stopped with an error.' }
    return
}
if ($Action -eq 'Watch') {
    $ok = 0; $failed = 0
    Write-Host 'Ctrl+C stops monitoring. Each sample is one real request; failures are counted.'
    while ($true) {
        try {
            $uri = "http://localhost:$Port/demo-version.txt?t=$([guid]::NewGuid().ToString('N'))"
            $response = Invoke-WebRequest -UseBasicParsing -Uri $uri -TimeoutSec 5 -Headers @{ 'Cache-Control'='no-cache' }
            $version = "$($response.Content)".Trim()
            if ($response.StatusCode -ne 200 -or $version -notin @('v1','v2')) { throw "Unexpected response: $version" }
            $ok++
            Write-Host "$(Get-Date -Format HH:mm:ss) HTTP 200 $version | OK=$ok FAIL=$failed" -ForegroundColor Green
        } catch {
            $failed++
            Write-Host "$(Get-Date -Format HH:mm:ss) FAIL=$failed | $($_.Exception.Message)" -ForegroundColor Red
        }
        Start-Sleep -Milliseconds 500
    }
}
$images = Get-Content -Raw $ImagesFile | ConvertFrom-Json
if (-not $images.v1 -or -not $images.v2 -or $images.v1 -eq $images.v2) { throw 'Build distinct v1/v2 demo images first.' }
switch ($Action) {
    'Prepare' {
        # Kiểm tra cả hai image local trước khi thay đổi Deployment.
        foreach ($image in @($images.v1,$images.v2)) {
            & docker image inspect $image --format '{{.Id}}' | Out-Host
            if ($LASTEXITCODE -ne 0) { throw "Missing local image: $image" }
        }
        Write-Host (Invoke-Kube -Arguments @('scale','deployment/gateway','--replicas=2'))
        Write-Host (Invoke-Kube -Arguments @('set','image','deployment/gateway',"gateway=$($images.v1)"))
        Wait-Gateway
        Test-GatewayPods -ExpectedImage $images.v1 -Version 'v1'
        Write-Host 'Baseline v1 is ready. Upgrade will capture its exact revision.' -ForegroundColor Green
    }
    'Upgrade' {
        Wait-Gateway
        Test-GatewayPods -ExpectedImage $images.v1 -Version 'v1'
        $deployment = Get-Gateway
        $revision = $deployment.metadata.annotations.'deployment.kubernetes.io/revision'
        if ("$revision" -notmatch '^\d+$') { throw 'Cannot determine baseline revision.' }
        $state = [ordered]@{ context=$Context; namespace=$Namespace; deploymentUid=$deployment.metadata.uid; revision=[int]$revision; v1=$images.v1; v2=$images.v2 }
        New-Item -ItemType Directory -Force (Split-Path $StateFile -Parent) | Out-Null
        $state | ConvertTo-Json | Set-Content $StateFile -Encoding UTF8
        Write-Host "Saved baseline revision $revision. Updating to $($images.v2)."
        Write-Host (Invoke-Kube -Arguments @('set','image','deployment/gateway',"gateway=$($images.v2)"))
        Wait-Gateway
        Test-GatewayPods -ExpectedImage $images.v2 -Version 'v2'
    }
    'Rollback' {
        $state = Get-Content -Raw $StateFile | ConvertFrom-Json
        $deployment = Get-Gateway
        if ($state.context -ne $Context -or $state.namespace -ne $Namespace -or $state.deploymentUid -ne $deployment.metadata.uid) { throw 'Saved rollback belongs to another cluster, namespace or Deployment. Run Prepare/Upgrade again.' }
        if ($state.v1 -ne $images.v1 -or $state.v2 -ne $images.v2) { throw 'Images changed after baseline was captured. Rehearse Prepare/Upgrade again.' }
        $sets = Invoke-Kube -Arguments @('get','replicasets','-l','app=gateway','-o','json') | ConvertFrom-Json
        $baseline = @($sets.items | Where-Object { $_.metadata.annotations.'deployment.kubernetes.io/revision' -eq "$($state.revision)" -and @($_.metadata.ownerReferences | Where-Object uid -eq $deployment.metadata.uid).Count -gt 0 })
        if ($baseline.Count -ne 1 -or (Get-GatewayImage $baseline[0]) -ne $state.v1) { throw 'Saved v1 revision is absent or changed. Do not undo blindly; use Prepare to reset.' }
        Write-Host "Rolling back explicitly to revision $($state.revision), image $($state.v1)."
        Write-Host "kubectl rollout undo deployment/gateway --to-revision=$($state.revision)"
        Write-Host (Invoke-Kube -Arguments @('rollout','undo','deployment/gateway',"--to-revision=$($state.revision)"))
        Wait-Gateway
        Test-GatewayPods -ExpectedImage $state.v1 -Version 'v1'
        Write-Host 'Rollback to v1 verified on every active Gateway pod.' -ForegroundColor Green
    }
    'Verify' {
        Wait-Gateway
        $image = Get-GatewayImage (Get-Gateway)
        if ($image -eq $images.v1) { Test-GatewayPods -ExpectedImage $image -Version 'v1' }
        elseif ($image -eq $images.v2) { Test-GatewayPods -ExpectedImage $image -Version 'v2' }
        else { throw "Gateway is outside this demo release: $image" }
    }
}
