# OpenClaw Gemma4 Warbook

一份面向实战的中文部署指南，目标是把本地 OpenClaw 稳定接到 Google 原生 Gemma 4，并且保留现有模型作为备用模型池。

这份仓库不是“理论介绍”，而是基于一次真实落地、真实踩坑、真实验证整理出来的可复用方案。

## 这份指南解决什么问题

如果你直接把 Gemma 4 塞进 OpenClaw，常见会遇到这几类问题：

- 用 OpenRouter 或 Hugging Face Router 接入时，tool/function calling 不稳定或不可用
- OpenClaw 内置 provider/catalog 里未必直接带 `gemma-4-31b-it`
- Gemma 4 的流式响应会带 `thought: true` 片段，旧做法容易诱发解析异常
- 网关长期运行时，shell 里可用的环境变量，不一定能被 LaunchAgent/systemd 继承

这份方案的核心目标是：

- 让 `google-ai/gemma-4-31b-it` 成为 OpenClaw 默认主模型
- 保留你原有的 NVIDIA/OpenRouter 模型作为 fallback
- 让 API key 使用方式尽量贴近 OpenClaw 官方推荐的长期运行最佳实践
- 给出一套能验证“文本生成 + function calling + OpenClaw 探针”都通过的闭环

## 最终结论

经过实测，**OpenClaw 2026.3.24** 可以通过一个**自定义 `google-ai` provider**稳定接入 **Gemma 4 31B IT**，关键点如下：

1. 不走 OpenRouter / HF Router 这类中转层来跑 Gemma 4 的 agent tool use。
2. 直接走 Google 原生 `google-generative-ai` 接口。
3. 在模型定义里显式写 `reasoning: false`。
4. 不把密钥明文硬编码进 `auth-profiles.json`，而是放进 `~/.openclaw/.env`，再通过 SecretRef/环境引用读取。
5. 不建议使用过于通用的 `GOOGLE_API_KEY` 变量名作为这条链路的唯一来源，因为它可能顺带激活 OpenClaw 内置 `google` provider，制造无关的 probe 噪音。更干净的做法是单独定义 `OPENCLAW_GOOGLE_AI_API_KEY`。

## 真实验证结果

本方案在一台本地常驻运行的 OpenClaw 网关上验证通过，结果包括：

- `openclaw gateway status` 显示 `RPC probe: ok`
- `openclaw models list` 可以看到 `google-ai/gemma-4-31b-it`
- `openclaw models status --probe` 对 `google-ai/gemma-4-31b-it` 返回 `ok`
- 直连 Google API 可列出 `models/gemma-4-31b-it`
- 文本生成调用成功
- function calling 调用成功，Gemma 4 能返回真实 `functionCall`

## 适用环境

这份方案优先适用于：

- OpenClaw 2026.3.x
- macOS 本地常驻网关
- `launchd` / LaunchAgent 方式运行 OpenClaw
- 已有一套现成的 NVIDIA / OpenRouter 模型配置，希望新增 Gemma 4 而不是替换一切

如果你是 Linux + systemd，原理一样，只是“重启网关”的命令和进程环境注入方式略有区别。

## 仓库结构

```text
.
├── README.md
├── docs
│   ├── deployment-checklist.md
│   └── troubleshooting.md
├── examples
│   ├── openclaw.env.example
│   └── openclaw.json.snippet.json
└── scripts
    └── verify-gemma4.sh
```

## 背景与根因

### 1. 为什么不建议走 OpenRouter / HF Router

在 OpenClaw 里，真正麻烦的不是“能不能聊天”，而是“能不能稳定 tool use”。Gemma 4 如果只是做普通文本问答，中转层有时也能返回结果；但 OpenClaw 的主价值在 agent/tool calling，这时中转层兼容性就会成为短板。

### 2. 为什么要自定义 provider

文章方案的核心判断是对的：与其等内置 catalog 完整收录 Gemma 4，不如直接给 OpenClaw 配一个自定义 provider，显式指定：

- `baseUrl`
- `api`
- `authHeader`
- `models`

而 OpenClaw 2026.3.24 的运行时已经内置了 `google-generative-ai` transport，所以这条路线不需要改 OpenClaw 源码。

### 3. 为什么 `reasoning: false` 很关键

Gemma 4 的响应里会带类似下面这种片段：

```json
{
  "text": "The user wants to call the tool...",
  "thought": true
}
```

如果模型定义或调用链路没处理好，某些版本/组合下就容易在结构化解析阶段出问题。实战里把模型显式标为 `reasoning: false`，是这条链路稳定运行的重要保险丝。

### 4. 为什么不用明文 API key 写进 `auth-profiles.json`

很多教程会直接把 key 塞进：

```json
~/.openclaw/agents/main/agent/auth-profiles.json
```

这当然“能跑”，但对长期运行网关并不优雅。OpenClaw 官方文档更推荐：

- API key 放到网关宿主机环境变量里
- 对 daemon / LaunchAgent 场景，放进 `~/.openclaw/.env`
- 配置文件只保留 SecretRef 或环境引用

这也是本文采用的做法。

