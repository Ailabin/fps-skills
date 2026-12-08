<#
.SYNOPSIS
  《三角洲行动》ReBAR v2 与 617.42 驱动提帧体检脚本（100% 纯只读、零联网、绝不删改任何文件）。
.DESCRIPTION
  检测项：
  1. Windows 系统版本与 Build（是否达标 Win11 24H2+ / Build >= 26100）
  2. 设备形态（台式机 / 笔记本）与系统盘分区格式（GPT / MBR）
  3. NVIDIA 显卡真实型号、显卡改名检测、驱动版本判定（621.14-35 写盘坑 / 621.40-47 兼容提醒 / 617.42 推荐）
  4. 硬件层 BAR1 显存窗口（判断 BIOS/VBIOS ReBAR 状态）与早期 30 系 VBIOS 风险提示
  5. 总显存与当前桌面可用显存（配合局内 ≥1GB 余量提醒与全面战场建议）
  6. Windows 显示器实时 HDR 开关状态（Win32 DisplayConfig 只读 API）
  7. 4 处着色器缓存精准定位与体积统计（官方 / Steam / WeGame / 自定义目录 PSOCache + 3 处系统缓存）
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File ".\check_pc.ps1"
  powershell -NoProfile -ExecutionPolicy Bypass -File ".\check_pc.ps1" -CustomPath "D:\Games\Delta Force"
#>
param(
    [string]$CustomPath = ""
)

