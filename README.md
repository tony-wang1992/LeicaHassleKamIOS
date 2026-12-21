# LeicaHassleKamIOS v1.0.0

将 [`ziyuan-404/leica-camera-port-fix`](https://github.com/ziyuan-404/leica-camera-port-fix)（小米 17 Pro / Pro Max 背屏徕卡相机移植修复）的核心体验以 **原生 iOS（SwiftUI + Metal + CoreImage + Vision + WidgetKit）** 重新开发，并与本地 **`HassleKamIOS`** 深度融合，提供两个独立可安装的 **v1.0.0** 无签名 IPA 版本：

| 版本 | 显示名称 | Bundle ID | Artifact | 图标数量 |
| --- | --- | --- | --- | --- |
| **融合版 (Fusion)** | `Hassle×Leica` | `com.tony.hassleleica.ios` | `HassleLeicaKamIOS-Fusion-v1.0.0.ipa` | 13 款 |
| **单独徕卡版 (Standalone Leica)** | `Leica Kam` | `com.tony.leicakam.ios` | `LeicaKamIOS-Standalone-v1.0.0.ipa` | 6 款 |

两个版本拥有独立的 Bundle ID、App Group 与沙盒相册目录，**可同时安装在同一台 iPhone 上互不冲突**。

---

## 核心特性

### 徕卡相机系统（融合版 & 单独徕卡版共有）
- **徕卡双画质**：`徕卡经典`（Authentic）与 `徕卡生动`（Vibrant）一键切换。
- **12.5M / 50M 分辨率**：对齐原生菜单像素档位（50M 启用 RAM 安全的 Lanczos 超分细节强化）。
- **原生焦段与 Smart FOV**：
  - 拍照模式：`0.6×` / `1×`（连续点击循环 `23 / 28 / 35mm`）/ `2×` / `5×` / `10×↔20×`
  - 人像模式：`0.7×` / `1×` / `2×`（`46 / 75mm` 往返切换）/ `5×` + 大师镜头（35mm黑白 / 50mm旋焦 / 75mm肖像 / 90mm柔焦）
  - 取景器底部短暂显示毫米焦段提示并自动淡出。
- **背屏紧凑模式（ESP Rear-Card 16:10）**：
  - 顶部一键进入/退出背屏紧凑取景，支持补光灯常亮光环、轻点取景拍照。
  - 下拉菜单与底部拍摄区遵循原生互斥规则；画幅选择后返回上级菜单且保持菜单展开。
- **魔棒效果面板（滤镜 / 美颜双标签）**：
  - 滤镜包含徕卡经典、生动、M9、自然黑白、黑白高对比、漂白、蓝调、褐调、原生奶油/清新与原图，支持导入自定义 `.cube` 3D LUT。
  - 美颜提供磨皮 / 焕亮 / 红润实时滑块。
- **大头贴（Photo Booth）**：内置 4 款模板（徕卡胶片条 / Leitz 画报 / 双格拍立得 / 红标手账）。
- **徕卡一瞬 M9 & 人像虚化编辑**：
  - 拍摄支持 `一瞬M9` 模式，相册成片预览中支持一键启用/还原 **M9 CCD 增强**。
  - 内置基于 `Vision` 人像分割的 **人像虚化编辑**（`f/1.4 – f/16` 可调光圈 + 大师镜头风格，无人像场景自动回退柔焦景深）。
- **机型回显与真实 EXIF 注入**：支持在设置中选择 `Xiaomi 17 Ultra by Leica`、`LEITZPHONE powered by Xiaomi`、`Xiaomi 17 Pro Max`、`Xiaomi 17 Pro`、`LEICA M11-P`、`LEICA M9`、`iPhone` 或自定义名称，使用 `ImageIO` 将 `Make` / `Model` / `FocalLengthIn35mmFilm` / `FNumber` / `ExposureTime` / `ISO` 直接写入保存的 JPEG。
- **声学与仪式感**：冷启动徕卡红标光影动画（长按快门可重播），内置 M 旁轴轻音 & SL 机械快门 WAV 音效。
- **6 款 WidgetKit 桌面小部件**：胶片条（深/浅）、快捷栏（深/浅）、快门拨盘（深/浅）。

### 哈苏系统（融合版专属）
- 顶部胶囊一键切换 `LEICA` ↔ `HASSEL`，主题色随系统自动切换（徕卡红 `#E20613` ↔ 哈苏橙 `#FF6A00`）。
- 完整保留 `HassleKamIOS`：`XPAN 65:24` / `X2D II (4:3 & 16:9)` 双机身、苔绿/曜石黑机身主题、`LUNA.4I AI HDR`、`LUNA.FR` 构图助手、光学光圈星芒、9 大拍摄模式（普通/HQ/RAW/UP/快速/夜景/实况/双曝/全景）、19 款胶片色彩 + 自定义 3D LUT、哈苏 & Noel 圣诞相框、X2D II 开机光影与机械快门声效。

---

## 构建说明

本项目使用 **XcodeGen** 管理双目标工程，可通过 GitHub Actions（`macos-15`）自动编译输出两份无签名 IPA：

```bash
python3 scripts/prepare_assets.py
xcodegen generate
xcodebuild -project LeicaHassleKamIOS.xcodeproj -scheme HassleLeicaKamIOS -configuration Release -sdk iphoneos CODE_SIGNING_ALLOWED=NO build
xcodebuild -project LeicaHassleKamIOS.xcodeproj -scheme LeicaKamIOS -configuration Release -sdk iphoneos CODE_SIGNING_ALLOWED=NO build
```

无签名 `.ipa` 可通过 AltStore、SideStore、TrollStore 或 Sideloadly 安装到 iPhone（iOS 16.0+）。

---

## 致谢与声明

- 徕卡移植功能与交互设计参考：[`ziyuan-404/leica-camera-port-fix`](https://github.com/ziyuan-404/leica-camera-port-fix)（基础模块声明作者：酷安 `kobbin`）
- 哈苏系统与原生 iOS 框架重构参考：`HassleKamIOS` / `Bai-2008/Hassle-Kam-CN`（原作风格：`Yume. System`）
- 本项目不包含任何原厂 APK、厂商私有库或受版权保护的资源。Leica、Hasselblad、XPAN、X2D、Xiaomi 等名称与商标归各自权利人所有。
