# 鸿蒙原生阅读 3.0 书源兼容与核心阅读补齐计划

状态：P0、P1 已完成（定义模型、RDB v2、10,000 条流式导入与原生书源管理页已落地；真实语料导入回归通过，真机 RDB/界面行为待验收）
P2 已启动（2026-10-24：建立离线契约基线与原因归因，补齐 5 个高频 Java API；RuleSandbox v2 主体未开始）
日期：2026-10-21（2026-10-24 补充 P2 启动基线与证据入口）
范围：`origo-x-harmonyos`（实现目标）、`origo-x`（Flutter 语义参照）、`Reader`（Legado 规则权威参照）

开工前先看量化基线：[兼容矩阵](legado3-compatibility-matrix.md)。它由两个只读脚本产出，
不使用主观评估：`scripts/compatibility-scan.cjs`（全量分布）与 `scripts/build-compatibility-matrix.cjs`（分层抽样）。
2026-10-24 基线为 4,513 个唯一源、98.01% 通过离线契约，剩余失败已全部按原因归因。
P2 的范围应由该分布约束，而不是按 7,768 个源的想象去建。

## 1. 结论先行

这个计划不是把 Flutter 版或 Android 版搬进鸿蒙，也不是再写一个“能导入多少书源”的演示。

目标是把开元阅读鸿蒙版升级为：

1. **原生 ArkUI 负责书架、发现、详情、阅读器、登录和书源管理**；
2. **ArkTS 原生层负责网络、Cookie、会话、缓存、数据库、文件、TTS、图片、取消和并发**；
3. **ArkWeb 只作为不可信 JavaScript / DOM 的执行沙箱**，不承载业务页面，不直接联网，不持有账号；
4. **文本书源先达到阅读 3.0 的搜索、发现、详情、目录、正文、登录、刷新和换源可用**；
5. **图片、音频、视频、文件、段评、`mainJs`、`contentBatch` 按真实样本逐项开启**，不以“结构上支持”冒充“已经可用”；
6. **底层只有一套书源主链**：ORSP 与 Legado 共享引擎契约、请求、缓存、会话、错误和阅读器接缝；新代码有明确职责与规模预算，迁移完成即删除旧路径。

验收单位不是“导入成功”，而是每一层的可复现证据：

```
原文件指纹 → 离线规则契约 → 真实网络链路 → 缓存/重启恢复 → 手机原生交互
```

## 2. 三个项目的定位与可复用结论

### 2.1 Reader / Legado

`Reader/legado` 和 `Reader/legado-with-MD3` 是规则语义的权威来源。当前计划以以下契约为准：

- `BookSource.kt`：`bookSourceType`、`header`、`jsLib`、`loginUrl`、`loginUi`、`loginCheckJs`、`coverDecodeJs`、`searchUrl`、`exploreUrl`、`exploreScreen`、`ruleSearch / Explore / BookInfo / Toc / Content / Review`、`mainJs`、`eventListener`、`customButton`。
- `AnalyzeRule.kt`：规则串接、`@put` / `@get`、`{{}}`、`$1..$99`、`##` 替换、JS / XPath / JSON / CSS / 正则模式、`@all` / `@ownText` / `@textNodes`、DOM 列表和 Java 兼容对象。
- `AnalyzeUrl.kt`：URL 后置选项、方法、Header、Body、charset、retry、timeout、`webView` / `webJs` / `bodyJs` / `js`、分页模板和相对地址。
- `ReviewRule.kt`：统计、段落索引、详情分页和回复列表是独立协议，不能把普通正文动作冒充为段评。

Reader 的两个分支能力并不相同。计划必须固定参照提交，不把任一分支当作全部 3.0 源的完整规格。

### 2.2 Flutter 版 Origo X

Flutter 版已经有一套成熟实现，适合作为“已踩过坑的语义参照”，但不直接复制其架构：

- `lib/book_sources/README.md`：`BookSourceClient` 门面、运行时所有权、请求/会话/缓存/浏览器边界。
- `docs/source-contract-compatibility.md`：已明确 01—07 的兼容顺序，并记录了共享 DOM、浏览器桥、`ruleReview`、`mainJs`、`contentBatch` 的样本门槛。
- Flutter 已覆盖：导入去重、搜索/发现/详情/目录/正文、脚本与 Java 兼容子集、登录态、后台浏览器（Android）、书源调试、响应缓存、文件源、图片/音频/视频播放和 `ruleReview` 动作。
- 仍需保持边界：不具备完整 JVM/Jsoup，不默认支持所有网页桥 API，真实站点可用性必须单独验收。

可复用的是**契约和测试思路**，不是 Flutter widget、QuickJS 运行时或 Dart 业务层。

### 2.3 当前鸿蒙版

已存在且应保留的能力：

- 原生 ArkUI 书架、EPUB/TXT 阅读、三种翻页、字体/主题、书签、正文搜索、统计、系统 TTS、备份、账号和同意流程。
- 一个沙箱 Legado 解释器：`entry/src/main/resources/rawfile/legado-runtime.js`，约 802 行，支持 `search / explore / exploreKinds / detail / catalog / content / login`。
- 原生传输：`LegadoTransport.ets`，提供 HTTP、Cookie、AES/DES、digest。
- 每书源加密会话：`LegadoSessionStore.ets` + Asset Store。
- 发现页已支持分类分组、分类 URL、`ruleExplore` 回退、列表前缀和 toast 提示。
- 在线详情页使用悬浮「加入书架 / 阅读」操作栏和结构化简介，支持目录、“整本保存为本地 TXT”和独立全屏在线阅读页。

## 3. 当前真实缺口（按影响排序）

> 下表保留立项时的评估快照；已完成项以第 5 节实施记录和当前代码为准。

