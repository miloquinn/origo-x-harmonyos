# Origo X HarmonyOS UI 设计指南

本文件定义元知（Origo X）鸿蒙原生版（ArkTS / Stage 模型，minSdk API 21，target API 26）的共享 UI 原则、玻璃材质边界与组件索引，对齐 Flutter 版 [DESIGN.md](../origo-x/DESIGN.md) 的语义，同时坚持 HarmonyOS 原生交互与系统组件优先。

## 设计原则

1. **内容实底，浮层玻璃**：书封、正文、内容列表与设置项主体一律保持实底（`Palette.surface` / `Palette.bg`），清晰可读；仅浮在内容之上的 chrome（TabBar、滚动后顶栏/标题栏、多选或主操作底条、阅读器上下浮层、半模态与悬浮按钮）使用材质。
2. **三级材质降级（统一由 `GlassKit` 解析）**：
   - **API 26+ 且支持沉浸材质**：`uiMaterial.ImmersiveMaterial`（系统光感材质）。
   - **API 21–25 或不支持沉浸材质**：`BlurStyle` 系统模糊 + 中性兜底色。
   - **关闭玻璃或降级兜底**：`BlurStyle.NONE` + 实底 `Palette.surface`。
   - 玻璃档位保持 `thin`（纤细）/ `regular`（标准）/ `thick`（厚实）与开关偏好，不新增重复配方；页面禁止直接手写模糊参数或各自判定 API 版本。
3. **一种交互只有一套共享入口**：
   - 二级页面统一使用 `AppPage`（`NavDestination` + `BarStyle.STACK` 浮动模糊标题栏 + 自动安全区与内容限宽）。
   - 一级根 Tab 页统一使用 `TabPageHeader`（大标题 + 右侧操作槽位）。
   - 确认对话框统一使用 `AppConfirm`；瞬时提示与带「撤销」操作提示统一使用 `AppFeedback`；异步加载/空/部分成功/失败/离线统一使用 `AsyncStateView` / `EmptyStateCard`；半模态统一使用 `NativeUI.sheetOptions` / `compactSheetOptions`。
4. **现代与克制布局**：`16/24vp` 栅格留白，`20vp` 卡片圆角，`28vp` 半模态圆角；宽屏（宽度 ≥ `600vp` 且横屏）切换左侧竖向导航并保持内容区限宽居中。严禁添加无实际信息价值的装饰性英文标签或假状态指示。
5. **模块预算与稳定边界**：`pages`、`features`、`core/theme`、`core/widgets` 纳入 `scripts/check-architecture.cjs` 400 行文件预算；新页面与新组件应保持单文件 ≤ 300 行。所有持久化键名与用户数据保持向后兼容，不随意升级 `compatibleSdkVersion`。

## 共享组件索引

| 范围 | 入口文件 | 说明 |
| --- | --- | --- |
| 颜色与尺度令牌 | `core/theme/{Palette,Metrics,ReaderTokens,Tokens}.ets` | 系统明暗自适应色彩与尺寸常量 |
| 玻璃材质与修饰器 | `core/theme/{GlassPolicy,GlassKit,GlassModifiers,NativeUI}.ets` | 三级降级、档位解析、Tab/Header/Bar/Panel 修饰器 |
| 响应式断点 | `core/theme/ResponsiveLayout.ets` | `inset`、`shelfColumns`、`isWideLayout`、`sheetHeight` |
| 页面骨架 | `core/widgets/page/{AppPage,TabPageHeader}.ets` | 二级页统一标题栏与安全区；一级页大标题头 |
| 玻璃容器 | `core/widgets/glass/{GlassBar,GlassIconButton,GlassPill}.ets` | 底部操作条、圆形图标按钮、筛选胶囊 |
| 反馈与状态 | `core/widgets/feedback/{AppFeedback,AppConfirm,AsyncStateView}.ets` | `HdsSnackBar` + Toast 回退、确认弹窗、五态视图 |
| 分组列表与分段 | `core/widgets/list/{SettingsGroup,SettingsRow,SettingsToggleRow,SectionHeader,SegmentedControl}.ets` | 卡片分组设置项与分段选择器 |
| 书籍封面 | `core/widgets/book/{BookCover,DefaultCoverStyle}.ets` | 实底封面与默认封面配色 |

## 与 Flutter 参考指南的对照

- 全局设计原则：[origo-x/DESIGN.md](../origo-x/DESIGN.md)
- 首页与导航结构：[origo-x/docs/home-navigation.md](../origo-x/docs/home-navigation.md)
- 玻璃材质策略：[origo-x/docs/glass-material.md](../origo-x/docs/glass-material.md)
- 半模态与弹窗规范：[origo-x/docs/bottom-sheets.md](../origo-x/docs/bottom-sheets.md)
