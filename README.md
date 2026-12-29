<p align="center">
  <img src="./docs/images/icon.png" width="104" height="104" alt="ClashOv 应用图标">
</p>

<h1 align="center">ClashOv</h1>

<p align="center">
  基于 Mihomo 的原生 macOS 代理客户端<br>
  管理订阅、切换节点，查看每条连接命中的规则和实际链路。
</p>

<p align="center">
  <a href="https://github.com/zAura-xec/ClashOv/releases/download/v0.2.10/ClashOv-0.2.10-arm64.dmg"><strong>下载 v0.2.10 · Apple Silicon</strong></a> &nbsp;·&nbsp;
  <a href="https://github.com/zAura-xec/ClashOv/releases/latest">更新说明</a> &nbsp;·&nbsp;
  <a href="#快速上手">快速上手</a> &nbsp;·&nbsp;
  <a href="#常见问题">常见问题</a> &nbsp;·&nbsp;
  <a href="https://github.com/zAura-xec/ClashOv/issues">反馈问题</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./docs/images/overview-dark.jpg">
    <img src="./docs/images/overview.jpg" width="100%" alt="ClashOv 概览，显示当前节点、实时流量、代理开关和活跃连接">
  </picture>
</p>

<p align="center">
  <a href="./docs/images/overview.jpg">浅色概览</a> ·
  <a href="./docs/images/overview-dark.jpg">深色概览</a> ·
  <a href="./docs/images/nodes.jpg">代理节点</a> ·
  <a href="./docs/images/routing.jpg">域名与分流</a>
  <br><sub>截图来自本机 SwiftUI 界面，节点、连接和流量均为示例数据。</sub>
</p>

## 快速上手

**系统要求**　macOS 14 或更高版本。当前 DMG 仅适用于 Apple 芯片（M 系列）Mac。可在苹果菜单的「关于本机」中查看芯片型号。

**开始前**　应用已内置 Mihomo 内核。请自行准备可信的 Mihomo YAML 配置文件或订阅链接。首次启动使用「本地直连」，不附带代理节点。

### 1. 安装应用

