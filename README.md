# Runcomputer 接入 OpenCode 配置仓库（手动 API Key 模式）

把 [Runcomputer](https://runcomputer.id/)（runcomputer.id）接入 OpenCode 的可复用配置包。新机器上 `git clone` 后运行一条 `scripts/setup.sh` 即可，无需重新摸索。

- 接入协议：OpenAI Chat Completions 兼容（`https://api.runcomputer.id/v1`）
- 模型目录：76 个文本模型（含免费模型与 Token Plan），见 [`models.json`](models.json)（来源：<https://runcomputer.id/#harga>，已排除图像/视频模型）
- 默认推荐模型：`deepseek-v4.1-flash-1214-free`（DeepSeek V4.1 Flash 1214 Free，**完全免费** $0/百万 token）
- 官方价格：<https://runcomputer.id/#harga>
- 官方 OpenCode 指南：<https://runcomputer.id/cara-pakai-api-ai-di-opencode>

## 目录结构

```
runcomputer-opencode-config/
├── README.md                          # 本文档
├── models.json                        # 76 个模型 ID 与显示名（可增删）
├── templates/
│   └── opencode-provider.jsonc        # providers 配置块模板（Key 为占位符）
└── scripts/
    └── setup.sh                       # 一键配置脚本（幂等，可重复运行）
```

## 前置条件

1. Runcomputer 账号与 API Key：<https://runcomputer.id/dashboard#apikey>（`rc_live_` 开头）
2. OpenCode ≥ v2.0（建议最新版）
3. `python3`（脚本合并 JSONC 用）

## 快速使用

```bash
git clone git@github.com:zseagate/runcomputer-opencode-config.git
cd runcomputer-opencode-config

# 方式 A：交互式输入 Key（推荐）
bash scripts/setup.sh

# 方式 B：环境变量
RUNCOMPUTER_API_KEY=rc_live_xxxxxxxx bash scripts/setup.sh

# 方式 C：从 Key 文件提取（文件里任意位置有 rc_live_... 即可）
KEY_FILE=/path/to/key.txt bash scripts/setup.sh

# 方式 D：命令行参数
bash scripts/setup.sh --key rc_live_xxxxxxxx

# 可选：同时把默认模型设为免费的 DeepSeek 1214 Free
SET_DEFAULT_MODEL=1 bash scripts/setup.sh --key rc_live_xxxxxxxx
```

验证：

```bash
# OpenCode 识别
opencode models | grep runcomputer

# 实测调用（免费模型，不扣余额）
opencode run -m runcomputer/deepseek-v4.1-flash-1214-free "Reply with exactly: OK"

# 直接测 API
curl -s -X POST "https://api.runcomputer.id/v1/chat/completions" \
  -H "Authorization: Bearer rc_live_xxxxxxxx" \
  -H "Content-Type: application/json" \
  -d '{"model":"deepseek-v4.1-flash-1214-free","messages":[{"role":"user","content":"hi"}]}'
```

配置改完 OpenCode **自动热重载，无需重启**。在 OpenCode 里 `/models` 选择 Runcomputer 分组下的模型即可。

## 脚本做了什么（幂等，重复运行安全）

1. 读取 API Key（交互 / `RUNCOMPUTER_API_KEY` / `KEY_FILE` / `--key`），校验 `rc_live_` 格式。
2. 用 `templates/opencode-provider.jsonc` + `models.json` 生成 `runcomputer` provider 配置块（**手动模式**：`settings.apiKey` 直接写真实 Key），用标记注释 `// >>> RUNCOMPUTER PROVIDER START` / `// <<< RUNCOMPUTER PROVIDER END` 合并进 `~/.config/opencode/opencode.jsonc`：
   - 已存在标记则整体替换；已有 `providers` 则追加；都没有则新建 `providers`；
   - 保留文件里其它 provider 和无关配置；
   - 合并后做 JSON 合法性校验。
3. 将配置文件 `chmod 600`（因为含明文 Key），并输出验证命令。
4. 设置 `SET_DEFAULT_MODEL=1` 时，同时把顶层 `"model"` 设为 `runcomputer/deepseek-v4.1-flash-1214-free`。

可用 `OPENCODE_CONFIG=/path/to/opencode.jsonc` 指定其它配置文件（默认 `~/.config/opencode/opencode.jsonc`）。

## 手动配置参考

### providers 配置块

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "model": "runcomputer/deepseek-v4.1-flash-1214-free",
  "providers": {
    // >>> RUNCOMPUTER PROVIDER START
    "runcomputer": {
      "name": "Runcomputer",
      "package": "@opencode/ai/providers/openai-compatible",
      "settings": {
        "baseURL": "https://api.runcomputer.id/v1",
        "apiKey": "rc_live_xxxxxxxx" // ← 手动模式：直接写真实 Key
      },
      "models": {
        "deepseek-v4.1-flash-1214-free": {
          "modelID": "deepseek-v4.1-flash-1214-free",
          "name": "DeepSeek V4.1 Flash 1214 Free"
        }
        // ... 其余 75 个模型见 models.json / setup.sh 生成的完整块
      }
    }
    // <<< RUNCOMPUTER PROVIDER END
  }
}
```

要点：

- `package` 用 `@opencode/ai/providers/openai-compatible`（OpenCode V2 结构）。
- **手动模式**：`settings.apiKey` 直接写 `rc_live_` 开头的真实 Key（不用 `{env:...}`），配置保存后热重载立即生效，无需重启 OpenCode。
- `modelID` 必须与 Runcomputer 官网目录的模型 ID 完全一致（含连字符与数字），否则 404。
- 增删模型：改 `models.json` 后重跑 `setup.sh`，或直接编辑 `opencode.jsonc` 里的 `runcomputer.models`。

### 为什么用"手动模式"而不是环境变量（踩坑记录）

最初完全照 TeleAI 的方式配置：

```jsonc
"settings": { "baseURL": "https://api.runcomputer.id/v1", "apiKey": "{env:RUNCOMPUTER_API_KEY}" }
```

配合 `~/.config/environment.d/runcomputer.conf` + `~/.bashrc` 的 `export RUNCOMPUTER_API_KEY=...`。结果在 Linux 桌面版（Electron App）里切到 Runcomputer 模型时报：

```
API key required: use the Authorization: Bearer <API key> header or x-api-key: <API key>.  (HTTP 401)
```

原因：`{env:...}` 在服务端**解析配置时**就从进程环境取值，而桌面版后台服务进程启动早于环境变量的写入，进程环境里没有这个变量 → 解析成空字符串。必须注销重登/重启 OpenCode 让服务进程重新继承环境变量后才正常（TeleAI 当年能用正是因为服务重启过）。

改成手动模式（Key 直写 `settings.apiKey`）后：

- ✅ 配置保存即热重载生效，**不依赖进程环境，不需要重启**
- ✅ 新机部署只需一条命令，跨平台（Linux/macOS/Windows 桌面版与终端版通用）
- ⚠️ Key 以明文存在于 `~/.config/opencode/opencode.jsonc`，脚本已 `chmod 600`；不要提交或分享该文件

备选方案：`"apiKey": "{file:~/.config/opencode/runcomputer.key}"` 也能即时生效（文件不存在时为空串）；或者坚持环境变量模式并重启 OpenCode。

## 实测记录（2026-12）

在 OpenCode v2 桌面版（Linux）实测 `runcomputer/deepseek-v4.1-flash-1214-free`：

| 项目 | 结果 |
|---|---|
| 基础对话 | ✅ 正常 |
| 工具调用（Agent 读写文件） | ✅ 正常（read + write 两步 tool 调用成功） |
| 流式输出 SSE | ✅ `HTTP 200` `text/event-stream` 正常分块 |
| 计费 | ✅ `cost: 0`，免费不扣余额 |
| 官方指标（页面） | 成功率 99.7%、输出 ~111 tok/s、中位 TTFT ~5s、ZDR |

## 免费与常用模型

| 模型 ID | 说明 | 价格 |
|---|---|---|
| `deepseek-v4.1-flash-1214-free` | DeepSeek V4.1 Flash 1214 Free | 免费 $0 |
| `deepseek-v4.1-flash-1017` | DeepSeek V4.1 Flash 1017（促销） | 约 $0.0054/百万 token |
| `claude-sonnet-5-5` | Claude Sonnet 5.5 | $0.808 / $4.042 |
| `gpt-6.1-sol` | GPT-6.1 Sol | $0.477 / $2.371 |

完整 76 个模型见 [`models.json`](models.json)。收费模型需账户有余额，免费模型不受余额影响。

## 常见问题

| 现象 | 原因 / 处理 |
|---|---|
| `401 API key required: use the Authorization: Bearer <API key> header...` | `apiKey` 为空或没填：检查 `opencode.jsonc` 里 `runcomputer.settings.apiKey` 是否为真实 `rc_live_...` Key（用 `{env:...}` 且服务进程没该环境变量时也会这样） |
| `401`/`403` Key 无效 | Key 复制不全或已吊销，到 dashboard 重新复制，重跑 `setup.sh` |
| `402 insufficient_quota`（Insufficient balance） | 账户余额不足：充值，或换免费模型 `deepseek-v4.1-flash-1214-free` |
| `404` 模型不存在 | 模型 ID 与官网目录不一致（大小写、连字符、数字），对照 `models.json` |
| `429` | 请求过多，稍后重试 |
| `503` | 模型临时不可用，换一个模型再试 |
| `/models` 里看不到 Runcomputer | 检查 `opencode.jsonc` 是否 JSON 合法、START/END 标记是否完整；可用 `/reload` 强制重载 |
| 改了配置没生效 | OpenCode 自动热重载；不行就 `/reload` 或重启 OpenCode |
| 桌面版环境变量模式不生效 | 见上文「踩坑记录」：需注销重登/重启，或改用手动模式 |
| 想换回环境变量模式 | `apiKey` 改为 `"{env:RUNCOMPUTER_API_KEY}"`，写入 `~/.config/environment.d/runcomputer.conf` 与 `~/.bashrc`，注销重登/重启 OpenCode |

## 安全说明

- 本仓库**不含任何真实 API Key**，模板里是占位符 `__RUNCOMPUTER_API_KEY__`。
- `setup.sh` 生成后的 `~/.config/opencode/opencode.jsonc` 含明文 Key（已 `chmod 600`），属敏感文件，不要提交到仓库或分享给他人。
- Key 若曾在聊天/日志中明文出现过，建议到 dashboard 轮换后重跑 `setup.sh`。
