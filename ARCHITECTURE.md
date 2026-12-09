# OrigoX 架构规则

> 元知（Origo X）· 鸿蒙原生版。本文件是分层契约，改代码前先读这里。
> 目标：功能持续加进来时，每个文件仍然只有一件事。

## 分层

```
entry/src/main/ets/
├── entryability/   壳：UIAbility、窗口、沉浸式避让区。不含任何业务。
├── app/            窗口环境（AppEnv）、版本常量（AppInfo）与启动编排（AppStartup）。业务状态仍由 core service 拥有。
├── core/           基础设施，可被所有 features 引用，但绝不反向依赖 features。
│   ├── theme/      设计令牌、原生材质/动效与 API 版本保护。
│   │               AppearanceStore 拥有 APP 深浅色和独立阅读主题偏好；ReaderThemes 对齐 Flutter 阅读配色，ReaderCustomTheme 校验并生成自定义配色。
│   ├── fonts/      字体目录、TTF / OTF 校验、在线下载缓存、本地导入、注册与两个字体域的偏好。
│   ├── legal/      离线协议、同意记录与校验；不依赖网络，仅在明确同意成功落盘后开放启动。
│   ├── router/     全局 NavPathStack 与路由名。跳转只走 AppRouter。
│   ├── library/    本地书籍模型、文件副本、Preferences 元数据和 TXT / EPUB 索引。
│   ├── reading/    前台阅读时长记账、日期拆分与统计持久化。
│   ├── sources/    ORSP 与 Legado 3.0 定义、传输、沙箱解释器、加密会话、RDB 来源持久化、离线快照、
│   │               换源查找与书源健康观测（健康数据独立于书源定义，可丢弃）。
│   │               目标单一 SourceEngine 主链与在线缓存见 docs/legado3-harmonyos-plan.md。
│   ├── files/      有界文件读写与文本编码。
│   ├── backup/     本机书库 ZIP、清单校验与合并恢复。
│   └── widgets/    后续跨 feature 复用的纯展示组件。
└── features/       业务功能，feature-first。feature 之间禁止互相 import。
    ├── shelf/      书架（Page + ViewModel 同目录，私有组件不外挪）
    ├── reader/     共享阅读会话、本地/在线全屏正文、分页、目录、设置、书签、搜索与系统朗读。
    ├── discover/   发现搜索、书源选项/选择/分类弹层、书源管理、在线书籍详情、换源页与阅读入口。
    ├── stats/      真实阅读时长、连续天数与近期阅读。
    ├── mine/       我的
    ├── legal/      首次协议页、离线正文、协议目录与撤回同意。
    └── settings/   外观与字体设置、字体选择与导入管理、WebDAV 备份、缓存管理与本地书库备份恢复。
```

## 四条铁律

1. **依赖方向**：`features → core`、`features → app`；`core` 不认识 `features`；`features` 互不认识。
2. **状态归属**：页面状态放本 feature 的 ViewModel（`@ObservedV2` + `@Trace`）；
   跨页面共享的数据放专门的 service（当前 `core/library/LibraryStore`，未来 `core/db`、`core/net`），
   不塞 AppStorage/AppEnv。LibraryStore 只拥有书籍领域状态，用惰性共享实例保留 V2 可观察性。
3. **组件纯度**：`core/widgets` 下的组件只接收 `@Param` 数据、只回调事件，不订阅业务数据。
4. **书源单一主链**：页面不执行规则、不按 ORSP/Legado 分支。当前 `SourceApi` 是唯一派发入口；
   v2 收口为 `BookSourceClient → SourceService → SourceRuntime → SourceEngine`。
   ORSP 与 Legado 共用输入输出、错误、缓存、会话和阅读器接缝，协议差异只存在于引擎适配器。

## 可执行护栏

提交前运行：

```sh
node scripts/check-architecture.cjs
node scripts/audit-legado-corpus.cjs <外部源目录> --json
node scripts/compatibility-dom-scan.cjs --corpus <外部源文件>
node scripts/verify-legado-live.cjs --corpus <外部源文件> --query <书名> --limit 12
```

架构检查会强制依赖方向、书源域文件/函数预算和规则/网络执行入口；存量超标只能进入
`scripts/architecture-baseline.json` 且只减不增。语料审计只输出统计与文件哈希，不输出源名称、URL、
Header、Cookie 或规则正文。兼容性扫描在固定响应下跑完整规则链路，输出按原因归因的分布，
数据写入 `docs/legado3-compatibility-matrix.md`。HTML/CSS/XPath 源必须在真实 DOM 宿主
（`compatibility-dom-scan.cjs`）中评估；Node 宿主只能测 JSON/JS 规则。
离线契约证明的是规则可被引擎执行，不证明真实站点可用；
真实可用性只能由 `verify-legado-live.cjs` 的在线链路给出，两者必须分别记录。
第三方源和账号不得进入仓库。

