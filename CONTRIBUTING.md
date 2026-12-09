# 参与贡献（Contributing）

感谢你关注并为 **元知（Origo X · 鸿蒙原生开源版）** 贡献代码或文档！

## 开发约定

1. **遵循分层边界**：详见 [ARCHITECTURE.md](ARCHITECTURE.md)。
   - `features/*` 只能依赖 `core/*` 与 `app/*`，禁止 feature 之间互相 import。
   - `core/*` 禁止反向依赖 `features/*`、`app/*`、`pages/*` 或 `entryability/*`。
   - 新组件统一使用 ArkUI V2 装饰器（`@ComponentV2`、`@Local`、`@Param`、`@ObservedV2`、`@Trace`），颜色/间距/字体大小统一引用 `core/theme/Tokens.ets`。
2. **保持开源边界干净**：
   - 严禁提交签名证书（`*.p12`、`*.p7b`、`*.cer`）、密码、密钥、个人路径或第三方未授权书源内容。
   - 严禁向 `build-profile.json5` 写入真实签名凭据。
3. **提交前必跑检查**：
   ```bash
   node scripts/release-contracts.cjs --write
   node scripts/check-oss-hygiene.cjs
   node scripts/check-architecture.cjs
   node --test tests/*.test.cjs
   ```
   若修改了 ArkTS 代码，请同时执行 `hvigorw assembleHap --no-daemon` 确认可正常编译。

## 许可协议与 CLA

- 本开源仓库源代码遵循 [GNU AGPLv3](LICENSE) 开源协议。
- 为使社区贡献能够同时合规用于 **GNU AGPLv3 开源版** 与 **元知官方应用商店发行版**，提交 Pull Request 前需阅读并同意贡献者许可协议 [CLA.md](CLA.md)（在 PR 描述中勾选 CLA 确认框，或在 PR 下评论 `I have read the CLA Document and I hereby sign the CLA`）。