| 层 | 当前状态 | 缺口 |
| --- | --- | --- |
| 架构 | 书源域有 `SourceApi`/`LegadoRuntime`/`SourceStore`，但无统一引擎契约 | 规则、请求、缓存、会话和阅读器接缝没有唯一所有权；缺依赖与规模护栏，后续能力容易堆进大文件 |
| 定义模型 | 只解析少量字段 | 缺 `bookSourceType`、`bookSourceGroup`、`header`、`loginCheckJs`、`coverDecodeJs`、`variableComment`、`exploreScreen`、`ruleReview`、`mainJs`、`contentBatch`、`concurrentRate` 等 |
| 存储 | 书源和映射写入 Preferences | 上限 64 个、8 MiB 文件、2 MiB 单源；不适合 7,000+ 源、目录/正文缓存和迁移 |
| 规则语法 | 简化解析器 | 缺 `@put/@get`、`&&`、`||`、`%%`、索引/排除/区间、`@all/@ownText/@textNodes`、完整 JSONPath、混合 JS/CSS/XPath 流水线、`$1..$99` 等 |
| 选择器/DOM | 基础 CSS/XPath | 缺 Jsoup 兼容方法、Java 节点对象、节点身份、跨规则 DOM 快照、DOM 修改语义 |
| JS 桥 | 少量 `java.*` | 缺登录 UI、浏览器、`showBrowser`、`startBrowserAwait`、`open`、`refreshExplore`、事件回调、网络/文件/图片等样本所需 API |
| 请求 | 基础 GET/POST/headers/charset | 缺 `retry`、`webView/webJs/bodyJs`、`followRedirects`、`type`、上传、复杂表单编码、每源并发限制 |
| 登录 | 原生表单首个按钮 | 无 `loginCheckJs`、无验证码/可见浏览器、无登录状态刷新与正文重试 |
| 阅读 | 整本下载后入库；未入架可全屏按章在线阅读并续读 | 没有“在线书架条目 + 按章缓存 + 离线续读 + 自动更新 + 换源” |
| 媒体 | 纯文本 | 无图片/漫画、音频、视频、文件型书源和封面解密 |
| 段评 | 无 | 无 `ruleReview` 统计/详情/回复 |
| 高级协议 | 无 | 无 `mainJs`、`contentBatch` |
| 并发 | 单隐藏 Web，串行队列 | 多源搜索被串行化；单次 120 秒，512 次桥调用，32 MiB 累计上限 |
| 测试 | 180 项 Node 测试，179 过 1 失败 | release 契约缺 `group/groupId` keep rule；缺少鸿蒙专用 3.0 合规矩阵和真实语料回归 |
| 文档 | 存在旧描述 | `README.md`、`ARCHITECTURE.md`、`CORE_FEATURES.md` 与当前紧凑顶栏/发现页实现有漂移 |

开工前必须先修复 release 契约失败：

```sh
node scripts/release-contracts.cjs --write
node --test tests/*.test.cjs
node scripts/release-contracts.cjs --verify-cache
```

这不是兼容性开发，而是防止后续新增字段再次破坏发布序列化。

## 4. 目标、边界与兼容分层

### 4.1 目标

- 文本类 Legado 3.0 源：导入、管理、搜索、发现、详情、目录、正文、登录、缓存、更新、换源和原生阅读。
- 兼容常用脚本、模板、变量、请求选项、Cookie 和登录校验。
- 保持本地 TXT/EPUB 阅读、书签、搜索、TTS、统计和备份不回归。
- 大规模书源（至少 10,000 条定义）可导入、筛选和按需启用，不把全部源塞进 Preferences。
- 所有新增缓存都可失效、可重建，不污染用户书籍、进度、书签和账号身份。

### 4.2 非目标

- 不引入 Flutter 运行时、Android JVM、Rhino、QuickJS 或第二套 Web UI。
- 不承诺 100% Java 类库/Jsoup/网页桥兼容；没有样本的 API 返回明确不支持。
- 不内置、推荐或分发任何第三方书源。
- 不绕过 DRM、付费、验证码、登录或站点访问控制。
- 不把 `bookSourceType: 1/2/4` 的源伪装成文本源。
- 不在第一阶段重写本地阅读内核、账号系统或备份格式。

### 4.3 兼容层级与验收含义

| 层级 | 能力 | 判定标准 |
| --- | --- | --- |
| C0 | 定义导入与展示 | 字段原样保留、去重、分组、启用、删除；不要求联网 |
| C1 | 声明式文本链 | 搜索/发现/详情/目录/正文，含 CSS/XPath/JSONPath/正则/模板 |
| C2 | 脚本化文本链 | JS/jsLib、请求选项、变量、Cookie、登录脚本、登录校验 |
| C3 | 交互文本链 | 可见浏览器登录/验证码、事件回调、刷新、换源、真实手机阅读 |
| C4 | 媒体与文件 | 漫画图片、音频、视频、文件型源 |
| C5 | 高级协议 | `ruleReview`、`mainJs`、`contentBatch`、样本驱动的 Java/网页桥扩展 |

最终报告必须按层统计，例如“C1 通过 42/50、C2 通过 31/50、C3 通过 8/12”，不能只报一个“兼容率”。

### 4.4 架构质量红线（所有阶段硬约束）

兼容能力可以分阶段增加，架构质量不能后补。以下规则违反即不合并：

- **单一事实源**：书源定义只在 `SourceRepository`，进度/书签只在 `LibraryStore`，会话只在 `SourceSessionStore`。ViewModel 只持有派生展示状态，不复制业务真相。
- **单一主链**：ORSP 与 Legado 都实现同一个 `SourceEngine` 契约，共用请求、缓存、会话、错误、规范化和阅读器链路。禁止两套搜索/目录/正文实现，也禁止页面按源格式分支。
- **薄 UI**：页面只做“观察状态 + 发命令”。网络、规则执行、缓存、文件、数据库逻辑不得写进 ArkUI 页面。
- **依赖单向**：`feature → core/app`；`core` 不 import `feature`；feature 之间不直接 import。协议差异只存在于定义层和引擎适配器，不下沉到页面。
- **先复用再新增**：先找现有组件、工具和契约；同类逻辑第三次出现才抽公共抽象。禁止复制超过约 20 行的业务块，也禁止为一次性需求搭“未来框架”。
- **无样本不搭空架子**：`mainJs`、`contentBatch`、`ruleReview`、媒体类型在没有真实非空样本前，不建空接口、不铺占位 UI。
- **迁移即删除**：新路径通过验收后删除旧解释器、Preferences 主体和废弃字段；不长期双写双读，不保留“以后可能用”的死代码。
- **规模预算**：普通逻辑文件目标 150–300 行、上限 400 行；函数目标 ≤ 30 行、上限 50 行；嵌套 ≤ 3 层。超限必须拆分或说明职责为何不可分（纯表格/生成代码除外）。UI 用 `@Builder`/子组件拆分，单个 `build()` 不堆整页。
- **可读性优先于行数**：不为了压行数写密集表达式、多重三元或超长参数表。“几十行解决”指职责小、重复少，不是把 300 行硬压成 80 行。
- **错误与类型**：全链路一个错误模型和错误码；不吞异常、不把失败伪装成空列表；公共边界不用 `any`/`object` 糊过去。
- **可测试内核**：规则解析、缓存键、分页、身份和进度映射是纯函数或可注入 IO，不依赖隐藏单例才能测试。

## 5. 目标架构

### 5.1 分层

```
ArkUI feature 页面（只观察状态、发命令）
        │
BookSourceClient（页面唯一门面）
        │
SourceService（唯一工作流入口：代次、取消、去重、更新、换源）
        │
┌──────────────────┬──────────────────┬───────────────────┐
│ SourceRepository  │ SourceCache       │ SourceSessionStore │
│ RDB 定义/绑定/目录 │ 内存 + 文件 + RDB │ Asset Store 会话    │
└──────────────────┴──────────────────┴───────────────────┘
        │
SourceRuntime（引擎选择、池、预算、取消、重试）
        │
┌────────────────────────────┬───────────────────────────┐
│ SourceEngine 契约            │ SourceBrowserSession       │
│ ├ OrspEngine（原生直连）      │ 仅用户可见登录/验证码       │
│ └ LegadoRuleEngine → RuleSandbox（ArkWeb，断网）          │
└────────────────────────────┴───────────────────────────┘
        │
SourceGateway（NetworkKit：请求/Cookie/重定向/编码/限额）
        │
CryptoKit / CoreFileKit / ImageKit / CoreSpeechKit
```

