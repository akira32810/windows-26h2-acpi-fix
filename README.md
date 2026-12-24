# Windows 11 26H2 update failure and blue screens: what happened and how it was fixed

Date: December 23, 2026

## Summary

There were most likely two separate problems.

| Problem | Cause | Status |
|---|---|---|
| 26H2 kept failing and rolling back | The driver database record for `acpi.inf` had no `Version` value | Fixed. 26H2 (build 26300.10251) installed at 7:52 PM |
| Blue screens and random program crashes | Most likely an unstable i9-14900K CPU (not proven) | Held back by a lower CPU speed, not repaired |

**Still to do**

- [ ] Leave the BIOS ratio at 50 and use the PC normally for several days, including the Python work that kept crashing.
- [ ] If it stays stable, start a CPU warranty claim (see below).
- [ ] If it crashes, note the time, set the ratio to 45 and test again. After that, test the RAM with MemTest86.
- [ ] After a few days of normal use, delete `C:\AcpiFix` and any copies of it.

## The PC

| Part | Details |
|---|---|
| CPU | Intel Core i9-14900K |
| Motherboard | ASUS TUF GAMING Z790-PLUS WIFI, BIOS 1836, microcode 0x133 |
| RAM | 2 x 32 GB Corsair CMK64GX5M2B5200C40, running at 4800 MT/s (XMP off) |
| Graphics | NVIDIA GeForce RTX 4080 |
| Windows before | 11 25H2, build 26200.9711 |
| Windows after | 11 26H2, build 26300.10251 |

## Problem 1: 26H2 would not install

### Symptoms

- The update restarted, failed and rolled back to 25H2, sometimes after a blue screen loop.
- Windows Update showed `0x800F0845`, `0x80073712` and `0x800F0900` on different attempts.
- DISM failed with error 3017 (`0x80070bc9`) because an earlier rollback had not finished.

### Cause

`C:\Windows\Logs\CBS\CBS.log` showed the update failing while staging drivers:

```
Doqe: Recording result: 0x80070490, for Inf: acpi.inf
Doqe: Failed staging driver updates [HRESULT = 0x80070490 - ERROR_NOT_FOUND]
```

`C:\Windows\INF\setupapi.dev.log` (and its dated copies) showed why:

```
Failed to query processor architecture for 'acpi.inf_amd64_bd2cdc555016247a'. Error = 0x00000490
Failed to register driver package 'acpi.inf_amd64_7607cd321fcade88' against 'acpi.inf'. Error = 0x00000490
```

This record was the only one of 306 without a `Version` value:

```
HKLM\SYSTEM\DriverDatabase\DriverPackages\acpi.inf_amd64_bd2cdc555016247a
```

The driver files themselves were intact, and an earlier component store scan had reported no corruption.

How the value went missing is unknown. One possibility is a blue screen on December 9 at about 7:15 AM, minutes after Windows had been installing updates.

### Fix

1. **Cleared the unfinished rollback.** Running DISM made Windows schedule the cleanup again, and the next restart completed it.
2. **Restored the missing value** with [acpi_fix.ps1](acpi_fix.ps1). Only the SYSTEM account can write to this key, so the script used a temporary scheduled task and then removed it.
3. **Restarted** to confirm Windows still started normally.
4. **Ran Windows Update again.** 26H2 installed, and `acpi.inf` moved to the package that had failed before (`acpi.inf_amd64_7607cd321fcade88`).

### The value that was added

```
FF-FF-09-00-00-00-00-00-7D-E9-36-4D-25-E3-CE-11-BF-C1-08-00-2B-E1-03-18-
00-80-8C-A3-C5-94-C6-01-4D-25-F4-65-00-00-0A-00-00-00-00-00-00-00-00-00
```

| Bytes | Meaning | Value here |
|---|---|---|
| 0-7 | Header, which appears to include the architecture (`09` = amd64) | Same as other records |
| 8-23 | Device class GUID | `{4d36e97d-e325-11ce-bfc1-08002be10318}` (System) |
| 24-31 | Driver date (FILETIME) | 06/21/2006 |
| 32-39 | Driver version, stored in reverse order | 10.0.26100.9549 |
| 40-47 | Unknown, possibly flags. Zero in nearly all records | Zero |

