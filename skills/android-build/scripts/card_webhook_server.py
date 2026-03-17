#!/usr/bin/env python3
"""
飞书卡片回调处理服务器
接收 card.action.trigger 事件，调用脚本发送 @OpenClaw 消息

用法:
    python3 card_webhook_server.py

环境变量:
    PACK_BOT_WEBHOOK_URL - 助手机器人的 Webhook 地址
    HANDLE_SCRIPT_PATH - handle_card_callback.sh 脚本路径
"""

import os
import sys
import json
import subprocess
from http.server import HTTPServer, BaseHTTPRequestHandler
from urllib.parse import parse_qs, urlparse

# 配置
PACK_BOT_WEBHOOK_URL = os.environ.get(
    "PACK_BOT_WEBHOOK_URL", 
    "https://open.feishu.cn/open-apis/bot/v2/hook/e5060835-5af3-45ac-99dc-c68b2c04570c"
)
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
HANDLE_SCRIPT = os.path.join(SCRIPT_DIR, "handle_card_callback.sh")


class CardWebhookHandler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        # 简化日志输出
        print(f"[{self.log_date_time_string()}] {format % args}")

    def do_GET(self):
        """健康检查"""
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        self.wfile.write(json.dumps({"status": "ok"}).encode())

    def do_POST(self):
        """处理飞书回调"""
        content_length = int(self.headers.get('Content-Length', 0))
        if content_length == 0:
            self._send_error(400, "Empty body")
            return

        try:
            body = self.rfile.read(content_length).decode('utf-8')
            data = json.loads(body)
            
            print(f"收到回调: {json.dumps(data, ensure_ascii=False)[:500]}")
            
            # 处理卡片 action 回调
            if data.get('action') == 'card.action.trigger' or 'action' in str(data):
                self._handle_card_action(data)
            else:
                print(f"未知的回调类型: {data}")
                
            # 返回成功响应（飞书要求）
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self.end_headers()
            self.wfile.write(json.dumps({"code": 0, "msg": "success"}).encode())
            
        except json.JSONDecodeError as e:
            self._send_error(400, f"Invalid JSON: {e}")
        except Exception as e:
            print(f"处理回调出错: {e}")
            self._send_error(500, str(e))

    def _handle_card_action(self, data):
        """处理卡片按钮点击"""
        try:
            # 提取 action value
            action_value = data.get('action', {}).get('value', {})
            if not action_value:
                # 尝试其他格式
                action_value = data.get('value', {})
            
            action_type = action_value.get('action', '')
            variant = action_value.get('variant', '')
            
            print(f"卡片动作: action={action_type}, variant={variant}")
            
            if action_type == 'trigger_build' and variant:
                # 调用脚本发送 @OpenClaw 消息
                result = subprocess.run(
                    ['bash', HANDLE_SCRIPT, variant],
                    capture_output=True,
                    text=True,
                    timeout=30
                )
                print(f"脚本输出: {result.stdout}")
                if result.returncode != 0:
                    print(f"脚本错误: {result.stderr}")
            else:
                print(f"未知的卡片动作: {action_value}")
                
        except Exception as e:
            print(f"处理卡片动作出错: {e}")

    def _send_error(self, code, message):
        """发送错误响应"""
        self.send_response(code)
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        self.wfile.write(json.dumps({"code": code, "error": message}).encode())


def main():
    port = int(os.environ.get('PORT', 8080))
    server = HTTPServer(('0.0.0.0', port), CardWebhookHandler)
    print(f"卡片回调服务器启动于 http://0.0.0.0:{port}")
    print(f"助手机器人 Webhook: {PACK_BOT_WEBHOOK_URL}")
    print(f"处理脚本: {HANDLE_SCRIPT}")
    
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n服务器停止")
        server.shutdown()


if __name__ == '__main__':
    main()
