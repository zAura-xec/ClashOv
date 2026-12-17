# ClashOv for macOS

SwiftUI、AppKit、Charts 和 SystemConfiguration 实现的原生桌面客户端，面向 macOS 14+。参考 [Clash Verge Rev](https://github.com/clash-verge-rev/clash-verge-rev/tree/2966dd5) 的内核管理、订阅更新、代理恢复及菜单栏交互。

## 本地构建

使用完整 Xcode 和 Swift 5.10 以上工具链。本次验证环境为 Apple Silicon、Swift 6.4.4。Xcode 可直接打开 Package.swift 编辑和运行测试。需要实际使用内置内核和 URL Scheme 时，运行打包后的应用。

```sh
Scripts/core.sh
swift test
Scripts/build.sh
open dist/ClashOv.app
```

构建脚本按本机架构下载 [Mihomo v1.19.35](https://github.com/MetaCubeX/mihomo/releases/tag/v1.19.35)，校验固定的 gzip SHA-256 后嵌入 Contents/Helpers。签名仅供本地开发，未公证。Mihomo 使用 GPLv3，Yams 使用 MIT，许可证随应用放在 Contents/Resources。对外分发前需要另行处理代码签名、公证和 GPL 对应源码等义务。

## 使用

- 初始配置只有 DIRECT 和 REJECT，默认直连。打开订阅管理，导入可信的本地 YAML 或远程订阅，点击「使用配置」。支持 clash://install-config?url=... 唤起导入确认框。若系统安装了多个同协议客户端，实际打开哪个由 macOS 决定。
- 默认在首次打开应用时自动启动内核，可在设置中关闭。关窗再打开不会重复启动。首页启停按钮可手动启停内核。默认混合代理端口为 127.0.0.1:7897。启动与接管系统流量分开操作，菜单栏也能控制。选择规则、全局或直连模式，在代理节点页选择组和节点。测速会通过所选节点请求 www.gstatic.com/generate_204。
- 系统代理功能通过网络服务，将当前主网络服务切换至本地 HTTP、HTTPS、SOCKS，或使用用户填写的远程 PAC。仅在系统代理开启且启用了守卫时每 10 秒重新应用。更换网络服务后需要关闭再开启。停止内核或正常退出时尝试恢复原值。若应用被强制结束，下次启动时在设置中恢复。
- 关闭窗口保留菜单栏，按 Command-Q 完全退出。稳定版已内置，可信 Alpha 可执行文件可自行放到配置目录的 mihomo-alpha，停止内核后切换。未实现 Alpha 自动下载。
- 本地数据位于 ~/Library/Application Support/ClashOv/。profiles.json 保存订阅地址和 YAML，runtime.yaml 是运行时配置，旧版 proxy-backup.plist 是旧版代理恢复快照。这些文件采用用户私有权限，未加密，可能包含凭据，请勿分享。仅导入可信配置，校验会调用 Mihomo 并可能下载规则、节点提供方或地理数据。
- 当前未提供系统扩展或自动更新。代理恢复使用单元测试覆盖，不在自动化测试中改写真实 macOS 网络设置。内核测试使用临时目录和回环端口，不依赖真实订阅。

### 订阅校验

0.1.1 打包时校验并附带 [MetaCubeX GeoIP 数据库](https://github.com/MetaCubeX/meta-rules-dat/tree/5a44a8bcba68372f696b0a933b928137620bec17)。首次校验时仅补齐缺失的 geoip.metadb，不覆盖已有数据库。其他依赖（例如 GeoSite、远程规则集）仍可能需要联网获取。URLSession 超时、连接失败或中断后通过系统 curl 重试一次，订阅地址通过标准输入传递。校验失败仅展示已知类别及数字位置，避免直接展示内核原始报错中的订阅信息。


### 网络服务 0.2.0

构建输出的 ClashOv-Network.pkg 与 ClashOv.app 配套使用，保留在同一目录。第一次点系统代理或 TUN 时，按应用引导打开 macOS 安装器，在本机系统盘安装并授权。安装后回到应用，等待显示服务已就绪，再打开所需开关。服务不存储密码。安装器未使用 Developer ID 证书签名，未公证，仅供本地开发测试。macOS 如要求批准后台项目，请检查系统设置中的登录项与扩展。

服务由 launchd 托管，限定安装时的控制台用户和匹配客户端的代码签名哈希。更新本地构建后若哈希改变，需重新安装对应版本的网络服务。服务程序与固定版本的 Mihomo 放在 /Library/PrivilegedHelperTools/com.zaura.clashov.network/，代理恢复快照位于该目录的 state/ 下。启动项为 /Library/LaunchDaemons/com.zaura.clashov.network.plist。服务接收有限的 XPC 请求，退出应用或连接失效时尝试关闭虚拟网卡并恢复代理。

TUN 使用独立的固定配置中继，将流量通过本机 SOCKS5 送往当前用户的内核。用户订阅、规则、节点和控制器仍由非特权进程持有。开启时将主内核出站绑定到当前物理网络接口，出口变化时尝试关闭 TUN。此方式与直接使用同一内核接管 TUN 存在区别，部分连接仅能识别 IP 和中继进程，依赖域名或源进程的规则需要实网验证。不要和其他接管默认路由的 VPN 同时使用。

卸载前先关闭两种代理并退出应用。通过管理员终端执行以下命令停用并移除启动项。保留服务目录用于故障排查，确认代理已恢复后可在 Finder 移至废纸篓。

```sh
sudo launchctl bootout system/com.zaura.clashov.network
sudo unlink /Library/LaunchDaemons/com.zaura.clashov.network.plist
sudo pkgutil --forget com.zaura.clashov.network
```

## 打包 DMG

执行 `Scripts/dmg.sh`，在 dist 中生成当前架构的只读安装镜像和 SHA-256 校验文件。打开镜像后将整个 ClashOv 文件夹拖至 Applications，保留应用与网络服务安装包的相对位置。首次启动默认使用本地直连配置。网络服务按需安装。