只有上述职责，每个职责只有一个所有者；不为对称性新增同义层。`SourceService` 负责所有书源工作流，不再设 `OnlineReadingRepository` 之类的并行入口。

页面不得读取源名称、域名或原始规则字段来选择执行方式。协议识别只发生在定义层和引擎适配器；搜索、目录、正文、缓存、错误和进度使用同一套模型与管线。

建议目录（名称可随实现微调，职责不变）：

```
entry/src/main/ets/core/sources/
  BookSourceClient.ets       页面唯一门面
  SourceService.ets          工作流、代次、取消、去重
  model/                     定义、绑定、章节、错误等共享模型
  repository/                RDB 定义/绑定/目录与迁移
  cache/                     内存 + 文件 + RDB 正文缓存
  session/                   Asset Store 会话
  runtime/                   SourceRuntime + SourceEngine 契约
  engines/                   OrspEngine、LegadoRuleEngine
  network/                   SourceGateway（NetworkKit 封装）
  browser/                   SourceBrowserSession（可见登录）
entry/src/main/resources/rawfile/engine/
  rule-parser.js  selectors.js  dom.js  java-bridge.js  runtime.js
```

一个动作从入口到结果只经过 `BookSourceClient → SourceService → SourceRuntime → SourceEngine`；缓存、网关和会话由构造注入，不在引擎内 new 单例。

### 5.2 RuleSandbox v2

保留 ArkWeb 作为规则执行环境，因为 3.0 源包含任意 JavaScript 和 DOM 操作，ArkTS 无法安全地重新实现 JS 引擎。但**现有 823 行解释器要整体升级，而不是继续打补丁**：

- 把 `rawfile/legado-runtime.js` 拆为 `engine/rule-parser.js`、`engine/selectors.js`、`engine/dom.js`、`engine/java-bridge.js`、`engine/runtime.js`，由本地 HTML 按固定顺序加载。每个文件单一职责，共享同一份规则 AST、规范化结果和错误模型；不复制解析/选择器逻辑。
- 规则解析在 JS 内完成；ArkTS 只传定义、动作、输入、会话状态和已完成宿主调用。引擎输出只经过一个规范化适配器，ORSP 与各动作不得各自拼装业务模型。
- 每次执行使用 fresh realm；会话状态由 ArkTS 加密保存，JS 不持有长期凭据。
- 宿主调用继续使用“完成记录重放”，确保同步 `java.ajax` 不会重复 POST。
- 所有宿主调用有类型、预算、超时和错误码；网络只走 `SourceTransport`。
- 规则引擎语义版本独立于 APP 版本。解析语义变化时只失效派生缓存，不动账号、书籍、进度。
- 引擎 v2 上线后删除旧解释器路径，不保留双规则引擎。

规则语义至少覆盖：

- 模式：默认 DOM/CSS、`@XPath:`、`@Json:`、`@js:`、`<js>`、正则、`@CSS:`、全流水线 `:`。
- 串接：`&&`、`||`、`%%`、`!`、索引/排除/区间、倒序、`@all`、`@ownText`、`@textNodes`。
- 变量：`@put:{...}`、`@get:key`、`{{expr}}`、`$1..$99`、源/书/章变量。
- 替换：`##regex##replacement##first`，以及规则级和正文级替换。
- 请求：`@js:`、`<js>`、`{key}`、`{page}`、`<1,2,3>`、相对 URL、URL 后置 JSON 选项。
- 选项：method、headers、body、charset、retry、timeout、followRedirects、type、`webView`、`webJs`、`bodyJs`、`js`。
- 数据：JSONPath、CSS、XPath、HTML 实体、XML、data URI、GBK/GB18030、响应 headers/status/cookies。
- 脚本：jsLib、Java 兼容子集、DOM 节点/集合、登录脚本、登录校验、事件回调。
- 分页：目录、正文有界翻页和循环检测；不得无限跟随 nextUrl。

HTML/DOM 生命周期：

- 单次执行尝试内保留节点身份，删除节点后父节点和后续选择器看到一致树。
- `Jsoup.parse` 每次建新树；隐式相同 HTML 共享树。
- 返回值、缓存和持久队列只写 HTML 快照，不写活动节点 ID。
- 取消、超时、重放、失败后释放节点和文档。

### 5.3 原生层与沙箱的职责

| 能力 | 原生 ArkTS | ArkWeb 沙箱 |
| --- | --- | --- |
| 请求、重定向、Cookie、TLS、限流 | 是 | 否 |
| 会话、密码、Token | Asset Store | 只经宿主按需读取 |
| 规则解析、DOM、JS、Java 兼容对象 | 否 | 是 |
| 缓存、数据库、文件、封面、媒体 | 是 | 否 |
| 阅读器排版、分页、翻页、TTS | 是 | 否 |
| 书源登录表单/可见浏览器 | 原生壳 | 网页内容 |
| 搜索结果/目录/正文模型 | 是 | 只返回结构化数据 |

### 5.4 原生能力映射

| 需求 | HarmonyOS 原生方案 |
| --- | --- |
| 页面与导航 | `Navigation` / `NavDestination`、`Tabs`、`List`、`Grid`、`Search`、`Menu`、`bindSheet` |
| 书源与缓存数据库 | `@kit.ArkData` 的 `relationalStore`（RDB），带版本化迁移 |
| 轻量 UI 偏好 | `Preferences`，只存主题、字号、开关 |
| HTTP | `@kit.NetworkKit`，统一超时、重定向、响应上限、Cookie 注入 |
| 加密/摘要 | `@kit.CryptoArchitectureKit` |
| 凭据/会话 | `@kit.AssetStoreKit`，按源密钥、`DEVICE_FIRST_UNLOCKED`、不参与同步/备份 |
| 文件下载/离线 | `@kit.CoreFileKit`，临时文件 + fsync + 原子替换，失败清理 |
| 封面/漫画图片 | `@kit.ImageKit`，尺寸/像素/格式校验 |
| 朗读 | `@kit.CoreSpeechKit`，跨章连续播放 |
| 浏览器登录 | 可见 `Web` 组件 + 原生返回/关闭/进度，Cookie 回传宿主 |
| 长任务 | 先做前台可控下载；评估 Background Tasks + 通知，不承诺未验证的后台行为 |
| 无障碍/响应式 | 原生语义、字体缩放、深浅色、安全区、横竖屏、大屏双栏/双页 |

### 5.5 数据模型与身份

新增 RDB 表（名称可调整，身份语义固定）：

