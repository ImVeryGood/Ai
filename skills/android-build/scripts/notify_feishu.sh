#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# 飞书构建进度通知（单卡片更新模式）
#
# 用法:
#   ./notify_feishu.sh init      <variant> <chat_id>          — 发送初始进度卡片
#   ./notify_feishu.sh building  <variant>                    — 更新：构建 APK 中
#   ./notify_feishu.sh build_done <variant> [duration]        — 更新：APK 构建完成
#   ./notify_feishu.sh uploading <variant> [msg] [build_dur]  — 更新：上传中
#   ./notify_feishu.sh publishing <variant> [msg] [build_dur] — 更新：发布中
#   ./notify_feishu.sh success   <result_file> <variant> [total_dur]
#   ./notify_feishu.sh failure   <error_msg> <variant> [fail_step]
#   ./notify_feishu.sh progress  <msg> <variant> [build_dur]  — 通用进度（兼容旧调用）
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.env"

MSGID_FILE="${SCRIPT_DIR}/.progress_msgid"

# ──────────────────────────────────────────
# Feishu App API helpers
# ──────────────────────────────────────────

get_tenant_token() {
    if [ -z "${FEISHU_APP_ID:-}" ] || [ -z "${FEISHU_APP_SECRET:-}" ]; then
        return 1
    fi
    local resp
    resp=$(curl -s -X POST \
        "https://open.feishu.cn/open-apis/auth/v3/tenant_access_token/internal/" \
        -H "Content-Type: application/json" \
        -d "{\"app_id\":\"${FEISHU_APP_ID}\",\"app_secret\":\"${FEISHU_APP_SECRET}\"}")
    echo "${resp}" | python3 -c "
import sys, json
d = json.load(sys.stdin)
if d.get('code') == 0:
    print(d['tenant_access_token'])
else:
    sys.exit(1)" 2>/dev/null
}

