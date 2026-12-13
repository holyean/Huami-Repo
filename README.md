# Huami-Repo

[![同步状态](https://github.com/holyean/Huami-Repo/actions/workflows/huami.yml/badge.svg)](https://github.com/holyean/Huami-Repo/actions/workflows/huami.yml)

[huami1314](https://github.com/huami1314) 公开发布的非官方 IPA 订阅。安装包从原项目的 GitHub Releases 下载，本仓库只维护索引。

## 在 LCSign 中添加

打开「软件源」，选择添加，粘贴下方地址并保存。读取这份公开订阅无需填写 GitHub 令牌。

```text
https://raw.githubusercontent.com/holyean/Huami-Repo/main/source.json
```

[查看软件源 JSON](https://raw.githubusercontent.com/holyean/Huami-Repo/main/source.json) · [浏览全部项目及插件](projects.md) · [复制各项目的发布页地址](releases.txt)

## 收录和更新

- 每 6 小时检查一次公开仓库，包括 Fork。也可在 [Actions](https://github.com/holyean/Huami-Repo/actions/workflows/huami.yml) 中选择 **Run workflow** 手动刷新。
- 检查各仓库最近 20 条发布中的首个正式版。每个项目最多收录一个不超过 200 MiB 的 IPA，优先选文件名与版本标签匹配的未签名包。
- TIPA、DEB 和 dylib 请从项目清单进入原发布页查看。只有源码或仅在其他渠道发布的项目不会出现在 IPA 订阅里。
- 版本与 Bundle ID 取自安装包。生成索引时会核对上游提供的 SHA-256 摘要。安装前请查看项目说明和设备兼容条件。