- `book_sources`：`source_id`（SHA-256 of `bookSourceUrl`）、url、name、group、type、definition_json、enabled、explore_enabled、custom_order、definition_fingerprint、engine_version、capabilities、created/updated。
- `source_books`：书源与书籍绑定，`book_key`、title、author、cover、source_book_url、toc_url、latest_chapter、last_checked、metadata。
- `source_catalogs`：目录快照，按 `source_book_key` 和 `catalog_revision` 保存；章节行含原始 URL、标题、顺序、卷/VIP/付费标记。
- `source_chapters`：按章缓存元数据和正文引用；`chapter_key`、content_hash、fetched_at、semantics_version、source_fingerprint、state。
- `source_cache_meta`：TTL、stale-while-revalidate、清理 epoch。
- `source_variables`：书级/章级变量，按 book/chapter key 隔离，设有上限。
- `library_books`：扩展现有本地书模型，增加 `location`（local/online）、`source_id`、`source_book_key`。

`definition_json` 是原始定义的唯一保存载体（保留未知字段），其他表只存检索、绑定和缓存所需的派生字段，不镜像整份 JSON。RDB 只做向前迁移，不维护多套并行 schema。

身份规则：

- 书源身份 = 规范化 `bookSourceUrl` 的 SHA-256，展示名可改、身份不可改。
- 书籍身份 = `source_id + book_url`；换源后是另一个书籍绑定，不以标题合并。
- 章节身份 = 章节 URL 的稳定哈希；无 URL 时使用目录顺序 + 标题的稳定哈希。
- 阅读进度按书籍保存，换源时按章节标题/百分比映射，不复制旧缓存正文。
- 持久缓存键包含源定义指纹和规则引擎语义版本；只失效派生内容，不清用户进度和账号。

### 5.6 并发、取消与预算

- 规则沙箱使用有界 worker 池（建议 2 个，按设备内存可降为 1），而非全局单队列。
- 同一书源串行，不同书源可并行到池上限；搜索聚合使用“先完成先显示”。
- 每个动作有独立 generation、取消令牌和 60–120 秒上限；超时换 realm，迟到响应不得回写。
- 章节缓存请求按 `source_id + book_key + chapter_key` 去重；并发等价加载共享同一 Future。
- 目录/正文响应、宿主调用次数、单次结果、会话数量、DOM 节点、缓存条目都有硬上限。
- 阅读器切章后，上一章的预取和正文请求取消；已持久化的缓存保留。
- 长目录（4,000+ 章）不得在 UI 主线程一次性构造全部原生节点。

### 5.7 安全边界

- RuleSandbox：`connect-src 'none'`、无 storage/file/database、无图片加载；宿主是唯一网络出口。
- 请求只允许 HTTP/HTTPS，拒绝用户名/密码内嵌 URL；默认拒绝私网/回环，沿用“允许内网书源”开关后再放行。
- TLS 校验永不关闭；证书错误、DNS、连接失败分别呈现，不重试绕过。
- Cookie/密码/Token 按源隔离，加密保存；书源删除时清理该源会话。
- 日志只记录阶段、状态码、耗时、脱敏 URL；不记录正文、Cookie、密码、完整响应。
- 可见浏览器登录只由用户触发；不把已存密码自动注入任意网页。
- `deviceID`/`androidId` 只提供应用级稳定伪标识，不读取真实硬件编码；不得用其绕过设备封禁。
- 付费章节、购买、点赞、发评等写操作不随只读兼容验收自动触发；`payAction` 默认只提示。
- 不内置源、不运营内容代理、不把第三方源打包进仓库或发布包。

### 5.8 现有资产复用与删除清单

必须复用而不是重写：

- 阅读体验：现有本地阅读器、分页/滚动、书签、正文搜索、TTS、阅读计时与统计，通过 `ChapterContentProvider` 接入在线正文。
- 数据与服务：`LibraryStore`、`TextDocument`、`ImportResult`、备份/恢复和现有原生 Kit 封装。
- 书源基础：`LegadoTransport` 的请求/Cookie/加密能力、`LegadoSessionStore`、现有源规范化模型和测试夹具；在其上收口，不另起一套。
- UI：现有原生顶栏、主题令牌、列表/弹层/菜单和响应式布局约定；新增页面优先组合，不复制样式常量。

必须合并或删除：

- v2 验收后删除旧解释器路径，不保留双引擎。
- Preferences 迁移后删除书源双写路径，不保留双读分支。
- 任何绕过 `SourceService` 的搜索/目录/正文入口，合并回唯一主链。
- 本次改动触达的死代码、临时开关和未使用字段一并删除，不留在仓库“备用”。

复用不等于强行同构：ORSP 原生适配器与 Legado 沙箱引擎实现同一 `SourceEngine` 契约，但内部各用合适的解析方式；共享的是输入输出、错误、缓存和生命周期，不是把 HTML 规则塞进 JSON 引擎。

## 6. 核心阅读功能补齐

### 6.1 在线书籍成为正式书架条目

当前“加入书架 = 先下载整本 TXT”。改为：

- 从搜索结果或详情页加入书架时，立即创建 `location=online` 的书架条目，保存源绑定、详情、目录和当前进度。
- 打开时走统一 `ChapterContentProvider`：内存 → 磁盘正文缓存 → 网络。
- 只有用户明确选择“下载全部/下载所选”才生成本地 TXT/EPUB 快照。
- 本地书和在线书共用 ReaderPage、主题、字体、分页、书签、搜索、TTS 和统计。
- 离线打开时展示已缓存章节；未缓存章节给出“等待网络/切换源/下载”的原生状态，不伪造正文。

### 6.2 目录与正文缓存

- 目录：内存 + RDB 持久化，交互读取默认 30 分钟内复用；过期后 stale-while-revalidate。
- 正文：按章持久化，默认长期复用；用户下拉刷新或源定义/引擎语义变化时失效。
- 阅读器打开先显示缓存，再后台刷新；刷新失败不把已经可读的缓存替换成错误页。
- 预取：默认预取下一章，可在设置中关闭；预取失败不影响当前章。
- 所有缓存有 source/book/chapter 作用域和清理入口；清理缓存不动进度、书签和书架。
- 保存原子化：先写临时文件/事务，成功后再替换引用；中途取消不留下半章。

### 6.3 更新、换源和多源

- 书架条目显示“有更新”数量；检查目录后只增加/标记新章，不覆盖已读状态。
- 自动检查限频、可关闭，只在应用前台或用户手动触发时进行。
- “换源”按书名/作者向其他启用源搜索，保留当前进度，按章节标题与百分比映射。
- 换源候选展示源名、最新章节、更新时间、登录/失败状态；用户确认后写新的书籍绑定。
- 搜索结果按书籍聚合时保留来源标签，可展开同名书；不静默合并不同内容。

### 6.4 登录与正文恢复

- 正文返回登录/付费/封禁提示时，展示原生状态页，区分网络、TLS、登录、源脚本和规则错误。
- 源声明了 `loginUrl` / `loginUi` 时提供登录入口；登录成功后重试当前章节，不自动跳章。
- `loginCheckJs` 在搜索/详情/目录/正文后按源执行；失败只标记登录态，不把响应正文当成功。
- 验证码/网页登录使用可见浏览器；捕获 Cookie 后回到阅读，关闭/取消不改变当前章节。
- 登录状态在书源管理、详情和错误页一致展示，可手动退出并清除该源会话。

