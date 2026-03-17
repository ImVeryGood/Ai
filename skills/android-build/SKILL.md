---
name: android-build
description: "Android APK 打包并上传到蒲公英分发平台。Use when: 用户说「打包」「构建」「build」「出包」「发包」「打个包」「打debug包」「打release包」「打测试包」等与 Android 打包相关的指令。"
metadata: { "openclaw": { "emoji": "📦", "requires": { "bins": ["bash"] } } }
---

# Android 打包 Skill

在本地构建 Android APK 并上传到蒲公英分发平台。

**交互流程**:
1. 用户在群里说「打包」→ OpenClaw 发送构建环境选项卡片
2. 用户点击按钮（如 Debug）→ OpenClaw 收到 `card.action.trigger` 回调，自动执行 `打包 debug`
3. 构建过程在飞书群聊中以单张进度卡片实时更新

**完整配置指南**: 参见 `SETUP.md`

## When to Use

✅ **USE this skill when:**

- 用户说「打包」「构建」「build」「出包」「发包」
- 用户说「打 debug 包」「打测试包」「打正式包」
- 用户说「打包 staging」「打包 release」「打包 debug」
- 用户说「打包并上传」「发一个测试包」
- 任何与 Android APK 构建/分发相关的请求

❌ **DON'T use this skill when:**

- 用户只是在讨论代码，没有要求打包
- 用户在问打包相关的问题但不需要执行

## 项目信息

- **项目路径**: `/Users/spc/Downloads/project/wandian_project/mtz-mobile-app-android`
- **项目类型**: 原生 Android (Gradle)
- **打包脚本**: `/Users/spc/Downloads/project/Ai/skills/android-build/scripts/openclaw_build.sh`
- **入口脚本**: `/Users/spc/Downloads/project/Ai/skills/android-build/scripts/openclaw_build_entry.sh`

## 指令解析规则

根据用户的消息解析出两个参数：**variant**（构建变体）和 **description**（构建描述）。

### 无变体时的交互式选择

当用户只说「打包 / 构建 / 出包」且**未指定变体**时：
1. 不直接开始构建
2. 调用入口脚本，它会自动发送"构建环境选择卡片"
3. 用户点击按钮后，OpenClaw 自动收到 `打包 debug` 等文本，触发对应构建

**卡片按钮行为**: 
1. 点击按钮 → OpenClaw 收到 `card.action.trigger` 事件
2. 按钮 value 中的 `text` 字段（如 `打包 debug`）作为消息分发给 agent
3. agent 收到 `打包 debug` 后直接执行构建

如果无法获取 `chat_id` 或发送卡片失败，则**退回默认构建**（使用 DEFAULT_BUILD_VARIANT）。

### variant 映射表

| 用户说的 | variant 参数 |
|---------|-------------|
| 打包 / 构建 / 出包（无指定类型） | 触发"选择卡片"，等待用户点击 |
| 打包 staging / stg / 预发布 | staging |
| 打包 debug / 测试 / 调试 / 打debug包 / 打测试包 | debug |
| 打包 release / 正式 / 发布 / 打正式包 | release |
| 打包 secureRelease / 加固正式 | secureRelease |
| 打包 secureStaging / 加固预发布 | secureStaging |

### description 提取

如果用户在变体之后还附带了文字说明，作为 description 传入。例如：
- 「打包 staging 修复登录Bug」→ variant=staging, description="修复登录Bug"
- 「打个测试包 新增首页功能」→ variant=debug, description="新增首页功能"

## 执行方法

### 入口脚本（统一调用）

```bash
bash /Users/spc/Downloads/project/Ai/skills/android-build/scripts/openclaw_build_entry.sh "<用户输入>"
```

只需传入用户原始输入，chat_id 脚本会自动从 config.env 读取，不需要手动传递。

入口脚本会自动判断：
- 输入包含环境（如「打包 debug」）→ 直接构建
- 输入只是「打包」→ 发送交互式卡片

**重要：只需要调用入口脚本**，它会自动判断是发卡片还是直接构建。不要单独调用 `send_build_menu.sh` 或 `openclaw_build.sh`。不要用文字回复让用户选择环境。

### 示例

用户说「打包」：
```bash
bash /Users/spc/Downloads/project/Ai/skills/android-build/scripts/openclaw_build_entry.sh "打包"
```
→ 入口脚本自动发送选择卡片

用户说「打debug包 修复首页崩溃」：
```bash
bash /Users/spc/Downloads/project/Ai/skills/android-build/scripts/openclaw_build_entry.sh "打debug包 修复首页崩溃"
```
→ 入口脚本自动检测到 debug 变体，直接开始构建

## 飞书通知机制

构建过程中使用**单卡片实时更新**模式：
1. 构建开始时发送一张「进度卡片」，显示「您选择了 xxx 环境打包」
2. 构建过程中的每个步骤（构建 APK → 上传蒲公英 → 等待发布）通过 PATCH API 更新同一张卡片
3. 构建完成后，卡片更新为成功（含下载链接）或失败（含错误信息）
4. **不会为每个步骤单独发送消息**

## 执行注意事项

1. **打包耗时较长**（通常 3-10 分钟），执行时使用 `exec` 工具并设置足够长的 timeout（至少 600 秒）
2. 脚本会自动完成：Gradle 构建 → 上传蒲公英 → 飞书卡片更新，**不需要额外操作**
3. 收到用户「打包」且**未指定变体**时，先发送选项卡片，不要直接构建
4. 执行前先简短回复用户「收到，开始打包 xxx 变体...」
5. 执行完成后，把脚本输出中的关键信息（成功/失败、下载链接等）回复给用户

## 可用的构建变体说明

| 变体 | 包名后缀 | 用途 |
|------|---------|------|
| unsecureDebug | .debug | 开发调试 |
| unsecureStaging | .stg | 测试/预发布（默认） |
| unsecureRelease | 无 | 正式发布 |
| secureDebug | .debug | 加固调试 |
| secureStaging | .stg | 加固测试 |
| secureRelease | 无 | 加固正式 |

## 解读输出结果

脚本执行完成后，在输出末尾会有一段结构化的结果摘要：

```
===BUILD_RESULT===
状态: 成功
应用: AppName
版本: 1.7.5
变体: unsecureDebug
下载: https://www.pgyer.com/xxxx
耗时: 120s
===BUILD_RESULT_END===
```

请将这些信息格式化后回复给用户，重点是 **下载链接** 和 **版本号**。

如果脚本执行失败（exit code != 0），告诉用户构建失败并附上错误信息。

## 配置文件

打包相关配置在 `/Users/spc/Downloads/project/Ai/skills/android-build/scripts/config.env` 中，包括：
- `PGYER_API_KEY` — 蒲公英 API Key（已配置）
- `FEISHU_WEBHOOK_URL` — 飞书通知 Webhook（可选，未配置时自动跳过）
- `FEISHU_APP_ID` / `FEISHU_APP_SECRET` — 飞书应用机器人凭证
- `PACK_BOT_OPEN_ID` — 打包机器人的 open_id（可选，用于 @ 消息）
- `DEFAULT_BUILD_VARIANT` — 默认构建变体（当前为 unsecureDebug）
