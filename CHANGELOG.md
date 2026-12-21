# Changelog

## v1.0.0 (2026-12-21)

- 首个双版本原生 iOS 正式版（SwiftUI + Metal + CoreImage + Vision + WidgetKit，iOS 16.0+）。
- 将 `ziyuan-404/leica-camera-port-fix` 的核心功能与操作逻辑重新开发为原生 iOS 徕卡相机模块：
  - 徕卡经典/生动双画质、12.5M/50M 分辨率、原生 Smart FOV 与人像 46/75mm 焦段切换
  - ESP 背屏紧凑取景模式、互斥下拉菜单、返回上级菜单的画幅选择流程、补光灯常亮光环
  - 魔棒效果面板（滤镜 + 美颜双标签）、4 款大头贴模板
  - 徕卡一瞬 M9 模式与成片一键增强、基于 Vision 的人像虚化编辑（f/1.4–f/16）
  - 机型显示回显与 ImageIO 真实 EXIF（Make/Model/焦段/光圈/快门/ISO）写入
  - 6 款徕卡水印画框、6 款徕卡原生图标、M 旁轴/SL 机械快门与开机光影动画
- 发布 **融合版** (`HassleLeicaKamIOS-Fusion-v1.0.0.ipa`)：完整合并 `HassleKamIOS` 与徕卡系统，支持顶部一键切换 `LEICA` / `HASSEL`，共 13 款图标与 6 款双品牌桌面小部件。
- 发布 **单独徕卡版** (`LeicaKamIOS-Standalone-v1.0.0.ipa`)：纯净徕卡体验，共 6 款徕卡图标与 6 款徕卡桌面小部件。
