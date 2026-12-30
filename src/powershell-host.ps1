# Loaded first by every command, before any other module is needed.
# A shell started from PowerShell 7 hands its PSModulePath on to Windows PowerShell 5.1.
# 5.1 then finds the PowerShell 7 copy of its own modules first, cannot load it, and
# loses commands such as Import-PowerShellDataFile. Putting this host's own module
# folder first repairs this process and every worker it starts.
if ($PSVersionTable.PSEdition -ne 'Core') {
    $ownModules = Join-Path $PSHOME 'Modules'
    $otherModules = @($env:PSModulePath -split ';' | Where-Object { $_ -and $_.TrimEnd('\') -ne $ownModules })
    $env:PSModulePath = (@($ownModules) + $otherModules) -join ';'
    Remove-Variable -Name ownModules, otherModules
}
