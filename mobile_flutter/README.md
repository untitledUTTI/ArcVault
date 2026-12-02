# ArcVault · 文溯 Mobile (Flutter Edition)

> **版本维护声明**：本 Flutter 版仅发布此一个归档版本，后续不再迭代新功能；后续版本更新与问题修复均仅在 **Tauri 版**继续维护。完整小白向操作指南请见 [《Flutter 移动端完全图文教程（单版本归档版）》](../docs/guides/flutter-mobile.md)。

面向 **Android（手机 + 平板）** 与 **iOS / iPadOS** 的纯 Dart / Flutter 移动端，核心功能与桌面端对齐，并针对触控场景提供沉浸式状态栏、多造型触控滚动手柄、手势批注抽屉与手机/平板自适应分栏工作台。

## 核心亮点

- **沉浸式状态栏（Edge-to-Edge，非隐藏）**：状态栏始终可见，主题底色延伸至状态栏与底部导航手势条后方，图标与文字明暗随当前主题实时自适应。
- **移动端四套主题引擎**：
  1. 浅色极简 (`light`)
  2. 深邃夜色 (`dark`)
  3. 护眼纸感 (`paper`)
  4. Material 3 Expressive (`m3-expressive`，10 种莫奈风格 + 相册壁纸像素取色)
- **AI 智能词/句/段落修改与学术套件**：
  - 默认开启，支持普通编辑模式与审阅模式；划词弹出胶囊支持动态扩缩选循环与单行微调指令，串联内置 Markdown Skills、学术句库拼句、批注修订硬约束与连贯性校验，采用朴素高效的嵌入式左右滑动对比卡片。
  - 集成可吸边拖拽学术句库悬浮胶囊、自由光标、快捷学术格式条、黑板网格贴纸审阅、Word 模板向导与导出自检清单。
- **协议与桌面端 100% 兼容**：PBKDF2-HMAC-SHA256 (`120000` 次) + AES-256-GCM 信封、CAS 去重快照、Word `.docx` 无损封面剥离与回写、HLC + E2EE 局域网扫码 / WebDAV / S3 同步。
- **开源排版字体**：通过 `google_fonts` 集成 Noto Sans SC、Noto Serif SC、LXGW WenKai TC 与 ZCOOL XiaoWei，完整第三方开源致谢列表可在「设置 → 关于文溯」查看。

## 运行与构建

```bash
cd mobile_flutter
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter run          # Android / iOS 真机或模拟器
flutter build apk --release
```
