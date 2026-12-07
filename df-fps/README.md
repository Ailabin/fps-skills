# df-fps

《三角洲行动》**ReBAR v2 + 617.42 驱动自动体检**与 **4 处着色器缓存一键安全清理** Skill。

- 所属开源合集：[github.com/Ailabin/fps-skills](https://github.com/Ailabin/fps-skills)
- 离线压缩包：`df-fps.zip`（适用于网络无法直连 GitHub 时，在电脑版豆包工作「我的技能 → 新建 → 上传技能」直接拖入使用）

## 包含文件

```text
df-fps/
├── SKILL.md                  # AI Skill 指令与三层安全规范
├── README.md                 # 本说明文档
└── scripts/
    ├── check_pc.ps1          # 纯只读体检脚本（零修改、零删除、零联网）
    └── clean_cache.ps1       # 严格白名单缓存清理脚本（必须显式传 -ConfirmClean 才删除）
```

## 命令行独立运行（不依赖任何 AI 客户端亦可直接审计与使用）

```powershell
# 1. 纯只读体检（查看系统 / 驱动 / 硬件 ReBAR / 显存 / HDR / 4 处缓存）
powershell -NoProfile -ExecutionPolicy Bypass -File ".\scripts\check_pc.ps1"

# 2. 清理预览（默认不加 -ConfirmClean 绝不删除任何文件）
powershell -NoProfile -ExecutionPolicy Bypass -File ".\scripts\clean_cache.ps1" -DryRun

# 3. 确认清理 4 处着色器缓存（建议先彻底关闭游戏和启动器）
powershell -NoProfile -ExecutionPolicy Bypass -File ".\scripts\clean_cache.ps1" -ConfirmClean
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

加好后重新打开《三角洲行动》，耐心等待**首次完整着色器预热**全部跑完即可。