## 最终推荐架构

```text
OpenClaw agent
  -> custom provider: google-ai
  -> api: google-generative-ai
  -> baseUrl: https://generativelanguage.googleapis.com/v1beta
  -> apiKey: SecretRef(env -> OPENCLAW_GOOGLE_AI_API_KEY)
  -> model: gemma-4-31b-it
```

模型路由策略：

- 主模型：`google-ai/gemma-4-31b-it`
- 备用模型：保留你已有的 NVIDIA / OpenRouter 模型

## 实施步骤

### 第 0 步：先备份

在开始之前，建议至少备份这两个文件：

```bash
cp ~/.openclaw/openclaw.json ~/.openclaw/openclaw.json.bak-$(date +%Y%m%d-%H%M%S)
cp ~/.openclaw/.env ~/.openclaw/.env.bak-$(date +%Y%m%d-%H%M%S) 2>/dev/null || true
```

### 第 1 步：把 Google key 放到 `~/.openclaw/.env`

推荐变量名：

```bash
OPENCLAW_GOOGLE_AI_API_KEY=YOUR_GOOGLE_AI_STUDIO_API_KEY
```

理由：

- 适合 daemon / LaunchAgent 场景
- 不把密钥直接写进主配置 JSON
- 避免使用 `GOOGLE_API_KEY` 触发内置 `google` provider 的额外探针噪音

可直接参考：

- [examples/openclaw.env.example](examples/openclaw.env.example)

然后把权限收紧：

```bash
chmod 600 ~/.openclaw/.env
```

### 第 2 步：在 `~/.openclaw/openclaw.json` 里新增自定义 provider

把下面这个 provider 合并到 `models.providers` 下：

```json
{
  "google-ai": {
    "baseUrl": "https://generativelanguage.googleapis.com/v1beta",
    "api": "google-generative-ai",
    "authHeader": true,
    "apiKey": {
      "source": "env",
      "provider": "default",
      "id": "OPENCLAW_GOOGLE_AI_API_KEY"
    },
    "models": [
      {
        "id": "gemma-4-31b-it",
        "name": "Gemma 4 31B IT",
        "reasoning": false,
        "input": ["text", "image"],
        "cost": {
          "input": 0,
          "output": 0,
          "cacheRead": 0,
          "cacheWrite": 0
        },
        "contextWindow": 262144,
        "maxTokens": 32768
      }
    ]
  }
}
```

可直接参考：

- [examples/openclaw.json.snippet.json](examples/openclaw.json.snippet.json)

### 第 3 步：把 Gemma 4 设为默认模型

在 `agents.defaults.model` 下设置：

```json
{
  "primary": "google-ai/gemma-4-31b-it",
  "fallbacks": [
    "nvidia/moonshotai/kimi-k2-instruct",
    "nvidia/deepseek-ai/deepseek-v3.2",
    "nvidia/minimaxai/minimax-m2.1",
    "nvidia/z-ai/glm4.7",
    "nvidia/deepseek-ai/deepseek-v3.1-terminus",
    "nvidia/deepseek-ai/deepseek-v3.1",
    "nvidia/qwen/qwen3.5-122b-a10b",
    "nvidia/mistralai/mistral-large-3-675b-instruct-2512",
    "openrouter/arcee-ai/trinity-mini:free",
    "openrouter/nvidia/nemotron-3-super-120b-a12b:free",
    "openrouter/stepfun/step-3.5-flash:free",
    "openrouter/openrouter/free"
  ]
}
```

再给模型一个短别名：

```json
{
  "google-ai/gemma-4-31b-it": {
    "alias": "gemma4"
  }
}
```

这样你就可以在 OpenClaw 里直接：

```text
/model gemma4
```

### 第 4 步：校验配置

如果你准备了临时副本，可以先验 JSON：

```bash
jq empty ~/.openclaw/openclaw.json
openclaw config validate
```

### 第 5 步：重启网关

```bash
openclaw gateway restart
```

然后确认：

```bash
openclaw gateway status
```

目标是看到：

- `RPC probe: ok`

### 第 6 步：检查模型目录

```bash
openclaw models list | grep -i 'gemma\|google-ai'
```

预期至少能看到：

```text
google-ai/gemma-4-31b-it
```

### 第 7 步：做探针验证

```bash
openclaw models status --probe
```

理想状态应出现：

```text
google-ai/gemma-4-31b-it  ...  ok
```

### 第 8 步：做 Google 原生 API 验证

先列模型：

```bash
source ~/.openclaw/.env
curl -sS \
  -H "x-goog-api-key: $OPENCLAW_GOOGLE_AI_API_KEY" \
  "https://generativelanguage.googleapis.com/v1beta/models" \
  | jq -r '.models[]?.name' \
  | grep '^models/gemma-4-31b-it$'
```

再测简单生成：

```bash
curl -sS \
  -H "x-goog-api-key: $OPENCLAW_GOOGLE_AI_API_KEY" \
  -H "Content-Type: application/json" \
  -X POST \
  "https://generativelanguage.googleapis.com/v1beta/models/gemma-4-31b-it:generateContent" \
  -d '{"contents":[{"parts":[{"text":"Reply with OK only."}]}]}' \
  | jq -r '.candidates[0].content.parts[0].text // .error.message'
```

