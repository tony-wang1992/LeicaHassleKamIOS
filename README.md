<p align="center">
  <img src="docs/assets/readme-hero.png" alt="LeicaHassleKamIOS v1.1.0 · 融合版与单独徕卡版" width="100%">
</p>

<h1 align="center">LeicaHassleKamIOS · v1.1.0</h1>

<p align="center">
  <strong>把徕卡红标与哈苏中画幅，一次装进你的 iPhone。</strong><br>
  <sub>融合版 (Hassle×Leica) · 单独徕卡版 (Leica Kam) · 原生 SwiftUI + Metal + Core Image + Vision + WidgetKit</sub>
</p>

<p align="center">
  <a href="https://github.com/tony-wang1992/LeicaHassleKamIOS/releases/tag/v1.1.0">
    <img src="https://img.shields.io/badge/Release-v1.1.0%20(Build%202)-e20613?style=for-the-badge" alt="Release v1.1.0">
  </a>
  <a href="https://tony-wang1992.github.io/LeicaHassleKamIOS/">
    <img src="https://img.shields.io/badge/%E5%9C%A8%E7%BA%BF%E9%A2%84%E8%A7%88-GitHub%20Pages-f4cf8d?style=for-the-badge&logoColor=090909" alt="在线网页预览">
  </a>
  <img src="https://img.shields.io/badge/iOS-16.0%2B%20ARM64-000000?style=for-the-badge&logo=apple" alt="iOS 16.0+">
  <img src="https://img.shields.io/badge/Swift-5.9%20%7C%20Metal%20%7C%20Vision-f05138?style=for-the-badge&logo=swift&logoColor=white" alt="Swift 5.9">
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-2ea44f?style=for-the-badge" alt="MIT License">
  </a>
</p>

<p align="center">
  <a href="https://tony-wang1992.github.io/LeicaHassleKamIOS/"><strong>🌐 在线交互预览网页 →</strong></a>
  &nbsp;&nbsp;·&nbsp;&nbsp;
  <a href="https://github.com/tony-wang1992/LeicaHassleKamIOS/releases/download/v1.1.0/HassleLeicaKamIOS-Fusion-v1.1.0.ipa"><strong>📲 下载融合版 (12.6 MB)</strong></a>
  &nbsp;&nbsp;·&nbsp;&nbsp;
  <a href="https://github.com/tony-wang1992/LeicaHassleKamIOS/releases/download/v1.1.0/LeicaKamIOS-Standalone-v1.1.0.ipa"><strong>● 下载单独徕卡版 (1.91 MB)</strong></a>
</p>

---

## ✨ 项目简介

