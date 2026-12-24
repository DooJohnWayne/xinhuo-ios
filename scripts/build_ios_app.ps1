param(
    [string]$RepoName = "xinhuo-ios"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

# Prefer the bundled portable GitHub CLI; fall back to PATH.
$gh = Join-Path (Split-Path -Parent $root) "tools\gh\bin\gh.exe"
if (-not (Test-Path $gh)) {
    $cmd = Get-Command gh -ErrorAction SilentlyContinue
    if (-not $cmd) {
        Write-Host "[x] 找不到 gh.exe，请确认 tools\gh\bin\gh.exe 存在，或安装 GitHub CLI。" -ForegroundColor Red
        exit 1
    }
    $gh = $cmd.Source
}

Write-Host "[1/6] 检查 GitHub 登录…"
& $gh auth status *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "尚未登录 GitHub。即将打开浏览器，请复制页面上的验证码并完成授权。"
    & $gh auth login --hostname github.com --git-protocol https --web
    if ($LASTEXITCODE -ne 0) { Write-Host "[x] GitHub 登录失败" -ForegroundColor Red; exit 1 }
    & $gh auth setup-git
}

Write-Host "[2/6] 准备本地 git 仓库…"
if (-not (Test-Path (Join-Path $root ".git"))) {
    & git init -b main | Out-Null
}
& git config user.name *> $null
if ($LASTEXITCODE -ne 0) { & git config user.name "XinHuo Builder" }
& git config user.email *> $null
if ($LASTEXITCODE -ne 0) { & git config user.email "xinhuo-builder@users.noreply.github.com" }
& git add -A
& git commit -m "XinHuo iOS v1.0.0" *> $null

Write-Host "[3/6] 创建并推送公开仓库 $RepoName …"
$owner = (& $gh api user --jq .login).Trim()
Write-Host "    GitHub 用户：$owner"
& $gh repo view "$owner/$RepoName" *> $null
if ($LASTEXITCODE -ne 0) {
    & $gh repo create $RepoName --public --source=. --remote=origin --push
    if ($LASTEXITCODE -ne 0) { Write-Host "[x] 创建仓库或推送失败" -ForegroundColor Red; exit 1 }
} else {
    & git remote get-url origin *> $null
    if ($LASTEXITCODE -ne 0) { & git remote add origin "https://github.com/$owner/$RepoName.git" }
    & git push -u origin main
    if ($LASTEXITCODE -ne 0) { Write-Host "[x] 推送失败" -ForegroundColor Red; exit 1 }
}

Write-Host "[4/6] 等待云端 macOS 编译（约 5–10 分钟，可打开仓库 Actions 页面看进度）…"
Start-Sleep -Seconds 5
$runId = $null
for ($i = 0; $i -lt 30; $i++) {
    $raw = & $gh run list --branch=main --limit=1 --json databaseId,status 2>$null
    if ($raw) {
        $runs = $raw | ConvertFrom-Json
        if ($runs -and $runs.Count -gt 0 -and $runs[0].databaseId) {
            $runId = $runs[0].databaseId
            break
        }
    }
    Start-Sleep -Seconds 4
}
if (-not $runId) {
    Write-Host "[x] 没有找到 Actions 运行记录，请打开仓库的 Actions 页面查看。" -ForegroundColor Red
    exit 1
}
Write-Host "    Run ID: $runId"
& $gh run watch $runId --exit-status
if ($LASTEXITCODE -ne 0) {
    Write-Host "[x] 云端编译失败，最后 80 行日志：" -ForegroundColor Red
    & $gh run view $runId --log-failed | Select-Object -Last 80
    exit 1
}

Write-Host "[5/6] 下载 IPA…"
$out = Join-Path $root "out"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Path $out | Out-Null
& $gh run download $runId -n BandHeart-unsigned-ipa -D $out
if ($LASTEXITCODE -ne 0) { Write-Host "[x] 下载 IPA 失败" -ForegroundColor Red; exit 1 }
$ipa = Get-ChildItem -Path $out -Recurse -Filter *.ipa | Select-Object -First 1
if (-not $ipa) { Write-Host "[x] 没找到 ipa 文件" -ForegroundColor Red; exit 1 }

Write-Host "[6/6] 完成：$($ipa.FullName)" -ForegroundColor Green
Write-Host ("SHA256: " + (Get-FileHash $ipa.FullName -Algorithm SHA256).Hash.ToLower())
Write-Host ""
Write-Host "下一步：用 Sideloadly（https://sideloadly.io）把这个 ipa 签到 iPhone 上。"
Write-Host "Sideloadly 需要 Apple 官网版的 iTunes 提供 USB 驱动（不要用 Microsoft Store 版）。"
Write-Host "免费 Apple ID 签名 7 天后过期，可以在 Sideloadly 里开启自动续签。"
