# Legado 通用书源兼容

发现 → 书源管理可以从系统文件选择器导入原始 Legado JSON，也可以输入 JSON URL。
单次最多 64 个、文件最多 8 MiB，单个定义最多 2 MiB。已有源按 `bookSourceUrl` 更新且保留启停状态；
数组导入只规范化 JSON 表示，不改写脚本和规则字段。大合集须先选取要使用的源。

## 发现（探索）页

- 发现页默认显示发现内容；搜索只由顶栏按钮进入，返回后回到分类浏览，不再使用「搜索 / 发现」分段页签。
  发现列出带 `exploreUrl` 的启用书源（ORSP 源无发现能力）。
- 发现结果按书源声明的标题分组：一级原生 Tabs 展示分组，二级 Tabs 只展示当前组分类；
  无分组书源只显示一排分类，「全部分类」入口位于一级栏右侧，弹层可跨组筛选。
- 分类解析与 Legado 一致：`<js>`/`@js:` 脚本求值（可走完整宿主桥接）、JSON 数组、`{"标题":"url"}` 对象映射、`标题::URL&&…` 文本四种形态；
  空标题/空 URL 条目（Legado 用作分组头/占位）被过滤，去重后上限 500，原始条目上限 2000。
- 列表请求用分类 URL 走与搜索相同的请求模板（`{{page}}`、`{page}`、`{{(page-1)*N}}`、`<,>` 页选），
  规则取 `ruleExplore`，其 `bookList` 为空时整体回退 `ruleSearch`（对齐 Legado BookList 语义）；
  `bookList` 的 `-`/`+` 前缀（倒序/原序）与 Legado 一致，`nextUrl` 为可选扩展。
- 书源脚本的 toast 提示（如"番茄登录已过期"）作为非阻塞提示行显示，不失败请求。
- 分类结果复用搜索结果行与详情/目录/离线保存链路；书籍上下文契约与搜索结果一致。

## 实现边界

- 保留 ORSP 请求和书架/排版/离线保存；`SourceApi` 按书源格式路由。
- 通用解释器在系统 ArkWeb 的本地页面运行。应用层 ArkTS 不使用动态 eval。
- 支持基础 JSONPath、DOM CSS/XPath、常用 Legado class/tag/id 选择器、JS、规则串接、模板和正则替换。
  这不是完整 JSONPath/JVM/Jsoup 的替代实现；复杂选择器须用样本补充契约测试。
- 请求支持模板、页码、POST/body/headers、响应编码、重定向及目录/正文分页。
- 任意带 type 的 `data:` 请求都返回原始字节的 hex；无 type 的 HTTP URL 包装按 Flutter 契约解包。
  不识别特定 type 值或站点域名。
- `java.ajax` 等同步脚本调用通过已完成调用记录重放；捕获挂起的源也会在外层恢复。
  时间/随机数在单次操作内固定，非确定性请求顺序会明确报错，避免重复 POST。
- `cookieGet` 在运行时内做读取缓存：任何 request/cookieSet/cookieRemove 完成即失效。
  这保证逐章读 Cookie 的源（如书山逐章拼 session）不再按章产生桥接往返
  （修复前 2000+ 章目录会撞 512 次宿主调用上限；修复后实测 4357 章目录可拉全），
  且重放确定性不变——每次读取仍精确反映该重放位置的 Cookie 罐状态。
- 请求超时尊重书源自带 `timeout`（钳制 1s–300s），未提供时默认读超时 60s
  （聚合源服务端构建几千章目录可能超过旧固定 20s）。
- 书籍 `intro` 按 Legado HtmlFormatter 语义做轻量清洗（块级标签转行、常见实体解码）。
- 编码、常用 AES/DES 加解密、digest、Cookie、source/cache/book/chapter 变量通过统一宿主接口。
- 每次操作重建浏览器上下文；Cookie、书籍/章节变量和加密会话按书源/书籍/章节隔离。
  会话使用独立 Asset Store 密钥及 AES-GCM 保存，不进入 Origo 账号凭据或 ZIP 备份。
  移除书源同时清除该源的持久会话及内存状态，清除失败时保留书源并提示错误。
  目录共享一份书籍上下文，各章只保存自己的规则数据，避免长目录重复复制简介和变量。
- 原始 `loginUi` 首个表单的 text/password 字段与按钮直接使用原生控件，执行原按钮 action 和 `loginUrl` 脚本。
  不执行后续注册/设置动作，不将书源密码用于开元账号；离开表单清空输入，密码不回显于反馈。
- 不实现登录/验证码浏览器、播放器、购买动作和完整 Java Packages；相关请求明确返回未支持。
- 未登录/规则错误返回疑似未解码的长 Base64 正文时明确报错，不显示或保存为正常章节。

## 可复现验证

本地回归：

```sh
node scripts/release-contracts.cjs --write
node --test tests/*.test.cjs
node scripts/check-architecture.cjs
node scripts/audit-legado-corpus.cjs '/path/to/legado-sources' --json
source env.sh
hvigorw assembleHap --no-daemon
hvigorw assembleHap -p module=entry@ohosTest --no-daemon
```

