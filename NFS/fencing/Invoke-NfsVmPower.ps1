# Custom LAB controller. Install at C:\NfsHa\Invoke-NfsVmPower.ps1.
# Reads only the allowlisted VMX paths in C:\NfsHa\host.json.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('health','status','off','on')][string]$Action,
    [string]$Node
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Vmrun {
    param([string[]]$VmArguments)
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $script:config.VmrunPath
    $startInfo.Arguments = $VmArguments -join ' '
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo
    try {
        if (-not $process.Start()) { throw 'Cannot start vmrun' }
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(25000)) {
            $process.Kill()
            throw 'vmrun timeout; VM state is unknown'
        }
        $process.WaitForExit()
        if ($process.ExitCode -ne 0) {
            throw 'vmrun returned an error; VM state is unknown'
        }
        $null = $stderr.GetAwaiter().GetResult()
        $text = $stdout.GetAwaiter().GetResult()
        return @($text -split '\r?\n' | Where-Object { $_ -ne '' })
    } finally {
        $process.Dispose()
    }
}

function Get-VerifiedState {
    param([string]$Vmx)
    $listed = @(Invoke-Vmrun -VmArguments @('-T','ws','list'))
    if ($listed.Count -lt 1 -or $listed[0] -notmatch '^Total running VMs: [0-9]+$') {
        throw 'Unexpected vmrun list format; no OFF acknowledgement'
    }
    $paths = @($listed | Select-Object -Skip 1 | Where-Object { $_.Trim() -ne '' })
    $expectedCount = [int]($listed[0] -replace '^Total running VMs: ','')
    if ($paths.Count -ne $expectedCount) { throw 'Incomplete vmrun list' }
    $isListed = $false
    foreach ($path in $paths) {
        if ([IO.Path]::GetFullPath($path.Trim()) -ieq $Vmx) { $isListed = $true }
    }
    # Never infer OFF solely from vmrun's user-scoped list.
    $processes = @(Get-CimInstance Win32_Process -Filter "Name='vmware-vmx.exe'")
    $hasProcess = $false
    $pattern = '(?:^|[\s"])' + [regex]::Escape($Vmx) + '(?:[\s"]|$)'
    foreach ($process in $processes) {
        if ([string]::IsNullOrWhiteSpace($process.CommandLine)) {
            throw 'Cannot inspect every VMware process; no OFF acknowledgement'
        }
        if ($process.CommandLine -imatch $pattern) { $hasProcess = $true }
    }
    if ($isListed -and $hasProcess) { return 'on' }
    if (-not $isListed -and -not $hasProcess) { return 'off' }
    throw 'VM list/process disagreement; VM state is unknown'
}

try {
    $script:config = Get-Content -Raw -LiteralPath 'C:\NfsHa\host.json' | ConvertFrom-Json
    if ($config.OwnerAndVisibilityVerified -ne $true) { throw 'Host qualification incomplete' }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    if ($identity -ine $config.ExpectedIdentity) { throw 'Wrong Windows VM-owner identity' }
    if (-not (Test-Path -LiteralPath $config.VmrunPath -PathType Leaf)) { throw 'vmrun missing' }
    $nodes = @($config.Nodes.PSObject.Properties)
    if ($nodes.Count -ne 2) { throw 'Exactly two VM mappings are required' }
    $seen = @()
    foreach ($entry in $nodes) {
        if ($entry.Name -notmatch '^[A-Za-z0-9_][A-Za-z0-9_.-]*$') { throw 'Invalid node name' }
        $path = [string]$entry.Value
        if ($path -match 'CHANGE_ME|"' -or -not [IO.Path]::IsPathRooted($path)) { throw 'Invalid VMX path' }
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw 'VMX does not exist' }
        if ([IO.Path]::GetExtension($path) -ine '.vmx') { throw 'Not a VMX file' }
        $full = (Get-Item -LiteralPath $path).FullName
        if ($seen -contains $full) { throw 'Duplicate VM mapping' }
        $seen += $full
    }
    if ($Action -eq 'health') {
        foreach ($path in $seen) { $null = Get-VerifiedState -Vmx $path }
        Write-Output 'ok'
        exit 0
    }
    $entry = @($nodes | Where-Object { $_.Name -ceq $Node })
    if ($entry.Count -ne 1) { throw 'Node not allowlisted' }
    $vmx = (Get-Item -LiteralPath ([string]$entry[0].Value)).FullName
    $state = Get-VerifiedState -Vmx $vmx
    if ($Action -eq 'status') { Write-Output $state; exit 0 }
    $wanted = $Action
    if ($state -ne $wanted) {
        $quotedVmx = '"' + $vmx + '"'
        if ($Action -eq 'off') {
            $null = Invoke-Vmrun -VmArguments @('-T','ws','stop',$quotedVmx,'hard')
        } else {
            $null = Invoke-Vmrun -VmArguments @('-T','ws','start',$quotedVmx,'nogui')
        }
        $deadline = (Get-Date).AddSeconds(35)
        $confirmed = $false
        do {
            Start-Sleep -Seconds 1
            try {
                $state = Get-VerifiedState -Vmx $vmx
                if ($state -eq $wanted) { $confirmed = $true; break }
            } catch {
                # Transient disagreement during power transition is not success.
            }
        } while ((Get-Date) -lt $deadline)
        if (-not $confirmed) { throw 'Power transition was not verified' }
    }
    Write-Output $wanted
    exit 0
} catch {
    [Console]::Error.WriteLine('FENCE FAILED: ' + $_.Exception.Message)
    exit 1
}
