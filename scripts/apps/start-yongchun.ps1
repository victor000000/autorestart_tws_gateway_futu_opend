# Starts AlgoMaster (YongChun Master 2) and logs it in by default; installation defaults are in config/apps.psd1.
[CmdletBinding()]
param(
    [ValidateRange(1, 3600)][int]$TimeoutSeconds = 60,
    [ValidateRange(1, 65535)][int]$ProxyPort,
    [ValidateNotNullOrEmpty()][Net.IPAddress[]]$TradingHost,
    [ValidateNotNullOrEmpty()][string]$RouteInterface,
    # Groups that dispatch a covering login worker pass -NoLogin.
    [switch]$NoLogin
)

. (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'src/common.ps1')
# Parameters override the optional network gates in config/apps.psd1, so group
# starts (which pass no gate arguments) apply the same gates as a manual start.
$definition = (Import-PowerShellDataFile -LiteralPath (Join-Path $ProjectRoot 'config/apps.psd1')).yongchun
if (-not $PSBoundParameters.ContainsKey('ProxyPort') -and $definition.ProxyPort) { $ProxyPort = [int]$definition.ProxyPort }
if (-not $PSBoundParameters.ContainsKey('TradingHost') -and $definition.TradingHost) {
    $TradingHost = [Net.IPAddress[]]@($definition.TradingHost)
}
if (-not $PSBoundParameters.ContainsKey('RouteInterface') -and $definition.RouteInterface) { $RouteInterface = [string]$definition.RouteInterface }
if ([bool]$TradingHost -ne [bool]$RouteInterface) {
    throw 'Supply TradingHost and RouteInterface together.'
}

# An already-running client is reused as-is; the gates only protect a launch.
if (-not (Get-Process -Name $definition.ProcessName -ErrorAction SilentlyContinue)) {
    # One deadline covers the gates and the launch, so -TimeoutSeconds bounds the call.
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    if ($TradingHost) {
        foreach ($address in $TradingHost) {
            while ($true) {
                # Find-NetRoute returns the route Windows selects (a default
                # route included, as on a full-tunnel VPN) plus the source
                # address; only the interface carrying the route matters.
                $route = Find-NetRoute -RemoteIPAddress $address.IPAddressToString -ErrorAction SilentlyContinue |
                    Where-Object { $_.DestinationPrefix -and $_.InterfaceAlias -eq $RouteInterface }
                if ($route) { break }
                if ([DateTime]::UtcNow -ge $deadline) { throw "Yongchun's route to $address on $RouteInterface is unavailable." }
                Start-Sleep -Seconds 1
            }
        }
    }
    if ($ProxyPort) {
        while (-not (Test-PortListening -Port $ProxyPort -TimeoutMs 750)) {
            if ([DateTime]::UtcNow -ge $deadline) { throw "Yongchun's loopback proxy on port $ProxyPort is unavailable." }
            Start-Sleep -Seconds 1
        }
    }
    $TimeoutSeconds = [int][Math]::Max(1, [Math]::Ceiling(($deadline - [DateTime]::UtcNow).TotalSeconds))
}
$started = Start-ConfiguredApplication -Name 'yongchun' -TimeoutSeconds $TimeoutSeconds -PassThru
if ($started -and -not $NoLogin) { Invoke-AppLogin -Entry 'start-yongchun.ps1' }
