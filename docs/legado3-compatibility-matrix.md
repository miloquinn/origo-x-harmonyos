# Legado 3.0 兼容矩阵

本文件只记录可复现证据，不存放原始书源、账号、Cookie 或正文。
源文件用 SHA-256 标识；样本文件保留在外部目录，不进入仓库。

**证据层级必须分开写**，低层不能替代高层：

| 层级 | 能证明什么 | 不能证明什么 |
| --- | --- | --- |
| L2 构建 | ArkTS 类型与资源完整 | 任何运行时行为 |
| L3a 离线契约（Node） | 规则语法可被引擎解析 | HTML 源完全不可测，Node 无 DOMParser |
| L3b 离线契约（Chrome） | 规则在**真实 DOM** 下能产出数据 | 真实站点可用性 |
| L4 在线链路 | 某源在真实网络下可读 | 其他源、其他设备 |

## 记录字段

| 字段 | 说明 |
| --- | --- |
| 样本 | 源文件 SHA-256 前 12 位（不含源名称/URL） |
| 层级 | C1–C5，按 docs/legado3-harmonyos-plan.md §4.3 |
| 类型 | text / audio / image / file / video |
| 离线契约 | 固定桩响应下的结果与失败原因 |
| 在线链路 | 搜索 → 发现 → 详情 → 目录 → 正文 |
| 缓存 | 首次 / 二次 / 断网 / 重启 / 清理后 |
| 登录 | 未登录 / 成功 / 过期 / 退出 |
| 设备 | 模拟器或物理机、API、窗口尺寸 |
| 结论 | 通过 / 失败 / 阻塞；失败必须写具体阶段，禁止只写“不可用” |

## 如何重新生成

数据必须由脚本产出，不允许手写数字：

```sh
# 真实在线链路：唯一能证明“站点能读”的证据
node scripts/verify-legado-live.cjs --corpus <外部源.json> --query 书名 --limit 12
# 单个样本复跑（排查某阶段失败）
node scripts/verify-legado-live.cjs --corpus <外部源.json> --query 书名 --id <样本哈希前 12 位>

# 真实 DOM 环境（推荐）：HTML/CSS/XPath 源只有在这里才可测
node scripts/compatibility-dom-scan.cjs --corpus <外部源.json>

# Node 环境：只能测 JSON / JS 规则，HTML 源记为 environmentBlocked
node scripts/compatibility-scan.cjs --corpus <外部源.json> --action search

# 分层抽样矩阵（样本级证据，可贴进 PR）
node scripts/build-compatibility-matrix.cjs --corpus <外部源.json> --size 30
```

`--corpus` 必须指向仓库外的路径。所有脚本只读、只输出哈希与稳定原因标签，
不输出源名称、URL、Header、Cookie 或规则正文。

## 当前基线（2026-10-25）

语料：`sha256 7498b1c9…0043d`，25,757,012 字节，4,513 条记录 / 4,513 个唯一 `bookSourceUrl`。

层级分布：C1 1992、C2 2213、C3 308、C4 0、C5 0。
该语料只有文本书源，没有 `ruleReview` / `mainJs` / 媒体源。

### L4 在线链路（真实网络，2026-10-25）

**这是唯一能回答“能不能读书”的证据。** 命令：

```sh
# 只测当前在线站点，避免把“站点已关闭”算成引擎失败
node scripts/verify-legado-live.cjs --corpus <外部源.json> --query 三体 \
  --limit 60 --reachable-only --probe-hosts 300
```

它让 headless Chrome 执行与 App 相同的引擎脚本，由 Node 用 curl 发出真实请求
（`--compressed` 解压、多跳转只取最后一个响应头），按 搜索 → 详情 → 目录 → 正文
逐阶段记录，正文要求至少 100 个汉字。

| 抽样 | 探测在线主机 | 样本 | 搜索 | 详情 | 目录 | 正文可读 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 全语料前 25 个（不筛站点） | — | 25 | 0 | 0 | 0 | 0 |
| 在线站点 40 个样本 | 300→180 | 40 | 4 | 3 | 1 | 1 |
| 在线站点 60 个样本 | 300→178 | 60 | 6 | 5 | 1 | **1** |

**关键发现：搜索成功 6 个，但其中 4 个目录为空。** 抽样明细：

