#!/usr/bin/env bash
# Runcomputer -> OpenCode 一键配置（手动 API Key 模式，幂等，可重复运行）
# 用法:
#   bash scripts/setup.sh                          # 交互式输入 Key（或在 RUNCOMPUTER_API_KEY 里提供）
#   RUNCOMPUTER_API_KEY=rc_live_xxx bash scripts/setup.sh
#   KEY_FILE=/path/to/key.txt bash scripts/setup.sh   # 从文件提取 rc_live_... Key
#   bash scripts/setup.sh --key rc_live_xxx
#   SET_DEFAULT_MODEL=1 bash scripts/setup.sh      # 同时把默认模型设为免费的 deepseek-v4.1-flash-1214-free
#   OPENCODE_CONFIG=~/.config/opencode/opencode.jsonc bash scripts/setup.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONFIG="${OPENCODE_CONFIG:-$HOME/.config/opencode/opencode.jsonc}"
SET_DEFAULT_MODEL="${SET_DEFAULT_MODEL:-0}"

KEY="${RUNCOMPUTER_API_KEY:-}"
KEY_FILE="${KEY_FILE:-}"

while [ $# -gt 0 ]; do
  case "$1" in
    --key)
      [ $# -ge 2 ] || { echo "ERROR: --key 需要一个值"; exit 1; }
      KEY="$2"; shift 2 ;;
    --key=*) KEY="${1#*=}"; shift ;;
    -h|--help)
      sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) echo "ERROR: 未知参数: $1（支持 --key <KEY>、-h/--help）"; exit 1 ;;
  esac
done

echo "==> 1/3 读取 Runcomputer API Key"
if [ -z "$KEY" ] && [ -n "$KEY_FILE" ]; then
  if [ ! -f "$KEY_FILE" ]; then
    echo "ERROR: Key 文件不存在: $KEY_FILE"; exit 1
  fi
  KEY="$(grep -oE 'rc_live_[A-Za-z0-9]+' "$KEY_FILE" | head -1 || true)"
  [ -n "$KEY" ] || { echo "ERROR: 在 $KEY_FILE 里没找到 rc_live_ 开头的 Key"; exit 1; }
fi
if [ -z "$KEY" ] && [ -t 0 ]; then
  read -rsp "Runcomputer API key (rc_live_...): " KEY
  echo
fi
if [ -z "$KEY" ]; then
  echo "ERROR: 未提供 API Key。用 RUNCOMPUTER_API_KEY=...、KEY_FILE=... 或 --key ... 指定"
  echo "       Key 在 https://runcomputer.id/dashboard#apikey 获取"
  exit 1
fi
if ! printf '%s' "$KEY" | grep -qE '^rc_live_[A-Za-z0-9]+$'; then
  echo "ERROR: Key 格式不对（应以 rc_live_ 开头，只含字母数字）"; exit 1
fi
echo "    Key 已读取（${KEY:0:12}...）"

echo "==> 2/3 生成 providers 配置块并合并到 $CONFIG"
mkdir -p "$(dirname "$CONFIG")"
python3 - "$CONFIG" "$SCRIPT_DIR/../templates/opencode-provider.jsonc" \
  "$SCRIPT_DIR/../models.json" "$KEY" "$SET_DEFAULT_MODEL" <<'PY'
import json, os, re, sys

cfg, tpl_path, models_path, key, set_default = (
    sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5] == "1"
)

DEFAULT_MODEL = "runcomputer/deepseek-v4.1-flash-1214-free"
MARK_START = "// >>> RUNCOMPUTER PROVIDER START"
MARK_END = "// <<< RUNCOMPUTER PROVIDER END"

def strip_comments(text):
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"(^|\s)//.*$", "", text, flags=re.M)
    return text

def next_is_close(tail):
    """跳过空白和整行 // 注释后，判断尾部是否以 } 开始（即当前块是最后一个元素）。"""
    s = tail.lstrip()
    while s.startswith("//"):
        nl = s.find("\n")
        if nl == -1:
            return False
        s = s[nl + 1:].lstrip()
    return s.startswith("}")

def line_has_comment(s):
    return s.lstrip().startswith("//")