**LeicaHassleKamIOS** 将开源安卓补丁项目 [`ziyuan-404/leica-camera-port-fix`](https://github.com/ziyuan-404/leica-camera-port-fix)（小米 17 Pro / 17 Pro Max 背屏徕卡相机移植修复）的核心功能、色彩风格与交互逻辑，使用 **纯原生 iOS（SwiftUI + AVFoundation + Core Image + Metal + Vision + WidgetKit）** 完整重新开发，并与本地 **`HassleKamIOS`** 深度融合，**零第三方依赖**。

## 🆚 双版本对比（可同时安装共存）

两个版本拥有完全独立的 `Bundle ID`、`URL Scheme`、`App Group` 与沙盒相册目录，**可同时安装在同一台 iPhone 上互不冲突**：

| 对比项 | 融合版（Fusion） | 单独徕卡版（Standalone Leica） |
| :--- | :--- | :--- |
| **显示名称** | `Hassle×Leica` | `Leica Kam` |
| **安装包** | `HassleLeicaKamIOS-Fusion-v1.1.0.ipa` | `LeicaKamIOS-Standalone-v1.1.0.ipa` |
| **文件大小** | `12.63 MiB`（13,239,847 bytes） | `1.91 MiB`（1,998,634 bytes） |
| **Bundle ID** | `com.tony.hassleleica.ios` | `com.tony.leicakam.ios` |
| **URL Scheme** | `hassleleica://` | `leicakam://` |
| **App Group** | `group.com.tony.hassleleica.shared` | `group.com.tony.leicakam.shared` |
| **影像系统** | **徕卡 + 哈苏双系统**（顶部一键切换） | **纯净徕卡系统**（红标 `#E20613`） |
| **水印画框** | **16 款**（6 徕卡 + 哈苏/XPAN + 5 圣诞） | **6 款**（全部徕卡专属画框） |
| **应用图标** | **13 款**（双镜融合 + 6 徕卡 + 哈苏/圣诞） | **6 款**（经典黑 / 徕卡红 / 银铬 / 军绿 / M9 / 夜神） |
| **桌面小部件** | **6 款**（双品牌深浅双主题） | **6 款**（纯净徕卡深浅双主题） |

---

## 🚀 核心特性详解

### ● 徕卡相机系统（融合版 & 单独徕卡版共有）
- **徕卡双画质**：`徕卡经典`（Authentic）与 `徕卡生动`（Vibrant）一键切换。
- **12.5M / 50M 分辨率**：对齐原生菜单像素档位（50M 启用 RAM 安全的 Lanczos 超分细节强化）。
- **原生焦段记忆与 Smart FOV 循环**：
  - **拍照模式**：`0.6×` / `1×`（连续点击循环 `23 / 28 / 35mm`）/ `2×` / `5×` / `10× ↔ 20×`
  - **人像模式**：`0.7×` / `1×` / `2×`（`46 / 75mm` 往返切换）/ `5×` + 4 枚大师镜头（35mm 黑白 / 50mm 旋焦 / 75mm 肖像 / 90mm 柔焦）
  - 切换焦段时取景器底部**短暂显示毫米提示**并自动淡出，还原原厂交互手感。
- **ESP 背屏紧凑取景（16:10）**：
  - 顶部一键进入/退出背屏紧凑模式，支持**补光灯常亮光环**与**轻点取景拍照**。
  - 展开背屏下拉菜单时自动收起底部拍摄区（原生互斥规则）；选择画幅后**自动返回上级菜单并保持展开**。
- **魔棒效果面板（滤镜 / 美颜双标签）**：
  - 内置徕卡经典、生动、M9、自然黑白、黑白高对比、漂白、蓝调、褐调、原生奶油 / 清新与原图，支持导入自定义 `.cube` 3D LUT。
  - 美颜提供 `磨皮` / `焕亮` / `红润` 实时滑块调节。
- **背屏大头贴（Photo Booth）**：内置 4 款模板（`徕卡胶片条` / `Leitz 画报` / `双格拍立得` / `红标手账`）。
- **徕卡一瞬 M9 & Vision 人像虚化编辑**：
  - 拍摄支持 `一瞬M9` 模式，相册预览中支持一键开启/还原 **M9 CCD 增强**（微反差、高光滚降、细腻颗粒）。
  - 成片编辑内置基于 **`VNGeneratePersonSegmentationRequest`** 的人像虚化重编辑（`f/1.4 – f/16` 可调光圈 + 大师镜头风格，无人像场景自动平滑回退中心景深柔焦）。
- **机型回显与真实 EXIF 注入（`ImageIO`）**：
  - 可选 `Xiaomi 17 Ultra by Leica`、`LEITZPHONE powered by Xiaomi`、`Xiaomi 17 Pro Max`、`Xiaomi 17 Pro`、`LEICA M11-P`、`LEICA M9`、`iPhone` 或自定义名称。
  - 保存 JPEG 时通过 `CGImageDestination` 直接写入真实 `Make`、`Model`、`Software`、`FocalLengthIn35mmFilm`、`FNumber`、`ExposureTime` 与 `ISOSpeedRatings`。
- **声学与仪式感**：冷启动徕卡红标光影动画（长按快门或设置内可重播），内置 M 旁轴轻音 & SL 机械快门 WAV 音效。
- **原生横屏拍摄（v1.1.0 新增）**：支持自动旋转与一键强制横/竖屏切换（忽略系统旋转锁定），配备横屏双侧人体工学取景 HUD、60 Hz 横屏电子水平仪与防抖重力方向识别、全画幅横屏比例裁切、横屏自适应水印画框及 Live Art 3s 横屏录制。

### ✦ 哈苏系统（融合版专属）
- 顶部胶囊一键切换 `LEICA` ↔ `HASSEL`，主题色随系统自动切换（徕卡红 `#E20613` ↔ 哈苏橙 `#FF6A00`）。
- 完整保留 `HassleKamIOS`：`XPAN 65:24` / `X2D II (4:3 & 16:9)` 双机身、苔绿 / 曜石黑主题、`LUNA.4I AI HDR`、`LUNA.FR` 构图助手、60 FPS 光学光圈星芒、9 大拍摄模式、19 款胶片色彩 + 自定义 3D `.cube` LUT、哈苏 & Noel 圣诞相框及 X2D II 开机/快门声效。

---

## 🧭 拍摄模式总览

| 所属系统 | 模式 | 说明 | iOS 实现 |
| :--- | :--- | :--- | :--- |
| 徕卡 | **拍照** | 经典/生动双画质、12.5M/50M、23/28/35mm 循环 | AVFoundation + Core Image + ImageIO EXIF |
| 徕卡 | **人像** | 46/75mm 切换 + 4 枚大师镜头风格 | Vision 人像分割 + DiscBlur 景深 |
| 徕卡 | **一瞬 M9** | 复古 CCD 色彩、微反差与暖白画廊边框 | Core Image 色调曲线 + 有机颗粒 |
| 徕卡 | **大头贴** | 4 款模板边框 + 背屏补光灯常亮光环 | CoreGraphics 模板合成 |
| 徕卡 | **专业** | 手动 EV / ISO / 快门 / 白平衡 / 对焦 | `AVCaptureDevice` 手动锁定 API |
| 共有 | **夜景 ART** | 光轨叠加 / 弱光多帧合成，带实时进度环 | `CILightenBlendMode` / 均值累积 |
| 共有 | **实况 Live Art** | 同步录制约 3 秒 H.264 动态视频 | `AVAssetWriter` 实时编码 |
| 哈苏 | **普通 / HQ / RAW / UP / 快速** | LUNA.4I HDR、多帧融合、DNG、超分与低延迟 ISP | Metal + Core Image + ProRAW |
| 哈苏 | **双重曝光 / XPAN 全景** | 滤色/柔光/正片叠底实时叠影、陀螺仪宽幅拼接 | CoreMotion + 横向切片拼接 |

---

## 🎨 13 款原创应用图标

全部裁切为 `1024×1024` **纯 RGB 无透明通道** PNG，首次启动引导页与设置页均可一键切换：

<p align="center">
  <img src="docs/assets/readme-icons-grid.png" alt="13 款原创应用图标" width="100%">
</p>

## 🧩 6 款 iOS 桌面小部件（WidgetKit）

返回主屏幕长按空白处 → 点击左上角 **`+`** → 搜索 **`Hassle×Leica`** 或 **`Leica Kam`** 即可添加：

<p align="center">
  <img src="docs/assets/readme-widgets-preview.png" alt="6 款 WidgetKit 桌面小部件" width="100%">
</p>

| 小部件 | 主题 | 功能 | Deep Link 示例 |
| :--- | :---: | :--- | :--- |
| **胶片条** | 深色 / 浅色 | 展示最近一张成片、画幅与 EXIF 参数 | `leicakam://launch?brand=leica&mode=leicaPhoto` |
| **模式快捷栏** | 深色 / 浅色 | 一键直达拍照 / 人像 / 一瞬M9 / 大头贴（或 XPAN / X2D II） | `hassleleica://launch?brand=hasselblad&body=xpan` |
| **快门拨盘** | 深色 / 浅色 | 机械拨盘展示与常用色彩风格快速启动 | `hassleleica://launch?preset=leica_m9` |

---

## 📲 下载与安装 IPA

### 融合版 · `HassleLeicaKamIOS-Fusion-v1.1.0.ipa`
- **大小**：`12.63 MiB`（`13,239,847` bytes）
- **SHA-256**：`2dc3bf4e2f793586864401d6da6b5ef452c337718bc9d21b81be830ed7aa1272`
- **下载线路**：[GitHub 官方原链](https://github.com/tony-wang1992/LeicaHassleKamIOS/releases/download/v1.1.0/HassleLeicaKamIOS-Fusion-v1.1.0.ipa) · [镜像 gh-proxy.com](https://gh-proxy.com/https://github.com/tony-wang1992/LeicaHassleKamIOS/releases/download/v1.1.0/HassleLeicaKamIOS-Fusion-v1.1.0.ipa) · [备用 gh-proxy.org](https://gh-proxy.org/https://github.com/tony-wang1992/LeicaHassleKamIOS/releases/download/v1.1.0/HassleLeicaKamIOS-Fusion-v1.1.0.ipa)

### 单独徕卡版 · `LeicaKamIOS-Standalone-v1.1.0.ipa`
- **大小**：`1.91 MiB`（`1,998,634` bytes）
- **SHA-256**：`f883287b7b7cb97c835ee0d8144c854ecf245b418addb7459d28bf109c0b473f`
- **下载线路**：[GitHub 官方原链](https://github.com/tony-wang1992/LeicaHassleKamIOS/releases/download/v1.1.0/LeicaKamIOS-Standalone-v1.1.0.ipa) · [镜像 gh-proxy.com](https://gh-proxy.com/https://github.com/tony-wang1992/LeicaHassleKamIOS/releases/download/v1.1.0/LeicaKamIOS-Standalone-v1.1.0.ipa) · [备用 gh-proxy.org](https://gh-proxy.org/https://github.com/tony-wang1992/LeicaHassleKamIOS/releases/download/v1.1.0/LeicaKamIOS-Standalone-v1.1.0.ipa)

> 完整校验文件见 [`SHA256SUMS.txt`](SHA256SUMS.txt)，也可以前往 [Release v1.1.0 下载页面](https://github.com/tony-wang1992/LeicaHassleKamIOS/releases/tag/v1.1.0)。

### 安装方式
1. **Sideloadly（Windows / macOS 推荐）**：连接 iPhone → 拖入 `.ipa` → 输入 Apple ID → 点击 `Start` 安装 → 前往「设置 → 通用 → VPN 与设备管理」信任证书。
2. **TrollStore（巨魔商店）**：下载 `.ipa` 后直接永久安装，无 7 天续签限制，完整支持 App Group 小部件实时同步。
3. **AltStore / SideStore**：导入 `.ipa` 至 `My Apps` 自动签名安装与续签。

---

## 🛠️ 源码架构与构建

```text
LeicaHassleKamIOS/
├── project.yml                         # XcodeGen 四目标配置（融合版/单独徕卡版 + 各自 WidgetKit）
├── .github/
│   ├── workflows/build-ipa.yml         # macOS-15 云端编译双版本无签名 IPA
│   └── ISSUE_TEMPLATE/                 # Bug 反馈与功能建议模板
├── Sources/
│   ├── Shared/                         # Edition 分支、数据模型、App Group 共享存储
│   ├── App/
│   │   ├── HassleLeicaApp.swift        # 入口、Deep Link 路由、冷启动开机光影
│   │   ├── Engine/                     # 相机、Metal 滤镜、Vision 虚化、EXIF、LUT、音效
│   │   └── Views/                      # SwiftUI 主取景器、背屏 ESP、成片编辑、设置页
│   └── Widgets/CameraWidgets.swift     # 6 款 WidgetKit 桌面小部件
├── Resources/
│   ├── FusionAssets.xcassets/          # 融合版 13 款图标 + AccentColor
│   ├── LeicaAssets.xcassets/           # 单独徕卡版 6 款图标 + AccentColor
│   ├── Sounds/                         # 8 组机械快门/对焦/定时/开机 WAV 音效
│   ├── Fusion/ & Leica/                # 各自独立 Entitlements
├── docs/                               # GitHub Pages 在线交互预览与下载网站
└── scripts/                            # 图标、音效与文档视觉资源生成脚本
```

### 本地编译（macOS + Xcode 15+）

```bash
git clone https://github.com/tony-wang1992/LeicaHassleKamIOS.git
cd LeicaHassleKamIOS
brew install xcodegen
xcodegen generate
open LeicaHassleKamIOS.xcodeproj
```

### 云端编译（Windows / Linux / 无 Mac）

Fork 本仓库后推送改动至 `main` 分支，GitHub Actions（`macos-15`）会自动构建并在 **Actions → Artifacts** 输出两份 `.ipa` 与 `SHA256SUMS.txt`。详见 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [CHANGELOG.md](CHANGELOG.md)。

---

## 🙏 致谢、协议与免责声明

- 徕卡移植功能与背屏交互设计参考：[`ziyuan-404/leica-camera-port-fix`](https://github.com/ziyuan-404/leica-camera-port-fix)（基础模块声明作者：酷安 `kobbin`）
- 哈苏系统与原生 iOS 框架参考：[`tony-wang1992/HassleKamIOS`](https://github.com/tony-wang1992/HassleKamIOS) / [`Bai-2008/Hassle-Kam-CN`](https://github.com/Bai-2008/Hassle-Kam-CN)（原作者风格：`Yume. System`）
- 本项目源码采用 [MIT License](LICENSE) 开源，**不包含任何原厂 APK、厂商私有库或受版权保护的资源**。
- `Leica`、`Hasselblad`、`XPAN`、`X2D`、`Xiaomi` 等商标归各自权利人所有，本项目为非官方个人开源项目。

<p align="center"><sub>如果这个项目对你有帮助，欢迎点一个 Star ⭐ 支持持续更新。</sub></p>
