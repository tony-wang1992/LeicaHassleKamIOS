# 参与贡献 (Contributing)

感谢关注 **LeicaHassleKamIOS**！欢迎通过 Issue 或 Pull Request 一起完善融合版（`Hassle×Leica`）与单独徕卡版（`Leica Kam`）。

## 开发环境

- **macOS（本地调试）**：macOS 14+、Xcode 15+、`xcodegen`（`brew install xcodegen`）、iPhone 真机（iOS 16.0+）
- **Windows / Linux（云端构建）**：Fork 本仓库后修改源码并推送到 `main`，GitHub Actions（`macos-15`）会自动编译输出双版本无签名 `.ipa`

## 本地构建

```bash
git clone https://github.com/tony-wang1992/LeicaHassleKamIOS.git
cd LeicaHassleKamIOS
xcodegen generate
open LeicaHassleKamIOS.xcodeproj
```

分别选择 `HassleLeicaKamIOS`（融合版）或 `LeicaKamIOS`（单独徕卡版）Scheme 运行。

## 代码与资源规范

1. **最低兼容 iOS 16.0 / Swift 5.9**：使用 iOS 17+ 新 API 时必须加上 `#available(iOS 17.0, *)` 保护。
2. **双版本编译宏一致**：所有融合版专属功能需通过 `AppEdition.current.supportsHasselblad` 或 `#if EDITION_LEICA_ONLY` 严格隔离。
3. **App Icon 规范**：所有 `.appiconset` PNG 必须为 `1024×1024` **纯 RGB 无透明通道** 图片，并与 `project.yml` 的 `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` 一一对应。
4. **零第三方依赖**：保持仅使用 SwiftUI、AVFoundation、Core Image、Metal、Vision、ImageIO、CoreMotion、WidgetKit 等系统原生框架。

## 提交约定

- 推荐使用 Conventional Commits 前缀：`feat:`、`fix:`、`docs:`、`ci:`、`chore:`。
- 修改 Swift / 资源 / `project.yml` 后请确认 GitHub Actions 双目标构建全部通过。