### 6.5 阅读体验补齐

在在线链路稳定后，再补与阅读直接相关的能力：

- 大屏双页/双栏阅读（复用现有分页结果，不另造分页器）。
- 阅读页顶/底信息栏：时间、电量、章节、章内页码，可关闭。
- 自动翻页/自动滚动，触摸暂停，加载时缓停。
- 保持屏幕常亮；系统允许时支持音量键翻页。
- TTS 跨章连续播放，章节切换时取消旧朗读请求。
- 阅读进度计算从逐章线性扫描改为二分定位，长书滚动不再每帧 O(n)。
- 目录使用真正的懒加载数据源和更新通知，支持 30,000 章而 not 一次性构建全部节点。

### 6.6 媒体与高级协议（后置）

- `bookSourceType: 1` 音频：曲目列表、原生播放器、后台播放边界、来源鉴权。
- `bookSourceType: 2` 图片/漫画：图片列表、纵向连续阅读、解码失败占位、`imageStyle`。
- `bookSourceType: 4` 视频：复用网页播放或系统播放器，保留来源请求头。
- `bookSourceType: 3` 文件：下载到私有文件后走现有导入器，不把 HTML 错误页当文件。
- `coverDecodeJs`、`imageDecode`：只在样本声明确实需要时接入，并给解码结果加大小/格式上限。
- `ruleReview`：先统计，再详情分页，再回复列表；写操作独立设计。
- `mainJs`、`contentBatch`：只有取得真实非空定义并通过离线契约后才开发。

## 7. 分阶段实施

### P0 · 基线、契约和度量（2–3 天）

工作：

- 运行并修复 release keep rule：`node scripts/release-contracts.cjs --write`，复跑全量 Node 测试和构建。
- 建立本计划与现有文档的“当前事实”入口；修正明显过时描述，不重写历史验收记录。
- 新增只读语料审计脚本：按目录扫描原始 JSON，输出源数量、字段命中、规则模式、类型分布和文件 SHA-256；不输出正文、Header、Cookie、账号。
- 固定 Reader 两分支提交、Flutter 参照提交和鸿蒙基线提交。
- 建立兼容矩阵 CSV/Markdown 模板：源、层级、离线、在线、缓存、登录、设备、备注。
- 更新 `ARCHITECTURE.md`：写清书源域模块所有权、单向依赖、公共契约和删除计划。
- 新增 `scripts/check-architecture.cjs`：检查 `core → feature`、feature 交叉 import、书源域文件/函数超预算和重复执行入口。存量违规进白名单且只减不增；新增违规直接失败。

退出：

- `node --test tests/*.test.cjs` 全绿。
- `node scripts/check-architecture.cjs` 通过。
- `source env.sh && hvigorw assembleHap --no-daemon` 成功。
- 审计脚本可重复运行，仓库不含原始第三方源。

P0 实施记录（2026-10-21）：

- release keep rules 补齐 `group/groupId`，共校验 243 个稳定 JSON 字段；debug 与 release 构建成功，`--verify-cache` 通过。
- Node 回归 186/186 通过，其中新增语料审计 3 项、架构护栏 3 项。
- 新增 `scripts/audit-legado-corpus.cjs`（只读统计与哈希）、`scripts/check-architecture.cjs`（依赖方向、源域预算、单一执行入口）和 `scripts/architecture-baseline.json`（存量白名单）。
- 新增 `docs/legado3-compatibility-matrix.md`；README、ARCHITECTURE、CORE_FEATURES、LEGADO_COMPATIBILITY 已校正当前顶栏/发现页与工具入口，历史验收记录未改写。

### P1 · 定义模型、RDB 与大规模书源管理（1–1.5 周）

工作：

- 新增 `SourceDefinition` v2，完整保留 3.0 字段和未知字段；解析失败只拒绝该条，不拖垮整批。
- 导入上限提升到 64 MiB / 10,000 条；支持数组、包装对象、嵌套 URL 清单；批次内去重。
- 先定 `SourceRepository` 接口（读取、写入、迁移、事务），再实现 RDB；调用方不直接写 SQL。
- 使用 RDB 替换 `SourceStore` 的 Preferences 主体；迁移现有 64 个源、启停状态和 `savedBooks` 映射。
- 迁移成功后删除 Preferences 双写路径，只保留一次性只读迁移入口；书源删除、会话清理和缓存清理走同一事务边界。
- 书源管理页：搜索、分组、类型徽标、启用/停用、批量操作、排序、详情、登录状态、最后更新时间。
- 能力摘要只作展示和筛选，不据此删除源。

退出：

- 10,000 条定义可导入、分页浏览、筛选和按需启用。
- 旧数据迁移后源身份、启停、会话仍可读；迁移失败回滚且不丢数据。
- 原有发现页、导入、启停和删除测试通过。
- 代码中不存在第二套书源存储实现或双写分支。

P1 实施记录（2026-10-21，已完成）：

- `BookSource` 直接承载 Reader 3.0 元数据（来源类型、分组、排序、explore 开关、header/jsLib/loginCheckJs 等），未知字段继续由原始 JSON 定义完整保留；搜索/发现/阅读能力由规则字段派生，不因能力缺失删除源。
- 导入改为按条容错：无效记录跳过并给出有界诊断，整批不再因单条坏数据失败；全局搜索只列出具备搜索规则的启用源。
- `SourceImportParser` 用流式扫描替代整文件 `JSON.parse`：支持数组、`bookSourceList`/`sources`/`data` 包装、`sourceUrls` 网址清单、单对象与重名去重；上限 64 MB / 10,000 条 / 单清单 100 个网址 / 单条 2 MB，按 100 条分批落库，诊断最多保留 20 条。`sourceUrls` 可有限递归展开（根清单外最多再展开一层、合计 200 篇文档），已访问网址集合包含根清单地址，重复或循环引用不会重复抓取。
- `SourceImporter` 统一文件、地址与网址清单导入，报告有界进度并支持取消；已落库批次在取消后保留。超过 64 条的新书源默认停用，既有书源始终保留原启停状态与最后登录时间；网址清单中的单条文档与直接导入使用同一阈值。持久化或取消错误不再被误记为“坏记录”。
- `SourceRepository` + RDB `origo_sources.db` 升级到 schema v2（S2；`book_sources` / `source_saved_books` / `source_meta`）。摘要列覆盖分组、类型、排序、能力、登录控件、登录方式、更新时间与最后登录时间；定义仍以原始 JSON 单列保存，单源上限 2 MiB。v1 数据库自动补齐全部 v2 列并回填元数据；升级事务失败不写版本号，可重试。
- `SourceStore` 只加载摘要，定义按需从 RDB 读取并使用 8 条 LRU 缓存，避免 10,000 源常驻大 JSON。所有写入经串行队列，事务成功后才发布内存状态；删除先清理 Legado 加密会话，再删除源与映射，任一步失败都不发布删除。
- 原生书源管理页使用 `List + LazyForEach`，支持搜索、状态/分组筛选、排序、批量选择、启用/停用、移除、导入（地址/文件）、导入进度与取消、详情和登录状态；管理页与登录页都只传递摘要或按需定义。
- 验证：`node --test tests/*.test.cjs` 200/200（含 10,000 条定义经 `SourceImporter` 分 100 批写入、全部新源默认停用的回归，以及嵌套网址清单的进度、失败、防环与深度上限）；`node scripts/check-architecture.cjs` PASS（96 个 ETS 文件，107 个源函数，最大 49 行）；`node scripts/release-contracts.cjs` 校验 282 个字段，release 混淆缓存无 JSON 字段改名；debug 与 release HAP 均构建成功。真实语料回归（仅汇总）：61 个书源类 JSON 共 61,741,716 字节经同一 `SourceImporter` 导入，得到 10,111 个唯一源、39 条文件内重复、66 条无效记录，4 个文件触发批量默认停用，1 个非书源归档清单按预期失败，耗时约 2.8 秒；与 `audit-legado-corpus.cjs` 的 10,149 个有效 Legado 源 + 1 个 ORSP、66 条无效一致。真机 RDB 升级、10,000 条导入耗时/内存和管理页交互仍未验收。

