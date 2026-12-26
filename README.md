# Windows 电脑医生 · Windows PC Doctor

给 Codex 使用的 Windows 排障 Skill。适合处理“关了显示器再打开就黑屏”“电脑昨晚突然重启”“更新驱动之后还有没有报错”这类问题。

先把不同日志中的设备变化、显卡报错、桌面进程崩溃和系统启动排到同一条时间线上，再根据证据提出下一步。可单独运行 PowerShell 脚本查看 JSON，无需安装 Python 或第三方 PowerShell 模块。

## 使用示例

> 用 $windows-pc-doctor 查一下昨晚九点到十点的黑屏。我关过显示器，重新打开就没画面了。先别改设置。

> 用 $windows-pc-doctor 对比修复前后显卡版本、分辨率和刷新率，列出还没验证的项目。

> 用 $windows-pc-doctor 做一次完整体检。把无法读取的项目单独列出，别把“读不到”算作“正常”。

## 安装

**直接交给 Codex 安装**　将下面这段话复制到 Codex。

> 请从 https://github.com/Bob-27/windows-pc-doctor 安装 skills/windows-pc-doctor 到我的个人技能目录。先检查代码，遇到同名 Skill 停下。安装后运行仓库里的模拟测试，不要改系统设置。

**手动安装**　[下载 ZIP](https://github.com/Bob-27/windows-pc-doctor/archive/refs/heads/main.zip) 并解压，进入包含 README.md 的目录，用 PowerShell 执行以下命令。它只复制 Skill 文件，如有同名目录就停止。

```powershell
$homeDir = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }
$skills = Join-Path $homeDir 'skills'
$target = Join-Path $skills 'windows-pc-doctor'
if (Test-Path -LiteralPath $target) { throw 'Skill already exists' }
New-Item -ItemType Directory -Force -Path $skills | Out-Null
Copy-Item -LiteralPath './skills/windows-pc-doctor' -Destination $target -Recurse -ErrorAction Stop
```

在新的 Codex 会话中用 `$windows-pc-doctor` 调用。如未发现，请重新启动 Codex。也可以仅在当前项目的 `.agents/skills/` 下放置同名 Skill 文件夹。

## 独立运行

推荐使用 PowerShell 7，已在 Windows 11 上实测。脚本以 Windows PowerShell 5.1 为最低语法版本，未在 5.1 下完成运行验证。先用当前权限检查。若某项被策略或权限限制，请仅申请必要的访问权。

```powershell
$scan = './skills/windows-pc-doctor/scripts/Get-PcEvidence.ps1'
& $scan -Mode Quick

# 时间按目标电脑当地时间填写
$r = & $scan -Mode Display -Since '2026-01-08 17:30' -Until '2026-01-08 18:30' | ConvertFrom-Json
$r.Coverage
$r.Timeline | Format-Table
$r.DisplayPairs | Format-Table
```

| 模式 | 采集内容 |
| --- | --- |
| Quick | 硬件、系统、存储、事件概况 |
| Display / Crash | 显示与崩溃事件、关机和重启，Crash 同时查看内存与存储 |
| Performance | CPU、内存和磁盘活动快照 |
| Network | 连接状态与 DNS 配置数量，无外部探测 |
| Security | Defender 及防火墙状态 |
| Full | 全部采集项 |

所有模式包含操作系统与显卡快照。默认窗口 24 小时，最长 31 天。每类查询默认取最新 300 条，可用 `-Limit` 指定 10 至 2000 条。输出以 UTC 标时，快照反映当前配置。

## 如何看结果

以下是虚构的例子。时间差用于提示需要核对的事件，不能独立证明故障原因。

| 相对时间 | 记录 |
| --- | --- |
| 0 ms | Windows 检测到显示器移除 |
| +85 ms | 显卡驱动报错 |
| +42 s | 桌面窗口管理器崩溃 |

`DisplayPairs` 仅配对间隔不超过两秒的相邻相关事件，不跨越睡眠、唤醒或重启。多屏系统还需要人工确认具体屏幕。`Coverage` 中的 unavailable 表示读取失败，truncated 表示日志被截断。看到空数组时请先检查这两项。

## 边界与隐私

- 采集脚本只读，结果写入标准输出，不主动联网、不留后台服务、不自动安装或重启。经用户授权的修复由 Codex 根据现场条件另行执行。
- 默认省略原始日志正文、用户名、电脑名、序列号、设备实例路径和网络地址。时间、硬件型号和软件版本仍可能识别设备。将报告交给模型或对外分享前请检查内容。
- 不能替代离线硬件检测、杀毒引擎或远程连接工具。Windows 无法启动时需另行获取证据。

[Skill 入口](skills/windows-pc-doctor/SKILL.md) · [排查方法](skills/windows-pc-doctor/references/triage.md) · [诊断报告模板](skills/windows-pc-doctor/references/report.md)

## 测试

运行 `./tests/Test-Doctor.ps1`。测试使用模拟事件，覆盖时间排序、跨重启隔离、漏读、重复配对和敏感字段过滤，不需要读取实际设备日志。
