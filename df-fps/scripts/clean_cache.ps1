<#
.SYNOPSIS
  《三角洲行动》4 处着色器缓存安全白名单清理脚本（必须显式传 -ConfirmClean 才会删除）。
.DESCRIPTION
  严格白名单规则：
  1. 游戏 PSOCache：路径规范化后末尾必须严格匹配 \DeltaForce\Saved\PSOCache（禁止包含 .. 或指向其他目录）
  2. 系统 3 处缓存：仅清理 %LOCALAPPDATA%\D3DSCache、%LOCALAPPDATA%\NVIDIA\DXCache、
     %USERPROFILE%\AppData\LocalLow\NVIDIA\DXCache 内部文件与空子目录，保留根目录本身。
  3. 默认安全模式：未传 -ConfirmClean 或传入 -DryRun 时，仅输出将清理清单，绝不删除任何文件。
.EXAMPLE
  # 预览模式（不删文件）
  powershell -NoProfile -ExecutionPolicy Bypass -File ".\clean_cache.ps1" -DryRun
  # 确认执行清理
  powershell -NoProfile -ExecutionPolicy Bypass -File ".\clean_cache.ps1" -ConfirmClean
#>
param(
    [switch]$ConfirmClean,
    [switch]$DryRun,
    [string]$CustomPath = ""
)

$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

$isDryRun = ($DryRun -or (-not $ConfirmClean))