发现页探索动作实施记录（2026-10-21，基础链路完成）：

- `core/sources/SourceExploreRules` 统一解析 `kinds`/`controls`、旧版 `title::url`、`<js>`/`@js:` 消息和动作请求；`text` 控件归一为 `input`，控件、选项、动作、值都有硬上限。`SourceApi` 只负责调用沙箱并组装结果。
- 沙箱新增 `engine/legado-explore.js`，复用解释器求值与请求队列；`exploreAction` 只接受源声明的控件与选项，动作在沙箱内执行，原生层只提交有界值并接收重建后的目录及 `refreshExplore`/`searchBook`/`open`/登录请求。
- 发现页拆出 `DiscoverToolButton`、`DiscoverPickers`、`SourceOptionsSheet`。第一个工具按钮打开原生半模态「书源选项」，执行声明的输入/选择/按钮后就地刷新选项、分类和书籍列表；第二个按钮按源能力进入登录页或书源设置；选择器与分类弹层保持原生 List/Grid/Search。
- 验证：Node 202/202；架构护栏 PASS（100 个 ETS 文件、113 个源函数、最大 49 行，30 个预算文件 2 个存量白名单）；release contract 校验 288 个字段；HAP 构建、保数据安装成功。真机（127.0.0.1:5555）以书山聚合验收：性别「男频↔女频」后背景摘要、分类和书籍列表立即更新，打开中的半模态 Select 也同步显示新值；登录入口打开登录页，书源设置打开详情设置。其他源的动作形态、需登录后执行的发现动作和弱网/失败提示仍未逐源验收，留待 C1/C2 样本矩阵。

书源登录页实施记录（2026-10-21，原生动态表单完成）：

- `core/sources/SourceLoginRules` 按声明顺序解析全部控件：文本/密码、字符下拉、布尔开关、无动作标题和动作按钮；连续动作合并为同一个原生网格，首次出现的明确登录动作单独提升为主按钮。解析上限为 128 控件 / 24 字段 / 96 按钮 / 32 选项 / 64 KiB 动作脚本，未声明字段不回传；显示标签只剥离前导装饰符，源键名与动作字节保持不变。
- `SourceApi.loginFields/login` 统一加载静态 JSON 与经 `engine/legado-runtime.js` 求值的动态 `loginUi`，恢复加密会话中的已保存值；保存和任意动作都提交全部声明字段，空动作调用源默认 `login()`。密码在日志和结果消息中脱敏，动作结果、源消息和长文本使用原生对话框展示。
- `SourceLoginPage` 使用原生 TextInput（密码显隐）、Select、Toggle、Button 与 GridRow/GridCol 渲染；网页地址动作给出明确的暂不支持提示，清除登录信息经二次确认后仅删除账号、登录状态和 Cookie，保留变量与缓存。页面进入时切换 `KeyboardAvoidMode.RESIZE`，离开时恢复原模式，底部保存栏在键盘上方保持可见。
- 验证：`node --test tests/*.test.cjs` 205/205；架构护栏 PASS（103 个 ETS 文件、132 个源函数，`legado-runtime.js` 802 行与基线一致）；release contract 校验 291 个字段；HAP 构建与 `hdc install -r` 保数据安装成功。真机（127.0.0.1:5555）以书山聚合验收：邮箱与掩码密码恢复、主按钮「账号登录」、多组带图标动作与对应图标、后续字段块与标题、第二组动作和底部清除入口均可到达；聚焦输入框后保存栏位于键盘上方；清除确认框可打开并取消。为保留用户账号，未实际执行登录、保存或清除；网页登录与验证码仍未实现。

在线书籍详情页实施记录（2026-10-21，悬浮操作与简介投影完成）：

- `SourceDetailPage` 改为 `Stack` + 全高 `Scroll`：操作栏固定在底部并悬浮于内容之上，内容延伸至屏幕底部，末尾预留操作栏和手势区高度。加入书架/阅读按钮按 5:6、56 vp 高排布，最大内容宽度 752 vp；目录、简介、书籍信息、来源与版权、补充信息均为原生卡片。
- 操作按钮和信息行拆为 `SourceDetailActionButton` / `SourceDetailInfoRow`（`@ComponentV2` + `@Param`/`@Event`），修复按值 `@Builder` 在目录加载后不刷新、按钮停留在「加载中」的问题。
- 新增 `core/sources/SourceBookPresentation`：将书源 `intro` 投影为展示模型，解码 Unicode/HTML 转义并清理模板噪声，识别带标签字段块、版权与补充信息，分离简介、结构化字段、内容来源和附加说明；`core/widgets/ExpandableTextBlock` 负责 6 行折叠、展开与本机复制。
- 验证：`node --test tests/*.test.cjs` 205/205；架构护栏 PASS（106 个 ETS 文件、133 个源函数）；release contract 校验 291 个字段；HAP 构建与 `hdc install -r` 保数据安装成功。真机（127.0.0.1:5555）书山聚合《窃凡》：目录 1474 章加载后按钮更新为「加入书架 / 阅读」，阅读打开第 1 章在线预览，目录半模态可打开；简介显示为干净正文，信息（源名/主角/开坑/在线 5.2 万/状态/标签）、来源与版权（书源/内容来源/版权说明）、补充信息（阅读记录/真人主播）完整；滚动到底部时末尾说明与悬浮栏留白正常，内容可从按钮下方穿过。为避免向用户书库写入 1474 章，未执行加入书架。

全屏在线阅读实施记录（2026-10-22，替换半屏预览）：

