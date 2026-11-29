<div align="center">

# 🚗 MyYaris

**面向丰田 Yaris Hybrid 的全栈智能车机互联系统**

AI 语音副驾 · CAR NAVITIME 中文播报辅助 · SD 卡离线无损音乐 · 蓝牙 OBD-II 遥测 · iPhone 互联与桌面小组件

![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white)
![Android](https://img.shields.io/badge/Car%20App-v2.2.1-3DDC84?logo=android&logoColor=white)
![iOS](https://img.shields.io/badge/iOS%20App-v0.5.41-000000?logo=apple&logoColor=white)
![FastAPI](https://img.shields.io/badge/FastAPI-009688?logo=fastapi&logoColor=white)
![SQLite](https://img.shields.io/badge/SQLite-003B57?logo=sqlite&logoColor=white)
![Tailscale](https://img.shields.io/badge/Tailscale-242424?logo=tailscale&logoColor=white)

[车机端与总览](https://github.com/JamesXiaoMo/MyYaris) · [iPhone 客户端](https://github.com/JamesXiaoMo/MyYaris-iOS) · [后端服务](https://github.com/JamesXiaoMo/MyYaris-Backend) · [Releases 下载](https://github.com/JamesXiaoMo/MyYaris/releases)

</div>

---

MyYaris 是一套面向日常日本用车场景的个人车载互联系统，由 **Android 车机端（`car_app/`）**、**iPhone 客户端（`ios_app/`）** 与 **可自部署的 Python 后端（`backend/`）** 组成。三端通过 Tailscale 私有网络与 HTTPS / WebSocket 安全互联，不依赖特定车机盒子或服务器型号。

---

## 系统架构

```mermaid
flowchart LR
    Phone["iPhone 客户端 (Flutter + Widgets)"]
    Guest["副驾 / 后排扫码点歌 (Guest DJ Web)"]
    Server["自部署后端 (FastAPI + SQLite)"]
    AI["AI 语音链路\nWhisper ASR · DeepSeek · GPU Kokoro TTS"]
    Music["网易云第三方 API 服务"]
    Car["Android 车机端 (Flutter + Kotlin)\n播放器 · OBD-II · 读屏辅助 · 语音助手"]
    Nav["CAR NAVITIME"]
    OBD["蓝牙 OBD-II 适配器"]

    Phone <-->|"HTTPS / WebSocket"| Server
    Guest -->|"HTTPS"| Server
    Server <--> AI
    Server <--> Music
    Server <-->|"WebSocket / 长轮询 / 状态与轨迹上报"| Car
    Car -->|"Android Intent / 无障碍读屏"| Nav
    OBD <-->|"BLE GATT"| Car
```

> 使用 Tailscale Serve 时，HTTPS 入口仅在对应 Tailnet 私有网络内可达，客户端全程保留 HTTPS 证书校验，无需将个人服务暴露至公网。

---

## 核心功能

### 1. AI 车载语音副驾与主动简报
- **端到端低延迟中文语音链路**：车机录音（支持 **VAD 自动静音停录**）→ 后端 Faster-Whisper 语音识别 → DeepSeek 工具调用 → 本地 GPU 神经语音合成（Kokoro-82M-v1.1-zh，自动降级 Edge-TTS 与车机离线 Android 中文 TTS）。
- **全能语音工具调用**：
  - **智能导航**：优先模糊匹配用户已保存的收藏地址，未命中时自动回退 Google Places 检索；模糊类别（如“附近拉面店 / 加油站”）播报前 2–3 家候选供语音或触控选点。
  - **音乐控制**：按歌名/歌手/氛围点歌、下一首/上一首/暂停/继续、切回「我喜欢的音乐」、网易云收藏当前歌曲、立即缓存当前歌曲至 SD 卡、分别调节音乐或 AI 播报音量。
  - **实时车况问答**：语音查询剩余油量与续航、12V 蓄电池电压健康评估、水温、今日行驶段数/里程与近期参考油耗。
- **上车自动语音简报**：启动后自动播报当地时间问候、剩余油量续航、车外实时天气（Open-Meteo）及低油量/低电压提醒（内置 30 分钟冷却防重复，设置页可独立开关）。
- **灵活触发方式**：支持车机语音按钮、硬件语音快捷键（`KEYCODE_VOICE_ASSIST` / `KEYCODE_ASSIST`）一键触发自动静音停录；内置基于 Sherpa-ONNX GigaSpeech 3.3M int8 的离线 `"Hey Yaris"` 唤醒引擎（默认关闭，防止常驻麦克风占用 CarPlay 音频桥语音通道，设置页可按需开启）。

### 2. CAR NAVITIME 中文导航播报辅助
- 基于 Android 无障碍服务（`NavitimeAccessibilityService`）与 Android 11+ 静默截屏视觉分析，实时读取前方路口、高速出口、预计到达时间与剩余里程。
- **实时视觉识别**：自动识别蓝色推荐车道、VICS 道路拥堵条、日本圆形限速标志（20–120 km/h）、转向箭头与两步连续预告（`その先`）、SA/PA/道の駅休息区提示。
- **主动安全与防打扰**：结合 OBD 车速自适应调整播报距离阈值，提供超速提醒、低油量提醒、连续驾驶疲劳提醒，支持 **静音 / 车道与拥堵 / 完整播报** 三档切换及独立 AI 播报音量条。

### 3. 车机内置音乐播放器、SD 卡离线缓存与 Guest DJ
- **本地优先零流量播放**：支持边听边缓存与 Wi-Fi 批量缓存「我喜欢的音乐」（最高可用无损/Hi-Res 音质，支持限速与断 Wi-Fi 自动暂停），播放时优先读取外置 SD 卡本地缓存，离线自动跳过未缓存曲目。
- **无缝多端播控**：支持 Android `MediaSession` 方向盘上下曲/音量控制、队列磁盘持久化、断点续播及手机端实时双向同步。
- **副驾 / 后排扫码点歌（Guest DJ）**：车机一键生成临时二维码，同车乘客扫码即可搜歌插播，无需安装 App。

### 4. 蓝牙 OBD-II 车况遥测与后台行程轨迹
- **丰田 TNGA Yaris Hybrid 深度适配**：支持标准 OBD-II PID 及组合仪表油量（`7C0 → 21 29 / 22 10 22`）、12V 蓄电池电压、混动电池 SOC/总压/压差、水温、转速、车速与 MAF 油耗估算。
- **油量防抖阻尼滤波**：内置 7 点滑动中位数 + 慢速 EMA 滤波，自动剔除急刹/转弯/上下坡造成的油箱液面晃动毛刺，同时保留停车加油时的快速上升识别。
- **后台防杀与可靠轨迹**：`KeepAliveService` 前台保活 + 离线轨迹本地磁盘队列两阶段提交（`peek → upload → ack`）+ 隧道/地库过期 GPS 过滤，防止产生碎片假行程与异常高速漂移点。

### 5. iPhone 客户端与主屏幕小组件（独立仓库）
- 详见 [MyYaris-iOS](https://github.com/JamesXiaoMo/MyYaris-iOS)：3D 红色 Yaris 互动主页、油量续航大圆环（点入直达 **近 30 天平滑油量变化曲线**）、`MKMapSnapshotter` 上次停车位置地图卡片（一键步行找车）、iOS 主屏幕小组件、Apple Maps 行程轨迹回放、地址收藏与一键发车导航。

### 6. 应用内 OTA 更新
- 车机端支持直接检测 GitHub Releases 最新版本、显示更新日志、下载 APK 并拉起系统安装。

---

## 仓库与目录结构

本项目由三个独立 Git 仓库协同维护：

| 仓库 | 定位 |
| --- | --- |
| **[JamesXiaoMo/MyYaris](https://github.com/JamesXiaoMo/MyYaris)**（本仓库） | Android 车机端（`car_app/`）、三端共享文档（`docs/`）与部署脚本（`deploy/`） |
| **[JamesXiaoMo/MyYaris-Backend](https://github.com/JamesXiaoMo/MyYaris-Backend)** | FastAPI + SQLite 后端、AI 语音助手、OBD/行程与音乐代理服务 |
| **[JamesXiaoMo/MyYaris-iOS](https://github.com/JamesXiaoMo/MyYaris-iOS)** | Flutter iPhone 客户端与 SwiftUI 主屏幕小组件（`MyYarisWidgets`） |

```text
MyYaris/
├── car_app/     # Flutter Android 车机端（当前版本 v2.2.1）
├── ios_app/     # Flutter iPhone 客户端（独立 Git 仓库，根仓库忽略）
├── backend/     # FastAPI + SQLite 后端（独立 Git 仓库，根仓库忽略）
├── docs/        # 共享需求、API 契约、OBD 调研与验证记录
└── deploy/      # 辅助部署配置
```

> 克隆本仓库不会自动包含 `ios_app/` 和 `backend/`，请按需分别克隆对应仓库。

---

## 车机端本地开发与构建

### 环境要求
- Flutter SDK（Dart `^3.12.2`）
- Android SDK & JDK 17
- `arm64-v8a` Android 车机或测试设备

### 准备离线唤醒原生库（`sherpa-onnx`）
为避免 Git 仓库体积膨胀，`car_app/android/app/libs/*.aar` 已在 `.gitignore` 中忽略。本地编译 Android 车机端前，请先下载对应版本的 `sherpa-onnx` Android AAR 放到指定目录：

```bash
mkdir -p car_app/android/app/libs
curl -L -o car_app/android/app/libs/sherpa-onnx-2.0.3.aar \
  https://github.com/k2-fsa/sherpa-onnx/releases/download/v2.0.3/sherpa-onnx-2.0.3.aar
```

> 注：如果上游 Release 版本号有调整，可从 [k2-fsa/sherpa-onnx Releases](https://github.com/k2-fsa/sherpa-onnx/releases) 获取兼容的 `sherpa-onnx-*.aar` 并对应更新 `car_app/android/app/build.gradle.kts`。离线 KWS int8 模型与词表已内置于 `car_app/android/app/src/main/assets/kws/`。

### 静态检查、测试与打包

```bash
cd car_app
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

生成的安装包位于 `car_app/build/app/outputs/flutter-apk/app-release.apk`。编译期默认后端地址仅使用占位域名，可在车机端「设置 → 后端服务连接」中填写你自己的 HTTPS 地址与设备令牌，或通过 `--dart-define=MYYARIS_DEFAULT_BACKEND_URL=https://your-backend.example.com` 注入默认值。

---

## 文档索引

- [三端 API V2 契约](docs/API-V2三端契约.md)
- [后端 API 参考](https://github.com/JamesXiaoMo/MyYaris-Backend/blob/main/docs/API参考.md)
- [用户账户 API 与迁移方案](docs/用户账户API与迁移方案.md)
- [收藏夹 API 契约](docs/收藏夹API契约.md)
- [iPhone 快捷指令配置](docs/iPhone快捷指令配置.md)
- [iPhone 自用签名与安装研究](docs/iPhone-App-自用签名与安装可行性.md)
- [OBD 到货首次只读测试指南](docs/OBD到货首次只读测试指南.md)
- [Yaris 2022 Z OBD 数据可读性调研](docs/Yaris2022Z-OBD数据可读性调研.md)

---

## 使用边界与隐私安全说明

- **运行配置与凭据隔离**：严禁提交 `.env`、密码、令牌、网易云 Cookie、SQLite 数据库、签名证书、个人域名、私网 IP 或私人截图到公开仓库。
- **硬件与第三方服务边界**：
  - OBD-II 扩展 PID 支持情况因车型年份与蓝牙适配器固件而异，请先做只读验证。
  - 网易云音乐能力依赖第三方自部署 API 及登录账号权限，非官方公开接口。
  - CAR NAVITIME 读屏与视觉分析依赖其界面布局，若导航 App 大改版需同步适配节点 ID。
  - `launch_requested` 仅表示已发起系统导航 Intent，不单独等同于导航已开始引导。
- **权利声明**：车辆 3D 模型、第三方开源库与外部服务均遵循各自权利人条款，本项目未声明统一开源许可证，仅供个人学习与自用参考。
