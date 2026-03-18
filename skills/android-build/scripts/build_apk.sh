#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# Android APK 打包脚本
# 用法: ./build_apk.sh [variant] [branch]
#   variant: unsecureDebug / unsecureStaging / unsecureRelease
#            secureDebug / secureStaging / secureRelease
#   branch:  Git 分支名（可选，不传则使用当前分支）
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.env"

VARIANT="${1:-${DEFAULT_BUILD_VARIANT}}"
BRANCH="${2:-}"

# 直接根据变体映射到 Gradle task，避免字符串拼接出错
case "${VARIANT}" in
  unsecureDebug)
    ASSEMBLE_TASK="assembleUnsecureDebug"
    FLAVOR="unsecure"
    BUILD_TYPE="debug"
    ;;
  unsecureStaging)
    ASSEMBLE_TASK="assembleUnsecureStaging"
    FLAVOR="unsecure"
    BUILD_TYPE="staging"
    ;;
  unsecureRelease)
    ASSEMBLE_TASK="assembleUnsecureRelease"
    FLAVOR="unsecure"
    BUILD_TYPE="release"
    ;;
  secureDebug)
    ASSEMBLE_TASK="assembleSecureDebug"
    FLAVOR="secure"
    BUILD_TYPE="debug"
    ;;
  secureStaging)
    ASSEMBLE_TASK="assembleSecureStaging"
    FLAVOR="secure"
    BUILD_TYPE="staging"
    ;;
  secureRelease)
    ASSEMBLE_TASK="assembleSecureRelease"
    FLAVOR="secure"
    BUILD_TYPE="release"
    ;;
  *)
    echo "❌ 未知变体: ${VARIANT}" >&2
    exit 1
    ;;
esac

echo "============================================"
echo "  Android APK 构建"
echo "  变体: ${VARIANT}"
echo "  Flavor: ${FLAVOR}"
echo "  BuildType: ${BUILD_TYPE}"
echo "============================================"

cd "${PROJECT_ROOT}"

# 切换到指定分支（如果提供了 branch 参数）
if [ -n "${BRANCH}" ]; then
    echo "[0/2] 切换到分支: ${BRANCH}..."
    git fetch origin 2>&1 || true
    git checkout "${BRANCH}" 2>&1 || git checkout -b "${BRANCH}" "origin/${BRANCH}" 2>&1
    git pull origin "${BRANCH}" 2>&1 || true
    echo "  当前分支: $(git branch --show-current)"
fi

echo "[1/2] 开始构建 APK..."
echo "  执行任务: :app:${ASSEMBLE_TASK}"
./gradlew ":app:${ASSEMBLE_TASK}" 2>&1

echo "[2/2] 查找构建产物..."
FLAVOR_LOWER=$(echo "${FLAVOR}" | tr '[:upper:]' '[:lower:]')
BUILD_TYPE_LOWER=$(echo "${BUILD_TYPE}" | tr '[:upper:]' '[:lower:]')

APK_DIR="${APK_OUTPUT_DIR}/${FLAVOR_LOWER}/${BUILD_TYPE_LOWER}"
APK_FILE=$(find "${APK_DIR}" -name "*.apk" -not -name "*unsigned*" 2>/dev/null | head -1)

if [ -z "${APK_FILE}" ]; then
    APK_FILE=$(find "${APK_OUTPUT_DIR}" -name "*.apk" -not -name "*unsigned*" 2>/dev/null | head -1)
fi

if [ -z "${APK_FILE}" ]; then
    echo "❌ 错误: 未找到构建产物 APK 文件"
    exit 1
fi

APK_SIZE=$(du -h "${APK_FILE}" | cut -f1)
echo "============================================"
echo "  构建完成!"
echo "  APK: ${APK_FILE}"
echo "  大小: ${APK_SIZE}"
echo "============================================"

echo "${APK_FILE}"
