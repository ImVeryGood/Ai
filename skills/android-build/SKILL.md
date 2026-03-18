---
name: android-build
description: "Android APK 打包并上传到蒲公英分发平台。Use when: 用户说「打包」「构建」「build」「出包」「发包」「打个包」「打debug包」「打release包」「打测试包」等与 Android 打包相关的指令。"
metadata: { "openclaw": { "emoji": "📦", "requires": { "bins": ["bash"] } } }
---

# Android 打包 Skill

## Step 1: 执行脚本

收到打包相关指令后，立即用 exec 工具执行以下命令（timeout 设为 600 秒）：

```bash
bash /Users/spc/Downloads/project/Ai/skills/android-build/scripts/openclaw_build_entry.sh "<用户原始输入>"
```

将 `<用户原始输入>` 替换为用户实际说的话，例如：
- 用户说「打包」→ `"打包"`
- 用户说「打debug包」→ `"打debug包"`
- 用户说「打包 debug branch:develop」→ `"打包 debug branch:develop"`
- 用户说「打包 release 修复登录」→ `"打包 release 修复登录"`

## Step 2: 处理脚本输出

- 如果用户只说了「打包 / 构建 / 出包」（没有指定环境），脚本会自动发送选项卡片到群聊。此时**不需要回复任何文字**。
- 如果用户指定了环境（如「打包 debug」），脚本会自动开始构建。构建完成后输出末尾会有结果摘要，把**下载链接**和**版本号**回复给用户。
- 如果脚本执行失败（exit code != 0），告诉用户构建失败并附上错误信息。

## When to Use

- 用户说「打包」「构建」「build」「出包」「发包」「打个包」
- 用户说「打 debug 包」「打测试包」「打正式包」
- 用户说「打包 staging」「打包 release」「打包 debug」
- 任何与 Android APK 构建/分发相关的请求

## 参考信息

### variant 映射

| 用户说的 | variant |
|---------|---------|
| 打包 / 构建 / 出包（无指定） | 发送选项卡片 |
| debug / 测试 / 调试 | debug |
| staging / stg / 预发布 | staging |
| release / 正式 / 发布 | release |

### 输出结果格式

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

### 项目信息

- 项目路径: `/Users/spc/Downloads/project/wandian_project/mtz-mobile-app-android`
- 入口脚本: `/Users/spc/Downloads/project/Ai/skills/android-build/scripts/openclaw_build_entry.sh`
- 配置文件: `/Users/spc/Downloads/project/Ai/skills/android-build/scripts/config.env`
