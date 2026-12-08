# df-fps

《三角洲行动》**ReBAR v2 + 617.42 驱动自动体检**、**4 处着色器缓存一键安全清理**与 **预热结果纯只读验收（防 300MB 假预热）** Skill。

- 所属开源合集：[github.com/Ailabin/fps-skills](https://github.com/Ailabin/fps-skills)
- 离线压缩包：`df-fps.zip`（适用于网络无法直连 GitHub 时，在电脑版豆包工作「我的技能 → 新建 → 上传技能」直接拖入使用）

## 包含文件

```text
df-fps/
├── SKILL.md                  # AI Skill 指令与三层安全规范
├── README.md                 # 本说明文档
└── scripts/
    ├── check_pc.ps1          # 纯只读体检脚本（零修改、零删除、零联网；含 N 卡控制面板与预热状态检测）
    └── clean_cache.ps1       # 严格白名单缓存清理与预热验收脚本（-ConfirmClean 清理 / -VerifyWarmup 只读验收）
```

## 命令行独立运行（不依赖任何 AI 客户端亦可直接审计与使用）

```powershell
# 1. 纯只读体检（查看系统 / 驱动 / 硬件 ReBAR / 显存 / HDR / 4 处缓存）
powershell -NoProfile -ExecutionPolicy Bypass -File ".\scripts\check_pc.ps1"

# 2. 清理预览（默认不加 -ConfirmClean 绝不删除任何文件）
powershell -NoProfile -ExecutionPolicy Bypass -File ".\scripts\clean_cache.ps1" -DryRun

# 3. 确认清理 4 处着色器缓存（建议先彻底关闭游戏和启动器）
powershell -NoProfile -ExecutionPolicy Bypass -File ".\scripts\clean_cache.ps1" -ConfirmClean

# 4. 进游戏跑完着色器预热后，纯只读验收是否完整预热（防 275–300 MB 假预热）
powershell -NoProfile -ExecutionPolicy Bypass -File ".\scripts\clean_cache.ps1" -VerifyWarmup
```

## 安全白名单说明

`clean_cache.ps1` 仅允许操作以下 4 类目录，且强制做路径规范化与末尾规则校验，任何非白名单路径都会被硬拦截：

1. 已验证存在的游戏目录 `*\DeltaForce\Saved\PSOCache`（自动兼容官方启动器、Steam、WeGame 与自定义目录）
2. `%LOCALAPPDATA%\D3DSCache`（仅清理内部文件，保留目录）
3. `%LOCALAPPDATA%\NVIDIA\DXCache`（仅清理内部文件，保留目录）
4. `%USERPROFILE%\AppData\LocalLow\NVIDIA\DXCache`（仅清理内部文件，保留目录）

## 清完缓存必做：添加启动指令并重新预热着色器

清理完成后，请先在对应启动器中添加完整预热启动指令 **`-dx12 -WarmAllPSOWhenLaunch`**：

- **官方三角洲启动器**：右上角 **「用户」→「设置」→「启动命令行」** 添加 `-dx12 -WarmAllPSOWhenLaunch`
- **WeGame**：右下角 **「三个点（…）」→「助手设置」→「启动命令行」** 添加 `-dx12 -WarmAllPSOWhenLaunch`
- **Steam**：游戏库右键 **《Delta Force》→「属性」→「通用」→「启动选项」** 添加 `-dx12 -WarmAllPSOWhenLaunch`

加好后重新打开《三角洲行动》，耐心等待**首次完整着色器预热**跑满 `100%`。

## 防假预热：预热完记得验收 + 启动参数长期保留不用删！

判断完整预热成功看两点（不同显卡、画质与平台体积各异，不必强求都达到 `1.5 GB`）：
1. **看过程（最准）**：进游戏能看到着色器预热进度条从头缓慢推进跑满 `100%`（而非一闪而过）；
2. **看体积参考**：实测偶发表面预热完实际仅约 `273–300 MB`（未完整编译）。预热结束后，在豆包工作回复 **`检查预热`**（或命令行运行 `clean_cache.ps1 -VerifyWarmup`），通常 **`> 500 MB`** 大概率就没问题；**`-dx12 -WarmAllPSOWhenLaunch` 启动参数长期保留不用删**，以后游戏更新或重装显卡驱动都会自动完整预热，减少打架开镜卡顿。

## 常见问题：重装驱动后桌面右键没有「NVIDIA 控制面板」？

DDU 清洁装完新版 DCH 驱动后，有时默认只安装 NVIDIA App、桌面右键看不到传统的 NVIDIA 控制面板。直接打开 **Windows 微软商店（Microsoft Store）** 搜索 **`NVIDIA Control Panel`** 免费下载安装即可恢复右键菜单（日常调 ReBAR v2 和全局设置直接用 NVIDIA App 也完全够用）。
