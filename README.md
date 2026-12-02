# ArcVault · 文溯

**ArcVault · 文溯** 是一款 **Local-First（本地优先）、端到端加密（E2EE）** 的跨平台个人数字档案库与学术论文演进工作台，覆盖 **Windows / macOS / Web** 与 **Android（手机 + 平板）/ iOS / iPadOS**：

- **桌面端 / 移动端 & Web（主力持续维护）**（根目录 `src/` + `src-tauri/`）：基于 **Tauri v2 + React 19 + TypeScript + Rust** 构建。
- **Flutter 移动端归档版**（[`mobile_flutter/`](mobile_flutter/README.md)）：基于 **Flutter + 纯 Dart 引擎** 独立构建，数据格式与加密协议和桌面端 100% 互通。**注：Flutter 版只发布一个版本，后续仅维护 Tauri 版。**

## 核心特性

- **四大独立空间 & 内置永久回收站**：划分为「论文工作区、办公文档、写作笔记、档案保险箱」四大空间；内置回收站项目永久保留不自动清理，支持全文检索、只读预览与一键还原至原空间（完整保留版本历史、分支与批注）。
- **Word (`.docx`) 无损封面剥离、排版向导与平行批注**：
  - 导入 `.docx` 时自动识别并封存原封面 XML，支持可视化微调正文起点；正文可在 Markdown / LaTeX 双模间转换编辑，保护 OMML 公式与 Zotero / EndNote 引文域。
  - 内置 **Word 模板向导**、分节页码与目录排版配置、表格样式预设、长引用格式管理与导出自检清单，导出时原封不动拼回原封面并支持修订红线对比导出。
  - 批注与修订卡片在桌面端 / 平板横屏通过 **Arc-Link** 曲线与正文双向对齐，手机端自动适配为可滑动手势半屏抽屉，并支持分栏审阅与黑板网格贴纸（Stickers）标注。
- **AI 智能词 / 句 / 段落修改（普通与审阅模式全支持）**：
  - 划词自动弹出操作胶囊，支持基于文档标题层级的动态扩缩选循环（`词 → 句子 → 段落 → 四/三/二/一级标题 → 缩选到词`），确认前可附带可选单行微调指令。
  - 生成链路强制串联所有已启用 Skills、内置学术句库检索与拼句器（若不适配当前语境则提示用户后自由发挥）、选区内未解决批注与修订硬约束，以及确定性 + 上下文连贯性自动校验重修。
  - 采用**朴素高效嵌入式对比卡片**：`1px` 主题边框 + 强调色左竖线、最大高度锁定并自动下推后续段落、生成完毕即展示修改结果、支持左右手势/触控板滑动及分段切换原文与 AI 修改；点击「确认替换」自动标记命中批注为已解决、修订为已接受并完整保留撤销栈。
- **版本穹顶、废稿墓地与 A/B 平行分支**：基于内容寻址（CAS）的哈希去重快照，配合穹顶弧形时间轴、逐行 Diff、废稿墓地（Deleted Darlings，自动捕获删改片段）与跨版本全文考古检索。
- **学术科研套件、Built-in Skills & 三档 AI 隐私锁**：
  - 支持「云端或本地 / 仅本地（Ollama · LM Studio · llama.cpp · vLLM）/ 完全禁用 AI」三级策略；
  - 内置 7 个学术写作与格式守护 Skills（含 `academic-humanizer`、`anti-defensive-writing` 中英双版、`blader/humanizer`、`Humanizer-zh`、`not-but-killer` 中英双版、`Rebuttal Pro`、`LaTeX 引文守护`，支持按需懒加载与导入自定义 `SKILL.md`）；
  - 集成学术句库悬浮胶囊（桌面端 `Alt+P` / 移动端可吸边拖拽）、一致性体检官、Rebuttal 返修生成器、修改动机留痕、写作热力图、进化延时回放、纸质稿相机扫描与系统分享入库。
- **保险箱加密与多端 E2EE 同步**：保险箱支持 PBKDF2-HMAC-SHA256（`120000` 次）+ AES-256-GCM 主密码、本机生物识别（指纹 / 面容）解锁及 SHA-256 只读封存校验；支持局域网扫码直连、WebDAV 与 S3 增量加密同步及 HLC 三方冲突合并；支持自定义 CAS 缓存目录与自动备份目录。
- **双轨主题引擎、自由光标与触控交互**：
  - **桌面端 6 套主题**：浅色极简、深邃夜色、护眼纸感、Material 3 Expressive（10 种莫奈风格 + 壁纸取色）、天象光影（WebGL2 GLSL Shader）、实时天气。
  - **移动端 4 套主题**：浅色极简、深邃夜色、护眼纸感、Material 3 Expressive（10 种莫奈风格 + 壁纸取色），配备 Edge-to-Edge 沉浸状态栏、多造型右侧 `TouchScrollScrubber` 触控滚动手柄、自由光标（Free Cursor）与移动端快捷学术格式条。
  - **跨端开源排版字体**：支持 `Noto Sans SC`、`Noto Serif SC`、`LXGW WenKai TC`（霞鹜文楷）与 `ZCOOL XiaoWei`（站酷小薇体）。
