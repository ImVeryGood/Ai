#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# 飞书构建选项卡片（含 Git 分支选择 + 描述）
# 使用 card v2 + form 表单容器
#
# 用法:
#   ./send_build_menu.sh <chat_id> [desc]
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.env"

CHAT_ID="${1:?请提供飞书 chat_id}"
DESC="${2:-请选择要打包的环境}"

if ! command -v jq >/dev/null 2>&1; then
    echo "❌ 需要安装 jq: brew install jq" >&2
    exit 1
fi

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
    echo "${TOKEN_RESPONSE}" | python3 -m json.tool 2>/dev/null || echo "${TOKEN_RESPONSE}" >&2
    exit 1
fi

TENANT_TOKEN=$(echo "${TOKEN_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin).get('tenant_access_token',''))")
if [ -z "${TENANT_TOKEN}" ]; then
    echo "❌ tenant_access_token 为空" >&2
    exit 1
fi

# ── 获取 Git 分支列表 ──
cd "${PROJECT_ROOT}"
CURRENT_BRANCH=$(git branch --show-current 2>/dev/null || echo "main")

git fetch --prune 2>/dev/null || true

MAX_BRANCH_OPTIONS="${MAX_BRANCH_OPTIONS:-100}"

# 飞书 select_static 选项数量有限制，分支过多会导致整卡发送失败
# 这里按最近提交时间排序展示常用分支，同时提供手填分支输入框兜底
BRANCHES=$(git for-each-ref --format='%(refname:short)' --sort=-committerdate \
    refs/heads refs/remotes/origin 2>/dev/null \
    | sed 's|^origin/||' \
    | grep -v '^HEAD$' \
    | sed '/^$/d' \
    | awk '!seen[$0]++' \
    | head -n "${MAX_BRANCH_OPTIONS}" || true)

if [ -z "${BRANCHES}" ]; then
    BRANCHES="${CURRENT_BRANCH}"
fi

if ! echo "${BRANCHES}" | grep -qx "${CURRENT_BRANCH}" 2>/dev/null; then
    BRANCHES=$(printf '%s\n%s' "${CURRENT_BRANCH}" "${BRANCHES}")
fi

BRANCH_OPTIONS=$(echo "${BRANCHES}" | grep -v '^$' | jq -Rn \
    '[inputs | select(length > 0) | {text: {tag: "plain_text", content: .}, value: .}]')

