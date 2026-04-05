# Gemma 4 部署清单

## 准备

- 已安装 OpenClaw
- 已有可用的 Google AI Studio API key
- 已确认本机使用的 OpenClaw 版本在 2026.3.x 左右
- 已备份 `~/.openclaw/openclaw.json`

## 配置

- 在 `~/.openclaw/.env` 写入 `OPENCLAW_GOOGLE_AI_API_KEY`
- 给 `~/.openclaw/.env` 设置 `600` 权限
- 在 `models.providers` 下新增自定义 `google-ai`
- 模型 ID 使用 `gemma-4-31b-it`
- 模型配置里写入 `reasoning: false`
- 在 `agents.defaults.model.primary` 设置 `google-ai/gemma-4-31b-it`
- 保留原有 fallback 模型
- 在 `agents.defaults.models` 给 Gemma 4 配置别名 `gemma4`

## 验证

- `jq empty ~/.openclaw/openclaw.json`
- `openclaw config validate`
- `openclaw gateway restart`
- `openclaw gateway status`
- `openclaw models list | grep -i 'gemma\\|google-ai'`
- `openclaw models status --probe`

## API 验证

- `curl ... /v1beta/models` 能看到 `models/gemma-4-31b-it`
- `generateContent` 普通文本生成成功
- function calling 请求能返回 `functionCall`

## 经验提醒

- 不建议把 key 直接写进 `auth-profiles.json`
- 不建议把通用 `GOOGLE_API_KEY` 当作这条链路的唯一变量名
- 如果 `gateway status` 提示 LaunchAgent 用的是 `nvm` Node，后续可考虑 `openclaw doctor --repair`