规则引擎按语言拆分，避免旧解释器继续膨胀：`engine/legado-css.js`（选择器语法）、
`engine/legado-json.js`（JSONPath 与规则组合）、`engine/legado-java.js`（`java.*` 兼容子集）。
新增模块必须登记在 `scripts/engine-scripts.cjs` 的 `ENGINE_SCRIPTS` 并由 `legado-runtime.html` 加载，
`tests/architecture-guard.test.cjs` 会强制检查；任何宿主都不得硬编码引擎脚本列表。

文档落位与四层证据分级见 `docs/DOCUMENTATION.md`。

## 书源存储与导入

- `SourceRepository` 是书源持久化的唯一契约；RDB（`origo_sources.db`，schema v2，S2）保存检索摘要列和原始定义，
  `definition_json` 是未知字段的唯一载体。书源身份、会话清理和书籍映射都由这一条主链拥有。
- `SourceStore` 只持有摘要，完整定义按需读取并进入 8 条 LRU 缓存；ViewModel 和组件不直接访问 SQL，也不常驻整批定义。
- `SourceImportParser` 流式扫描 64 MB / 10,000 条并按 100 条分批交付；`SourceImporter` 负责进度、取消、网址清单和
  “超过 64 条的新源默认停用”。取消或持久化失败必须中止导入，不能降级为单条坏记录。
- 删除书源先清理 Legado 加密会话，再在同一仓库事务内删除源与映射；任一步失败都不发布内存删除。
- 发现页只消费 `SourceApi.exploreKinds/exploreAction` 的规范化结果。选项、分类、请求与值的解析归
  `core/sources/SourceExploreRules`；源声明的发现动作只在 `engine/legado-explore.js` 沙箱内执行，
  原生层只提交有界值并接收目录与请求，不解释规则。
- 登录页只消费 `SourceApi.loginFields/login` 的规范化表单与结果。`core/sources/SourceLoginRules`
  负责声明顺序、控件上限、保存值恢复、主/次动作分组和显示标签；脚本型 `loginUi` 只在
  `engine/legado-runtime.js` 沙箱内求值。页面不解析动作脚本，只提交有界字段与声明的动作字节；
  密码不进入日志或结果消息。
- 在线详情只消费 `SourceBookPresentation` 的展示投影：HTML/转义规范化、标签字段识别、简介与版权/补充信息分离都在
  `core/sources` 完成；页面不拼接规则文本，也不直接渲染原始 `intro`。

## 组件写法约定

- 新组件一律 `@ComponentV2` + `@Local`/`@Param`；跨组件可观察模型用 `@ObservedV2` + `@Trace`。不用 V1 装饰器。
- 颜色/间距/字号必须引用 `core/theme/Tokens`，禁止裸字面量（评审直接打回）。
- `padding/margin` 用 `{ left/right/top/bottom }`，ArkTS 不认 `horizontal/vertical`。
- `bindSheet` 内容依赖 ViewModel 时直接传入可观察 VM，不拷贝瞬时数组；ForEach 行的展示值会变化时，
  key 必须包含该值，否则 ArkUI 复用节点会保留旧文案（发现页 Select 曾因此不随动作更新）。
- 依赖状态变化的复用控件使用 `@ComponentV2` + `@Param`/`@Event`；按值调用 `@Builder` 不会随参数更新而刷新
  （详情页操作按钮和信息行曾因此停留在加载态文案）。

## 拆分时机（现在不做，但要认得）

- 出现第二个共享业务域（如 多端/卡片）→ 把该 feature 抽 HAR。
- 阅读器复杂度爆炸 → reader 内部自成分层（渲染/分页/手势），仍在 features/reader 内。
- 引入三方库一律走 `ohpm` 并记录在根 `oh-package.json5`，不允许随手 vendor 源码。

## 里程碑

1. ✅ 原生 UI：Navigation + Tabs / BottomTabBarStyle + API 26 沉浸光感，四页统一风格
2. ✅ 本地 TXT / EPUB 2/3 导入、私有文件 + Preferences 书架、滚动 / 水平滑动 / 覆盖翻页与续读；RDB 后续推进
3. ✅ ORSP 1.x 与原始 Legado JSON 书源导入：10,000 条流式导入、RDB v2、原生管理/筛选/批量启停、多源搜索、
   发现分类、详情、分页目录、在线章节阅读与离线快照；Legado 3.0 完整链路（RuleSandbox v2、在线书架、登录/媒体）
   按 docs/legado3-harmonyos-plan.md 推进
4. ✅ 系统离线 TTS、书签/正文搜索、真实前台阅读记录、本地 ZIP 书库备份、华为账号；云同步与 IAP 后续推进

## 原生 UI 约定

- 根页负责系统 Navigation、Tabs、页签标题和路由注册，不实现 feature 业务。
- 使用系统 SymbolGlyph、Search、Select、Button、Progress、NavDestination 和 bindSheet；
  不通过 WebView、第三方组件或图片模拟系统控件。
- APP 使用系统颜色资源和 `resources/dark` 颜色覆盖，由 AppearanceStore 调用原生 setColorMode
  选择跟随系统、浅色、深色；阅读使用独立 ReaderThemes 配色和 WithTheme，不改应用外观。
