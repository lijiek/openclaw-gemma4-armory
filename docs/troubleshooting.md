# 排障手册

## 1. `openclaw models list` 看不到 `google-ai/gemma-4-31b-it`

优先检查：

- `openclaw.json` 是否写进了 `models.providers.google-ai`
- `api` 是否写成 `google-generative-ai`
- JSON 是否有效
- 网关是否已重启

建议执行：

```bash
jq empty ~/.openclaw/openclaw.json
openclaw config validate
openclaw gateway restart
```

## 2. `openclaw models status --probe` 里 Gemma 4 失败

排查顺序：

- `~/.openclaw/.env` 是否真的被网关读到
- 变量名是否和配置里的 SecretRef 一致
- API key 是否有效
- `baseUrl` 是否为 `https://generativelanguage.googleapis.com/v1beta`

建议先做 Google 原生 API 验证，确认问题是在 OpenClaw 层还是 Google 层。

## 3. 探针里出现一个无关的 `google/...` 404

这通常不是 Gemma 4 本身坏了，而是你把 key 放在了：

```text
GOOGLE_API_KEY
```

然后 OpenClaw 顺便激活了内置 `google` provider。

解决方法：

- 换成专属变量名，比如 `OPENCLAW_GOOGLE_AI_API_KEY`
- 自定义 provider 只引用这个专属变量

## 4. 直接调用 Google API 成功，但 OpenClaw 还是不工作

通常说明问题在以下几层：

- OpenClaw 网关还没重启
- LaunchAgent 没加载新的 `.env`
- `openclaw.json` 的模型目录项没配齐
- `primary` 指向了错误的 provider/model id

## 5. function calling 不返回 `functionCall`

先别急着怀疑完全不支持，先看完整 `parts`：

```bash
... | jq '.candidates[0].content.parts'
```

有时模型会先吐出若干 `thought: true` 片段，再在后面的 part 里返回真正的 `functionCall`。

## 6. 网关状态里提示 `RPC probe: failed` 或异常关闭

优先检查：

- 端口是否被旧进程占用
- 重启后是否真的切到新的配置
- `openclaw gateway restart` 后是否等了几秒再 probe

## 7. LaunchAgent 提示使用 `nvm` 路径

这不是 Gemma 4 专属问题，而是 OpenClaw 服务部署方式的问题。

短期影响：

- 一般不影响当前 Gemma 4 接入

长期风险：

- Node 版本升级后，LaunchAgent 指向的路径可能失效

建议：

```bash
openclaw doctor --repair
```

## 8. 为什么文章里建议改 `auth-profiles.json`，但这里不主推

因为“能用”和“适合长期维护”是两件事。

把 key 写进 `auth-profiles.json`：

- 上手快
- 但更容易形成明文散落
- 对 daemon/服务化场景不如 `~/.openclaw/.env` + SecretRef 干净

如果你是一次性临时实验，可以用明文方式；如果你是常驻网关，推荐本文方案。