send_card_to_chat() {
    local chat_id="$1"
    local card_json="$2"
    local token
    token=$(get_tenant_token) || { echo "" ; return; }

    local send_body
    send_body=$(python3 -c "
import json, sys
card_str = sys.argv[1]
body = {
    'receive_id': sys.argv[2],
    'msg_type': 'interactive',
    'content': card_str
}
print(json.dumps(body, ensure_ascii=False))
" "${card_json}" "${chat_id}")

    local resp
    resp=$(curl -s -X POST \
        "https://open.feishu.cn/open-apis/im/v1/messages?receive_id_type=chat_id" \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer ${token}" \
        -d "${send_body}")

    echo "${resp}" | python3 -c "
import sys, json
d = json.load(sys.stdin)
if d.get('code') == 0:
    print(d.get('data', {}).get('message_id', ''))
else:
    sys.exit(1)" 2>/dev/null || echo ""
}

update_card_msg() {
    local msg_id="$1"
    local card_json="$2"
    local token
    token=$(get_tenant_token) || return 1

    local update_body
    update_body=$(python3 -c "
import json, sys
print(json.dumps({'content': sys.argv[1]}, ensure_ascii=False))
" "${card_json}")

    curl -s -X PATCH \
        "https://open.feishu.cn/open-apis/im/v1/messages/${msg_id}" \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer ${token}" \
        -d "${update_body}" > /dev/null 2>&1 || true
}

upload_image_from_url() {
    local image_url="$1"
    [ -n "${image_url}" ] || return 1

    local token
    token=$(get_tenant_token) || return 1

    local tmp_img
    tmp_img=$(mktemp /tmp/feishu_qrcode.XXXXXX.png)
    if ! curl -fsSL "${image_url}" -o "${tmp_img}"; then
        rm -f "${tmp_img}"
        return 1
    fi

    local resp
    resp=$(curl -s -X POST \
        "https://open.feishu.cn/open-apis/im/v1/images" \
        -H "Authorization: Bearer ${token}" \
        -F "image_type=message" \
        -F "image=@${tmp_img}")

    rm -f "${tmp_img}"

    echo "${resp}" | python3 -c "
import sys, json
d = json.load(sys.stdin)
if d.get('code') == 0:
    print(d.get('data', {}).get('image_key', ''))
else:
    sys.exit(1)
" 2>/dev/null
}

# ──────────────────────────────────────────
# Card JSON builder (Python)
# ──────────────────────────────────────────

build_card_json() {
    python3 - "$@" <<'PYEOF'
import json, sys, os
from datetime import datetime

args = sys.argv[1:]
state   = args[0] if len(args) > 0 else 'init'
variant = args[1] if len(args) > 1 else 'debug'
extras  = args[2:]

DISPLAY = {
    'debug': 'Debug 调试包',   'unsecureDebug': 'Debug 调试包',
    'staging': 'Staging 预发布包', 'unsecureStaging': 'Staging 预发布包',
    'release': 'Release 正式包',  'unsecureRelease': 'Release 正式包',
    'secureDebug': 'Debug 加固包', 'secureStaging': 'Staging 加固包',
    'secureRelease': 'Release 加固包',
}
display = DISPLAY.get(variant, variant)
branch = os.environ.get('FEISHU_BUILD_BRANCH', '')
now = datetime.now().strftime('%Y-%m-%d %H:%M:%S')

OK   = '✅'
RUN  = '⏳'
WAIT = '⬜'
FAIL = '❌'

def dur_text(s):
    return f' ({s}s)' if s else ''

branch_text = f'  (分支: {branch})' if branch else ''

def steps_for_state():
    if state == 'init':
        return [
            f'{OK} 选择构建环境: {display}{branch_text}',
            f'{RUN} 准备构建...',
            f'{WAIT} 构建 APK',
            f'{WAIT} 上传到蒲公英',
            f'{WAIT} 等待发布',
        ]
    if state == 'building':
        return [
            f'{OK} 选择构建环境: {display}{branch_text}',
            f'{OK} 准备构建',
            f'{RUN} 构建 APK 中...',
            f'{WAIT} 上传到蒲公英',
            f'{WAIT} 等待发布',
        ]
    if state == 'build_done':
        d = extras[0] if extras else ''
        return [
            f'{OK} 选择构建环境: {display}{branch_text}',
            f'{OK} 构建 APK 完成{dur_text(d)}',
            f'{RUN} 准备上传...',
            f'{WAIT} 等待发布',
        ]
    if state == 'uploading':
        msg = extras[0] if extras else '上传中...'
        d   = extras[1] if len(extras) > 1 else ''
        return [
            f'{OK} 选择构建环境: {display}{branch_text}',
            f'{OK} 构建 APK 完成{dur_text(d)}',
            f'{RUN} 上传到蒲公英: {msg}',
            f'{WAIT} 等待发布',
        ]
    if state == 'publishing':
        msg = extras[0] if extras else '处理中...'
        d   = extras[1] if len(extras) > 1 else ''
        return [
            f'{OK} 选择构建环境: {display}{branch_text}',
            f'{OK} 构建 APK 完成{dur_text(d)}',
            f'{OK} 上传到蒲公英',
            f'{RUN} 发布: {msg}',
        ]
    if state == 'success':
        return [
            f'{OK} 选择构建环境: {display}{branch_text}',
            f'{OK} 构建 APK',
            f'{OK} 上传到蒲公英',
            f'{OK} 发布完成',
        ]
    if state == 'failure':
        fail_step = extras[1] if len(extras) > 1 else 'build'
        if fail_step == 'upload':
            return [
                f'{OK} 选择构建环境: {display}{branch_text}',
                f'{OK} 构建 APK',
                f'{FAIL} 上传到蒲公英失败',
            ]
        return [
            f'{OK} 选择构建环境: {display}{branch_text}',
            f'{FAIL} 构建 APK 失败',
        ]
    if state == 'progress':
        msg = extras[0] if extras else '处理中...'
        d   = extras[1] if len(extras) > 1 else ''
        if '[3/3]' in msg:
            return [
                f'{OK} 选择构建环境: {display}{branch_text}',
                f'{OK} 构建 APK 完成{dur_text(d)}',
                f'{OK} 上传到蒲公英',
                f'{RUN} {msg}',
            ]
        return [
            f'{OK} 选择构建环境: {display}{branch_text}',
            f'{OK} 构建 APK 完成{dur_text(d)}',
            f'{RUN} {msg}',
            f'{WAIT} 等待发布',
        ]
    return [f'{RUN} {state}...']

steps = steps_for_state()
steps_text = '\n'.join(steps)

# Header
if state == 'success':
    header_text = f'✅ 构建完成 — {display}'
    template = 'green'
elif state == 'failure':
    header_text = f'❌ 构建失败 — {display}'
    template = 'red'
else:
    header_text = f'📦 构建进度 — {display}'
    template = 'blue'

elements = [{'tag': 'div', 'text': {'tag': 'lark_md', 'content': steps_text}}]

# Success extra info
if state == 'success' and extras:
    result = {}
    try:
        with open(extras[0]) as f:
            result = json.load(f)
    except Exception:
        pass
    total_dur    = extras[1] if len(extras) > 1 else ''
    app_name     = result.get('app_name', '未知')
    version      = result.get('version', '')
    build_num    = result.get('build_number', '')
    download_url = result.get('download_url', '')
    qrcode_url   = result.get('qrcode_url', '')
    description  = result.get('description', '')
    qrcode_img_key = os.environ.get('FEISHU_QRCODE_IMG_KEY', '')

    version_text = version if version else '未知'
    if build_num:
        version_text = f'{version_text} ({build_num})'
    desc_text = description if description else '-'

    elements.append({'tag': 'hr'})
    elements.append({'tag': 'div', 'fields': [
        {'is_short': True, 'text': {'tag': 'lark_md', 'content': f'**应用名称**\n{app_name}'}},
        {'is_short': True, 'text': {'tag': 'lark_md', 'content': f'**版本号**\n{version_text}'}},
    ]})
    elements.append({'tag': 'div', 'fields': [
        {'is_short': True, 'text': {'tag': 'lark_md', 'content': f'**构建变体**\n{display}'}},
        {'is_short': True, 'text': {'tag': 'lark_md', 'content': f'**总耗时**\n{total_dur}s' if total_dur else f'**完成时间**\n{now}'}},
    ]})
    elements.append({'tag': 'div', 'text': {'tag': 'lark_md', 'content': f'**构建描述**\n{desc_text}'}})
    if download_url:
        elements.append({'tag': 'action', 'actions': [{
            'tag': 'button',
            'text': {'tag': 'plain_text', 'content': '📱 点击下载'},
            'type': 'primary',
            'url': download_url,
        }]})
    if qrcode_img_key:
        elements.append({'tag': 'img',
            'img_key': qrcode_img_key,
            'alt': {'tag': 'plain_text', 'content': '扫码下载二维码'}
        })
    elif qrcode_url:
        elements.append({'tag': 'action', 'actions': [{
            'tag': 'button',
            'text': {'tag': 'plain_text', 'content': '🔳 查看二维码'},
            'type': 'default',
            'url': qrcode_url,
        }]})
    elements.append({'tag': 'note', 'elements': [
        {'tag': 'plain_text', 'content': f'蒲公英分发 | 完成时间: {now}'}
    ]})

# Failure extra info
elif state == 'failure':
    error_msg = extras[0] if extras else '未知错误'
    elements.append({'tag': 'hr'})
    elements.append({'tag': 'div', 'text': {
        'tag': 'lark_md',
        'content': f'**错误信息**\n```\n{error_msg}\n```'
    }})
    elements.append({'tag': 'note', 'elements': [
        {'tag': 'plain_text', 'content': '请检查代码或构建配置后重试'}
    ]})

# In-progress note
else:
    elements.append({'tag': 'note', 'elements': [
        {'tag': 'plain_text', 'content': f'开始时间: {now}'}
    ]})

card = {
    'config': {'wide_screen_mode': True},
    'header': {
        'title': {'tag': 'plain_text', 'content': header_text},
        'template': template,
    },
    'elements': elements,
}
print(json.dumps(card, ensure_ascii=False))
PYEOF
}

# ──────────────────────────────────────────
# Main dispatcher
# ──────────────────────────────────────────

STATUS="${1:?请提供通知类型: init|building|build_done|uploading|publishing|success|failure|progress}"
shift

case "${STATUS}" in

    # ── 初始化：发送进度卡片 ──
    init)
        VARIANT="${1:?请提供 variant}"
        CHAT_ID="${2:-${FEISHU_CHAT_ID:-}}"
        if [ -z "${CHAT_ID}" ]; then
            echo "⚠️ 无 chat_id，跳过进度卡片" >&2
            exit 0
        fi
        CARD_JSON=$(build_card_json "init" "${VARIANT}")
        MSG_ID=$(send_card_to_chat "${CHAT_ID}" "${CARD_JSON}") || true
        if [ -n "${MSG_ID}" ]; then
            echo "${MSG_ID}" > "${MSGID_FILE}"
            echo "✅ 进度卡片已发送 (${MSG_ID})" >&2
        else
            echo "⚠️ 发送进度卡片失败" >&2
        fi
        ;;

    # ── 中间步骤：更新卡片 ──
    building)
        VARIANT="${1:-${DEFAULT_BUILD_VARIANT}}"
        if [ -f "${MSGID_FILE}" ]; then
            MSG_ID=$(cat "${MSGID_FILE}")
            CARD_JSON=$(build_card_json "building" "${VARIANT}")
            update_card_msg "${MSG_ID}" "${CARD_JSON}"
        fi
        ;;

    build_done)
        VARIANT="${1:-${DEFAULT_BUILD_VARIANT}}"
        DURATION="${2:-}"
        if [ -f "${MSGID_FILE}" ]; then
            MSG_ID=$(cat "${MSGID_FILE}")
            CARD_JSON=$(build_card_json "build_done" "${VARIANT}" "${DURATION}")
            update_card_msg "${MSG_ID}" "${CARD_JSON}"
        fi
        ;;

    uploading)
        VARIANT="${1:-${DEFAULT_BUILD_VARIANT}}"
        MSG="${2:-上传中...}"
        BUILD_DUR="${3:-}"
        if [ -f "${MSGID_FILE}" ]; then
            MSG_ID=$(cat "${MSGID_FILE}")
            CARD_JSON=$(build_card_json "uploading" "${VARIANT}" "${MSG}" "${BUILD_DUR}")
            update_card_msg "${MSG_ID}" "${CARD_JSON}"
        fi
        ;;

    publishing)
        VARIANT="${1:-${DEFAULT_BUILD_VARIANT}}"
        MSG="${2:-处理中...}"
        BUILD_DUR="${3:-}"
        if [ -f "${MSGID_FILE}" ]; then
            MSG_ID=$(cat "${MSGID_FILE}")
            CARD_JSON=$(build_card_json "publishing" "${VARIANT}" "${MSG}" "${BUILD_DUR}")
            update_card_msg "${MSG_ID}" "${CARD_JSON}"
        fi
        ;;

    # ── 最终状态：更新卡片并清理 ──
    success)
        RESULT_FILE="${1:-}"
        VARIANT="${2:-${DEFAULT_BUILD_VARIANT}}"
        TOTAL_DURATION="${3:-}"
        if [ -f "${MSGID_FILE}" ]; then
            MSG_ID=$(cat "${MSGID_FILE}")
            FEISHU_QRCODE_IMG_KEY=""
            if [ -f "${RESULT_FILE}" ]; then
                QRCODE_URL=$(python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(d.get('qrcode_url',''))" "${RESULT_FILE}" 2>/dev/null || echo "")
                if [ -n "${QRCODE_URL}" ]; then
                    FEISHU_QRCODE_IMG_KEY=$(upload_image_from_url "${QRCODE_URL}" 2>/dev/null || echo "")
                fi
            fi
            export FEISHU_QRCODE_IMG_KEY
            CARD_JSON=$(build_card_json "success" "${VARIANT}" "${RESULT_FILE}" "${TOTAL_DURATION}")
            update_card_msg "${MSG_ID}" "${CARD_JSON}"
            unset FEISHU_QRCODE_IMG_KEY
            rm -f "${MSGID_FILE}"
            echo "✅ 进度卡片已更新为成功" >&2
        fi
        ;;

    failure)
        ERROR_MSG="${1:-未知错误}"
        VARIANT="${2:-${DEFAULT_BUILD_VARIANT}}"
        FAIL_STEP="${3:-build}"
        if [ -f "${MSGID_FILE}" ]; then
            MSG_ID=$(cat "${MSGID_FILE}")
            CARD_JSON=$(build_card_json "failure" "${VARIANT}" "${ERROR_MSG}" "${FAIL_STEP}")
            update_card_msg "${MSG_ID}" "${CARD_JSON}"
            rm -f "${MSGID_FILE}"
            echo "✅ 进度卡片已更新为失败" >&2
        fi
        ;;

    # ── 通用进度（兼容 upload_to_pgyer.sh 的调用） ──
    progress)
        MSG="${1:-进度更新}"
        VARIANT="${2:-${DEFAULT_BUILD_VARIANT}}"
        BUILD_DUR="${3:-${FEISHU_BUILD_DURATION:-}}"
        if [ -f "${MSGID_FILE}" ]; then
            MSG_ID=$(cat "${MSGID_FILE}")
            if echo "${MSG}" | grep -q "\[3/3\]"; then
                CARD_JSON=$(build_card_json "publishing" "${VARIANT}" "${MSG}" "${BUILD_DUR}")
            else
                CARD_JSON=$(build_card_json "uploading" "${VARIANT}" "${MSG}" "${BUILD_DUR}")
            fi
            update_card_msg "${MSG_ID}" "${CARD_JSON}"
        fi
        ;;

    *)
        echo "❌ 未知通知类型: ${STATUS}" >&2
        exit 1
        ;;
esac