# ── 构建 card v2 + form JSON ──
CARD_JSON=$(python3 - "$DESC" "$CURRENT_BRANCH" "$BRANCH_OPTIONS" "$MAX_BRANCH_OPTIONS" <<'PYEOF'
import json, sys

desc = sys.argv[1]
current_branch = sys.argv[2]
branch_options = json.loads(sys.argv[3])
max_branch_options = sys.argv[4]

card = {
    "schema": "2.0",
    "header": {
        "title": {"tag": "plain_text", "content": "📦 请选择构建环境"},
        "template": "blue"
    },
    "body": {
        "elements": [
            {
                "tag": "markdown",
                "content": (
                    f"{desc}\n\n"
                    "**Debug 调试包** — 开发调试，包名后缀 .debug\n"
                    "**Staging 预发布包** — 测试预发布，包名后缀 .stg\n"
                    "**Release 正式包** — 正式发布"
                )
            },
            {
                "tag": "form",
                "name": "build_form",
                "elements": [
                    {
                        "tag": "column_set",
                        "horizontal_spacing": "8px",
                        "columns": [
                            {
                                "tag": "column",
                                "width": "weighted",
                                "weight": 1,
                                "vertical_align": "center",
                                "elements": [
                                    {"tag": "markdown", "content": "**Git 分支**"}
                                ]
                            },
                            {
                                "tag": "column",
                                "width": "weighted",
                                "weight": 4,
                                "elements": [
                                    {
                                        "tag": "select_static",
                                        "name": "branch",
                                        "placeholder": {"tag": "plain_text", "content": "选择 Git 分支"},
                                        "initial_option": current_branch,
                                        "options": branch_options,
                                        "width": "fill"
                                    }
                                ]
                            }
                        ]
                    },
                    {
                        "tag": "column_set",
                        "horizontal_spacing": "8px",
                        "margin": "8px 0px 0px 0px",
                        "columns": [
                            {
                                "tag": "column",
                                "width": "weighted",
                                "weight": 1,
                                "vertical_align": "center",
                                "elements": [
                                    {"tag": "markdown", "content": "**手动分支**"}
                                ]
                            },
                            {
                                "tag": "column",
                                "width": "weighted",
                                "weight": 4,
                                "elements": [
                                    {
                                        "tag": "input",
                                        "name": "branch_custom",
                                        "placeholder": {"tag": "plain_text", "content": "可直接输入任意分支名（填写后优先）"},
                                        "width": "fill",
                                        "max_length": 120
                                    }
                                ]
                            }
                        ]
                    },
                    {
                        "tag": "column_set",
                        "horizontal_spacing": "8px",
                        "margin": "8px 0px 0px 0px",
                        "columns": [
                            {
                                "tag": "column",
                                "width": "weighted",
                                "weight": 1,
                                "vertical_align": "center",
                                "elements": [
                                    {"tag": "markdown", "content": "**构建描述**"}
                                ]
                            },
                            {
                                "tag": "column",
                                "width": "weighted",
                                "weight": 4,
                                "elements": [
                                    {
                                        "tag": "input",
                                        "name": "description",
                                        "placeholder": {"tag": "plain_text", "content": "输入本次打包说明（选填）"},
                                        "width": "fill",
                                        "max_length": 100
                                    }
                                ]
                            }
                        ]
                    },
                    {
                        "tag": "column_set",
                        "horizontal_spacing": "8px",
                        "horizontal_align": "left",
                        "margin": "12px 0px 0px 0px",
                        "columns": [
                            {
                                "tag": "column",
                                "width": "auto",
                                "elements": [{
                                    "tag": "button",
                                    "text": {"tag": "plain_text", "content": "Debug 调试包"},
                                    "type": "primary",
                                    "form_action_type": "submit",
                                    "name": "btn_debug",
                                    "behaviors": [{"type": "callback", "value": {"variant": "debug"}}]
                                }]
                            },
                            {
                                "tag": "column",
                                "width": "auto",
                                "elements": [{
                                    "tag": "button",
                                    "text": {"tag": "plain_text", "content": "Staging 预发布包"},
                                    "type": "default",
                                    "form_action_type": "submit",
                                    "name": "btn_staging",
                                    "behaviors": [{"type": "callback", "value": {"variant": "staging"}}]
                                }]
                            },
                            {
                                "tag": "column",
                                "width": "auto",
                                "elements": [{
                                    "tag": "button",
                                    "text": {"tag": "plain_text", "content": "Release 正式包"},
                                    "type": "danger",
                                    "form_action_type": "submit",
                                    "name": "btn_release",
                                    "behaviors": [{"type": "callback", "value": {"variant": "release"}}]
                                }]
                            }
                        ]
                    }
                ]
            },
            {
                "tag": "markdown",
                "content": f"下拉仅展示最近 {max_branch_options} 个分支；可在“手动分支”输入任意分支名（优先于下拉）",
                "text_size": "notation"
            }
        ]
    }
}

print(json.dumps(card, ensure_ascii=False))
PYEOF
)

SEND_BODY=$(python3 -c "
import json, sys
body = {
    'receive_id': sys.argv[2],
    'msg_type': 'interactive',
    'content': sys.argv[1]
}
print(json.dumps(body, ensure_ascii=False))
" "${CARD_JSON}" "${CHAT_ID}")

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

echo "✅ 构建选项卡片已发送（含分支选择）"
