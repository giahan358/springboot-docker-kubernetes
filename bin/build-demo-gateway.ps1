[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$outputDir = Join-Path $projectRoot 'output/demo'
New-Item -ItemType Directory -Force $outputDir | Out-Null
# Mỗi lần chuẩn bị có tag mới; không build đè tag đã dùng trong lịch sử rollout.
$releaseId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
$images = [ordered]@{ v1 = "kubepay.gateway:demo-$releaseId-v1"; v2 = "kubepay.gateway:demo-$releaseId-v2" }
Push-Location $projectRoot
try {
    foreach ($version in @('v1', 'v2')) {
        & docker build --build-arg MODULE=gateway/gateway-service --build-arg "DEMO_VERSION=$version" -t $images[$version] .
        if ($LASTEXITCODE -ne 0) { throw "Build $version failed; previous image manifest is unchanged." }
        $inspection = & docker image inspect $images[$version]
        if ($LASTEXITCODE -ne 0) { throw "Image inspect failed: $version" }
        $marker = @($inspection -join "`n" | ConvertFrom-Json)[0].Config.Labels.'demo.kubepay.version'
        if ("$marker".Trim() -ne $version) { throw "Image marker check failed: $version" }
    }
    # Giữ tương thích Docker Compose hiện tại; Kubernetes dùng tag riêng phía trên.
    & docker tag $images.v1 kubepay.gateway:latest
    if ($LASTEXITCODE -ne 0) { throw 'Could not tag Compose gateway image.' }
    $images | ConvertTo-Json | Set-Content (Join-Path $outputDir 'gateway-images.json') -Encoding UTF8
    Write-Host 'Built and checked v1/v2. Checkout HTML was not modified.' -ForegroundColor Green
    $images | Format-Table
} finally { Pop-Location }
