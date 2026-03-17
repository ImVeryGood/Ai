#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# 处理飞书卡片回调 - 通过应用机器人发送 @OpenClaw 消息
# 用法:
#   ./handle_card_callback.sh <variant> [chat_id]
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.env"

VARIANT="${1:?请提供 variant (debug/staging/release)}"
CHAT_ID="${2:-${FEISHU_CHAT_ID:-}}"
RECEIVE_ID_TYPE="${3:-chat_id}"  # chat_id 或 open_id

if [ -z "${FEISHU_APP_ID:-}" ] || [ -z "${FEISHU_APP_SECRET:-}" ]; then
    echo "❌ FEISHU_APP_ID / FEISHU_APP_SECRET 未配置"
    exit 1
fi

if [ -z "${CHAT_ID}" ]; then
    echo "❌ CHAT_ID 未提供"
    exit 1
fi

# 获取 tenant_access_token
TOKEN_RESPONSE=$(curl -s -X POST \
    "https://open.feishu.cn/open-apis/auth/v3/tenant_access_token/internal/" \
    -H "Content-Type: application/json" \
    -d "{\"app_id\":\"${FEISHU_APP_ID}\",\"app_secret\":\"${FEISHU_APP_SECRET}\"}")

TOKEN_CODE=$(echo "${TOKEN_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin).get('code', -1))" 2>/dev/null || echo "-1")
if [ "${TOKEN_CODE}" != "0" ]; then
    echo "❌ 获取 tenant_access_token 失败"
    exit 1
fi

TENANT_TOKEN=$(echo "${TOKEN_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin).get('tenant_access_token',''))")
if [ -z "${TENANT_TOKEN}" ]; then
    echo "❌ tenant_access_token 为空"
    exit 1
fi

# 构建 @OpenClaw 的消息内容
# 使用飞书 text 消息的 at 格式
MESSAGE="<at user_id=\"ou_9aef87fa99b67d31c24ddf786ed9e635\"></at> 打包 ${VARIANT}"

# 构建请求体
SEND_BODY=$(cat <<EOF
{
  "receive_id": "${CHAT_ID}",
  "msg_type": "text",
  "content": "{\"text\": \"${MESSAGE}\"}"
}
EOF
)

echo "发送 @OpenClaw 消息到 chat: ${CHAT_ID}"

# 发送消息
SEND_RESPONSE=$(curl -s -X POST \
    "https://open.feishu.cn/open-apis/im/v1/messages?receive_id_type=${RECEIVE_ID_TYPE}" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer ${TENANT_TOKEN}" \
    -d "${SEND_BODY}")

echo "响应: ${SEND_RESPONSE}"

# 检查响应
SEND_CODE=$(echo "${SEND_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin).get('code', -1))" 2>/dev/null || echo "-1")
if [ "${SEND_CODE}" != "0" ]; then
    echo "❌ 发送消息失败"
    exit 1
fi

echo "✅ 已发送消息: @OpenClaw 打包 ${VARIANT}"
