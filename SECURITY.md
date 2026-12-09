# 安全政策（Security Policy）

## 报告安全漏洞

如果你在 **元知（Origo X · 鸿蒙开源版）** 中发现了安全漏洞（例如 ZIP 路径穿越、WebDAV 凭据存储风险、Legado 脚本沙箱逃逸或 XSS/任意文件读取等）：

- **请勿直接在公开 Issue 中披露可利用的漏洞细节或敏感凭据**。
- 请优先使用 GitHub 仓库的 **Security Advisories（Private vulnerability reporting）** 私密提交漏洞报告，或先通过 Issue 请求建立私密沟通渠道。
- 请尽量提供复现步骤、受影响的文件/模块与预期修复建议。

## 开源安全基线

本仓库通过 `scripts/check-oss-hygiene.cjs` 与 `tests/oss-hygiene.test.cjs` 持续校验仓库内不包含任何签名材料、密钥、个人路径或私有服务接口。