- **实景聚光灯互动教程**：桌面端与移动端流程对齐，直接在真实界面上以半透明遮罩高亮目标控件引导操作，支持 Action-Gate 动作门禁自动推进、自选板块重播与首次启动引导配置。

## 仓库结构

```text
ArcVault/
├── src/                  # 桌面端 & Web 前端（React 19 + TypeScript + CodeMirror 6 + KaTeX + WebGL2）
├── src-tauri/            # Tauri v2 Rust 原生宿主（CAS / SQLite / Notify / Sync / 移动端备用宿主）
├── mobile_flutter/       # 移动端独立 Flutter 工程（Android 手机/平板 + iOS / iPadOS）
├── public/               # 静态资源（黑板审阅手帐贴纸等）
└── docs/                 # 架构设计文档与六端编译部署指南
```

## 技术栈

- **桌面端前端 (`src/`)**：React 19, TypeScript, Vite 6, CodeMirror 6 (`@codemirror/*`, `@lezer/highlight`), KaTeX, JSZip, `@xmldom/xmldom`, `diff` (jsdiff), `@material/material-color-utilities`, Lucide React, Google Fonts CJK, Vitest
- **桌面端原生宿主 (`src-tauri/`)**：Tauri v2 (`tauri`, `tauri-plugin-dialog`, `tauri-plugin-fs`, `tauri-plugin-haptics`), Rust (`tokio`, `serde`, `serde_json`, `rusqlite`, `blake3`, `reqwest`, `notify`, `chrono`, `uuid`)
- **移动端原生工程 (`mobile_flutter/`)**：Flutter (`>= 3.29.0`), Dart (`>= 3.5.0`), `material_color_utilities`, `lucide_icons_flutter`, `google_fonts`, `flutter_markdown`, `flutter_math_fork`, `archive`, `xml`, `diff_match_patch`, `cryptography`, `crypto`, `http`, `qr_flutter`, `mobile_scanner`, `image`, `local_auth`, `file_picker`, `image_picker`, `share_plus`, `path_provider`, `shared_preferences`, `permission_handler`, `intl`, `uuid`

## 快速开始

### 桌面端 & Web（`Node.js >= 20`）

```bash
# 安装依赖
npm install

# 启动 Web 开发预览（可在「设置 → 多端与触控」模拟手机/平板视口）
npm run dev

# 运行前端单元测试
npm test

# TypeScript 类型检查与前端生产构建
npm run build

# 启动 Tauri 桌面端开发环境（需 Rust 工具链）
npm run tauri dev

# 构建 Tauri 原生安装包
npm run tauri build
```

### 移动端 Flutter（`Flutter >= 3.29.0`）

```bash
cd mobile_flutter

# 获取依赖
flutter pub get

# 静态分析与单元测试
flutter analyze --no-pub
flutter test --no-pub

# 连接真机或模拟器运行
flutter run

# 构建 Android Release APK
flutter build apk --release
```

## 文档

- [**各端图文版使用教程总导航（零基础小白无痛入门）**](docs/guides/README.md) — **注：Flutter 版只发布一个版本，后续只维护 Tauri 版**
  - [Tauri 桌面端（Windows / macOS）完全图文教程](docs/guides/tauri-desktop.md)
  - [Tauri 移动端 & Web（手机 / 平板 / 浏览器）完全图文教程](docs/guides/tauri-mobile-web.md)
  - [Flutter 移动端（Android / iOS · 单版本归档版）图文教程](docs/guides/flutter-mobile.md)
- [产品设计与跨端架构方案](docs/ARCHITECTURE.md)
- [六端编译与部署指南](docs/CROSS_PLATFORM_BUILD.md)
- [移动端 Flutter 工程说明](mobile_flutter/README.md)

## 开源许可与致谢

本项目基于 [MIT License](LICENSE) 开源。完整的第三方开源依赖、开源排版字体与内置开源 Skills 致谢及许可清单可在 Tauri 桌面端与 Flutter 移动端「设置 → 关于文溯」中直接查看。
