#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# Open Claw 集成脚本 — 飞书指令 → 打包 → 蒲公英 → 飞书通知
#
# 用法:
#   ./openclaw_build.sh [variant] [description] [chat_id] [branch]
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.env"

parse_variant() {
    local input="${1:-}"
    local lower=$(echo "${input}" | tr '[:upper:]' '[:lower:]')
    case "${lower}" in
        ""|staging|stg)
            echo "unsecureStaging" ;;
        release|rel|正式)
            echo "unsecureRelease" ;;
        debug|dbg|测试|调试)
            echo "unsecureDebug" ;;
        securestagig|securestg)
            echo "secureStaging" ;;
        securerelease|securerel)
            echo "secureRelease" ;;
        securedebug|securedbg)
            echo "secureDebug" ;;
        unsecurestaging|unsecuredebug|unsecurerelease)
            echo "${input}" ;;
        *)
            echo "${DEFAULT_BUILD_VARIANT}" ;;
    esac
}

VARIANT=$(parse_variant "${1:-}")
DESCRIPTION="${2:-自动打包 - $(date '+%Y%m%d_%H%M%S')}"
CHAT_ID="${3:-${FEISHU_CHAT_ID:-}}"
BRANCH="${4:-}"

export FEISHU_BUILD_BRANCH="${BRANCH}"

LOG_FILE="${SCRIPT_DIR}/build_$(date '+%Y%m%d_%H%M%S').log"

log() {
    echo "[$(date '+%H:%M:%S')] $*" | tee -a "${LOG_FILE}"
}

cleanup() {
    if [ -f "${SCRIPT_DIR}/.upload_result.json" ]; then
        rm -f "${SCRIPT_DIR}/.upload_result.json"
    fi
}
trap cleanup EXIT

main() {
    log "=========================================="
    log "  Open Claw 自动构建 & 分发流程"
    log "  变体: ${VARIANT}"
    if [ -n "${BRANCH}" ]; then
        log "  分支: ${BRANCH}"
    fi
    log "  描述: ${DESCRIPTION}"
    log "=========================================="

    # Step 0: 发送初始进度卡片（"您选择了 xxx 环境打包"）
    log "[Step 0] 发送构建进度卡片..."
    "${SCRIPT_DIR}/notify_feishu.sh" init "${VARIANT}" "${CHAT_ID}" 2>&1 | tee -a "${LOG_FILE}" || true

    # Step 1: 构建 APK
    log "[Step 1] 开始构建 APK..."
    "${SCRIPT_DIR}/notify_feishu.sh" building "${VARIANT}" 2>&1 | tee -a "${LOG_FILE}" || true

    BUILD_START=$(date +%s)

    APK_PATH=$("${SCRIPT_DIR}/build_apk.sh" "${VARIANT}" "${BRANCH}" 2>&1 | tee -a "${LOG_FILE}" | tail -1)

    BUILD_END=$(date +%s)
    BUILD_DURATION=$(( BUILD_END - BUILD_START ))
    log "  构建耗时: ${BUILD_DURATION} 秒"

    if [ ! -f "${APK_PATH}" ]; then
        log "❌ 构建失败: APK 文件不存在"
        "${SCRIPT_DIR}/notify_feishu.sh" failure "构建失败: APK 文件未生成，耗时 ${BUILD_DURATION}s" "${VARIANT}" "build" 2>&1 | tee -a "${LOG_FILE}" || true
        exit 1
    fi

    log "  APK: ${APK_PATH}"

    # 更新卡片：构建完成
    "${SCRIPT_DIR}/notify_feishu.sh" build_done "${VARIANT}" "${BUILD_DURATION}" 2>&1 | tee -a "${LOG_FILE}" || true

    # Step 2: 上传到蒲公英
    log "[Step 2] 上传 APK 到蒲公英..."
    export FEISHU_BUILD_DURATION="${BUILD_DURATION}"

    UPLOAD_START=$(date +%s)

    RESULT_FILE=$("${SCRIPT_DIR}/upload_to_pgyer.sh" "${APK_PATH}" "${DESCRIPTION}" "${VARIANT}" 2>&1 | tee -a "${LOG_FILE}" | tail -1)

    UPLOAD_END=$(date +%s)
    UPLOAD_DURATION=$(( UPLOAD_END - UPLOAD_START ))
    log "  上传耗时: ${UPLOAD_DURATION} 秒"

    if [ ! -f "${RESULT_FILE}" ]; then
        log "❌ 上传失败"
        "${SCRIPT_DIR}/notify_feishu.sh" failure "上传蒲公英失败，构建耗时 ${BUILD_DURATION}s" "${VARIANT}" "upload" 2>&1 | tee -a "${LOG_FILE}" || true
        exit 1
    fi

    # Step 3: 更新卡片为成功
    TOTAL_DURATION=$(( UPLOAD_END - BUILD_START ))
    log "[Step 3] 更新进度卡片为成功..."
    "${SCRIPT_DIR}/notify_feishu.sh" success "${RESULT_FILE}" "${VARIANT}" "${TOTAL_DURATION}" 2>&1 | tee -a "${LOG_FILE}" || true

    log "=========================================="
    log "  全流程完成!"
    log "  构建: ${BUILD_DURATION}s | 上传: ${UPLOAD_DURATION}s | 总计: ${TOTAL_DURATION}s"
    log "=========================================="

    if [ -f "${RESULT_FILE}" ]; then
        APP_NAME=$(python3 -c "import json; print(json.load(open('${RESULT_FILE}')).get('app_name',''))" 2>/dev/null || echo "")
        VERSION=$(python3 -c "import json; print(json.load(open('${RESULT_FILE}')).get('version',''))" 2>/dev/null || echo "")
        DOWNLOAD_URL=$(python3 -c "import json; print(json.load(open('${RESULT_FILE}')).get('download_url',''))" 2>/dev/null || echo "")
        echo ""
        echo "===BUILD_RESULT==="
        echo "状态: 成功"
        echo "应用: ${APP_NAME}"
        echo "版本: ${VERSION}"
        echo "变体: ${VARIANT}"
        echo "下载: ${DOWNLOAD_URL}"
        echo "耗时: ${TOTAL_DURATION}s"
        echo "===BUILD_RESULT_END==="
    fi
}

main 2>&1