Microsoft does not appear to document this layout. It was worked out from the other 305 records, whose dates and versions all matched their INF files. The [libguestfs source](https://github.com/libguestfs/libguestfs/commit/2817824bd34e30fe6a2eeb65105067bd058f1fac) writes a value with the same layout.

### If this happens again

- **Do not rerun `acpi_fix.ps1` as it is.** It is written for one driver version on the old Windows build, and it stops if those details do not match.
- Look for `Doqe: Recording result` in `CBS.log` to find the failing INF, then search for that INF in `setupapi.dev.log`.
- This lists driver records with no `Version` value:

```powershell
Get-ChildItem 'HKLM:\SYSTEM\DriverDatabase\DriverPackages' |
    Where-Object { $_.GetValueNames() -notcontains 'Version' } |
    Select-Object PSChildName
```

- The supported alternative is a repair install: run `setup.exe` from Microsoft's Windows 11 ISO and choose **Keep personal files and apps**.
- **Do not restore the backups in `C:\AcpiFix`.** They belong to the previous Windows version.

## Problem 2: blue screens and program crashes

### Evidence pointing to the CPU

- All four crash dumps that were analyzed crashed on logical processor 8 of 32.
- In the `0x3B` dump, the failing instruction was reading a stack address that was valid.
- There were 21 blue screens between November 7 and December 23, with several different stop codes.
- Unrelated programs crashed too, including Python, Edge, Defender, rustc and Explorer. There were at least 40 of these crashes in about three days.
- Windows logged a fatal hardware error on December 10.
- Intel 13th and 14th Gen desktop CPUs have a known instability problem. Microcode updates help prevent the damage but do not reverse it.

No crashes were logged between the first BIOS change at 6:46 PM and the last check at 7:54 PM. That is encouraging but too short to be proof. Bad RAM has not been ruled out.

### Analyzed dumps

| Dump | Stop code | Failed in | Process |
|---|---|---|---|
| 122326-10781-01.dmp | 0x1E | bfs / FLTMGR | wermgr.exe |
| 122326-10796-01.dmp | 0x1E | luafv / FLTMGR | TiWorker.exe |
| 122326-10265-01.dmp | 0x50 | nt!CcMapAndCopyInToCache | DSAService.exe |
| 122326-11343-01.dmp | 0x3B | FLTMGR | wermgr.exe |

`gameflt.sys` appeared in the first two. It and the old AMD drivers had already been removed, and the crashes continued.

### BIOS settings now in use

Found under **Ai Tweaker**:

| Setting | Before | Now |
|---|---|---|
| Intel Default Settings | Extreme | **Performance** |
| Performance Core Ratio | Auto | **Sync All Cores** |
| ALL-Core Ratio Limit | Auto | **50** |
| CPU Core/Cache Current Limit Max | 400 | **307** |
| ASUS MultiCore Enhancement | Disabled - Enforce All limits | Same |
| SVID Behavior | - | Intel's Fail Safe |
| Ai Overclock Tuner | - | Auto (XMP off) |

This caps the performance cores at 5.0 GHz. A BIOS update or loading defaults (F5) will usually reset these settings, so check them afterwards.

Intel Extreme Tuning Utility was also uninstalled.

### Warranty claim

Contact Intel for a boxed CPU, or the seller for a tray CPU or prebuilt PC. Intel extended the warranty on affected boxed CPUs to five years. Mention:

- i9-14900K with 21 blue screens since November 7, 2026
- All four analyzed dumps crashed on the same logical processor
- Whether the crashes stopped with the P-core ratio lowered to 50 (confirm this after several days)

Keep the crash dumps and the four `CrashAnalysis_*.txt` files as evidence.

With a healthy replacement CPU, set Performance Core Ratio back to Auto and keep Intel Default Settings on.

## Timeline, December 23

| Time | Event |
|---|---|
| 11:31 AM to 2:44 PM | Three failed 26H2 attempts |
| 3:39 PM | 26H2 fails on `acpi.inf`, followed by blue screens |
| 6:02 PM | 26H2 fails on `acpi.inf` again |
| 6:09 PM | The update program crashes during the rollback, leaving it unfinished |
| 6:46 PM | First restart with the P-core ratio at 50 |
| 6:57 PM | Restart after restoring the power limit settings |
| 6:59 PM | DISM fails with 3017 and Windows reschedules the cleanup |
| 7:03 PM | Rollback cleanup finishes |
| 7:11 PM | Missing `Version` value restored |
| 7:22 PM | Restart, Windows starts normally |
| 7:26 PM | 26H2 installation starts |
| 7:52 PM | 26H2 installed successfully |
