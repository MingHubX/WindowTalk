# 窗语 · WindowTalk OSS

一款为 Apple Silicon Mac 设计的中文桌面聊天应用。小夏会随每句话切换表情，窗外的海湾也会从白昼变成暮色和星夜。

**0.6.0**　·　macOS 14 及以上　·　SwiftUI　·　Apache-2.0

![窗语开源版的黄昏海湾和小夏](docs/evening.png)

[白昼](docs/day.png) · [夜晚](docs/night.png) · [本地语音配置](docs/voice.md) · [构建与发布检查](#构建与发布检查)

## 开始聊天

1. 解压 Apple Silicon 应用包，打开「窗语开源版」，或按照下方说明从源码构建。当前构建使用本机临时签名，未经 Apple 公证。
2. 打开设置（⌘,），填入自己的 [DeepSeek API Key](https://platform.deepseek.com/api_keys)，点「测试连接」，确认后保存。连接测试只查询模型列表。聊天和主动问候会调用所选模型，费用由自己的 API 账户承担。
3. 输入消息，按回车发送。小夏可在十种静态表情间切换。点左上角可切换白昼、黄昏、夜晚或跟随时间。角色名称、性格和开场白可在设置中修改。

文字聊天只需要 DeepSeek 密钥。应用独立运行，无需 Muse 或本地服务器。**朗读是可选项**，首次安装没有模型和音色。要启用本地朗读，需要另行准备 Qwen3-TTS 模型和有权使用的中文音色参数文件。六个位置用于存放用户自己的音色。应用不提供音色制作、录音复刻或系统声音回退。

## 隐私和权限

| 功能 | 数据去向 |
| --- | --- |
| 聊天 | 发送给 DeepSeek 的内容包括当前消息、角色名和设定、最近 10 轮对话与最新 40 条已确认记忆。最近的主动问候也可能进入聊天上下文。 |
| 长期记忆 | 模型只提出建议。确认后才保存。清空聊天不会清除记忆，删除记忆也不会删除原始聊天记录。 |
| 普通话听写 | 点麦克风后请求麦克风和语音识别权限，仅在系统支持本机识别时使用。音频不发给 DeepSeek，识别文字可编辑并由用户发送。 |
| 中文朗读 | 试听、朗读和重播在本机运行，使用可选的 MLX 语音引擎。完整句子只在内存缓存，最多 32 句且总量不超过 8 MB。 |
| 主动陪伴 | 默认关闭。启用后仅在本机根据聚焦窗口标题推断活动类别，向 DeepSeek 提供活动类别和时长，不附标题、应用名、截图、聊天记录或记忆。 |

密钥使用 macOS 钥匙串服务 `com.minghubx.windowtalk.oss.deepseek`。如需移除，可清空密钥并保存。开源版应用标识是 `com.minghubx.windowtalk.oss`。设置、记忆和聊天记录以明文保存在 `~/Library/Application Support/WindowTalkOSS/journal.json`。模型和音色也在此独立目录下，应用不会自动迁移其他版本的数据或权限。请勿将个人数据目录提交到 Git。

### 主动陪伴

打开「设置 → 主动陪伴」，为开源版单独授权 macOS 辅助功能并保存。系统授予的能力比读取标题更广。应用只查询当前聚焦窗口的标题，不读取正文、剪贴板和屏幕像素。分类来自关键词，可能误判或遗漏敏感场景。处理机密信息时可在菜单栏暂停或关闭。

应用约每 10 秒检查一次。默认持续使用同一窗口 1 分钟后触发，**没有每日上限和额外间隔**，持续活动时一小时可能产生约 60 次请求。切换窗口、类别变化、约 3 分钟无输入、返回窗语都会重置计时。合盖、睡眠、显示器休眠和锁屏时暂停，恢复后从零计时。已发出的请求仍可能计费。通知可选，主动朗读默认关闭。

## 构建与发布检查

建议使用带有 Metal Toolchain 的完整 Xcode、Swift 6.3 或更新版本，以及 Python 3.9+。Python 仅用于检查发布文件。首次构建由 SwiftPM 获取固定版本的依赖。运行应用无需 Python。

```bash
./verify.sh
./build.sh
dist/窗语开源版.app/Contents/Helpers/VoiceEngine --self-test
```

- `./verify.sh` 使用临时数据和模拟接口检查消息、记忆、主动陪伴、睡眠、音色导入和界面。它不需要密钥或本地模型。截图位于 `.build/`。
- `./build.sh` 检查许可证、构建并签名应用，扫描应用和 ZIP。输出为 `dist/窗语开源版.app` 及 `dist/WindowTalk-OSS-0.6.0-arm64.zip`。
- 引擎自检只做 MLX 向量运算。另行安装模型和至少一套合法音色后，可运行 `./verify.sh --live`，校验权重并执行静音朗读测试。
- 依赖变动后，先检查 `Engine/Package.resolved` 和 `./Tools/notices.sh` 输出，再更新 `Resources/ThirdParty/Dependencies.txt`。请复核新增的嵌套组件与资源。
- 提交前检查 `git status --short` 与 `git diff --cached`。运行 `./Tools/source.sh` 可从当前工作目录打包公开源码。扫描是辅助检查，公开前仍须核对文件清单。不要把整个工作目录或个人运行数据打包上传。

## 来源与许可

窗语开源版的自有代码采用 [Apache License 2.0](LICENSE)，详见 [NOTICE](NOTICE)。本项目是独立的社区应用，与素材作者和模型供应方没有官方隶属关系。

- 设计灵感来自 [nyosegawa/muse-talk](https://github.com/nyosegawa/muse-talk)。聊天界面和运行逻辑用 Swift 重写。三种海湾窗景由 [SwiftUI 代码](Sources/BayView.swift) 绘制。
- 「小夏」是应用内可修改的昵称。人物及应用图标使用 [MissionHub 开源社区的 MissionHub 娘](https://github.com/missionhub-oss/mascot)，保留[原始许可](Resources/ThirdParty/MissionHub-LICENSE.txt)及[版权声明](Resources/ThirdParty/MissionHub-NOTICE.txt)。应用对角色动作帧进行了命名、取景和图标适配。
- 本地朗读依赖 [MLX Swift](https://github.com/ml-explore/mlx-swift) 与 [MLX Audio Swift](https://github.com/Neywa-Labs/mlx-audio-swift)。见[依赖许可汇总](Resources/ThirdParty/Dependencies.txt)。自行安装的模型、音色和第三方 API 分别适用各自的许可及使用条件。
