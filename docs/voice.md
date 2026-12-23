# 配置本地中文朗读

窗语开源版默认支持文字聊天。本地语音需要两部分数据，分别是模型和兼容的音色参数。安装包不附带权重、参考录音、说话人样本或音色参数。请仅使用来源可靠并获准用于上述用途的文件。

## 1. 放置模型

在「设置 → 声音」点击「打开模型目录」，放入 [MLX 版 Qwen3-TTS 12Hz 1.7B Base](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-1.7B-Base-bf16/tree/a6eb4f68e4b056f1215157bb696209bc82a6db48) 对应文件。目录结构如下。

```text
~/Library/Application Support/WindowTalkOSS/
├── Models/
│   └── Qwen3-TTS-1.7B-Base/
│       ├── config.json
│       ├── model.safetensors
│       ├── speech_tokenizer/
│       └── …其余清单文件
└── Voices/
    └── Qwen3-1.7B/
        └── voice-01.safetensors
```

标准模型约 4.54 GB，所需文件、字节数和 SHA-256 见 [Model.json](../Resources/Model.json)。若已有兼容的本地 4 位量化模型，可将其放到同级的 `Qwen3-TTS-1.7B-Base-Q4/`，约 2.41 GB，须匹配 [ModelQ4.json](../Resources/ModelQ4.json)。应用启动时按大小优先识别 Q4，其次是标准模型。安装模型后请重新启动开源版。应用不会从其他应用的数据目录自动导入文件。

## 2. 导入并试听

点一个空位的「导入」，选择兼容的中文音色参数文件。导入会立即把文件复制到本机，按位置命名为 `voice-01.safetensors` 至 `voice-06.safetensors`。已有文件不会被覆盖。选择音色，点「试听」，按需打开「自动朗读」并保存。首次加载模型可能需要等待。更换或移除音色前请退出应用，在上述 Voices 子目录管理相应文件。

**普通录音、语音模型权重、单独的声纹向量均无法直接导入。** 文件应来自获授权的兼容提供方，本项目不制作或提供第三方声线。若没有合适的文件，可以继续使用文字和听写功能。

## 参数格式

每个文件是单个 SafeTensors 容器，最多 32 MiB。适配 [1.7B 模型配置](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-1.7B-Base-bf16/blob/main/config.json) 和锁定版本的 MLX Audio Swift。头部元数据 `__metadata__.language` 填写字符串 `"2055"`，对应中文。

| 张量名 | 类型与维度 | 含义 |
| --- | --- | --- |
| `speaker` | F16、BF16 或 F32，2048 个元素，允许前置单例维 | 说话人嵌入 |
| `speech` | I32、U32 或 I64，形状 [1,16,T] | 参考语音编码 |
| `text` | I32、U32 或 I64，形状 [1,N] | 配套参考文本的词元编号 |

T 和 N 都应大于零。应用检查基本结构、类型、数据区间和文件大小，无法验证文件提供方的授权、音色质量或词元含义。音色参数可能保留可识别声音和参考文本信息，请不要上传到公开仓库。

[返回项目主页](../README.md)
