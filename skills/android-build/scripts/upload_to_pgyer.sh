#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# 蒲公英上传脚本（API 2.0 新版三步上传）
# 参考文档: https://www.pgyer.com/doc/view/api#paramInfo
#
# 用法: ./upload_to_pgyer.sh <apk_path> [description] [variant]
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.env"

APK_PATH="${1:?请提供 APK 文件路径}"
DESCRIPTION="${2:-${BUILD_DESCRIPTION}}"
VARIANT="${3:-${DEFAULT_BUILD_VARIANT}}"
APK_FILENAME=$(basename "${APK_PATH}")

if [ ! -f "${APK_PATH}" ]; then
    echo "❌ 错误: APK 文件不存在: ${APK_PATH}"
    exit 1
fi

APK_SIZE=$(du -h "${APK_PATH}" | cut -f1)
echo "============================================"
echo "  上传到蒲公英 (API 2.0)"
echo "  文件: ${APK_FILENAME} (${APK_SIZE})"
echo "  描述: ${DESCRIPTION}"
echo "============================================"

notify_progress() {
    if [ -x "${SCRIPT_DIR}/notify_feishu.sh" ]; then
        "${SCRIPT_DIR}/notify_feishu.sh" progress "$1" "${VARIANT}" "${FEISHU_BUILD_DURATION:-}" >/dev/null 2>&1 || true
    fi
}

# Step 1: 获取上传凭证 (getCOSToken)
echo "[1/3] 获取上传凭证..."
notify_progress "[1/3] 获取上传凭证..."
TOKEN_RESPONSE=$(curl -s -X POST \
    "https://api.pgyer.com/apiv2/app/getCOSToken" \
    -F "_api_key=${PGYER_API_KEY}" \
    -F "buildType=android" \
    -F "buildDescription=${DESCRIPTION}" \
    -F "buildUpdateDescription=${DESCRIPTION}")

CODE=$(echo "${TOKEN_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin).get('code', -1))" 2>/dev/null || echo "-1")

if [ "${CODE}" != "0" ]; then
    echo "❌ 获取上传凭证失败 (code: ${CODE})"
    echo "${TOKEN_RESPONSE}" | python3 -m json.tool 2>/dev/null || echo "${TOKEN_RESPONSE}"
    exit 1
fi

ENDPOINT=$(echo "${TOKEN_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin)['data'].get('endpoint',''))")
COS_KEY=$(echo "${TOKEN_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin)['data'].get('key',''))")
SIGNATURE=$(echo "${TOKEN_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin)['data']['params'].get('signature',''))")
COS_TOKEN=$(echo "${TOKEN_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin)['data']['params'].get('x-cos-security-token',''))")

if [ -z "${ENDPOINT}" ] || [ -z "${COS_KEY}" ] || [ -z "${SIGNATURE}" ] || [ -z "${COS_TOKEN}" ]; then
    echo "❌ 获取上传凭证返回字段不完整"
    echo "${TOKEN_RESPONSE}" | python3 -m json.tool 2>/dev/null || echo "${TOKEN_RESPONSE}"
    exit 1
fi

echo "  凭证获取成功"
echo "  上传地址: ${ENDPOINT}"

# Step 2: 上传文件到 COS
echo "[2/3] 上传 APK 文件 (${APK_SIZE})..."
notify_progress "[2/3] 上传 APK 文件 (${APK_SIZE})..."
UPLOAD_RESP=$(mktemp /tmp/pgyer_upload_response.XXXXXX)
UPLOAD_PROGRESS_STEP=10
HTTP_CODE=$(
    curl -sS --progress-bar -o "${UPLOAD_RESP}" -w '%{http_code}' \
        -X POST "${ENDPOINT}" \
        --form-string "key=${COS_KEY}" \
        --form-string "signature=${SIGNATURE}" \
        --form-string "x-cos-security-token=${COS_TOKEN}" \
        --form-string "x-cos-meta-file-name=${APK_FILENAME}" \
        -F "file=@${APK_PATH}" --connect-timeout 30 --max-time 600 2> >(
            tr '\r' '\n' | awk -v step="${UPLOAD_PROGRESS_STEP}" '
                BEGIN { last = -1 }
                {
                    if (match($0, /[0-9]+%/)) {
                        pct = substr($0, RSTART, RLENGTH - 1) + 0
                        bucket = int(pct / step)
                        if (bucket > last) {
                            last = bucket
                            print pct
                            fflush()
                        }
                    }
                }
            ' | while read -r pct; do
                notify_progress "[2/3] 上传中 ${pct}%"
            done
        )
)

if ! [[ "${HTTP_CODE}" =~ ^[0-9]{3}$ ]]; then
    echo "❌ 上传失败: 无效 HTTP 状态码: ${HTTP_CODE}"
    cat "${UPLOAD_RESP}" 2>/dev/null || true
    exit 1
fi

if [ "${HTTP_CODE}" -ne 204 ] && { [ "${HTTP_CODE}" -lt 200 ] || [ "${HTTP_CODE}" -ge 300 ]; }; then
    echo "❌ 上传失败, HTTP 状态码: ${HTTP_CODE}"
    cat "${UPLOAD_RESP}" 2>/dev/null
    exit 1
fi

rm -f "${UPLOAD_RESP}"

echo "  文件上传成功 (HTTP ${HTTP_CODE})"
notify_progress "[2/3] APK 上传完成，等待发布..."

# Step 3: 轮询检查发布状态 (buildInfo)
echo "[3/3] 等待蒲公英处理..."
notify_progress "[3/3] 等待蒲公英处理..."
sleep 3