### 第 9 步：做 function calling 验证

```bash
curl -sS \
  -H "x-goog-api-key: $OPENCLAW_GOOGLE_AI_API_KEY" \
  -H "Content-Type: application/json" \
  -X POST \
  "https://generativelanguage.googleapis.com/v1beta/models/gemma-4-31b-it:generateContent" \
  -d '{
    "contents":[
      {
        "role":"user",
        "parts":[
          {
            "text":"Use the add_numbers tool with a=2 and b=3. Do not answer in natural language."
          }
        ]
      }
    ],
    "tools":[
      {
        "functionDeclarations":[
          {
            "name":"add_numbers",
            "description":"Add two numbers.",
            "parameters":{
              "type":"object",
              "properties":{
                "a":{"type":"number"},
                "b":{"type":"number"}
              },
              "required":["a","b"]
            }
          }
        ]
      }
    ],
    "toolConfig":{
      "functionCallingConfig":{"mode":"AUTO"}
    }
  }' \
  | jq '.candidates[0].content.parts'
```

你应该能看到：

- 若干 `thought: true` 片段
- 一个真实的 `functionCall`

这证明 Gemma 4 的工具调用链路本身是通的。

## 切换模型的方法

### 1. 切回 Gemma 4

```text
/model gemma4
```

### 2. 查看可选模型

```text
/model list
```

### 3. 临时切回备用模型

例如：

```text
/model moonshotai/kimi-k2-instruct
/model deepseek-ai/deepseek-v3.2
```

具体能否直接用短别名，取决于你在 `agents.defaults.models` 里怎么配 alias。

## 为什么推荐 `OPENCLAW_GOOGLE_AI_API_KEY` 而不是 `GOOGLE_API_KEY`

这是本次实战里一个非常有价值的经验点。

如果你把自定义 provider 的 key 绑定到：

```text
GOOGLE_API_KEY
```

那么 OpenClaw 可能同时把这把 key 视作内置 `google` provider 的候选认证来源。结果通常不是“不能用”，而是：

- 自定义 `google-ai/gemma-4-31b-it` 可以正常工作
- 但 `openclaw models status --probe` 里会多出一个无关的 `google/...` 探针
- 某些版本下这个内置探针可能报 `404`，让人误以为 Gemma 4 没配好

所以，更推荐：

- 自定义 provider 使用专属变量名
- 例如 `OPENCLAW_GOOGLE_AI_API_KEY`

这样干净得多。

## 安全最佳实践

- 不要把真实 key 提交到 Git 仓库
- 不要把真实 key 明文写进 `README.md`、`examples/`、截图或日志
- `~/.openclaw/.env` 权限尽量保持 `600`
- 如果你必须分享配置，只分享 SecretRef 写法，不分享真实值
- 如果你怀疑 key 泄露，立即在 Google 侧轮换

## 已知注意事项

### 1. LaunchAgent 使用版本管理器里的 Node

有些机器上，`openclaw gateway status` 会提示：

- gateway service PATH 包含 `nvm`
- gateway service uses Node from a version manager

这通常不影响 Gemma 4 接入本身，但可能在未来 Node 升级后带来服务稳定性问题。建议后续单独跑一次：

```bash
openclaw doctor --repair
```

### 2. `agents/main/agent/models.json` 中看到 key 来源

OpenClaw 的状态输出里，可能会把当前 provider 的有效 key 来源显示为：

- `models.json`
- `env`
- `profiles`

这是正常的运行时归因表现，不代表你必须把 key 明文写进 `models.json`。只要你的主配置确实是通过 env SecretRef 引用，且磁盘上没有把 key 硬编码进仓库文件，就没问题。

## 一句话部署清单

如果你只想看最短路径，请看：

- [docs/deployment-checklist.md](docs/deployment-checklist.md)

## 详细排障手册

如果你已经遇到模型不显示、探针失败、Google 404、网关重启后不生效等问题，请看：

- [docs/troubleshooting.md](docs/troubleshooting.md)

## 一键验证脚本

可直接参考：

- [scripts/verify-gemma4.sh](scripts/verify-gemma4.sh)

## 参考资料

- AI超元域：《在OpenClaw实测谷歌开源大模型Gemma 4》  
  <https://www.aivi.fyi/llms/Gemm4-in-OpenClaw>
- OpenClaw 官方文档：Authentication  
  <https://docs.openclaw.ai/gateway/authentication>
- OpenClaw 官方文档：Secrets Management  
  <https://docs.openclaw.ai/gateway/secrets>
- OpenClaw 官方文档：Configuration  
  <https://openclawlab.com/en/docs/gateway/configuration/>
- 本地运行时验证：OpenClaw 2026.3.24 实测

## 许可证建议

如果你准备把这份资料公开发布，推荐加上 MIT License 或 CC BY 4.0。本文仓库默认先不强行附带许可证，你可以按自己的偏好再补。