$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Normalize-Path([string]$p) {
    if ([string]::IsNullOrWhiteSpace($p)) { return $null }
    $p = $p.Trim().Trim('"').Trim("'")
    if ($p.StartsWith('\??\')) { $p = $p.Substring(4) }
    try { return [IO.Path]::GetFullPath($p).TrimEnd('\') } catch { return $p.TrimEnd('\') }
}

function Get-DirStats([string]$dirPath) {
    if (-not (Test-Path -LiteralPath $dirPath -PathType Container)) {
        return @{ Exists = $false; Count = 0; Bytes = [int64]0; MB = 0.0 }
    }
    $files = @(Get-ChildItem -LiteralPath $dirPath -File -Recurse -Force -ErrorAction SilentlyContinue)
    $bytes = ($files | Measure-Object -Property Length -Sum).Sum
    if (-not $bytes) { $bytes = [int64]0 }
    return @{ Exists = $true; Count = $files.Count; Bytes = [int64]$bytes; MB = [math]::Round($bytes / 1MB, 2) }
}

function Find-NvidiaSmi {
    $cmd = Get-Command nvidia-smi -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) { return $cmd.Source }
    foreach ($p in @(
        (Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'),
        'C:\Program Files\NVIDIA Corporation\NVSMI\nvidia-smi.exe'
    )) {
        if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
    }
    return $null
}

function Parse-NvidiaDriverFromWmi([string]$wmiVer) {
    # 例如 32.0.16.2140 -> 去掉点最后 5 位 62140 -> 621.40
    if (-not $wmiVer) { return $null }
    $digits = ($wmiVer -replace '[^0-9]', '')
    if ($digits.Length -ge 5) {
        $tail5 = $digits.Substring($digits.Length - 5)
        return "{0}.{1}" -f $tail5.Substring(0, 3), $tail5.Substring(3, 2)
    }
    return $null
}

function Get-LiveHdrStatus {
    $results = New-Object System.Collections.Generic.List[object]
    $typeName = 'DfFpsHdrProbeV1'
    if (-not ($typeName -as [type])) {
        $cs = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class DfFpsHdrProbeV1 {
    [StructLayout(LayoutKind.Sequential)] struct LUID { public uint LowPart; public int HighPart; }
    [StructLayout(LayoutKind.Sequential)] struct DISPLAYCONFIG_RATIONAL { public uint Numerator; public uint Denominator; }
    [StructLayout(LayoutKind.Sequential)] struct DISPLAYCONFIG_PATH_SOURCE_INFO { public LUID adapterId; public uint id; public uint modeInfoIdx; public uint statusFlags; }
    [StructLayout(LayoutKind.Sequential)] struct DISPLAYCONFIG_PATH_TARGET_INFO {
        public LUID adapterId; public uint id; public uint modeInfoIdx; public uint outputTechnology;
        public uint rotation; public uint scaling; public DISPLAYCONFIG_RATIONAL refreshRate;
        public uint scanLineOrdering; public bool targetAvailable; public uint statusFlags;
    }
    [StructLayout(LayoutKind.Sequential)] struct DISPLAYCONFIG_PATH_INFO { public DISPLAYCONFIG_PATH_SOURCE_INFO sourceInfo; public DISPLAYCONFIG_PATH_TARGET_INFO targetInfo; public uint flags; }
    [StructLayout(LayoutKind.Sequential)] struct DISPLAYCONFIG_MODE_INFO { public uint infoType; public uint id; public LUID adapterId; [MarshalAs(UnmanagedType.ByValArray, SizeConst = 48)] public byte[] pad; }
    [StructLayout(LayoutKind.Sequential)] struct DISPLAYCONFIG_DEVICE_INFO_HEADER { public int type; public uint size; public LUID adapterId; public uint id; }
    [StructLayout(LayoutKind.Sequential)] struct DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO { public DISPLAYCONFIG_DEVICE_INFO_HEADER header; public uint value; public int colorEncoding; public uint bitsPerColorChannel; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct DISPLAYCONFIG_TARGET_DEVICE_NAME {
        public DISPLAYCONFIG_DEVICE_INFO_HEADER header; public uint flags; public uint outputTechnology;
        public ushort edidManufactureId; public ushort edidProductCodeId; public uint connectorInstance;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string monitorFriendlyDeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string monitorDevicePath;
    }

    [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint numPathArrayElements, out uint numModeInfoArrayElements);
    [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint numPathArrayElements, [Out] DISPLAYCONFIG_PATH_INFO[] pathArray, ref uint numModeInfoArrayElements, [Out] DISPLAYCONFIG_MODE_INFO[] modeInfoArray, IntPtr currentTopologyId);
    [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(ref DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO requestPacket);
    [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(ref DISPLAYCONFIG_TARGET_DEVICE_NAME requestPacket);

    public static List<string> Query() {
        var list = new List<string>();
        uint pc, mc;
        if (GetDisplayConfigBufferSizes(2, out pc, out mc) != 0) return list;
        var paths = new DISPLAYCONFIG_PATH_INFO[pc];
        var modes = new DISPLAYCONFIG_MODE_INFO[mc];
        if (QueryDisplayConfig(2, ref pc, paths, ref mc, modes, IntPtr.Zero) != 0) return list;
        for (int i = 0; i < pc; i++) {
            var name = new DISPLAYCONFIG_TARGET_DEVICE_NAME();
            name.header.type = 2;
            name.header.size = (uint)Marshal.SizeOf(typeof(DISPLAYCONFIG_TARGET_DEVICE_NAME));
            name.header.adapterId = paths[i].targetInfo.adapterId;
            name.header.id = paths[i].targetInfo.id;
            DisplayConfigGetDeviceInfo(ref name);

            var color = new DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO();
            color.header.type = 9;
            color.header.size = (uint)Marshal.SizeOf(typeof(DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO));
            color.header.adapterId = paths[i].targetInfo.adapterId;
            color.header.id = paths[i].targetInfo.id;
            if (DisplayConfigGetDeviceInfo(ref color) == 0) {
                bool supported = (color.value & 1) != 0;
                bool enabled = (color.value & 2) != 0;
                string label = string.IsNullOrEmpty(name.monitorFriendlyDeviceName) ? ("Display " + (i + 1)) : name.monitorFriendlyDeviceName;
                list.Add(label + "|" + supported + "|" + enabled);
            }
        }
        return list;
    }
}
'@
        try { Add-Type -TypeDefinition $cs -ErrorAction Stop } catch {}
    }
    try {
        $probeType = $typeName -as [type]
        if ($probeType) {
            foreach ($row in $probeType::Query()) {
                $p = $row -split '\|'
                if ($p.Count -ge 3) {
                    $results.Add([pscustomobject]@{
                        Monitor   = $p[0]
                        Supported = ($p[1] -eq 'True')
                        Enabled   = ($p[2] -eq 'True')
                    })
                }
            }
        }
    } catch {}
    return ,$results.ToArray()
}

$sw = [Diagnostics.Stopwatch]::StartNew()
$now = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'

Write-Output "================================================================"
Write-Output "  《三角洲行动》df-fps 自动提帧体检报告（纯只读 · 零修改）"
Write-Output "  检测时间：$now"
Write-Output "================================================================"
Write-Output ""

# ---------------- 1. 系统版本与磁盘分区 ----------------
Write-Output "【1】Windows 系统门槛检查"
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
$buildNum = 0
if ($cv.CurrentBuildNumber) { [void][int]::TryParse([string]$cv.CurrentBuildNumber, [ref]$buildNum) }
$ubr = $cv.UBR
$dispVer = [string]$cv.DisplayVersion
$isWin11 = ($buildNum -ge 22000)
$osLabel = if ($isWin11) { "Windows 11 $dispVer (Build $buildNum.$ubr)" } else { "$($cv.ProductName) $dispVer (Build $buildNum.$ubr)" }

Write-Output "  系统版本：$osLabel"
if ($buildNum -ge 26100) {
    Write-Output "  判定结果：[通过] 满足 Win11 24H2+ 门槛，可正常搭配 617.42 驱动与 ReBAR v2。"
} else {
    Write-Output "  判定结果：[不达标] 当前为 Win10 或 Win11 23H2 及更早版本，不建议硬追新驱动 + ReBAR v2，建议留用稳定老驱动。"
}

# 系统盘分区格式（关 CSM 必要前提）
try {
    $sysDisks = @(Get-Disk -ErrorAction Stop | Where-Object { $_.IsSystem -or $_.IsBoot })
    if ($sysDisks.Count -gt 0) {
        $dInfo = ($sysDisks | ForEach-Object { "Disk$($_.Number) $($_.FriendlyName) ($($_.PartitionStyle))" }) -join ' ; '
        Write-Output "  系统盘分区：$dInfo"
        if ($sysDisks | Where-Object { $_.PartitionStyle -ne 'GPT' }) {
            Write-Output "  分区提醒：[警告] 存在非 GPT 系统盘，进 BIOS 关闭 CSM 前务必先确认/无损转 GPT，否则将无法开机。"
        }
    }
} catch {
    Write-Output "  系统盘分区：普通权限未读到（如需进 BIOS 关 CSM，请先在磁盘管理确认系统盘为 GPT）。"
}
Write-Output ""

# ---------------- 2. 设备形态（台式机 / 笔记本） ----------------
Write-Output "【2】设备形态识别"
$enc = Get-CimInstance Win32_SystemEnclosure -ErrorAction SilentlyContinue
$bat = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
$laptopChassis = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
$isLaptop = ($bat.Count -gt 0)
if (-not $isLaptop -and $enc -and $enc.ChassisTypes) {
    foreach ($ct in $enc.ChassisTypes) {
        if ($laptopChassis -contains [int]$ct) { $isLaptop = $true; break }
    }
}
$wmiGpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.PNPDeviceID -match '^PCI\\' })
$nvWmiGpus = @($wmiGpus | Where-Object { $_.PNPDeviceID -match 'VEN_10DE' -or $_.Name -match 'NVIDIA' })
foreach ($g in $wmiGpus) {
    if ($g.Name -match '(?i)Laptop GPU|Max-Q|Mobile') { $isLaptop = $true }
}

if ($isLaptop) {
    Write-Output "  设备类型：笔记本电脑（检测到电池/便携形态或 Laptop GPU）"
    Write-Output "  笔记本提醒："
    Write-Output "    - 驱动请认准 notebook 结尾的 617.42 WHQL，并尽量切到独显直连（MUX）+ 插电性能模式。"
    Write-Output "    - 请先在 GPU-Z -> Advanced -> PCIe Resizable BAR 确认 BIOS 未锁死 Above 4G 与 ReBAR。"
    Write-Output "    - 若 NVIDIA App 内无 ReBAR 开关，直接开 NPI 搜 Delta Force，仅将 rBAR - Enable v2 改为 Enabled 点 Apply。"
} else {
    Write-Output "  设备类型：台式机"
}
Write-Output ""

# ---------------- 3. 显卡、驱动、显卡改名与硬件 ReBAR (BAR1) ----------------
Write-Output "【3】显卡、驱动版本与硬件 ReBAR 状态"
$smiExe = Find-NvidiaSmi
$realGpuName = $null
$driverVerStr = $null
$vbiosVer = $null
$vramTotalMiB = $null
$vramFreeMiB = $null
$vramUsedMiB = $null
$bar1TotalMiB = $null

if ($smiExe) {
    $csvLine = (& $smiExe --query-gpu=name,driver_version,vbios_version,memory.total,memory.free,memory.used --format=csv,noheader,nounits 2>$null | Select-Object -First 1)
    if ($csvLine) {
        $cols = $csvLine -split ',\s*'
        if ($cols.Count -ge 6) {
            $realGpuName  = $cols[0].Trim()
            $driverVerStr = ($cols[1].Trim() -split '\s+')[0]
            $vbiosVer     = $cols[2].Trim()
            [void][double]::TryParse($cols[3].Trim(), [ref]$vramTotalMiB)
            [void][double]::TryParse($cols[4].Trim(), [ref]$vramFreeMiB)
            [void][double]::TryParse($cols[5].Trim(), [ref]$vramUsedMiB)
        }
    }
    $memOut = (& $smiExe -q -d MEMORY 2>$null) -join "`n"
    if ($memOut -match 'BAR1 Memory Usage[\s\S]*?Total\s*:\s*(\d+)\s*MiB') {
        $bar1TotalMiB = [int]$Matches[1]
    }
}

if (-not $realGpuName -and $nvWmiGpus.Count -gt 0) {
    $realGpuName = $nvWmiGpus[0].Name
    $driverVerStr = Parse-NvidiaDriverFromWmi $nvWmiGpus[0].DriverVersion
}

if ($realGpuName) {
    Write-Output "  真实显卡型号：$realGpuName"
    if ($vbiosVer) { Write-Output "  显卡 VBIOS：$vbiosVer" }

    # 显卡改名检测（对比注册表 WMI 名称 vs nvidia-smi 真实型号）
    $wmiNvName = if ($nvWmiGpus.Count -gt 0) { $nvWmiGpus[0].Name } else { "" }
    if ($wmiNvName -and ($wmiNvName -ne $realGpuName) -and ($wmiNvName -match '(?i)1050\s*Ti|750\s*Ti')) {
        Write-Output "  显卡改名状态：[已启用] 系统注册表显示为 `"$wmiNvName`"（真实硬件：$realGpuName）"
        Write-Output "  改名提醒：请确保游戏内「着色器质量」设为最低，否则改名不生效、树木仍会晃动；每次换驱动后需重跑改名脚本。"
    } elseif ($wmiNvName -and ($wmiNvName -ne $realGpuName)) {
        Write-Output "  注册表显示名：$wmiNvName"
    }

    # 30/40/50 系判定与早期 30 系 VBIOS 识别
    $isRtx304050 = ($realGpuName -match '(?i)RTX\s*(30|40|50)\d{2}')
    $isEarly30Risk = ($realGpuName -match '(?i)RTX\s*(3060\s*Ti|3070|3080|3090)' -and $realGpuName -notmatch '(?i)Laptop')
    if ($isRtx304050) {
        Write-Output "  架构兼容性：[支持] 属于 RTX 30/40/50 系显卡，支持 ReBAR v2。"
    } else {
        Write-Output "  架构兼容性：[不支持] 非 RTX 30/40/50 系显卡，不支持 ReBAR v2（仍可清缓存与做完整预热）。"
    }

    # 驱动版本判定
    Write-Output "  NVIDIA 驱动版本：$driverVerStr"
    $drvNum = 0.0
    if ($driverVerStr -and [double]::TryParse($driverVerStr, [ref]$drvNum)) {
        if ($drvNum -ge 621.14 -and $drvNum -le 621.35) {
            Write-Output "  驱动判定：[高危写盘坑!] 621.14–621.35 存在后台狂写固态硬盘日志 Bug，强烈建议按 6 步闭环 DDU 换装 617.42 WHQL！"
        } elseif ($drvNum -ge 621.40) {
            Write-Output "  驱动判定：[提醒] 621.40/621.47 已修写盘，多数机器正常；若遇到闪屏/花屏或想一步到位求稳，建议按 6 步闭环 DDU 换装同样原生支持 ReBAR v2 的 617.42 WHQL。"
        } elseif ([math]::Abs($drvNum - 617.42) -lt 0.001) {
            Write-Output "  驱动判定：[推荐达标] 当前已是稳健版 617.42 WHQL，无写盘 Bug 且原生支持 ReBAR v2。"
        } elseif ($drvNum -ge 616.56) {
            Write-Output "  驱动判定：[可用] 该分支支持 ReBAR v2；如追求稳健统一，推荐使用 617.42 WHQL。"
        } else {
            Write-Output "  驱动判定：[偏旧] 低于 616.56，尚未原生内置 rBAR - Enable v2；若满足 Win11 24H2+ 且想开启，建议按 6 步闭环升级至 617.42 WHQL。"
        }
    }

    # BAR1 显存窗口 -> 硬件/BIOS/VBIOS ReBAR 状态
    if ($null -ne $bar1TotalMiB) {
        if ($bar1TotalMiB -ge 1024) {
            Write-Output "  硬件 ReBAR (BAR1)：$bar1TotalMiB MiB -> [已开启] 主板 BIOS 与显卡 VBIOS 层的 Resizable BAR 均已生效！"
        } else {
            Write-Output "  硬件 ReBAR (BAR1)：$bar1TotalMiB MiB -> [未开启] 主板 BIOS 或显卡 VBIOS 尚未开启 Resizable BAR。"
            if ($isEarly30Risk) {
                Write-Output "  早期 30 系 VBIOS 警告：[重点核查] 早期批次 RTX 3060 Ti/3070/3080/3090 出厂 VBIOS 可能未带 ReBAR 支持。"
                Write-Output "    -> 确认主板 BIOS 全开后，打开 GPU-Z -> Advanced -> PCIe Resizable BAR："
                Write-Output "       若顶部仍 Disabled、下方硬件支持或 BIOS 开启项为 No，请去对应显卡品牌官网按精确型号刷官方 VBIOS（严禁跨品牌，刷写期间绝对不能断电）。"
            }
        }
    } else {
        Write-Output "  硬件 ReBAR (BAR1)：未读取到 BAR1 大小，建议用 GPU-Z -> Advanced -> PCIe Resizable BAR 核对。"
    }

    # 显存容量与当前桌面空闲显存
    if ($null -ne $vramTotalMiB) {
        $totGB  = [math]::Round($vramTotalMiB / 1024, 1)
        $freeGB = [math]::Round($vramFreeMiB / 1024, 1)
        $usedGB = [math]::Round($vramUsedMiB / 1024, 1)
        Write-Output "  显存状态：总显存 $totGB GB | 当前桌面已用 $usedGB GB | 当前空闲 $freeGB GB"
        if ($totGB -le 8.5) {
            Write-Output "  显存与模式建议：不搞 8G 一刀切——ReBAR 本身不同游戏/场景收益各异（NVIDIA App 默认用自动白名单，部分场景监控可能略多占几百兆显存映射）。打「烽火地带」显存宽裕可放心开；若打「全面战场」或显存快吃满时开完反而顿卡掉帧，先降纹理或 30 秒关回自动/禁用对比，哪个顺用哪个。"
        } else {
            Write-Output "  显存与模式建议：总显存充裕，打「烽火地带」建议开启 ReBAR v2；打「全面战场」若出现顿卡波动可 30 秒关回自动/禁用对比，哪个顺用哪个（完整预热照常保留）。"
        }
    }
    Write-Output "  DLSS / DLAA 建议：切勿无脑开 DLAA（100% 原生分辨率折损帧数大），建议先从游戏内「DLSS 均衡档」起步，不够清晰加质量档，帧数不够切性能档。"

    # NVIDIA 控制面板安装状态检测（高频问题：DDU 装完新版 DCH 驱动后桌面右键找不到控制面板）
    $nvcpStore = $null
    try { $nvcpStore = Get-AppxPackage -Name 'NVIDIACorp.NVIDIAControlPanel' -ErrorAction SilentlyContinue | Select-Object -First 1 } catch {}
    $nvcpClassic = (Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'NVIDIA Corporation\Control Panel Client\nvcplui.exe') -PathType Leaf)
    if ($nvcpStore) {
        Write-Output "  NVIDIA 控制面板：[已安装] Microsoft Store 版 (v$($nvcpStore.Version))，桌面右键可正常调出。"
    } elseif ($nvcpClassic) {
        Write-Output "  NVIDIA 控制面板：[已安装] 传统桌面版。"
    } else {
        Write-Output "  NVIDIA 控制面板：[未检测到] 若桌面右键没有「NVIDIA 控制面板」，可直接打开 Windows 微软商店（Microsoft Store）免费搜索下载 `"NVIDIA Control Panel`" 即可恢复（日常调 ReBAR v2 和全局电源/缓存设置用 NVIDIA App 也可完成）。"
    }
} else {
    $otherNames = ($wmiGpus | ForEach-Object { $_.Name }) -join ', '
    Write-Output "  检测到显卡：$otherNames"
    Write-Output "  判定结果：[非 NVIDIA 显卡] 本套 NVIDIA 617.42 + ReBAR v2 方案仅针对 N 卡 RTX 30/40/50 系；下方 4 处着色器缓存扫描仍可正常使用。"
}
Write-Output ""

# ---------------- 4. Windows 显示器 HDR 状态（加分排查项） ----------------
Write-Output "【4】Windows HDR 显示状态（加分防闪屏检查）"
$hdrList = @(Get-LiveHdrStatus)
if ($hdrList.Count -gt 0) {
    $anyHdrOn = $false
    foreach ($h in $hdrList) {
        $stateText = if ($h.Enabled) { "已开启 [注意]" } elseif ($h.Supported) { "已关闭 [良好]" } else { "显示器不支持/未开启 [良好]" }
        if ($h.Enabled) { $anyHdrOn = $true }
        Write-Output "  - $($h.Monitor)：HDR $stateText"
    }
    if ($anyHdrOn) {
        Write-Output "  HDR 提醒：[注意] 检测到 Windows HDR 已开启。若在 Win11 + 新驱动下遇到游戏闪屏、发灰或黑屏，建议先在 Windows 系统->显示中关闭 HDR 排查。"
    }
} else {
    Write-Output "  未获取到显示器 HDR 状态（可手动在 Windows 设置 -> 系统 -> 显示 -> HDR 核对）。"
}
Write-Output ""

# ---------------- 5. 游戏运行状态 & 4 处着色器缓存精准探测 ----------------
Write-Output "【5】《三角洲行动》4 处着色器缓存扫描（只读统计）"

$runningProcs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)DeltaForce|delta_force_launcher' })
if ($runningProcs.Count -gt 0) {
    $pDesc = ($runningProcs | ForEach-Object { "$($_.ProcessName)(PID=$($_.Id))" }) -join ', '
    Write-Output "  [运行中警告] 检测到游戏/启动器正在运行：$pDesc"
    Write-Output "               如需清理缓存，请先彻底关闭游戏和启动器，防止文件被占用！"
}

$foundGames = @{}
function Register-FromRoot([string]$rootPath, [string]$sourceTag) {
    $root = Normalize-Path $rootPath
    if (-not $root) { return $false }
    if ($root -match '\.[A-Za-z0-9]{2,4}$') { $root = Split-Path -Path $root -Parent }
    if ($root -match '(?i)^(.+\\DeltaForce)\\Binaries\\Win64$') { $root = $Matches[1] }
    elseif ($root -match '(?i)^(.+\\DeltaForce)\\Binaries$')    { $root = $Matches[1] }
    elseif ($root -match '(?i)^(.+)\\launcher$')               { $root = $Matches[1] }

    $candidates = @(
        (Join-Path $root 'Saved'),
        (Join-Path $root 'DeltaForce\Saved'),
        (Join-Path $root 'Game\DeltaForce\Saved'),
        (Join-Path $root 'Delta Force\DeltaForce\Saved'),
        (Join-Path $root 'Delta Force\Game\DeltaForce\Saved')
    )
    if ($root -match '(?i)\\DeltaForce\\Saved$') { $candidates = @($root) + $candidates }
    elseif ($root -match '(?i)\\DeltaForce\\Saved\\PSOCache$') { $candidates = @(Split-Path -Path $root -Parent) + $candidates }

    $hitAny = $false
    foreach ($cand in $candidates) {
        $normSaved = Normalize-Path $cand
        if (-not $normSaved -or $normSaved -notmatch '(?i)\\DeltaForce\\Saved$') { continue }
        if (Test-Path -LiteralPath $normSaved -PathType Container) {
            $dfRoot = Split-Path -Path $normSaved -Parent
            $hasExe = Test-Path -LiteralPath (Join-Path $dfRoot 'Binaries\Win64\DeltaForceClient-Win64-Shipping.exe') -PathType Leaf
            $hasConfig = Test-Path -LiteralPath (Join-Path $normSaved 'Config') -PathType Container
            $psoDir = Join-Path $normSaved 'PSOCache'
            $hasPso = Test-Path -LiteralPath $psoDir -PathType Container
            if ($hasExe -or $hasConfig -or $hasPso) {
                $key = $normSaved.ToLowerInvariant()
                if (-not $foundGames.ContainsKey($key)) {
                    $foundGames[$key] = @{
                        SavedDir = $normSaved
                        PsoDir   = $psoDir
                        HasExe   = $hasExe
                        Sources  = New-Object System.Collections.Generic.List[string]
                    }
                }
                if (-not $foundGames[$key].Sources.Contains($sourceTag)) {
                    $foundGames[$key].Sources.Add($sourceTag)
                }
                $hitAny = $true
            }
        }
    }
    return $hitAny
}

foreach ($pr in $runningProcs) { try { if ($pr.Path) { [void](Register-FromRoot $pr.Path '运行中进程') } } catch {} }
if ($CustomPath) { [void](Register-FromRoot $CustomPath '自定义路径') }

# 第 1 层：Windows 执行记录 / 注册表
$mui = Get-ItemProperty 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache' -ErrorAction SilentlyContinue
if ($mui) { foreach ($prop in $mui.PSObject.Properties) { if ($prop.Name -match '(?i)([A-Z]:\\[^"<>|*?]+DeltaForceClient-Win64-Shipping\.exe)') { [void](Register-FromRoot $Matches[1] 'MuiCache') } } }
$compat = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Compatibility Assistant\Store' -ErrorAction SilentlyContinue
if ($compat) { foreach ($prop in $compat.PSObject.Properties) { if ($prop.Name -match '(?i)([A-Z]:\\[^"<>|*?]+(?:DeltaForceClient-Win64-Shipping|delta_force_launcher)\.exe)') { [void](Register-FromRoot $Matches[1] 'AppCompat') } } }
$gpuPref = Get-ItemProperty 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' -ErrorAction SilentlyContinue
if ($gpuPref) { foreach ($prop in $gpuPref.PSObject.Properties) { if ($prop.Name -match '(?i)([A-Z]:\\[^"<>|*?]+DeltaForceClient-Win64-Shipping\.exe)') { [void](Register-FromRoot $Matches[1] 'GPU偏好') } } }
$fw = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules' -ErrorAction SilentlyContinue
if ($fw) { foreach ($prop in $fw.PSObject.Properties) { if ([string]$prop.Value -match '(?i)App=([A-Z]:\\[^|]+DeltaForceClient-Win64-Shipping\.exe)') { [void](Register-FromRoot $Matches[1] '防火墙规则') } } }

# 第 2 层：卸载注册表 / Steam 库 / WeGame
$uninstKeys = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
Get-ItemProperty $uninstKeys -ErrorAction SilentlyContinue | Where-Object {
    $_.DisplayName -match '(?i)三角洲|Delta\s*Force' -or $_.UninstallString -match '(?i)三角洲|Delta\s*Force'
} | ForEach-Object {
    foreach ($raw in @($_.InstallLocation, $_.UninstallString, $_.DisplayIcon)) {
        if ($raw -match '(?i)([A-Z]:\\[^",]+)') { [void](Register-FromRoot $Matches[1] '卸载注册表') }
    }
}

$steamRoots = New-Object System.Collections.Generic.HashSet[string]
foreach ($sp in @(
    (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath,
    (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' -ErrorAction SilentlyContinue).InstallPath
)) {
    if ($sp) {
        $normSp = Normalize-Path ($sp -replace '/', '\')
        if ($normSp -and (Test-Path -LiteralPath $normSp)) { [void]$steamRoots.Add($normSp) }
    }
}
foreach ($sr in @($steamRoots)) {
    $vdf = Join-Path $sr 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        $vdfText = Get-Content -LiteralPath $vdf -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
        foreach ($m in [regex]::Matches($vdfText, '"path"\s+"([^"]+)"')) {
            $lib = Normalize-Path ($m.Groups[1].Value -replace '\\\\', '\')
            if ($lib) { [void]$steamRoots.Add($lib) }
        }
    }
}
foreach ($lib in $steamRoots) {
    foreach ($name in @('Delta Force', 'Delta Force Demo')) {
        $p = Join-Path $lib "steamapps\common\$name"
        if (Test-Path -LiteralPath $p) { [void](Register-FromRoot $p 'Steam库') }
    }
}

$fixedDrives = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady })
foreach ($d in $fixedDrives) {
    foreach ($wgSub in @('WeGameApps\rail_apps', 'Program Files (x86)\WeGame\apps', 'WeGame\apps')) {
        $wgApps = Join-Path $d.Name $wgSub
        if (Test-Path -LiteralPath $wgApps -PathType Container) {
            Get-ChildItem -LiteralPath $wgApps -Directory -ErrorAction SilentlyContinue | Where-Object {
                $_.Name -match '(?i)三角洲|Delta|^df$'
            } | ForEach-Object { [void](Register-FromRoot $_.FullName 'WeGame') }
        }
    }
}

# 第 3 层：桌面 & 开始菜单快捷方式
$deskDirs = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory')) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
$menuDirs = @((Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'), (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs')) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
$wsh = New-Object -ComObject WScript.Shell
foreach ($ld in $deskDirs) {
    Get-ChildItem -LiteralPath $ld -Filter '*.lnk' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)三角洲|Delta' } | ForEach-Object {
        try { $t = $wsh.CreateShortcut($_.FullName).TargetPath; if ($t) { [void](Register-FromRoot $t '桌面快捷方式') } } catch {}
    }
}
foreach ($ld in $menuDirs) {
    Get-ChildItem -LiteralPath $ld -Filter '*.lnk' -Depth 2 -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)三角洲|Delta' } | ForEach-Object {
        try { $t = $wsh.CreateShortcut($_.FullName).TargetPath; if ($t) { [void](Register-FromRoot $t '开始菜单快捷方式') } } catch {}
    }
}

# 第 4 层：前 3 层未命中时剪枝全盘扫描
if ($foundGames.Count -eq 0) {
    $skipSet = New-Object System.Collections.Generic.HashSet[string]([StringComparer]::OrdinalIgnoreCase)
    @(
        'Windows','Users','ProgramData','$Recycle.Bin','System Volume Information',
        'Recovery','PerfLogs','MSOCache','Config.Msi','Intel','AMD','NVIDIA',
        'WindowsApps','Common Files','Microsoft','Microsoft Visual Studio','JetBrains',
        'Git','nodejs','Python311','Python312','Python313','msys64','MinGW','Docker','WSL',
        'node_modules','.git','.vscode','.vs','.venv','venv','__pycache__',
        'Content','Engine','Binaries','Plugins','Intermediate','DerivedDataCache',
        'Logs','Crashes','Temp','Cache','Caches','Packages','WinSxS','SysWOW64','System32','DriverStore'
    ) | ForEach-Object { [void]$skipSet.Add($_) }

    $queue = New-Object 'System.Collections.Generic.Queue[object]'
    foreach ($d in $fixedDrives) { $queue.Enqueue(@($d.Name.TrimEnd('\'), 0)) }
    while ($queue.Count -gt 0) {
        $item = $queue.Dequeue()
        $cur = [string]$item[0]; $depth = [int]$item[1]
        if (Test-Path -LiteralPath (Join-Path $cur 'DeltaForce\Saved') -PathType Container) {
            [void](Register-FromRoot $cur '全盘扫描'); continue
        }
        if ($depth -ge 4) { continue }
        $isPF = ($cur -match '(?i)^[A-Z]:\\Program Files( \(x86\))?$')
        foreach ($sub in (Get-ChildItem -LiteralPath ($cur + '\') -Directory -ErrorAction SilentlyContinue)) {
            if ($sub.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($skipSet.Contains($sub.Name)) { continue }
            if ($isPF -and $sub.Name -notmatch '(?i)Delta|三角洲|Steam|WeGame|Tencent|Epic|Game') { continue }
            if ($sub.Name -ieq 'DeltaForce') {
                if (Test-Path -LiteralPath (Join-Path $sub.FullName 'Saved') -PathType Container) { [void](Register-FromRoot $sub.FullName '全盘扫描') }
                continue
            }
            $queue.Enqueue(@($sub.FullName, $depth + 1))
        }
    }
}

$totalMB = 0.0
$totalFiles = 0

Write-Output "  [A] 游戏目录 PSOCache："
if ($foundGames.Count -eq 0) {
    Write-Output "      未自动定位到《三角洲行动》目录（可带 -CustomPath `"游戏目录`" 重新扫描）。"
} else {
    $idx = 1
    foreach ($kv in ($foundGames.GetEnumerator() | Sort-Object Name)) {
        $g = $kv.Value
        $st = Get-DirStats $g.PsoDir
        $src = ($g.Sources -join ' + ')
        if ($st.Exists -and $st.Count -gt 0) {
            Write-Output ("      #{0} [{1}] {2} -> {3} 个文件，约 {4:N2} MB" -f $idx, $src, $g.PsoDir, $st.Count, $st.MB)
            if ($st.MB -gt 500.0) {
                $gbNote = if ($st.MB -ge 1024.0) { "（约 $([math]::Round($st.MB / 1024.0, 2)) GB）" } else { "" }
                Write-Output ("         预热状态：[参考通过] 约 {0:N2} MB{1}（> 500 MB），只要进游戏时预热进度条缓慢走满 100% 通常就没问题（不同显卡/画质/平台体积各异）。" -f $st.MB, $gbNote)
            } elseif ($st.MB -gt 350.0) {
                Write-Output "         预热状态：[请结合预热过程判断] 350–500 MB（高于常见 273–300 MB 假预热；若亲眼看到进度条缓慢走满 100% 大概率也已正常，若一闪而过建议重清复检）。"
            } else {
                Write-Output ("         预热状态：[偏小提醒：疑似未完整预热！] 仅 {0:N2} MB（<= 350 MB）！若预热一闪而过，请核对启动器已加 -dx12 -WarmAllPSOWhenLaunch（长期保留不用删）并重清跑满 100%！" -f $st.MB)
            }
            $totalMB += $st.MB; $totalFiles += $st.Count
        } else {
            Write-Output ("      #{0} [{1}] {2} -> 当前为空/不存在（尚未生成预热缓存）" -f $idx, $src, $g.PsoDir)
        }
        $idx++
    }
}

Write-Output "  [B] 用户目录 3 处系统与 N 卡缓存："
$userCaches = @(
    @{ Name = 'DirectX 系统缓存 (Local\D3DSCache)';      Path = Join-Path $env:LOCALAPPDATA 'D3DSCache' },
    @{ Name = 'NVIDIA 新版缓存 (Local\NVIDIA\DXCache)';  Path = Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache' },
    @{ Name = 'NVIDIA 旧版残留 (LocalLow\NVIDIA\DXCache)'; Path = Join-Path $env:USERPROFILE 'AppData\LocalLow\NVIDIA\DXCache' }
)
foreach ($uc in $userCaches) {
    $st = Get-DirStats $uc.Path
    if ($st.Exists -and $st.Count -gt 0) {
        Write-Output ("      - {0}：{1} -> {2} 个文件，约 {3:N2} MB" -f $uc.Name, $uc.Path, $st.Count, $st.MB)
        $totalMB += $st.MB; $totalFiles += $st.Count
    } else {
        Write-Output ("      - {0}：{1} -> 当前为空/不存在" -f $uc.Name, $uc.Path)
    }
}

$sw.Stop()
Write-Output ""
Write-Output ("  缓存汇总：共 {0} 个缓存文件，预计可释放约 {1:N2} MB（扫描耗时 {2} ms）" -f $totalFiles, $totalMB, $sw.ElapsedMilliseconds)
Write-Output "================================================================"
Write-Output "  [安全提示] 本脚本为纯只读体检，未修改任何系统设置、未删除任何文件。"
Write-Output "  如需清理以上 4 处着色器缓存，请先关闭游戏并明确确认后再执行 clean_cache.ps1 -ConfirmClean。"
Write-Output "================================================================"
