#!/usr/bin/env python3
"""
飞书卡片回调处理服务器
接收 card.action.trigger 事件，解析环境 + 分支，调用脚本发送 @OpenClaw 消息

支持 card v1 和 v2 回调格式。

用法:
    python3 card_webhook_server.py

环境变量:
    PACK_BOT_WEBHOOK_URL - 助手机器人的 Webhook 地址
    HANDLE_SCRIPT_PATH - handle_card_callback.sh 脚本路径
"""

import os
import json
import subprocess
import traceback
from http.server import HTTPServer, BaseHTTPRequestHandler

PACK_BOT_WEBHOOK_URL = os.environ.get(
    "PACK_BOT_WEBHOOK_URL",
    "https://open.feishu.cn/open-apis/bot/v2/hook/e5060835-5af3-45ac-99dc-c68b2c04570c"
)
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
HANDLE_SCRIPT = os.path.join(SCRIPT_DIR, "handle_card_callback.sh")

BUTTON_VARIANT_MAP = {
    "btn_debug": "debug",
    "btn_staging": "staging",
    "btn_release": "release",
}

def _normalize_form_text(value):
    """兼容飞书 form_value 中 string / dict 等格式，统一转成纯文本。"""
    if value is None:
        return ""
    if isinstance(value, str):
        return value.strip()
    if isinstance(value, dict):
        for key in ("value", "text", "content"):
            v = value.get(key)
            if isinstance(v, str) and v.strip():
                return v.strip()
        return ""
    return str(value).strip()


class CardWebhookHandler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        print(f"[{self.log_date_time_string()}] {fmt % args}")

    def do_GET(self):
        """健康检查"""
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps({"status": "ok"}).encode())

    def do_POST(self):
        """处理飞书回调"""
        content_length = int(self.headers.get("Content-Length", 0))
        if content_length == 0:
            self._send_json(400, {"code": 400, "error": "Empty body"})
            return

        try:
            body = self.rfile.read(content_length).decode("utf-8")
            data = json.loads(body)

            print(f"收到回调: {json.dumps(data, ensure_ascii=False)[:800]}")

            # URL 验证（飞书首次配置事件订阅时发送）
            if data.get("type") == "url_verification":
                challenge = data.get("challenge", "")
                print(f"URL 验证: challenge={challenge}")
                self._send_json(200, {"challenge": challenge})
                return

            # 卡片操作回调
            self._handle_card_action(data)

            self._send_json(200, {"code": 0, "msg": "success"})

        except json.JSONDecodeError as e:
            self._send_json(400, {"code": 400, "error": f"Invalid JSON: {e}"})
        except Exception as e:
            print(f"处理回调出错: {e}")
            traceback.print_exc()
            self._send_json(500, {"code": 500, "error": str(e)})

    def _handle_card_action(self, data):
        """处理卡片按钮点击（兼容 v1 和 v2 回调格式）"""
        try:
            # ── 解析回调数据 ──
            # v2 格式: data.event.action / data.event.context
            event = data.get("event", {})
            action = event.get("action", {})
            context = event.get("context", {})

            if not action:
                # v1 格式回退: data.action
                raw_action = data.get("action", {})
                if isinstance(raw_action, dict):
                    action = raw_action
                context = data

            action_value = action.get("value", {}) or {}
            form_value = action.get("form_value", {}) or {}
            button_name = action.get("name", "")

            # ── 提取 variant ──
            variant = ""
            if isinstance(action_value, dict):
                variant = action_value.get("variant", "")
                if not variant:
                    text = action_value.get("text", "")
                    if text.startswith("打包 "):
                        variant = text.replace("打包 ", "").strip()

            if not variant:
                variant = BUTTON_VARIANT_MAP.get(button_name, "")

            # ── 提取 branch 和 description（来自 form_value） ──
            branch = ""
            description = ""
            if isinstance(form_value, dict):
                branch_custom = _normalize_form_text(form_value.get("branch_custom", ""))
                branch_select = _normalize_form_text(form_value.get("branch", ""))
                branch = branch_custom or branch_select
                description = _normalize_form_text(form_value.get("description", ""))

            # ── 提取 chat_id ──
            chat_id = ""
            if isinstance(context, dict):
                chat_id = context.get("open_chat_id", "")

            print(f"解析结果: variant={variant}, branch={branch}, desc={description}, chat_id={chat_id}, button={button_name}")

            if variant:
                cmd = [
                    "bash", HANDLE_SCRIPT,
                    variant,
                    chat_id or "",
                    "chat_id",
                    branch or "",
                    description or "",
                ]
                print(f"执行: {' '.join(cmd)}")
                result = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
                print(f"脚本输出: {result.stdout}")
                if result.returncode != 0:
                    print(f"脚本错误: {result.stderr}")
            else:
                print(f"未识别的卡片动作: value={action_value}, form={form_value}, name={button_name}")

        except Exception as e:
            print(f"处理卡片动作出错: {e}")
            traceback.print_exc()

    def _send_json(self, code, obj):
        """发送 JSON 响应"""
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps(obj).encode())


def main():
    port = int(os.environ.get("PORT", 8080))
    server = HTTPServer(("0.0.0.0", port), CardWebhookHandler)
    print(f"卡片回调服务器启动于 http://0.0.0.0:{port}")
    print(f"助手机器人 Webhook: {PACK_BOT_WEBHOOK_URL}")
    print(f"处理脚本: {HANDLE_SCRIPT}")

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n服务器停止")
        server.shutdown()


if __name__ == "__main__":
    main()
