#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# 飞书构建选项卡片 - 用户点击后触发打包
# 用法:
#   ./send_build_menu.sh <chat_id> [desc]
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.env"

CHAT_ID="${1:?请提供飞书 chat_id}"
DESC="${2:-请选择要打包的环境}"

if [ -z "${FEISHU_APP_ID:-}" ] || [ -z "${FEISHU_APP_SECRET:-}" ]; then
    echo "❌ FEISHU_APP_ID / FEISHU_APP_SECRET 未配置"
    exit 1
fi

TOKEN_RESPONSE=$(curl -s -X POST \
    "https://open.feishu.cn/open-apis/auth/v3/tenant_access_token/internal/" \
    -H "Content-Type: application/json" \
    -d "{\"app_id\":\"${FEISHU_APP_ID}\",\"app_secret\":\"${FEISHU_APP_SECRET}\"}")

TOKEN_CODE=$(echo "${TOKEN_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin).get('code', -1))" 2>/dev/null || echo "-1")
if [ "${TOKEN_CODE}" != "0" ]; then
    echo "❌ 获取 tenant_access_token 失败" >&2
    exit 1
fi

TENANT_TOKEN=$(echo "${TOKEN_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin).get('tenant_access_token',''))")
if [ -z "${TENANT_TOKEN}" ]; then
    echo "❌ tenant_access_token 为空" >&2
    exit 1
fi

NOW_TS=$(date +%s)

# 使用 jq 生成 JSON，避免 Python 编码问题
if ! command -v jq &> /dev/null; then
    echo "❌ 需要安装 jq: brew install jq" >&2
    exit 1
fi

# 转义 DESC 中的特殊字符
ESCAPED_DESC=$(echo "$DESC" | jq -Rs '.[:-1]')

CARD_JSON=$(jq -n \
    --arg desc "$DESC" \
    '{
        "config": {"wide_screen_mode": true},
        "header": {"title": {"tag": "plain_text", "content": "📦 请选择构建环境"}, "template": "blue"},
        "elements": [
            {
                "tag": "div",
                "text": {
                    "tag": "lark_md",
                    "content": "\($desc)\n\n**Debug 调试包** — 开发调试，包名后缀 .debug\n**Staging 预发布包** — 测试预发布，包名后缀 .stg\n**Release 正式包** — 正式发布"
                }
            },
            {
                "tag": "action",
                "actions": [
                    {"tag": "button", "text": {"tag": "plain_text", "content": "Debug 调试包"}, "type": "primary", "value": {"text": "打包 debug", "variant": "debug"}},
                    {"tag": "button", "text": {"tag": "plain_text", "content": "Staging 预发布包"}, "type": "default", "value": {"text": "打包 staging", "variant": "staging"}},
                    {"tag": "button", "text": {"tag": "plain_text", "content": "Release 正式包"}, "type": "danger", "value": {"text": "打包 release", "variant": "release"}}
                ]
            },
            {"tag": "note", "elements": [{"tag": "plain_text", "content": "点击按钮将自动触发打包流程"}]}
        ]
    }')

SEND_BODY=$(jq -n \
    --arg chat_id "$CHAT_ID" \
    --argjson card "$CARD_JSON" \
    '{
        "receive_id": $chat_id,
        "msg_type": "interactive",
        "content": ($card | tostring)
    }')

SEND_RESPONSE=$(curl -s -X POST \
    "https://open.feishu.cn/open-apis/im/v1/messages?receive_id_type=chat_id" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer ${TENANT_TOKEN}" \
    -d "${SEND_BODY}")

SEND_CODE=$(echo "${SEND_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin).get('code', -1))" 2>/dev/null || echo "-1")
if [ "${SEND_CODE}" != "0" ]; then
    echo "❌ 发送构建选项卡片失败" >&2
    echo "${SEND_RESPONSE}" | python3 -m json.tool 2>/dev/null || echo "${SEND_RESPONSE}" >&2
    exit 1
fi

echo "✅ 构建选项卡片已发送"