| 样本 | 搜索书籍数 | 目录 | 正文 |
| --- | ---: | --- | --- |
| `01f4b9865c61` | 100 | ok | **2260 汉字** |
| `0196c496d3c5` | 100 | empty | — |
| `0230031bdb78` | 50 | empty | — |
| `0459cf692cd9` | 12 | empty | — |
| `0545a7fc778d` | 1 | empty | — |
| `022b3ea71838` | 30 | 未执行 | — |

目录规则本身是标准写法（如 `#list dd a` + `href`），不空说明**站点结构或访问策略已变**，
不是引擎缺少语法。这直接决定下一步方向：**做换源/源更新，而不是继续堆规则语法**。

全语料抽样 0 命中，原因是语料整体陈旧，逐条查证：

- `00059d8f2543`：站点返回 200，但 `/modules/article/search.php` 实测 **404**，搜索路径失效。
- `00117c3203e1`：`curl` 35 `SSL_ERROR_SYSCALL`，站点证书已坏。
- `00191ec49726`：`empty-reply`，站点拒绝连接。
- 多个样本 `403`：站点主动拦截。

### 为什么不能只看离线契约

`907e6cf3b68e` 这类源在离线契约里和大量不可用源无法区分，因为离线桩是固定页面。
离线契约能证明语法，在线链路才能证明可用。两者必须分开记录，不能互相代替。

### L3 真实 DOM 环境（Chrome）

| 结果 | 源数 | 占比 | 含义 |
| --- | ---: | ---: | --- |
| `ok` | **434** | **9.62%** | 规则在真实 DOM 下产出可用的书名与书链 |
| `empty:books` | 2609 | 57.81% | 没有匹配到任何元素 |
| `empty:unusable-books` | 1233 | 27.32% | 匹配到元素但没有书名或书链 |
| `unsupported:webView` | 64 | 1.42% | 声明了 `webView`/`webJs`，后台执行明确拒绝 |
| `needs:digest` | 52 | 1.15% | 需要原生摘要结果才能继续（桩未提供） |
| `missing:javaMember` | 31 | 0.69% | 缺某个 `java.*` 成员 |
| `missing:javaImporter` | 21 | 0.47% | 缺 Java 类导入兼容 |

**重要限制**：`empty` 合计 85%，绝大部分是**固定桩页面没有目标站点结构的元素**，
不代表引擎缺陷。扩充桩页面（覆盖高频 class/id）后，同一语料 `ok` 从 72 升到 199，再升到 434，
说明当前数字仍是**下界**，不是引擎能力上限。

### Node 环境（仅作交叉验证）

`ok 74 / 4513`，其中 4,053 个记为 `environmentBlocked`（缺 DOMParser）。
Node 数字**不能**作为兼容性结论，只能用来快速回归 JSON/JS 规则语法。

### 历次变化（同一语料，同一脚本）

| 日期 | 变更 | Chrome `ok` | 说明 |
| --- | --- | --- | --- |
| 2026-10-24 | 初版（单 JSON 桩） | 72 | 桩类型单一，HTML 源基本全空 |
| 2026-10-24 | 补齐 CSS 索引/排除/区间/`||` 语法 | 199 | `querySelectorAll` 无效选择器错误全部消失 |
| 2026-10-25 | 桩覆盖高频 class/id | **434** | 桩更接近真实页面结构 |

## 已修复的真实引擎缺口（有语料证据）

| 缺口 | 证据 | 修复位置 |
| --- | --- | --- |
| `java.getString` / `getStringList` / `getElement(s)` 缺失（590 个源使用 `getString`） | 语料统计 + 离线契约 | `engine/legado-java.js` |
| `java.md5Encode` 缺失（550 个源使用） | 同上 | 同上 |
| `java.encodeURI` 缺失 | 3 个源直接失败 | 同上；**按 `java.net.URLEncoder` 语义，空格转 `+`** |
| `java.HMacHex` 缺失 | 2 个源失败 | 同上；**参数顺序是 `(data, algorithm, key)`** |
| `toNumChapter` 语义 | 未实现 | 同上；**返回“第12章”字符串，不是数字** |
| CSS 的选择器 `!排除`、`.`筛选、`:`区间、`[]`区间、`||`备选 | `querySelectorAll: 'tr!0' is not a valid selector` 等 1000+ 次 | `engine/legado-css.js` |
| `@JSon:` 前缀未识别（36 个源使用） | 被当作 CSS 选择器 | `engine/legado-json.js` |
| JSONPath 递归下降 `$..key`、`&&` 组合 | 语料广泛使用 | 同上 |