MAX_RETRIES=20
RETRY_COUNT=0
BUILD_INFO=""

while [ ${RETRY_COUNT} -lt ${MAX_RETRIES} ]; do
    BUILD_RESPONSE=$(curl -s -G \
        "https://api.pgyer.com/apiv2/app/buildInfo" \
        --data-urlencode "_api_key=${PGYER_API_KEY}" \
        --data-urlencode "buildKey=${COS_KEY}")

    BUILD_CODE=$(echo "${BUILD_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin).get('code', -1))" 2>/dev/null || echo "-1")

    if [ "${BUILD_CODE}" = "0" ]; then
        BUILD_INFO="${BUILD_RESPONSE}"
        echo "  发布完成!"
        notify_progress "[3/3] 发布完成"
        break
    elif [ "${BUILD_CODE}" = "1247" ]; then
        RETRY_COUNT=$((RETRY_COUNT + 1))
        PERCENT=$((RETRY_COUNT * 100 / MAX_RETRIES)); echo "  轮询进度：${PERCENT}% - 正在发布中... (${RETRY_COUNT}/${MAX_RETRIES})"
        if [ $((PERCENT % 20)) -eq 0 ]; then
            notify_progress "[3/3] 发布处理中 ${PERCENT}%"
        fi
        sleep 5
    elif [ "${BUILD_CODE}" = "1216" ]; then
        echo "❌ 蒲公英发布失败"
        echo "${BUILD_RESPONSE}" | python3 -m json.tool 2>/dev/null || echo "${BUILD_RESPONSE}"
        exit 1
    else
        RETRY_COUNT=$((RETRY_COUNT + 1))
        PERCENT=$((RETRY_COUNT * 100 / MAX_RETRIES)); echo "  轮询进度：${PERCENT}% - 等待中 (code: ${BUILD_CODE}) ... (${RETRY_COUNT}/${MAX_RETRIES})"
        if [ $((PERCENT % 20)) -eq 0 ]; then
            notify_progress "[3/3] 发布处理中 ${PERCENT}% (code: ${BUILD_CODE})"
        fi
        sleep 5
    fi
done

if [ -z "${BUILD_INFO}" ]; then
    echo "⚠️ 上传成功，但获取发布结果超时"
    RESULT_FILE="${SCRIPT_DIR}/.upload_result.json"
    python3 - "${RESULT_FILE}" "${DESCRIPTION}" <<'PYEOF'
import json, sys
result_file = sys.argv[1]
description = sys.argv[2]
data = {
    "status": "uploaded",
    "app_name": "",
    "version": "",
    "build_number": "",
    "download_url": "",
    "qrcode_url": "",
    "description": description,
}
with open(result_file, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, indent=2)
PYEOF
    echo "${RESULT_FILE}"
    exit 0
fi

APP_NAME=$(echo "${BUILD_INFO}" | python3 -c "import sys,json; d=json.load(sys.stdin)['data']; print(d.get('buildName',''))")
APP_VERSION=$(echo "${BUILD_INFO}" | python3 -c "import sys,json; d=json.load(sys.stdin)['data']; print(d.get('buildVersion',''))")
APP_VERSION_NO=$(echo "${BUILD_INFO}" | python3 -c "import sys,json; d=json.load(sys.stdin)['data']; print(d.get('buildVersionNo',''))")
APP_BUILD_VER=$(echo "${BUILD_INFO}" | python3 -c "import sys,json; d=json.load(sys.stdin)['data']; print(d.get('buildBuildVersion',''))")
APP_SHORT_URL=$(echo "${BUILD_INFO}" | python3 -c "import sys,json; d=json.load(sys.stdin)['data']; print(d.get('buildShortcutUrl',''))")
APP_QRCODE=$(echo "${BUILD_INFO}" | python3 -c "import sys,json; d=json.load(sys.stdin)['data']; print(d.get('buildQRCodeURL',''))")
APP_PKG=$(echo "${BUILD_INFO}" | python3 -c "import sys,json; d=json.load(sys.stdin)['data']; print(d.get('buildIdentifier',''))")

DOWNLOAD_URL="https://www.pgyer.com/${APP_SHORT_URL}"

echo "============================================"
echo "  上传成功!"
echo "  应用名: ${APP_NAME}"
echo "  包名: ${APP_PKG}"
echo "  版本: ${APP_VERSION} (versionCode: ${APP_VERSION_NO})"
echo "  蒲公英Build: ${APP_BUILD_VER}"
echo "  下载链接: ${DOWNLOAD_URL}"
echo "  二维码: ${APP_QRCODE}"
echo "============================================"

RESULT_FILE="${SCRIPT_DIR}/.upload_result.json"
python3 - "${RESULT_FILE}" \
    "${APP_NAME}" "${APP_VERSION}" "${APP_VERSION_NO}" "${APP_BUILD_VER}" \
    "${APP_PKG}" "${DOWNLOAD_URL}" "${APP_QRCODE}" "${DESCRIPTION}" <<'PYEOF'
import json, sys
(
    result_file,
    app_name,
    app_version,
    version_code,
    build_number,
    package_name,
    download_url,
    qrcode_url,
    description,
) = sys.argv[1:]
data = {
    "status": "success",
    "app_name": app_name,
    "version": app_version,
    "version_code": version_code,
    "build_number": build_number,
    "package": package_name,
    "download_url": download_url,
    "qrcode_url": qrcode_url,
    "description": description,
}
with open(result_file, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, indent=2)
PYEOF

echo "${RESULT_FILE}"
