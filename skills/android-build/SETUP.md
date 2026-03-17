# Android 打包完整配置指南

## 架构流程

```
用户说「打包」
    ↓
OpenClaw 发送选项卡片到群聊
    ↓
用户点击按钮（如 Debug）
    ↓
飞书发送 card.action.trigger 到 Webhook 服务器
    ↓
Webhook 服务器调用 handle_card_callback.sh
    ↓
助手机器人发送 @OpenClaw 打包 debug 到群聊
    ↓
OpenClaw 收到 @ 消息
    ↓
执行构建 → 上传蒲公英 → 通知结果
```

## 需要的组件

### 1. 飞书应用机器人（已配置）
- App ID: `cli_a92d16f5e4391cca`
- 用途: 发送交互式卡片

### 2. 助手机器人（已创建）
- Webhook: `https://open.feishu.cn/open-apis/bot/v2/hook/e5060835-5af3-45ac-99dc-c68b2c04570c`
- 用途: 发送 @OpenClaw 触发消息

### 3. Webhook 服务器（需要启动）
- 脚本: `card_webhook_server.py`
- 端口: 8080（可配置）
- 用途: 接收飞书卡片回调

## 配置步骤

### 步骤 1: 配置 config.env

文件: `/Users/spc/Downloads/project/Ai/skills/android-build/scripts/config.env`

```bash
# 飞书应用机器人（发送卡片用）
FEISHU_APP_ID="cli_a92d16f5e4391cca"
FEISHU_APP_SECRET="你的AppSecret"

# 助手机器人 Webhook（发送@消息用）
PACK_BOT_WEBHOOK_URL="https://open.feishu.cn/open-apis/bot/v2/hook/e5060835-5af3-45ac-99dc-c68b2c04570c"

# 其他配置...
```

### 步骤 2: 启动 Webhook 服务器

```bash
cd /Users/spc/Downloads/project/Ai/skills/android-build/scripts
./start_webhook.sh
```

或使用自定义端口:
```bash
./start_webhook.sh 3000
```

### 步骤 3: 配置飞书事件订阅

1. 访问 [飞书开放平台](https://open.feishu.cn/app)
2. 找到你的应用机器人
3. 进入 **事件订阅** 页面
4. 设置 **请求地址**: `http://你的服务器地址:8080`
   - 如果是本地开发，需要使用内网穿透（如 ngrok）
5. 订阅事件: `卡片操作触发` (card.action.trigger)

### 步骤 4: 测试

1. 在群里 @OpenClaw 说「打包」
2. 应该收到选项卡片
3. 点击 Debug 按钮
4. 群里应该出现 `@OpenClaw 打包 debug` 消息
5. OpenClaw 开始构建

## 本地开发（使用 ngrok）

如果没有公网服务器，可以使用 ngrok 进行本地开发测试:

```bash
# 安装 ngrok
brew install ngrok

# 启动 ngrok 转发到本地 8080
ngrok http 8080

# 复制 https 地址，如 https://xxxx.ngrok.io
# 在飞书事件订阅中设置请求地址为这个 URL
```

## 常见问题

### Q: 点击卡片没有反应？
A: 检查:
1. Webhook 服务器是否启动
2. 飞书事件订阅地址是否正确
3. 是否订阅了 `card.action.trigger` 事件

### Q: 助手机器人没有发送消息？
A: 检查:
1. `PACK_BOT_WEBHOOK_URL` 是否正确
2. 助手机器人是否在群里

### Q: OpenClaw 没有响应 @ 消息？
A: 检查:
1. OpenClaw 飞书配置中的 `groupPolicy` 是否为 `open`
2. 助手机器人发送的消息格式是否正确

## 文件清单

```
/Users/spc/Downloads/project/Ai/skills/android-build/scripts/
├── config.env              # 配置文件
├── send_build_menu.sh      # 发送选项卡片
├── card_webhook_server.py  # Webhook 服务器
├── handle_card_callback.sh # 处理卡片回调
├── start_webhook.sh        # 启动脚本
├── openclaw_build_entry.sh # 入口脚本
├── openclaw_build.sh       # 构建脚本
├── build_apk.sh            # APK 构建
├── upload_to_pgyer.sh      # 上传蒲公英
└── notify_feishu.sh        # 飞书通知
```
