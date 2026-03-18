#!/usr/bin/env bash
# ============================================================
# OpenClaw 打包统一入口脚本
# 根据用户输入决定是显示卡片还是直接构建
# 支持 branch:xxx 指定 Git 分支
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.env"

USER_INPUT="${1:-}"
CHAT_ID="${2:-${FEISHU_CHAT_ID:-}}"

contains_variant() {
    local input="$1"
    local variant="$2"
    case "$variant" in
        debug)
            echo "$input" | grep -qiE '(debug|测试|调试)'
            ;;
        staging)
            echo "$input" | grep -qiE '(staging|预发布)'
            ;;
        release)
            echo "$input" | grep -qiE '(release|正式)'
            ;;
        *)
            return 1
            ;;
    esac
}

get_variant() {
    local input="$1"
    if contains_variant "$input" "debug"; then
        echo "debug"
    elif contains_variant "$input" "staging"; then
        echo "staging"
    elif contains_variant "$input" "release"; then
        echo "release"
    else
        echo ""
    fi
}

get_branch() {
    local input="$1"
    # 未指定 branch 时返回空字符串，避免在 set -euo pipefail 下因 grep 无匹配而退出
    echo "$input" | grep -oE '(branch|分支):[^ ]+' | head -1 | sed 's/^branch://; s/^分支://' || true
}

strip_branch_tag() {
    local input="$1"
    echo "$input" | sed 's/branch:[^ ]*//g; s/分支:[^ ]*//g' | sed 's/  */ /g; s/^ *//; s/ *$//'
}

is_simple_build_request() {
    local input="$1"
    local simplified=$(echo "$input" | sed 's/[[:space:]]//g')
    case "$simplified" in
        "打包"|"构建"|"build"|"出包"|"发包"|"打个包")
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

main() {
    VARIANT=$(get_variant "$USER_INPUT")
    BRANCH=$(get_branch "$USER_INPUT")
    CLEAN_INPUT=$(strip_branch_tag "$USER_INPUT")

    if [ -n "$VARIANT" ]; then
        exec bash "${SCRIPT_DIR}/openclaw_build.sh" "$VARIANT" "$CLEAN_INPUT" "$CHAT_ID" "$BRANCH"
    elif is_simple_build_request "$USER_INPUT"; then
        if [ -z "$CHAT_ID" ]; then
            exec bash "${SCRIPT_DIR}/openclaw_build.sh" "debug" "$USER_INPUT" "" ""
        fi
        # 先快速返回提示，卡片异步发送，避免会话长时间 typing 导致超时体验
        (
            nohup bash "${SCRIPT_DIR}/send_build_menu.sh" "$CHAT_ID" "请选择要打包的环境" \
                > "${SCRIPT_DIR}/send_build_menu_async.log" 2>&1 &
        ) >/dev/null 2>&1 || true
        echo "已发送构建选项卡片，请选择 Debug / Staging / Release 环境开始打包。"
        exit 0
    else
        echo "❌ 无法识别打包命令: $USER_INPUT"
        echo "用法: 打包 [debug|staging|release] [branch:分支名]"
        exit 1
    fi
}

main "$@"