function Normalize-Path([string]$p) {
    if ([string]::IsNullOrWhiteSpace($p)) { return $null }
    $p = $p.Trim().Trim('"').Trim("'")
    if ($p.StartsWith('\??\')) { $p = $p.Substring(4) }
    try { return [IO.Path]::GetFullPath($p).TrimEnd('\') } catch { return $null }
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

function Clear-FolderContents([string]$dirPath) {
    $deletedFiles = 0; $skippedFiles = 0; $freedBytes = [int64]0
    if (-not (Test-Path -LiteralPath $dirPath -PathType Container)) {
        return @{ Deleted = 0; Skipped = 0; FreedBytes = [int64]0 }
    }
    foreach ($f in @(Get-ChildItem -LiteralPath $dirPath -File -Recurse -Force -ErrorAction SilentlyContinue)) {
        $sz = $f.Length
        try {
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
            $deletedFiles++
            $freedBytes += $sz
        } catch {
            $skippedFiles++
        }
    }
    $subDirs = @(Get-ChildItem -LiteralPath $dirPath -Directory -Recurse -Force -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending)
    foreach ($sd in $subDirs) {
        try {
            if (@(Get-ChildItem -LiteralPath $sd.FullName -Force -ErrorAction SilentlyContinue).Count -eq 0) {
                Remove-Item -LiteralPath $sd.FullName -Force -ErrorAction Stop
            }
        } catch {}
    }
    return @{ Deleted = $deletedFiles; Skipped = $skippedFiles; FreedBytes = $freedBytes }
}

Write-Output "================================================================"
Write-Output "  《三角洲行动》df-fps 4 处着色器缓存白名单清理工具"
if ($isDryRun) {
    Write-Output "  运行模式：[安全预览 DryRun] 未传 -ConfirmClean，绝不删除任何文件"
} else {
    Write-Output "  运行模式：[已确认清理] 仅操作严格白名单内的 4 类着色器缓存"
}
Write-Output "================================================================"

# 0. 检查游戏或启动器是否运行中
$procs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)DeltaForce|delta_force_launcher' })
if ($procs.Count -gt 0) {
    $pDesc = ($procs | ForEach-Object { "$($_.ProcessName)(PID=$($_.Id))" }) -join ', '
    Write-Output "[警告] 检测到游戏或启动器仍在运行：$pDesc"
    Write-Output "       占用中的缓存文件会被安全跳过，建议关闭游戏后重跑以获得最彻底效果。"
}

# 1. 定位有效 DeltaForce\Saved\PSOCache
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
                    $foundGames[$key] = @{ PsoDir = $psoDir; Sources = New-Object System.Collections.Generic.List[string] }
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

foreach ($pr in $procs) { try { if ($pr.Path) { [void](Register-FromRoot $pr.Path '运行中进程') } } catch {} }
if ($CustomPath) { [void](Register-FromRoot $CustomPath '自定义路径') }

$mui = Get-ItemProperty 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache' -ErrorAction SilentlyContinue
if ($mui) { foreach ($prop in $mui.PSObject.Properties) { if ($prop.Name -match '(?i)([A-Z]:\\[^"<>|*?]+DeltaForceClient-Win64-Shipping\.exe)') { [void](Register-FromRoot $Matches[1] 'MuiCache') } } }
$compat = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Compatibility Assistant\Store' -ErrorAction SilentlyContinue
if ($compat) { foreach ($prop in $compat.PSObject.Properties) { if ($prop.Name -match '(?i)([A-Z]:\\[^"<>|*?]+(?:DeltaForceClient-Win64-Shipping|delta_force_launcher)\.exe)') { [void](Register-FromRoot $Matches[1] 'AppCompat') } } }
$gpuPref = Get-ItemProperty 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' -ErrorAction SilentlyContinue
if ($gpuPref) { foreach ($prop in $gpuPref.PSObject.Properties) { if ($prop.Name -match '(?i)([A-Z]:\\[^"<>|*?]+DeltaForceClient-Win64-Shipping\.exe)') { [void](Register-FromRoot $Matches[1] 'GPU偏好') } } }
$fw = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules' -ErrorAction SilentlyContinue
if ($fw) { foreach ($prop in $fw.PSObject.Properties) { if ([string]$prop.Value -match '(?i)App=([A-Z]:\\[^|]+DeltaForceClient-Win64-Shipping\.exe)') { [void](Register-FromRoot $Matches[1] '防火墙规则') } } }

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
    if ($sp) { $normSp = Normalize-Path ($sp -replace '/', '\'); if ($normSp -and (Test-Path -LiteralPath $normSp)) { [void]$steamRoots.Add($normSp) } }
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

$psoTargets = New-Object System.Collections.Generic.List[string]
foreach ($kv in ($foundGames.GetEnumerator() | Sort-Object Name)) {
    $normPso = Normalize-Path $kv.Value.PsoDir
    if ($normPso -and ($normPso -match '(?i)\\DeltaForce\\Saved\\PSOCache$') -and (Test-Path -LiteralPath $normPso -PathType Container)) {
        $psoTargets.Add($normPso)
    }
}

$userCaches = @(
    @{ Name = 'DirectX 系统缓存 (D3DSCache)';      Path = (Normalize-Path (Join-Path $env:LOCALAPPDATA 'D3DSCache')) },
    @{ Name = 'NVIDIA 新版缓存 (Local\DXCache)';    Path = (Normalize-Path (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache')) },
    @{ Name = 'NVIDIA 旧版残留 (LocalLow\DXCache)'; Path = (Normalize-Path (Join-Path $env:USERPROFILE 'AppData\LocalLow\NVIDIA\DXCache')) }
)

if ($isDryRun) {
    $previewMB = 0.0
    $previewCount = 0
    Write-Output ""
    Write-Output "待清理白名单目标预览："
    foreach ($pso in $psoTargets) {
        $st = Get-DirStats $pso
        Write-Output ("  [PSOCache] {0} -> {1} 个文件，约 {2:N2} MB" -f $pso, $st.Count, $st.MB)
        $previewMB += $st.MB; $previewCount += $st.Count
    }
    foreach ($uc in $userCaches) {
        $st = Get-DirStats $uc.Path
        if ($st.Exists -and $st.Count -gt 0) {
            Write-Output ("  [{0}] {1} -> {2} 个文件，约 {3:N2} MB" -f $uc.Name, $uc.Path, $st.Count, $st.MB)
            $previewMB += $st.MB; $previewCount += $st.Count
        }
    }
    Write-Output ""
    Write-Output ("预览汇总：共 {0} 个文件，约 {1:N2} MB。当前未删除任何文件；确认清理请传 -ConfirmClean。" -f $previewCount, $previewMB)
    Write-Output "提示：正式清理后请确认启动器已添加 -dx12 -WarmAllPSOWhenLaunch，并重新打开游戏完成着色器预热。"
    exit 0
}

# 执行白名单清理
$sumDeleted = 0; $sumSkipped = 0; $sumFreedBytes = [int64]0
Write-Output ""

foreach ($pso in $psoTargets) {
    # 二次硬白名单校验
    if ($pso -notmatch '(?i)^[A-Z]:\\.+\\DeltaForce\\Saved\\PSOCache$') {
        Write-Output "  [安全拦截] 路径未通过白名单校验，已跳过：$pso"
        continue
    }
    $st = Get-DirStats $pso
    try {
        Remove-Item -LiteralPath $pso -Recurse -Force -ErrorAction Stop
        $sumDeleted += $st.Count
        $sumFreedBytes += $st.Bytes
        Write-Output ("  [已清理] {0}（删除 {1} 个文件，释放 {2:N2} MB）" -f $pso, $st.Count, $st.MB)
    } catch {
        $res = Clear-FolderContents $pso
        $sumDeleted += $res.Deleted; $sumSkipped += $res.Skipped; $sumFreedBytes += $res.FreedBytes
        Write-Output ("  [部分清理] {0}（删除 {1} 个，跳过占用 {2} 个，释放 {3:N2} MB）" -f $pso, $res.Deleted, $res.Skipped, ($res.FreedBytes / 1MB))
    }
}

$allowedUserPaths = @(
    (Normalize-Path (Join-Path $env:LOCALAPPDATA 'D3DSCache')).ToLowerInvariant(),
    (Normalize-Path (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache')).ToLowerInvariant(),
    (Normalize-Path (Join-Path $env:USERPROFILE 'AppData\LocalLow\NVIDIA\DXCache')).ToLowerInvariant()
)

foreach ($uc in $userCaches) {
    if (-not $uc.Path -or ($allowedUserPaths -notcontains $uc.Path.ToLowerInvariant())) {
        Write-Output "  [安全拦截] 非白名单系统目录，已跳过：$($uc.Path)"
        continue
    }
    $st = Get-DirStats $uc.Path
    if (-not $st.Exists -or $st.Count -eq 0) {
        Write-Output "  [已跳过] $($uc.Name)：当前已为空"
        continue
    }
    $res = Clear-FolderContents $uc.Path
    $sumDeleted += $res.Deleted; $sumSkipped += $res.Skipped; $sumFreedBytes += $res.FreedBytes
    if ($res.Skipped -gt 0) {
        Write-Output ("  [已清理] {0}：删除 {1} 个文件（释放 {2:N2} MB），跳过 {3} 个占用中文件" -f $uc.Name, $res.Deleted, ($res.FreedBytes / 1MB), $res.Skipped)
    } else {
        Write-Output ("  [已清理] {0}：删除 {1} 个文件（释放 {2:N2} MB）" -f $uc.Name, $res.Deleted, ($res.FreedBytes / 1MB))
    }
}

Write-Output ""
Write-Output "================================================================"
Write-Output ("  清理完成！共删除 {0} 个文件，累计释放约 {1:N2} MB" -f $sumDeleted, ($sumFreedBytes / 1MB))
if ($sumSkipped -gt 0) {
    Write-Output "  另有 $sumSkipped 个系统/驱动正在占用的文件已安全跳过（不影响游戏预热）。"
}
Write-Output ""
Write-Output "  【必做下一步：添加完整预热启动指令 + 重新预热着色器】"
Write-Output "  请先在启动器添加指令：-dx12 -WarmAllPSOWhenLaunch"
Write-Output "    - 官方三角洲启动器：右上角「用户」->「设置」->「启动命令行」添加"
Write-Output "    - WeGame          ：右下角「三个点(...)」->「助手设置」->「启动命令行」添加"
Write-Output "    - Steam           ：游戏库右键 Delta Force ->「属性」->「通用」->「启动选项」添加"
Write-Output "  添加完成后重新打开《三角洲行动》，耐心等待着色器重新完整预热完毕即可！"
Write-Output "================================================================"
