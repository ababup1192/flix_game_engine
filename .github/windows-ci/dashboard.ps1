param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'
$log = Join-Path $env:RUNNER_TEMP 'dashboard.out'
$errLog = Join-Path $env:RUNNER_TEMP 'dashboard.err'
$server = Start-Process -FilePath $Exe -ArgumentList @('dashboard','--setup','--no-open') -PassThru -RedirectStandardOutput $log -RedirectStandardError $errLog
try {
    $base = 'http://127.0.0.1:8790'
    $deadline = (Get-Date).AddMinutes(12)
    do {
        if ($server.HasExited) { throw 'Dashboard exited before setup completed' }
        if ((Get-Date) -gt $deadline) { throw 'Dashboard setup timed out' }
        Start-Sleep 2
        try { $who = Invoke-RestMethod "$base/_api/whoami" -TimeoutSec 5 } catch { continue }
        if ($who.app -ne 'flix-ge-dashboard' -or $who.pid -ne $server.Id) { throw 'Unexpected dashboard process' }
        $state = Invoke-RestMethod "$base/_api/state" -TimeoutSec 10
        if ($state.install.error) { throw $state.install.error }
        if (!$state.install.running -and $state.newest -and $state.templates.Count) { break }
    } while ($true)
    if (!(Select-String -SimpleMatch "$base/?setup=1" -Path $log)) { throw 'Missing setup URL' }
    $profile = Join-Path $env:RUNNER_TEMP 'setup-chrome'
    $html = & 'C:\Program Files\Google\Chrome\Application\chrome.exe' --headless --disable-gpu "--user-data-dir=$profile" --virtual-time-budget=5000 --dump-dom "$base/?setup=1&lang=ja" | Out-String
    if ($html -notmatch '(?s)<main[^>]*>(.*?)</main>') { throw 'Missing dashboard' }
    $main = $Matches[1]
    if (!$main.Contains('セットアップが完了しました') -or !$main.Contains('あなたのAIツールに戻る') -or $main.Contains('Claude Code')) { throw "Unexpected setup screen: $main" }
    Write-Host "Dashboard ready in Chrome: engine $($state.newest), $($state.templates.Count) templates"
} finally {
    if (!$server.HasExited) { Stop-Process -Id $server.Id }
    Get-Content $log,$errLog -Tail 15
}
