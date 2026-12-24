# Adds the missing Version value to the acpi.inf driver database record.
# Backs up first, writes once as SYSTEM through a temporary task, then verifies.
$ErrorActionPreference = 'Stop'
$dir  = 'C:\AcpiFix'
$pkg  = 'acpi.inf_amd64_bd2cdc555016247a'
$ref  = 'pci.inf_amd64_8bd681b6431363f8'
$base = 'HKLM:\SYSTEM\DriverDatabase\DriverPackages'
$task = 'AcpiFixOnce'
New-Item -ItemType Directory -Force $dir | Out-Null
$log = Join-Path $dir 'log.txt'
function Write-Log($m) { "$(Get-Date -Format s) $m" | Out-File $log -Append -Encoding utf8 }

try {
    Write-Log 'START'

    # 1. Preconditions
    $k = Get-Item "$base\$pkg"
    if ($k.GetValueNames() -contains 'Version') { throw 'Version already exists; nothing to do' }
    if ($k.GetValue('') -ne 'acpi.inf') { throw 'Record is not what was expected' }
    if ((Get-Item 'HKLM:\SYSTEM\DriverDatabase\DriverInfFiles\acpi.inf').GetValue('Active') -ne $pkg) { throw 'Record is not the active ACPI package' }
    $inf = Get-Content "C:\Windows\System32\DriverStore\FileRepository\$pkg\acpi.inf" -Raw
    if ($inf -notmatch 'DriverVer\s*=\s*06/21/2006,\s*10\.0\.26100\.9549') { throw 'acpi.inf version is not 10.0.26100.9549' }

    # 2. Build the value from the healthy pci.inf record (same class, date and OS build)
    $v = [byte[]](Get-Item "$base\$ref").GetValue('Version')
    if ($v.Length -ne 48) { throw 'Reference record has an unexpected length' }
    $b = [byte[]]$v.Clone()
    [BitConverter]::GetBytes([uint16]9549).CopyTo($b, 32)
    $hex = [BitConverter]::ToString($b)
    $expected = 'FF-FF-09-00-00-00-00-00-7D-E9-36-4D-25-E3-CE-11-BF-C1-08-00-2B-E1-03-18-00-80-8C-A3-C5-94-C6-01-4D-25-F4-65-00-00-0A-00-00-00-00-00-00-00-00-00'
    if ($hex -ne $expected) { throw "Computed value differs from the expected value: $hex" }
    Write-Log "Value: $hex"

    # 3. Backups
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $f1 = "$dir\acpi_record_$stamp.reg"
    $f2 = "$dir\SYSTEM_hive_$stamp.hiv"
    & reg.exe export "HKLM\SYSTEM\DriverDatabase\DriverPackages\$pkg" $f1 /y | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $f1)) { throw 'Record backup failed' }
    & reg.exe save 'HKLM\SYSTEM' $f2 /y | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $f2)) { throw 'SYSTEM hive backup failed' }
    Write-Log "Backups: $f1 ($((Get-Item $f1).Length) bytes), $f2 ($((Get-Item $f2).Length) bytes)"

    # 4. One write, as SYSTEM
    $cmd = @"
`$h='$hex'
`$b=[byte[]](`$h -split '-' | ForEach-Object { [Convert]::ToByte(`$_,16) })
`$k=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\DriverDatabase\DriverPackages\$pkg',`$true)
if(`$k.GetValueNames() -notcontains 'Version'){ `$k.SetValue('Version',`$b,[Microsoft.Win32.RegistryValueKind]::Binary) }
`$k.Close()
"@
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    $a = New-ScheduledTaskAction -Execute 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -Argument "-NoProfile -NonInteractive -EncodedCommand $enc"
    $p = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    if (Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue) { throw "A task named $task already exists" }
    Register-ScheduledTask -TaskName $task -Action $a -Principal $p | Out-Null
    try {
        Start-ScheduledTask -TaskName $task
        $end = (Get-Date).AddSeconds(30)
        do { Start-Sleep -Milliseconds 500; $now = (Get-Item "$base\$pkg").GetValue('Version') } while ($null -eq $now -and (Get-Date) -lt $end)
        Start-Sleep 1
        Write-Log "Task result: $((Get-ScheduledTaskInfo -TaskName $task).LastTaskResult)"
    } finally {
        Unregister-ScheduledTask -TaskName $task -Confirm:$false
        Write-Log 'Temporary task removed'
    }

    # 5. Verify
    if ($null -eq $now) { throw 'Value was not written' }
    if ([BitConverter]::ToString([byte[]]$now) -ne $hex) { throw 'Written value does not match' }
    Write-Log 'SUCCESS'
} catch {
    Write-Log "STOPPED: $($_.Exception.Message)"
    exit 1
}