- 新建 `features/reader/ReaderSession`，把本地/在线共用的排版、字号、翻页方式、页内偏移、分页位置和设置持久化收口到同一会话；`ReaderViewModel` 与新增的 `OnlineReaderViewModel` 只负责各自的文档来源和进度存储。
- 新增 `OnlineReaderPage`（`RouteName.onlineReader`）：全屏 `NavDestination`、滚动/水平/覆盖三种模式、目录 LazyForEach、章节目录选择、上一章/下一章、章末点按与滑动续章、加载/章节错误/重试状态，并复用 `ReaderPagedSurface`、`ReaderSettingsSheet`、主题与响应式布局。
- 新增 `SourceReadingStore`（独立 Preferences，最多 500 本）保存书源章节 ID、索引和字符偏移；退出、切后台和页面隐藏时保存，重新进入恢复。在线阅读时长使用稳定哈希 ID 计入现有统计。
- `SourceDetailPage` 删除半屏预览和 `bindSheet` 路径：阅读按钮直接路由到全屏页；从详情目录选中章节后经 `SourceReaderTarget` 打开对应章节。详情已加载的目录随路由传入，避免阅读页重复拉取 1474 章目录。
- 回归：`node --test tests/*.test.cjs` 205/205（在线章节源通知、切换章节丢弃迟到正文、目录随路由传入不重复请求）；架构护栏 PASS（110 个 ETS 文件、142 个源函数）；release contract 291 个字段；HAP 构建成功并 `hdc install -r` 保数据安装。
- 设备验收（127.0.0.1:5555，书山聚合《窃凡》，未点加入书架）：详情「阅读」进入全屏第 1 章；目录 1474 章选中第 2 章立即整页切换；下一章/上一章、水平翻页、章末翻到下一章、章首回上一章末页、滚动模式、阅读设置主题/翻页方式、返回详情均正常；滚动后返回再进入恢复到第 3 章相同段落。之后新增「详情目录随路由传入阅读页」：模型用例断言传入目录时不再调用 `catalog()`；该版本 HAP 构建、205/205 回归、架构护栏与 release contract 均通过并已保数据安装。最终设备复验未完成：模拟器重启后停留在带密码的锁屏，`aa start` 返回 10106102（开发者模式下无法自动解锁），应用无法启动；在不输入锁屏密码或清数据的前提下无法继续复核，该优化目前只有模型与构建证据。

### P2 · RuleSandbox v2（3–4 周）

分两段交付：

#### P2a · 请求、规则语法和选择器

- 请求模板、URL 选项、方法/Header/Body/charset/retry/timeout/重定向、data URI、分页。
- 规则模式、串接、`@put/@get`、`{{}}`、`$1..$99`、`##`、列表和相对地址。
- JSONPath、CSS、XPath、正则、HTML 实体、XML。
- 目录/正文分页上限、循环检测、失败阶段错误码。
- 建立 `tests/legado-3-rules.test.cjs` 和 headless Chrome DOM 契约用例；保留现有 27 项 runtime 测试并扩展。

#### P2b · JS、DOM、Java 兼容与登录

- jsLib、Java 兼容子集、Dom 节点/集合、节点身份和修改、跨规则快照。
- 源/书/章变量、Cookie、cache、source 登录 header。
- `loginUrl`、`loginUi` 脚本、登录动作、`loginCheckJs`。
- 事件回调基础：`eventListener`、`customButton` 的注册与宿主分派；无样本的网页 API 明确不支持。
- 源定义指纹和引擎语义版本进入缓存键。

退出：

- 目标样本矩阵中 C1/C2 文本源全部通过离线契约。
- 同一源在旧解释器上的失败用例先复现，再由 v2 通过；测试夹具只维护一份。
- 目录 4,000+ 章、正文跨页、登录后正文重试有回归。
- 旧 `legado-runtime.js` 被替换，无第二套规则引擎、无重复选择器或请求实现。
- 规则解析、选择器、DOM、宿主桥、运行时各自通过独立契约测试；没有超过预算且无说明的“大文件”。

### P3 · 在线阅读内核（2–3 周）

工作：

- 在线书架条目、`ChapterContentProvider`、目录/正文缓存、缓存优先级、stale-while-revalidate。
- `ChapterContentProvider` 只是内容读取契约；网络、缓存、登录重试一律复用 `SourceService`/`SourceGateway`/`SourceCache`，不另写在线书客户端。
- ReaderPage/ViewModel 适配在线内容源；加载/错误/登录/重试/刷新状态。阅读器只依赖该契约，不感知 ORSP/Legado。
- 章节预取、切章取消、离线可读、缓存清理。
- 加入书架不再强制整本下载；“下载全部/所选”独立入口。
- 书架更新角标、手动/限频自动更新、换源。
- 长书进度二分定位、目录懒加载。

退出：

- 4,000+ 章书可搜索/详情/目录/正文/跳章/续读。
- 断网后已缓存章节可读，未缓存章节有明确状态。
- 应用重启后目录、正文、进度、书签恢复。
- 换源保留进度；更新不覆盖已读状态。
- 在线书不自动生成 20 MiB 全本快照。

### P4 · 登录、浏览器和交互链路（1.5–2 周）

工作：

- ✅ 完整 `loginUi` 字段类型（以样本为准）和原生动态表单；密码安全存储/擦除（2026-10-21，见上文登录页实施记录；网页登录仍未实现）。
- 可见 ArkWeb 登录/验证码页面：返回、关闭、刷新、进度、Cookie/storage 捕获、超时、提前关闭。
- `loginCheckJs` 与错误分类；登录后重试当前章。
- 浏览器宿主桥接口按真实样本逐项增加；没有样本的 API 保持明确不支持。
- 事件回调的真实样本验证；自定义按钮入口门控。

退出：

- 至少一个需要登录的样本完成搜索→详情→目录→正文。
- 至少一个需要验证码/网页验证的样本完成用户可见交互并回到正文。
- 关闭后旧回调不复活新页面；Cookie 隔离；取消/超时不写入错误状态。
- Android/Flutter 的既有语义不被照搬为 HarmonyOS 已支持。

### P5 · 媒体与高级协议（按样本，2–3 周）

- 先完成 C4 的图片/漫画和音频，视频/文件按真实样本。
- `ruleReview` 按统计→详情→回复三步，每步独立验收。
- `mainJs`、`contentBatch` 只有在取得真实非空定义后启动；不能在 P1/P2 提前搭空接口。
- 封面解密、图片解密、下载 URL 规则按样本接入。

退出：

- 每个媒体类型至少一个原始样本完成离线契约和真实链路。
- 解码/播放成功与“手机实际观看/收听”分开记录。
- 普通文本源回归不增加无用请求。

### P6 · 性能、体验和交付（1.5–2 周）

- 阅读主线程隔离：规则执行不阻塞 UI；目录/正文请求可取消。
- 性能基准：首开、切章、缓存命中、4,000 章目录、10,000 源管理、内存峰值。
- 无障碍/大字体/深浅色/安全区/横竖屏/大屏；原生转场和反馈。
- API 21 兼容路径与 API 26 新能力特性检测。
- 真实设备：登录、浏览器、TTS、离线、更新、换源、长目录。
- 发布前全量回归、release keep rules、签名和保数据安装。

## 8. 测试与验收

### 8.1 语料审计

以现有 Flutter 审计为起点：50 个定义文件、10,138 条记录、7,768 个唯一 `bookSourceUrl`；其中 Jsoup 81、`<comment` 10、`onClick` 4、`onPress` 4、`deviceID` 7、非空 `ruleReview` 2，未发现非空 `mainJs`/`contentBatch`。