def insert_into_root(text, body):
    """把 body（一段顶部缩进好的配置文本，不含首尾换行）插入根对象末尾。"""
    t = text.rstrip()
    idx = t.rfind("}")
    if idx == -1:
        raise SystemExit("ERROR: 配置文件不是合法的 JSON 对象（缺少 }）")
    before, after = t[:idx].rstrip(), t[idx:]  # after 以 } 开头
    stripped_before = strip_comments(before).rstrip()
    has_content = not stripped_before.endswith("{")
    if has_content:
        lastline = before.splitlines()[-1].strip() if before else ""
        lead = before + ("\n," if line_has_comment(lastline) else ",")
    else:
        lead = before
    return lead + "\n" + body + "\n" + after + "\n"

# ---------- 1. 生成 provider 配置块 ----------
provider = json.loads(strip_comments(open(tpl_path).read()))
models = json.loads(open(models_path).read())

# 手动模式：apiKey 直接写入 settings（不用环境变量引用，配置热重载即刻生效）
provider["runcomputer"]["settings"]["apiKey"] = key
# 按 models.json 生成模型表（附带 modelID）
provider["runcomputer"]["models"] = {
    mid: {"modelID": mid, "name": m["name"]}
    for mid, m in models.items()
}

raw = json.dumps(provider, ensure_ascii=False, indent=2).splitlines()
inner = raw[1:-1]  # 去掉首行 { 与末行 }，内部键值对按 providers 下 4 空格基准缩进
indented = "\n".join("  " + l for l in inner)

if os.path.exists(cfg):
    text = open(cfg).read()
else:
    text = '{\n  "$schema": "https://opencode.ai/config.json"\n}\n'

# ---------- 2. 合并 runcomputer provider 块 ----------
if MARK_START in text:
    if MARK_END not in text:
        raise SystemExit(f"ERROR: {cfg} 里有 START 标记但缺少 END 标记，请手动修复")
    start = text.find(MARK_START)
    i = text.find(MARK_END)
    tail = text[i + len(MARK_END):]
    new_block = indented
    if not next_is_close(tail):
        new_block = new_block.rstrip() + ","
    text = (text[:start] + MARK_START + "\n" + new_block + "\n" + MARK_END + tail)
elif re.search(r'"providers"\s*:\s*\{', text):
    m = re.search(r'"providers"\s*:\s*\{', text)
    head_end = m.end()
    tail = text[head_end:]
    new_block = indented
    if not next_is_close(tail):
        new_block = new_block.rstrip() + ","
    text = (text[:head_end] + "\n" + MARK_START + "\n" + new_block +
            "\n" + MARK_END + tail)
else:
    providers_body = ('  "providers": {\n' + MARK_START + "\n" + indented +
                      "\n" + MARK_END + "\n  }")
    text = insert_into_root(text, providers_body)

# ---------- 3. 可选：设置默认模型 ----------
if set_default:
    lines = text.splitlines(keepends=True)
    replaced = False
    for i, line in enumerate(lines):
        if line_has_comment(line):
            continue
        m = re.match(r'^(\s*)"model"\s*:\s*"[^"]*"', line)
        if m:
            lines[i] = line[:m.start()] + f'{m.group(1)}"model": "{DEFAULT_MODEL}"' + line[m.end():]
            replaced = True
            break
    text = "".join(lines)
    if not replaced:
        text = insert_into_root(text, f'  "model": "{DEFAULT_MODEL}"')

# ---------- 4. 校验并写回 ----------
json.loads(strip_comments(text))
if not text.endswith("\n"):
    text += "\n"
with open(cfg, "w") as f:
    f.write(text)
# 配置里含明文 Key，收紧权限
os.chmod(cfg, 0o600)
print("    配置合并完成，JSON 合法（文件权限已设为 600）")
PY

echo "==> 3/3 完成"
echo
echo "验证："
echo "  opencode models | grep runcomputer"
echo "  opencode run -m runcomputer/deepseek-v4.1-flash-1214-free 'Reply with exactly: OK'"
echo
echo "在 OpenCode 里 /models 选择 Runcomputer 下的模型；免费模型: deepseek-v4.1-flash-1214-free"
if [ "$SET_DEFAULT_MODEL" = "1" ]; then
  echo "已设置默认模型: runcomputer/deepseek-v4.1-flash-1214-free"
fi
