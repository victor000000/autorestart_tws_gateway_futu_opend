# The starter with fake boundaries: no WSL, no process, no network.
BeforeAll {
    $script:RepositoryRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $RepositoryRoot 'src/common.ps1')
    . (Join-Path $RepositoryRoot 'src/status.ps1')
    # Exclude only the imports; everything they provide is loaded above and faked below.
    $text = [IO.File]::ReadAllText((Join-Path $RepositoryRoot 'scripts/apps/start-trading-website.ps1'))
    $script:Website = [scriptblock]::Create(($text -replace '(?m)^\. \(Join-Path[^\r\n]+\r?\n', ''))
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
