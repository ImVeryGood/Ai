---
name: weather
description: "Get current weather and forecasts via Open-Meteo (free, no API key, works in China). Use when: user asks about weather, temperature, or forecasts for any location."
metadata: { "openclaw": { "emoji": "☔", "requires": { "bins": ["curl"] } } }
---

# Weather Skill (Open-Meteo)

使用 Open-Meteo API 查询天气，国内直连无需代理，免费无需 API Key。

## When to Use

✅ **USE this skill when:**

- "今天天气怎么样？"
- "杭州天气"
- "明天会下雨吗？"
- "Temperature in [city]"
- Travel planning weather checks

## 查询方法

### Step 1: 获取城市坐标

常用城市坐标表：

| 城市 | 纬度 | 经度 |
|------|------|------|
| 杭州 | 30.25 | 120.17 |
| 上海 | 31.23 | 121.47 |
| 北京 | 39.90 | 116.40 |
| 深圳 | 22.54 | 114.06 |
| 广州 | 23.13 | 113.26 |
| 成都 | 30.57 | 104.07 |
| 南京 | 32.06 | 118.80 |
| 武汉 | 30.58 | 114.27 |
| 重庆 | 29.56 | 106.55 |
| 西安 | 34.26 | 108.94 |
| 苏州 | 31.30 | 120.62 |
| 长沙 | 28.23 | 112.94 |
| 天津 | 39.13 | 117.20 |
| 郑州 | 34.75 | 113.65 |
| 东京 | 35.68 | 139.69 |
| 首尔 | 37.57 | 126.98 |
| 新加坡 | 1.35 | 103.82 |
| 纽约 | 40.71 | -74.01 |
| 伦敦 | 51.51 | -0.13 |
| 旧金山 | 37.77 | -122.42 |

如果城市不在列表中，用 Open-Meteo Geocoding API 查找：

```bash
curl -s "https://geocoding-api.open-meteo.com/v1/search?name=CityName&count=1&language=zh"
```

### Step 2: 查询天气

#### 当前天气

```bash
curl -s "https://api.open-meteo.com/v1/forecast?latitude=30.25&longitude=120.17&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,wind_direction_10m,weather_code,precipitation&timezone=Asia/Shanghai"
```

#### 今日 + 未来 7 天预报

```bash
curl -s "https://api.open-meteo.com/v1/forecast?latitude=30.25&longitude=120.17&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,precipitation&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,precipitation_probability_max,wind_speed_10m_max&timezone=Asia/Shanghai"
```

#### 逐小时预报（未来 24 小时）

```bash
curl -s "https://api.open-meteo.com/v1/forecast?latitude=30.25&longitude=120.17&hourly=temperature_2m,precipitation_probability,weather_code&forecast_hours=24&timezone=Asia/Shanghai"
```

### Step 3: 解读 weather_code

| Code | 天气 |
|------|------|
| 0 | 晴天 ☀️ |
| 1 | 大部晴朗 🌤 |
| 2 | 多云 ⛅ |
| 3 | 阴天 ☁️ |
| 45, 48 | 雾 🌫 |
| 51, 53, 55 | 毛毛雨 🌦 |
| 61, 63, 65 | 小雨/中雨/大雨 🌧 |
| 66, 67 | 冻雨 🌨 |
| 71, 73, 75 | 小雪/中雪/大雪 ❄️ |
| 80, 81, 82 | 阵雨 🌧 |
| 85, 86 | 阵雪 ❄️ |
| 95 | 雷暴 ⛈ |
| 96, 99 | 雷暴+冰雹 ⛈ |

## 回复格式示例

查到数据后用这个格式回复用户：

```
📍 杭州天气 (2026-03-16 10:00)

🌡 当前温度: 13°C (体感 12°C)
💧 湿度: 83%
💨 风速: 3.7 km/h
☁️ 天气: 阴天

📅 未来 3 天预报:
  周一: 🌧 10~16°C 降水概率 80%
  周二: ⛅ 12~19°C 降水概率 20%
  周三: ☀️ 11~21°C 降水概率 5%
```

## Notes

- Open-Meteo 免费、无需 API Key
- 国内直连速度快（<1 秒）
- 支持全球城市查询
- 数据来源：ECMWF / GFS 气象模型