开工时复跑并生成鸿蒙专用清单：

- 只读扫描，不修改源文件。
- 记录文件 SHA-256、源数量、类型分布、规则字段命中、脚本特征、登录字段和样本优先级。
- 选取 20–30 个文本样本组成矩阵：C1 声明式、C2 脚本/登录、C3 浏览器/事件、边界长目录/编码/正则。
- 原始源和账号不进入仓库；在线探针只用环境变量传入文件路径。

### 8.2 测试层次

| 层 | 工具 | 覆盖 |
| --- | --- | --- |
| 纯模型/迁移 | `node --test tests/*.test.cjs` | 定义解析、导入去重、RDB 迁移、缓存身份、分页边界、错误分类 |
| 规则契约 | Node VM + headless Chrome（本机可用时） | 规则语法、DOM、JS 重放、请求选项、登录脚本、变量隔离 |
| 原生集成 | `entry@ohosTest` 生产组件 | NetworkKit、Asset Store 会话、RDB、取消/超时、封面、缓存重启 |
| 在线探针 | `scripts/verify-legado.cjs` / 新增 opt-in 工具 | 原始源真实搜索→详情→目录→正文→登录；结果脱敏 |
| 设备验收 | 模拟器 + 物理设备 | 登录、浏览器、TTS、离线、更新、换源、旋转、长目录 |

### 8.3 每个样本的验收表

| 检查 | 证据 |
| --- | --- |
| 原文件 | 路径、SHA-256、Reader 参照提交 |
| 导入 | 字段保留、能力摘要、去重结果 |
| 离线契约 | 搜索/详情/目录/正文/登录固定响应 |
| 在线链路 | 各阶段状态码、耗时、脱敏错误 |
| 缓存 | 首次、二次、断网、重启、清除后 |
| 登录 | 未登录、登录成功、过期、退出 |
| 阅读器 | 打开、跳章、书签、搜索、TTS、进度恢复 |
| 设备 | 模拟器/物理机、API、窗口尺寸 |
| 结论 | 通过/失败/阻塞及原因，禁止只写“可用” |

### 8.4 性能目标（首版，设备实测后调整）

- 缓存命中的章节打开：≤ 300 ms 到正文首屏（不含排版）。
- 网络正文：P50 ≤ 2.5 s，P95 ≤ 8 s（排除站点超时）。
- 4,000 章目录：打开和滚动无明显掉帧；不一次性创建全部节点。
- 10,000 源管理页：搜索/筛选 ≤ 200 ms（设备基线内）。
- 单个规则动作不阻塞主线程；搜索 10 个源时至少 2 个可并行执行。
- 长书滚动进度更新为 O(log n)，不得每次 O(章数)。

### 8.5 发布门槛

必须同时满足：

- Node 全量测试通过；release keep rules 校验通过。
- 架构护栏通过：依赖单向、无重复执行入口、无超预算新文件、无未删除的旧路径。
- 主 HAP 和 `entry@ohosTest` 构建通过。
- C1/C2 目标样本离线契约通过；C3 至少一个真实样本通过。
- 本地 TXT/EPUB、书签、搜索、TTS、统计、备份回归通过。
- 无账号/密码/Cookie/完整正文进入日志、备份或仓库。
- 保数据升级验证通过；清除缓存不影响书架和进度。
- 物理设备未验证项必须单列，不能以模拟器构建替代。

## 9. 主要风险与应对

| 风险 | 应对 |
| --- | --- |
| 规则语义量巨大，永远追不完 | 以样本和层级驱动；C1/C2 先收敛，C3–C5 逐样本开启 |
| ArkWeb 内存/崩溃/回调不稳定 | 有界 worker 池、定期换 realm、统一超时和取消、设备长跑 |
| 同步 JS 请求重放导致重复副作用 | 已完成调用记录 + 非确定性检测；只重放纯读，POST 由宿主严格校验 |
| 站点反爬/设备绑定/登录封禁 | 不伪造真实设备；错误分类；用户可见登录；不做绕过 |
| RDB 迁移丢数据 | 事务迁移、失败回滚、启动前备份、迁移回归和保数据安装验证 |
| 大目录/大缓存失控 | 硬上限、分页、LRU、按书/源清理、正文不重复存两份 |
| 换源内容错位 | 章节标题+百分比映射、用户确认、进度不静默重置 |
| 媒体/DRM/编解码差异 | 后置、分类型验收；不解密受保护内容 |
| 范围蔓延到云同步/AI/全格式 | 本计划只处理书源和阅读主链，其他模块不并行重构 |
| 缺少物理设备 | 计划允许模拟器证明构建和离线契约，但“手机交互”保持未验收 |

## 10. 实施顺序与并行边界

1. **先 P0，再 P1。** 没有可靠基线和大规模存储，后面的兼容结果不可比较。
2. **P2 与 P3 可有限并行**：P2 负责规则契约，P3 只依赖稳定的 `SourceDefinition` 和 `ChapterContentProvider` 接口；两者不共用 Web runtime 文件。
3. **P4 依赖 P2b 的登录脚本和 P3 的阅读错误状态**；不要先做浏览器再补会话。
4. **P5 永远在文本主链之后**；`ruleReview`、`mainJs`、`contentBatch` 无样本不开发。
5. 每个阶段只允许一个共享文件修改负责人；跨阶段改动先合并契约再改实现。
6. 每个阶段开始前先写该阶段的删除清单；退出时旧路径、死代码和临时开关必须一起消失。
7. 每个提交说明写清 `Tested:` 与 `Not-tested:`；构建成功、安装成功、启动成功、真实功能通过分别记录。

架构改造范围限定在书源域及其与阅读器的接缝；本地排版、账号、备份不做顺带重写。存量文件只在本次功能实际触及时按新规则拆分，避免“大爆炸重构”。

## 11. 第一批可执行任务

建议下一次开工按以下顺序执行，不直接动规则引擎：

1. 修复 release keep rule，跑全量 Node 测试和 HAP 构建，冻结基线。
2. 写 `scripts/audit-legado-corpus.cjs`，生成鸿蒙专用静态语料清单。
3. 写清书源域模块契约与删除清单，加入 `scripts/check-architecture.cjs` 护栏。
4. 定义 `SourceDefinition` v2、`SourceRepository` 接口和 RDB schema，补迁移测试。
5. 把现有 64 源/`savedBooks` 从 Preferences 迁入 RDB，验证书源和会话不丢，删除双写路径。
6. 用 5 个代表性原始源建立 C1/C2 失败样例，先让旧解释器失败可复现。
7. 再开始 RuleSandbox v2 的规则解析和请求层重写。

这样做的原因是：当前最大的风险不是少写某个选择器，而是**规则执行、缓存、存储和阅读器所有权同时重写，导致无法判断回归来自哪一层**。先把基线和数据边界固定，再逐层替换，才能把“兼容阅读 3.0”变成可重复的工程结果，而不是一次不可回退的大改。