打开 [ClashOv-0.2.10-arm64.dmg](https://github.com/zAura-xec/ClashOv/releases/download/v0.2.10/ClashOv-0.2.10-arm64.dmg)，将 **ClashOv** 拖入 **Applications（应用程序）**，然后从「应用程序」启动。

> [!IMPORTANT]
> v0.2.10 使用本地签名，未经 Apple 公证。请从本仓库下载，并在[发布页](https://github.com/zAura-xec/ClashOv/releases/tag/v0.2.10)核对 SHA-256。升级前请先关闭系统代理和 TUN，按 ⌘Q 退出旧版，再替换应用。已有订阅可以保留。

### 2. 导入并启用配置

在侧栏打开 **订阅管理**，选择一种方式。

| 你已有的内容 | 操作 |
| --- | --- |
| 订阅链接 | 点击「导入订阅」，粘贴链接，点击「下载并校验」 |
| 本地 YAML 文件 | 点击「打开本地 YAML」，选择配置文件 |

导入成功后，点击新配置上的 **使用配置**，确认右上角显示「使用中」。进入 **代理节点**，在顶部选择代理组。手动选择组支持点击节点切换，蓝色卡片表示当前节点。

### 3. 让应用流量进入代理

回到 **概览 → 快捷控制**。初次使用建议选择 **规则**，再根据需要打开一个开关。

| 使用场景 | 建议开启 | 工作方式 |
| --- | --- | --- |
| 浏览器及遵循 macOS 代理设置的应用 | 系统代理 | 在当前网络上设置 HTTP、HTTPS 和 SOCKS 代理 |
| 终端、游戏、UDP 或忽略系统代理的应用 | TUN 模式 | 通过虚拟网卡接管进入隧道的流量 |

首次开启或升级后若提示安装网络服务，点击 **打开安装器**，在 macOS 安装器中完成授权。回到 ClashOv，等待「服务已就绪」，再打开所需开关。网络服务随应用提供，无需另外下载。

### 4. 验证分流

打开一个新网页，在 **连接** 中搜索目标域名，查看「命中规则」和「链路」。如果链路显示 `DIRECT`，说明这条连接走直连。在规则模式下，这是部分网站的预期结果。

**内核显示「运行中」只表示 Mihomo 已启动。** 如果连接列表始终为空，请先检查系统代理或 TUN 是否已开启。

## 日常使用

- **切换模式**　「规则」按配置分流，「全局」使用 GLOBAL 组当前选择的出口，「直连」让流量直接访问目标。模式决定流量进入内核后的去向。
- **选择节点**　在「代理节点」中搜索、整组测速、按延迟排序或隐藏超时节点。切换节点后，已有长连接可能继续使用旧出口。需要立即切换时，可在「连接」中断开指定连接后重新访问。
- **更新订阅**　远程订阅默认每 24 小时更新。点击「更新」可立即刷新，在「编辑 YAML」中可调整间隔或改为手动更新。剩余流量和到期日取决于订阅服务返回的信息。
- **菜单栏控制**　关闭窗口后，仍可从菜单栏查看速率、切换系统代理或 TUN。点击 Dock 图标或在应用内按 ⌘0 可重新打开主窗口。按 ⌘Q 完全退出。

| 代理节点 | 域名与分流 |
| --- | --- |
| [![代理组横栏、选中的蓝色节点卡片和延迟结果](./docs/images/nodes.jpg)](./docs/images/nodes.jpg) | [![设置中的 DNS 劫持、Fake-IP 和域名嗅探开关](./docs/images/routing.jpg)](./docs/images/routing.jpg) |

### DNS 和域名识别

大多数情况下可以保留 **设置 → 域名与分流** 的默认值。调整 DNS 劫持或 Fake-IP 前，请先关闭 TUN。

| 选项 | 默认 | 作用 |
| --- | --- | --- |
| DNS 劫持 | 开启 | 将进入 TUN 的普通 DNS 查询交给主内核，供域名规则匹配 |
| Fake-IP | 关闭 | 默认使用真实 IP（Redir-Host）。开启后使用虚拟地址映射域名，需要先开启 DNS 劫持 |
| 域名嗅探 | 开启 | 从 HTTP、TLS 和部分 QUIC 握手中补充识别域名 |

## 常见问题

<details>
<summary><strong>导入成功后，为什么没有可选节点？</strong></summary>

确认新配置标记为「使用中」，且概览显示内核正在运行。应用自带的「本地直连」只提供直连和拒绝选项。若只看到自动选择组，请检查订阅是否包含支持手动切换的代理组。

</details>

<details>
<summary><strong>为什么浏览器能用代理，终端却不走代理？</strong></summary>

部分命令行工具忽略 macOS 系统代理。可以开启 TUN，或为工具单独指定代理。例如，仅让一次请求使用默认混合端口。

```sh
curl --proxy http://127.0.0.1:7897 -I https://github.com
```

如果修改过端口，请使用「设置 → 内核管理」中显示的值。避免同时开启多个接管默认路由的 VPN。

</details>

<details>
<summary><strong>为什么连接只显示 IP，或命中了 MATCH？</strong></summary>

`MATCH` 通常是配置末尾的兜底规则。先检查「规则」中的匹配顺序，再确认 DNS 劫持和域名嗅探已开启。重新建立连接后查看链路。应用自带的加密 DNS、加密的 TLS 握手信息、共享 IP 和旧缓存都可能影响识别。

</details>

<details>
<summary><strong>升级后为什么要重新安装网络服务？</strong></summary>

服务会校验客户端签名。新版与已安装的服务不匹配时，请在「设置 → 网络服务」按提示覆盖安装。管理员密码由 macOS 安装器处理，ClashOv 不读取或保存密码。

</details>

<details>
<summary><strong>异常退出后无法联网，怎么恢复？</strong></summary>

重新打开 ClashOv，关闭 TUN，在「设置 → 系统代理」点击「恢复原代理」。如果更换了 Wi-Fi 或有线网络，请检查原网络的代理设置。卸载前也请先恢复代理，详见[网络服务与卸载](./docs/maintenance.md#卸载)。

</details>

## 反馈与开发

提交 [Issue](https://github.com/zAura-xec/ClashOv/issues/new) 时，请附上 macOS 版本、芯片型号、ClashOv 版本、所用模式和复现步骤。**请勿上传完整订阅链接、配置文件、密钥或未经脱敏的日志。**

- [从源码构建、运行测试与打包 DMG](./docs/maintenance.md#从源码构建)
- [配置文件位置与网络服务原理](./docs/maintenance.md#配置与隐私)
- [历史版本与更新说明](https://github.com/zAura-xec/ClashOv/releases)

## 致谢

ClashOv 使用 SwiftUI 和 AppKit 构建，参考了 [Clash Verge Rev](https://github.com/clash-verge-rev/clash-verge-rev) 的配置管理与 TUN 设计。感谢 [Mihomo](https://github.com/MetaCubeX/mihomo/tree/v1.19.35) 提供代理内核、[Yams](https://github.com/jpsim/Yams) 提供 YAML 解析能力，以及 [MetaCubeX](https://github.com/MetaCubeX/meta-rules-dat) 维护 GeoIP 数据。
