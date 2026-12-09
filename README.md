# 元知（Origo X · 鸿蒙原生开源版）

> 纯客户端开源的 HarmonyOS 原生电子书阅读器（基于 ArkTS / ArkUI 重写，GNU AGPLv3）。

[![License: AGPL v3](https://img.shields.io/badge/License-AGPLv3-blue.svg)](LICENSE)

## 开源说明

**元知鸿蒙版本已全部开源**。本仓库（[`miloquinn/origo-x-harmonyos`](https://github.com/miloquinn/origo-x-harmonyos)）为 **纯客户端开源版**，专注于纯粹的本地阅读、开放书源与个人网盘备份体验：

- **完整开源的客户端能力**：本地 TXT / EPUB / PDF 原生阅读、排版与分页引擎、书签与划线笔记中心、本地阅读统计与目标、书架分组与目录扫描、ORSP 1.x & Legado 3.0 书源引擎、自定义主题与开源字体、正文替换净化、本地 ZIP 备份与 Markdown/JSON 导出、个人 WebDAV 备份。
- **纯客户端边界**：本仓库不包含任何私有后端服务、官方账号体系、商业会员系统、官方云同步服务端接口，也不包含任何签名证书、私钥、AppGallery `client_id` 或运维配置。

---

## 核心特性

### 1. 本地阅读与原生排版
- **多格式支持**：本地导入 TXT、EPUB（流式 EPUB 2 / EPUB 3，含栅格插图与嵌套目录）与 PDF（基于系统 `@kit.PDFKit` 原生渲染与笔记标注）。
- **编码与去重**：自动识别 UTF-8、带 BOM 的 UTF-16 与 GB18030，按原文件 SHA-256 去重；单文件上限 20 MiB。
- **翻页与排版**：支持上下滚动、水平滑动与覆盖翻页；支持字号、字重、行距、段距、字间距及独立边距调节，内置系统离线朗读（CoreSpeechKit）。
- **自适应交互**：支持手机与平板大屏响应式多列书库、API 26 沉浸光感悬浮页签（旧版本自动回退标准原生页签）、深浅色模式与自定义 4 色阅读主题。

### 2. 开放书源（ORSP 1.x + Legado 3.0）
- **ORSP 1.x**：遵循 [Origo Source Protocol](https://github.com/miloquinn/origo-source-protocol/blob/main/SPECIFICATION.md) 的纯文本开放书源发现、搜索、详情、目录与在线阅读。
- **Legado 3.0 兼容引擎**：通过独立隔离的 ArkWeb 沙箱运行 Legado JSON 规则与脚本，复用原生搜索、全局并发检索、发现分类、详情、目录、正文阅读、换源、书源登录表单与整本离线保存；书源会话凭据与 Cookie 使用 AES-256-GCM 加密保存在本机（密钥由系统 Asset Store 托管）。
- **零预装原则**：应用不预装、不推荐、不托管任何第三方书源。

### 3. 笔记、统计与数据备份
- **划线与笔记中心**：统一管理 TXT / EPUB / PDF 与在线章节的划线批注，支持按书筛选与导出。
- **本地阅读统计**：记录真实前台阅读时长、连续天数、每日目标与 24 小时阅读习惯分布。
- **自由备份与导出**：
  - 本地书库完整 ZIP 导出与合并恢复（含原文件、自选封面、书签、笔记与统计，保留已有进度）。
  - 阅读数据与笔记导出为 Markdown / JSON。
  - **个人 WebDAV 备份**：支持连接自建 NAS 或兼容 WebDAV 的个人网盘，凭据经系统 Asset Store 加密存储。

---

## 工程架构

详情见 [ARCHITECTURE.md](ARCHITECTURE.md) 与 [CORE_FEATURES.md](CORE_FEATURES.md)。源码位于 `entry/src/main/ets/`，严格遵循单向分层依赖：

```text
entry/src/main/ets/
├── entryability/   # UIAbility 生命周期、窗口沉浸式避让
├── app/            # 应用环境 (AppEnv)、元信息 (AppInfo) 与启动编排 (AppStartup)
├── core/           # 基础设施层（禁止反向依赖 features）
│   ├── backup/     # 本地书库 ZIP 备份与阅读数据导出
│   ├── content/    # 正文替换净化规则
│   ├── files/      # 有界文件读写与编码识别
│   ├── fonts/      # 开源字体目录与本地 TTF/OTF 导入校验
│   ├── help/       # 首次欢迎信持久化
│   ├── legal/      # 离线协议与同意状态门禁
│   ├── library/    # 书库管理、TXT/EPUB 解析、分组与下载队列
│   ├── reading/    # 阅读统计账本、每日目标与划线笔记
│   ├── router/     # 全局 NavPathStack 路由表
│   ├── sources/    # ORSP / Legado 运行时、RDB 存储、加密会话与健康度
│   ├── sync/       # 个人 WebDAV 备份客户端与安全缓存清理
│   ├── theme/      # 设计令牌、玻璃材质、外观与阅读主题
│   └── widgets/    # 跨模块纯 UI 组件
└── features/       # 业务模块（按领域隔离，禁止横向互引）
    ├── discover/   # 书源发现、全局搜索、书源管理与在线详情
    ├── help/       # 新手教程、致读者的一封信、关于与支持
    ├── home/       # 首页阅读仪表盘
    ├── legal/      # 协议门禁与离线文档阅读
    ├── mine/       # 我的、WebDAV 快捷入口与设置索引
    ├── notes/      # 划线笔记中心
    ├── reader/     # TXT / EPUB / 在线 / PDF 阅读器与系统朗读
    ├── settings/   # 外观、字体、主题编辑、书库布局、WebDAV、备份与缓存管理
    ├── shelf/      # 书架、分组整理与书籍详情
    └── stats/      # 阅读统计与 24h 热力图
```

---

## 构建与运行

### 环境要求
- **DevEco Studio**（随附 HarmonyOS SDK **API 26 / targetSdkVersion 26.0.0**，最低兼容 **HarmonyOS 6.0.1 / API 21**）
- **Node.js 22+**（推荐 Node 24，用于运行本地模型单测、架构检查与混淆契约校验）

### 1. 打开与构建（命令行）

macOS / Linux：

```bash
source env.sh
ohpm install
hvigorw assembleHap --no-daemon
```

Windows（PowerShell）：

```powershell
. .\env.ps1 -DevEcoHome 'E:\Program Files\Huawei\DevEco Studio'
ohpm.bat install
hvigorw.bat assembleHap --no-daemon
```

编译产物位于 `entry/build/default/outputs/default/`。

### 2. 本地调试签名

本仓库**不包含任何签名证书或私钥**。如需安装到模拟器或真机运行：

- 方式 A：在 DevEco Studio 中打开工程，使用你自己的华为开发者账号配置 Automatic / Debug Signing（注意不要将签名密码提交到受 Git 跟踪的 `build-profile.json5`）。
- 方式 B：将 Hvigor `signingConfigs` JSON 数组保存在仓库外部文件（默认读取 `~/.ohos/config/origo-x-debug-signing.json`，或通过环境变量 `ORIGO_HARMONY_SIGNING_FILE` 指定路径），[hvigorfile.ts](hvigorfile.ts) 会在构建时自动注入。

安装并启动示例：

```bash
hdc install entry/build/default/outputs/default/entry-default-signed.hap
hdc shell aa start -a EntryAbility -b com.origox.harmonyos
```

---

## 质量校验与测试

提交或修改代码前请确保以下全部检查通过：

```bash
# 1. 开源安全与敏感信息扫描（必须 0 违规）
node scripts/check-oss-hygiene.cjs

# 2. 架构分层、函数与文件预算护栏
node scripts/check-architecture.cjs

# 3. 发布混淆与序列化字段契约校验
node scripts/release-contracts.cjs

# 4. Node 本地单元与契约回归测试
node --test tests/*.test.cjs
```

更多 Legado 兼容性与真机 `ohosTest` 说明见 [docs/LEGADO_COMPATIBILITY.md](docs/LEGADO_COMPATIBILITY.md)。

---

## 开源许可与致谢

- 本项目源代码基于 [**GNU Affero General Public License v3.0 (AGPL-3.0-only)**](LICENSE) 开源。
- 欢迎通过 [GitHub Issues](https://github.com/miloquinn/origo-x-harmonyos/issues) 与 [Pull Requests](CONTRIBUTING.md) 参与改进；外部 PR 需签署贡献者许可协议（[CLA.md](CLA.md)），以同时授权用于开源版与官方应用商店发行版。
- 致谢 [OpenHarmony](https://www.openharmony.cn/)、[Origo Source Protocol (ORSP)](https://github.com/miloquinn/origo-source-protocol)、[Legado](https://github.com/gedoor/legado) 开放生态，以及 Noto Serif SC、思源黑体、Instrument Sans、Newsreader 与 JetBrains Mono 等 SIL OFL 1.1 开源字体项目。