语料审计只读取外部 JSON，输出源数量、字段命中、规则特征和文件 SHA-256；
不输出源名称、URL、Header、Cookie、规则正文或账号。原始第三方源不进入仓库。

原始源的脚本/网络验证（不打包源，不修改源，不使用私用账号）：

```sh
node scripts/verify-legado.cjs --source '/path/to/legado-sources/sample.json' --query '狂人日记' --chapters 2
# 发现链路：分类 → 列表 → 详情 → 目录 → 正文（--explore 取分类下标）
node scripts/verify-legado.cjs --source '/path/to/legado-sources/sample.json' --explore 2 --chapters 1
```

验证宿主的设备码须与真机格式一致（16 位十六进制随机标识，本机稳定）。
2026-10-15 教训：旧版脚本发送字面量 `origo-harmonyos-verification`，书山正文接口的反伪造
校验将其标记为"伪造设备码"并连带账号进入设备异常状态（错误码 1004），需源作者手动解封。
不要向书源服务器发送任何明显合成格式的设备/账号标识。

原生集成使用生产 `LegadoRuntimeHost`、NetworkKit、CryptoArchitectureKit 和 SourceDownload。
测试 HAP 单独编译，因此测试窗口挂载同一生产组件，避免跨模块 singleton 假共享。
测试通过生产同意方法挂载脚本环境，结束恢复此前同意状态，保存书籍使用隔离书库并清理。

```sh
node tests/legado-fixture.cjs '/path/to/legado-sources/sample.json'
hdc rport tcp:8788 tcp:8788
hdc shell aa test -b com.origox.harmonyos -m entry_test -s unittest OpenHarmonyTestRunner -s class LegadoNativeIntegration -s timeout 180000 -w 240
```

加 `-s legado_live true -s source_url http://127.0.0.1:8788/original.json -s live_query 狂人日记`
启用原始源在线验收。短本（30 章以内）完成整本离线保存与重载；不购买付费章节。
模拟器默认 5 秒测试超时不适用于真实网络，必须显式传 timeout。
测试窗口使用独立的 Preferences 目录，不能假设它能直接读取正式入口的登录状态。
认证测试使用用户授权的会话；账号不打包进应用或测试 HAP。
可用 `-s live_session_file` 显式导入 `{key,encrypted}` 的原生 AES-GCM 会话记录，测试核对源标识、
验证密文结构，结束恢复原测试存储。文件通过 `hdc file send -b com.origox.harmonyos` 进入测试应用的沙箱，
内容仅为密文；测试后移除临时文件。正式入口的会话文件保持不变。
脚本验证器可用 `--login-info-stdin` 接收原表单字段 JSON，并执行首个原始登录按钮；不要在命令行传密码。
`--start-chapter 1` 可以越过短版权页，正文验收仍要求至少 100 个汉字。

## 验收记录

原始书山 5.65 文件 SHA-256：`a327817856d23f2618e27bf803649c9ecc6812628a0f0d5cf0cf34fdbd91a9b1`。
2026-10-14 实测记录：

- Node 全量回归：166/166 通过，0 跳过。包括真实 Chrome DOM、同步重放、变量隔离、原生控制流取消/超时/提交回滚、会话加密和 ORSP 回归。
- HarmonyOS 7 / API 26 Mate 90 Pro 模拟器：`LegadoNativeIntegration` 2/2 通过。
  使用生产组件验证真实 NetworkKit 请求、XPath/CSS/旧 class 选择器、原生 AES、通用表单登录、清空内存后的加密状态恢复，以及完整两章保存后取消网络、重载离线正文。
- 正式入口已通过系统 UI 导入原始书山定义，并持久化为一个可启用的书源。
- 原始书山匿名实测搜索返回 531/574 条结果（服务器动态变化），详情与 13 章目录正常。
  匿名 `/content` 返回高熵 Base64 字符形态的数据，包含内部 padding，原规则不解码；原源密钥提供方同时提示未登录。
  已增加强正文及离线一致性检查，先前仅有 HTTP 成功和非空字符串的结果不计为正文通过。
- 用户明确授权使用本地已有书山测试账号后，正式入口的原生表单执行原按钮，源返回会员登录成功；会话加密保存。
- 正式应用实测搜索 574 条结果 → 《狂人日记》详情 → 15 章目录 → 全部 15 章保存完成。
  强制退出应用再启动，从书架打开本地书籍，版权页和中文正文正常显示。
  重启后首个正文段落前 40 字 SHA-256：`2b50a0c19edc684b992ad5723ef92f1604cbfbb5f8dd619c8fb72a670454cdc9`。
