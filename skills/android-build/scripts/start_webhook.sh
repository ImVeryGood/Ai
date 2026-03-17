#!/usr/bin/env bash
# ============================================================
# 启动卡片回调 Webhook 服务器
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.env"

export PACK_BOT_WEBHOOK_URL
export HANDLE_SCRIPT_PATH="${SCRIPT_DIR}/handle_card_callback.sh"

PORT="${1:-8080}"

echo "启动卡片回调服务器..."
echo "端口: ${PORT}"
echo "助手机器人 Webhook: ${PACK_BOT_WEBHOOK_URL}"

cd "${SCRIPT_DIR}"
python3 card_webhook_server.py