- 自定义阅读主题与当前选择一起写入 Preferences 快照，串行提交后才发布状态；失败恢复缓存，避免后续 flush 保存被拒绝的修改。
  ReaderThemePicker 只接收配色、选择与回调，以原生横向 List 展示；主题管理与编辑归 settings，reader 通过路由进入。
- APP 字体由 FontStore 在 loadContent 完成后注册并调用 ApplicationContext.setFont；阅读 Text
  显式设置阅读字体族，MeasureUtils 使用完全相同的字体与回退链，字体变化取消旧分页、按字符偏移重排。
  字体选择页通过 AppRouter 进入，由根页注册，阅读 feature 不 import 设置 feature。
- 字体文件在私有目录保存，启动校验大小、SFNT 表边界与 SHA-256，缺失或损坏回退系统字体。
  文件选择器 URI 授权期间先读入有界缓冲区并写私有副本，再哈希、去重、注册；不向哈希与复制 API 传外部 URI。
- `core/theme/NativeUI` 统一包装 API 26 材质和悬浮页签，先检查
  `deviceInfo.apiAvailable('26.0.0')`，旧系统保留标准 Tabs。
- 四个页签共用 56 vp 常驻紧凑顶栏（加状态栏避让），无大标题、副标题或滚动收起动画，
  内容直接从顶栏下开始。顶栏由各页原生 Column、Text、Button、SymbolGlyph 组成，
  API 26 保留原生背景模糊；不使用固定玻璃替身或 `lightUpEffect`。
- 发现页顶栏对齐 Flutter 工具行：书源选项、登录、居中书源选择、搜索、书源管理。
  默认进入发现内容，搜索只由顶栏按钮进入，返回后回到分类浏览。
- 书架使用 GridRow / GridCol 排版，由外层 Scroll 统一滚动，避免嵌套滚动截断最后一排。
- 按压回弹使用 `curves.springMotion`，页签使用系统 Symbol 动效，路由与弹层沿用原生转场。
- 空书架只提供明确的导入入口，书架与统计只展示真实本机数据；手机三列封面，600 vp 起
  按窗口可用宽度增加列数，书库内容最大宽度 1280 vp。
- 正文使用原生 Text / List / LazyForEach，章节与正文均惰性渲染；单个长行按 400 个 UTF-16 单元拆分，避免超大布局节点。
- 文件选择器授权期间复制到私有目录，按原文件 SHA-256 去重；先完成文件与元数据保存再通知书架。
- 续读位置采用解码和换行规范化后的字符偏移；滚动保存首个可见段落，分页保存页首字符，允许在段内恢复。排版变化定位包含原位置的页面，不使用页码作为持久化锚点。
- 分页使用 UIContext / MeasureUtils 和正文相同的字号、字重、行距、字间距、边距，按章节保留最多五份缓存；长章节让出 UI 线程，布局失效时取消旧任务。
- 水平滑动移动两张页面；覆盖翻页前进移走当前页，后退从左侧盖回上一页。相邻页在手势开始前准备，松手后才提交位置；取消或书籍边界不得推进位置。
- 字号、字重、行距、段距、字间距和页边距保存在 Preferences；上下边距独立，默认 4 / 0，只避让系统安全区，不为控制栏预留正文空间。
- 阅读器只依赖 core/library，目录和字号使用 bindSheet / Slider / Button；上下控制栏使用普通纯色背景，不使用背景模糊、玻璃面板或渐隐覆盖层。
- `ReaderSession` 拥有两种阅读器共用的排版、字号、翻页方式、分页位置和偏好持久化；
  `ReaderViewModel` 负责本地书文档与书库进度，`OnlineReaderViewModel` 一次加载一章书源正文并写
  `SourceReadingStore`。在线页复用 `ReaderPagedSurface`、`ReaderSettingsSheet` 和同一套主题/响应式令牌，
  不维护第二套翻页或设置实现。
- 在线目录与正文都归 `OnlineReaderViewModel`：目录 `OnlineChapterSource` 通过 `onDataReloaded` 通知 LazyForEach；
  切换章节或离开页面会取消旧 `SourceApi` 并拒绝迟到响应。详情页已加载的目录随路由目标传入，
  未传入时由阅读页自行加载；书源章节间的前后跳转由阅读页处理，不把网络逻辑放进分页组件。
- EPUB 基础设施拆为 EpubZip（ZIP 索引、按需有界解压、CRC）、EpubXml（有界 XML 与包内路径）、EpubDocument（OPF / spine / nav / NCX / XHTML 索引）和 EpubStore（私有栅格图片）。正文转换成统一 TextDocument，翻页和续读不另建一套状态。
- EPUB 目录只保留有内容的、按正文索引排序且不重复的锚点；图片占一个稳定字符锚点，分页按固定显示高度计算。导入先保存原文件和图片，最后写书架元数据，失败清理尚未提交的文件。
- 阅读控制栏只作为 Stack 覆盖层收放；正文视口、padding 和滚动锚点不依赖控制栏显隐，呼出时不得挤动正文。