- 同一原始规则的独立脚本验证在认证后读到 4,908 字符、4,088 汉字的正文。
- 加入原始书山在线验收的原生套件：3/3 通过（0 错误、0 跳过）。
  认证会话下搜索 574 条结果，读取 13 章版本的详情、目录和正文，全部 13 章保存后关闭下载 API，
  重新初始化书库并读取 603 个本地段落；选定正文段落前 40 字在线及离线 SHA-256 均为
  `9c4c06203e44b2ac1a98881c3739b89c152ca44015146902a9b9c6c9a359b2cf`。
  没有修改源规则、猜测解密格式或绕过登录；没有将账号写入代码和日志。物理设备尚未测试。

## 验收记录 2026-10-15（发现页）

原始书山 5.65 文件 SHA-256 保持 `a3278178…fdbd91a9b1` 不变。

- Node 回归 177/177 通过、0 跳过（新增：分类三种形态、宿主桥接分类脚本、ruleExplore 回退与页模板、
  `-/+` 列表前缀、列表 toast 透传、cookie 读取缓存契约、发现模型校验、intro 清洗、短拒绝话术守卫）。
- 在线（验证宿主，已改为同构设备码）：书山原始源 `exploreKinds` 解析出 215 个分类（含番茄登录态提示透传），
  发现列表 30 本/页 hasMore 正常；**cookie 读取缓存修复后 2033/1934/1184/4357 章的番茄长书目录全部可拉全**
  （修复前宿主与应用同样会撞 512 次桥接上限）。
- API 26 Mate 90 Pro 模拟器原生套件 14 项：13 过 1 错。新增合成用例
  `realArkWebExploreKindsAndExploreList` 通过；新增在线用例 `originalShushanExploreKindsAndList` 通过；
  唯一失败为 `originalShushanSearchDetailCatalogAndText` 的正文阶段——当天账号处于设备异常封禁态（见下），
  属会话态而非回归；该用例 2026-10-14 已在认证会话下完整通过。
- 正式入口 UI 验收（未登录态登录提示正确显示）：发现 → 发现模式 → 书山自动选中 → 215 分类 chips
  （内部滚动收纳，结果紧随其下）→ 个性推荐自动加载 30 本 → 结果行封面/书名/作者/来源正常 →
  点开《凡戒窃灵》（番茄）→ 详情完整 → 目录 **1456 章**加载成功 → 在线阅读第一章正文完整可读
  （作者解封设备异常后，应用自身十六进制设备码通过正文校验）。
- 事故记录：验证宿主旧设备码字面量触发书山反伪造（"伪造设备码，已永久封禁"，登录报 1004 账户被封禁），
  用户联系源作者于当日解封；验证脚本已改为 `~/.origo/verify-device-id` 同构设备码；
  应用侧新增短拒绝话术守卫，服务器封禁/付费提示不再被渲染为章节正文。

## 验收记录 2026-10-21（在线详情页）

- `node --test tests/*.test.cjs` 205/205；架构护栏 PASS（106 个 ETS 文件、133 个源函数，2 个预算存量白名单）；
  release contract 校验 291 个字段；debug HAP 构建与 `hdc install -r` 保数据安装成功。
- 真机（127.0.0.1:5555）书山聚合 →《窃凡》：详情返回 1474 章，目录半模态可打开；
  「加入书架 / 阅读」悬浮栏在目录加载后正确启用，阅读打开第 1 章在线预览。
- 简介投影为干净正文，信息、来源与版权、补充信息卡片完整；滚动到底部时内容从悬浮按钮下方穿过，
  末尾说明与操作栏之间保留手势区安全间距。
- 为不向用户的真实书库写入 1474 章，本次未执行加入书架；整本保存链路沿用此前已验收的实现。

## 验收记录 2026-10-22（全屏在线阅读）

- 详情页移除半屏预览：未入架书籍的「阅读」和目录选章都进入独立全屏 `NavDestination`，与本地阅读共用
  `ReaderSession` 的排版、字号、三种翻页方式和 MeasureUtils 分页；章末点按/滑动可继续相邻章节。
- 模拟器（127.0.0.1:5555，书山聚合《窃凡》，未加入书架）验证：第 1 章正文完整显示；目录 1474 章中选第 2 章
  立即切换；下一章、上一章、水平翻页、章末进入下一章、章首回到上一章末页、滚动模式、设置弹层和返回详情均正常；
  滚动后返回再进入恢复到第 3 章相同段落。阅读位置保存在独立 Preferences，不写入书库。
- 详情页已加载的 1474 章目录随路由传入阅读页，避免重复请求；该优化版本的 HAP 构建、模型回归、架构护栏和
  release contract 均通过，并已保数据安装。最终设备复验未完成：模拟器重启后停留在带密码的锁屏，
  `aa start` 返回 10106102（开发者模式下无法自动解锁），应用无法启动；在不输入锁屏密码或清数据的前提下
  无法继续复核。该优化由模型用例覆盖（传入目录时 `catalog()` 调用为 0），全屏阅读本身已在此之前完成上述设备验收。
- `node --test tests/*.test.cjs` 205/205；架构护栏 PASS（110 个 ETS 文件、142 个源函数）；
  release contract 291 个字段。为保留用户书库，未执行加入书架。