## Java 兼容子集：按真实使用量排序

统计口径：4,513 个源中，规则文本里出现 `java.<API>` 的源数量。

| API | 使用源数 | 状态 |
| --- | ---: | --- |
| `java.ajax` | 870 | 已实现 |
| `java.get` | 714 | 已实现 |
| `java.put` | 666 | 已实现 |
| `java.getString` | 590 | 已实现（2026-10-24） |
| `java.md5Encode` | 550 | 已实现（2026-10-24） |
| `java.base64DecodeToByteArray` | 260 | 已实现 |
| `java.timeFormat` | 251 | 已实现 |
| `java.log` | 172 | 已实现 |
| `java.aesBase64DecodeToString` | 153 | 未实现（可走 `createSymmetricCrypto`） |
| `java.encodeURI` | 70 | 已实现（2026-10-24） |
| `java.getElements` | 66 | 已实现 |
| `java.getElement` | 55 | 已实现 |
| `java.base64Decode` | 51 | 已实现 |
| `java.setContent` | 39 | 未实现 |
| `java.getStringList` | 35 | 已实现 |
| `java.util` | 25 | 未实现 |
| `java.getCookie` | 24 | 已实现 |
| `java.toNumChapter` | 23 | 已实现（2026-10-24） |
| `java.getZipStringContent` | 21 | 未实现 |
| `java.HMacHex` | 16 | 已实现 |
| `java.base64Encode` | 14 | 已实现 |

共 45 个不同 `java.*` API 被使用。顺序按“可解锁源数”而非出现频次决定，
且必须保持通用语义，**禁止按站点名或域名分支**。

## 代码位置与维护约束

| 文件 | 职责 | 约束 |
| --- | --- | --- |
| `engine/legado-css.js` | CSS 选择器语法（索引、排除、区间、备选） | 纯函数，不碰网络；`tests/legado-css-rules.test.cjs` |
| `engine/legado-json.js` | JSONPath 子集与规则组合 | 同上 |
| `engine/legado-java.js` | `java.*` 兼容子集 | 语义以 Reader `JsExtensions`/`AnalyzeRule` 为准 |
| `engine/legado-explore.js` / `legado-login.js` | 发现与登录扩展 | — |
| `legado-runtime.js` | 旧解释器，**P2 完成后整体删除** | 受行数预算约束，只减不增 |

新增引擎模块必须登记到 `scripts/engine-scripts.cjs` 的 `ENGINE_SCRIPTS`
并在 `legado-runtime.html` 中加载。`tests/architecture-guard.test.cjs` 会强制检查这一点
（历史上漏加载曾导致所有 JSON 规则返回空）。

## 尚未覆盖的证据

- **在线链路的规模**：只有 12 个在线源抽样，不足以判断整体可用率。
  需要在更大样本上重复，并按 C1–C5 分别统计。
- **单源深验证**：`verify-legado.cjs`（Node 全链路，含多章正文哈希）尚未对通过源执行。
- **缓存 / 登录 / 设备**：全部待填。当前无连接设备（`hdc list targets` 为空）。
- **C4 / C5**：该语料无媒体源、无 `ruleReview`/`mainJs`，需另找语料。
- **`unknown:*` 归因**：约 2% 的错误尚未映射到具体原因，需逐条排查后补进 `REASONS` 表。

## 填写规则

- 先复现失败，再修改规则引擎；同一失败在旧解释器与新引擎上的结果分别记录。
- 通过项必须附命令、时间、设备与脱敏日志位置；不得用构建成功代替真实链路。
- 原因标签由 `scripts/compatibility-scan.cjs` 的 `reasonOf` 定义。新增引擎拒绝必须同时登记，
  否则会显示成 `unknown:<hash>`，等于丢失归因。
- **改写历史数字时必须保留旧值并注明日期**，否则无法判断是引擎变好还是夹具变松。
