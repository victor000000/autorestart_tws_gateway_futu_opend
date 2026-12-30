# Start and stop with fake boundaries: no WSL, no process, no network.
BeforeAll {
    $script:RepositoryRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $RepositoryRoot 'src/common.ps1')
    . (Join-Path $RepositoryRoot 'src/status.ps1')
    # Exclude only the imports; everything they provide is loaded above and faked below.
    $script:Website, $script:StopWebsite = foreach ($name in 'start', 'stop') {
        $text = [IO.File]::ReadAllText((Join-Path $RepositoryRoot "scripts/apps/$name-trading-website.ps1"))
        [scriptblock]::Create(($text -replace '(?m)^\. \(Join-Path[^\r\n]+\r?\n', ''))
    }
}

Describe 'Starting the trading website' {
    BeforeEach {
        $script:States = New-Object 'System.Collections.Generic.Queue[string]'
        $script:HasExited = $false
        Mock Write-AppLog {}
        Mock Start-Sleep {}
        Mock Get-TradingWebsiteSetting { [pscustomobject]@{ Distribution = 'Demo'; User = 'demo'; Folder = '/srv/demo desk' } }
        Mock New-TradingWebsiteRequest { [pscustomobject]@{} }
        Mock Get-TradingWebsiteStatus { [pscustomobject]@{ State = $(if ($States.Count) { $States.Dequeue() } else { 'off' }); Text = 'synthetic' } }
        Mock Start-Process { [pscustomobject]@{ HasExited = $script:HasExited } }
    }
    It 'starts it once, hidden, as the configured user and folder, and waits for its answer' {
        'off', 'off', 'runs' | ForEach-Object { $States.Enqueue($_) }
        & $Website
        Should -Invoke Start-Process -Times 1 -Exactly
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
            $FilePath -like '*\System32\wsl.exe' -and $WindowStyle -eq 'Hidden' -and
            $ArgumentList -eq '-d Demo -u demo --cd "/srv/demo desk" --exec bash -lc "exec uv run python -m desk"'
        }
    }
    It 'leaves a website that already answers alone' {
        $States.Enqueue('runs')
        & $Website
        Should -Invoke Start-Process -Times 0 -Exactly
    }
    It 'starts nothing when another page has the address' {
        $States.Enqueue('unknown')
        { & $Website } | Should -Throw 'Nothing was started*'
        Should -Invoke Start-Process -Times 0 -Exactly
    }
    It 'starts nothing when it is not set up on this PC' {
        Mock Get-TradingWebsiteSetting {}
        { & $Website } | Should -Throw '*not set up*'
        Should -Invoke Start-Process -Times 0 -Exactly
    }
    It 'fails at once when it ends before it answers' {
        $script:HasExited = $true
        { & $Website } | Should -Throw '*ended before it answered*'
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }
    It 'fails when it does not answer in time' {
        { & $Website -TimeoutSeconds 1 } | Should -Throw '*did not answer within 1 seconds*'
    }
    It 'is started by no group and no sign-in task' {
        $groups = Import-PowerShellDataFile -LiteralPath (Join-Path $RepositoryRoot 'config/groups.psd1')
        @($groups.Values | ForEach-Object { $_ }) | Should -Not -Contain 'start-trading-website.ps1'
        [IO.File]::ReadAllText((Join-Path $RepositoryRoot 'scripts/setup/setup-autostart-task.ps1')) | Should -Not -Match 'website'
    }
}

Describe 'Stopping the trading website' {
    BeforeEach {
        # A small Ubuntu: who listens, where that process works, and what it runs.
        $script:Listener = 'LISTEN 0 100 127.0.0.1:8770 0.0.0.0:* users:(("python",pid=42,fd=7))'
        $script:SameFolder = 0
        $script:Runs = '/srv/demo desk/.venv/bin/python3.14 -m desk'
        $script:LooksUntilEnd = 1
        $script:Asked = $false
        Mock Write-AppLog {}
        Mock Start-Sleep {}
        Mock Get-TradingWebsiteSetting { [pscustomobject]@{ Distribution = 'Demo'; User = 'demo'; Folder = '/srv/demo desk' } }
        Mock New-TradingWebsiteRequest { [pscustomobject]@{} }
        Mock Get-TradingWebsiteStatus { [pscustomobject]@{ State = 'off' } }
        Mock Invoke-LinuxCommand {
            $code = 0
            $lines = @()
            switch ($Command -join ' ') {
                'ss -H -ltnp sport = :8770' { if ($script:Listener -and -not $script:Asked) { $lines = @($script:Listener) } }
                'test /proc/42/cwd -ef /srv/demo desk' { $code = $script:SameFolder }
                'ps -ww -o args= -p 42' { $lines = @($script:Runs) }
                'kill -INT 42' { $script:Asked = $true }
                'test -e /proc/42' { if ($script:LooksUntilEnd-- -le 0) { $code = 1 } }
                default { throw "Unexpected command: $_" }
            }
            [pscustomobject]@{ ExitCode = $code; Output = $lines }
        }
    }
    It 'asks its own server once and waits for its end, not only for the free port' {
        & $StopWebsite
        Should -Invoke Invoke-LinuxCommand -Times 1 -Exactly -ParameterFilter { $Command[0] -eq 'kill' }
        Should -Invoke Invoke-LinuxCommand -Times 2 -Exactly -ParameterFilter { $Command[1] -eq '-e' }
        Should -Invoke Write-AppLog -Times 1 -Exactly -ParameterFilter { $Message -match 'has stopped' }
    }
    It 'stops nothing when the port belongs to <Case>' -ForEach @(
        @{ Case = 'a process in another folder'; Set = { $script:SameFolder = 1 } }
        @{ Case = 'another module'; Set = { $script:Runs = '/usr/bin/python3 -m http.server 8770' } }
        @{ Case = 'a command that only names it'; Set = { $script:Runs = 'bash -c python -m desk' } }
        @{ Case = 'another user, so without a process number'; Set = { $script:Listener = 'LISTEN 0 100 127.0.0.1:8770 0.0.0.0:*' } }
        @{ Case = 'two processes'; Set = { $script:Listener += ' users:(("python",pid=43,fd=7))' } }
    ) {
        . $Set
        { & $StopWebsite } | Should -Throw 'Nothing was stopped*something else*'
        $Asked | Should -BeFalse
    }
    It 'stops nothing when a Windows program answers' {
        $script:Listener = $null
        Mock Get-TradingWebsiteStatus { [pscustomobject]@{ State = 'unknown' } }
        { & $StopWebsite } | Should -Throw 'Nothing was stopped*outside Ubuntu*'
        $Asked | Should -BeFalse
    }
    It 'ends well when nothing runs' {
        $script:Listener = $null
        & $StopWebsite
        $Asked | Should -BeFalse
        Should -Invoke Write-AppLog -Times 1 -Exactly -ParameterFilter { $Message -match 'nothing to stop' }
    }
    It 'stops nothing when Ubuntu cannot be asked' {
        Mock Invoke-LinuxCommand { [pscustomobject]@{ ExitCode = 1; Output = @() } }
        { & $StopWebsite } | Should -Throw 'Nothing was stopped*could not be asked*'
        Should -Invoke Invoke-LinuxCommand -Times 1 -Exactly
    }
    It 'says so, and does not ask again, when it does not end in time' {
        $script:LooksUntilEnd = [int]::MaxValue
        { & $StopWebsite -TimeoutSeconds 1 } | Should -Throw '*did not stop within 1 seconds*'
        Should -Invoke Invoke-LinuxCommand -Times 1 -Exactly -ParameterFilter { $Command[0] -eq 'kill' }
    }
}
