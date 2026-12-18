# ClashOv 构建与维护

[返回首页](../README.md) · [下载已构建的版本](https://github.com/zAura-xec/ClashOv/releases/latest)

## 从源码构建

需要 macOS 14 或更高版本、完整的 Xcode 和 Swift 5.10 或更高版本。首次构建需要联网获取依赖。

```sh
git clone https://github.com/zAura-xec/ClashOv.git
cd ClashOv
Scripts/core.sh
swift test
Scripts/build.sh
open dist/ClashOv.app
```

可在 Xcode 中打开 `Package.swift` 编辑和调试。需要使用内置内核、网络服务或订阅导入链接时，请运行打包好的应用。

| 命令 | 用途 |
| --- | --- |
| `Scripts/core.sh` | 按本机架构下载并校验 Mihomo，供内核测试和打包使用 |
| `swift test` | 运行配置、服务通信、布局和分流测试。双内核测试以本机回环端口代替真实 TUN 网卡 |
| `Scripts/build.sh` | 构建应用、图标和网络服务，默认输出到 `dist/ClashOv.app` |
| `Scripts/dmg.sh` | 重新构建并在 `dist/` 生成当前架构的只读 DMG 和 SHA-256 校验文件 |

构建脚本会校验 [Mihomo v1.19.35](https://github.com/MetaCubeX/mihomo/releases/tag/v1.19.35) 和 [GeoIP 数据库](https://github.com/MetaCubeX/meta-rules-dat/tree/5a44a8bcba68372f696b0a933b928137620bec17)。应用内的 `Contents/Resources/` 包含 Mihomo（GPLv3）及 Yams（MIT）的许可文本。本地构建采用临时签名，未经 Apple 公证。

## 从命令行发布

1. 在 `Scripts/Info.plist` 中更新版本号和构建号，运行 `swift test`。
2. 新增与版本号一致的发布说明，如 `releases/v0.2.9.md`，一起提交并推送至 `main`。
3. [GitHub Actions](../.github/workflows/release.yml) 会在 Apple Silicon 上重新构建并校验 DMG，创建版本标签和公开 Release，上传 DMG 与 SHA-256 文件。请用发布页的校验值核对下载文件，独立构建的镜像可能有不同的哈希。
4. 发布成功后更新 README 中的下载链接。单独修改 README 或应用源码不会触发发布。

## 配置与隐私

在 **设置 → 内核管理 → 打开配置目录** 中可访问 `~/Library/Application Support/ClashOv/`。

| 文件 | 内容 |
| --- | --- |
| `profiles.json` | 订阅地址、配置原文、当前选择和应用偏好 |
| `runtime.yaml` | 内核运行时使用的配置，可能含节点凭据和控制密钥 |
| `geoip.metadb` | 本地 GeoIP 数据库。校验时仅补齐缺失文件 |
| `mihomo-alpha` | 可选的本地测试内核。放入可信的可执行文件后，先停止内核再切换版本 |
| `proxy-backup.plist` | 旧版客户端可能保留的系统代理恢复快照 |

配置文件采用用户私有权限，内容未加密。请勿将配置目录放入公开仓库或随问题报告上传。迁移前先退出应用并妥善保管备份。

### 订阅与校验

- 支持 HTTP、HTTPS、Mihomo YAML 文件和 `clash://install-config?url=...` 导入链接。安装多个客户端时，同协议链接可能被 macOS 交给其他应用。
- 导入或编辑配置时会调用 Mihomo 校验。规则集、节点提供方和地理数据可能需要联网获取。校验失败时先检查 YAML 结构及外部资源是否可用。
- 远程下载优先使用 URLSession，部分网络错误会触发系统 curl 重试。订阅地址通过标准输入传递。远程配置更新可能覆盖手动编辑的内容，长期自定义时建议另存为本地文件。

## 网络服务

首次开启系统代理或 TUN 时，应用使用系统 `pkgbuild` 生成配套安装包。安装器请求管理员授权，ClashOv 不保存密码。若 macOS 要求批准后台项目，请在「系统设置 → 通用 → 登录项与扩展」中检查。

服务由 launchd 托管，通过 XPC 校验客户端签名哈希，安装时记录控制台用户。更新应用或重新构建后，签名哈希可能改变，此时需要重新安装配套服务。

- 服务目录为 `/Library/PrivilegedHelperTools/com.zaura.clashov.network/`，其中的 `state/` 保存代理恢复快照和中继配置。
- 启动项为 `/Library/LaunchDaemons/com.zaura.clashov.network.plist`。
- 系统代理作用于当前主网络服务，支持绕过列表和远程 PAC。启用代理守卫后，应用每 10 秒检查一次系统代理。切换网络后请关闭再开启系统代理。
- 停止内核、退出应用或服务连接失效时，客户端或服务会尝试停止 TUN 并恢复代理。若异常退出后仍无法联网，请先恢复原代理，再清理服务文件。

### TUN 如何识别域名

中继负责接收虚拟网卡流量，通过本机 SOCKS5 端口交给普通用户权限下的主内核。订阅、节点、规则和控制器均由主内核管理。开启 TUN 前，客户端将主内核出站绑定到物理网络接口，出口变化时会尝试关闭 TUN。

启用 DNS 劫持后，中继将进入隧道的 TCP 和 UDP 53 查询转交给主内核的本地随机端口。主内核统一维护 Redir-Host 映射或分配 Fake-IP，并用同一份映射匹配连接。优先使用订阅上游 DNS，过滤可能引起解析循环的 `system` 项，缺省时沿用 Mihomo 默认值。关闭 TUN 后释放该监听端口。

域名嗅探支持独立热重载。连接列表会优先展示嗅探得到的域名。由于流量经过中继，进程名可能显示为 Mihomo，请结合域名、命中规则和代理链路排查。

实现参考 [Clash Verge Rev 的 TUN 配置合并](https://github.com/clash-verge-rev/clash-verge-rev/blob/2966dd5537c283e9bf6e22e891213b90ecf43326/crates/clash-verge-config-render/src/tun.rs)。

## 卸载

1. 在概览中关闭系统代理和 TUN，确认网络已恢复，按 ⌘Q 退出 ClashOv。
2. 将「应用程序」中的 ClashOv 移至废纸篓。如果从未安装网络服务，可以跳过下一步。
3. 如需移除网络服务，在终端逐条执行下列命令，依次停止服务、移除启动项和清除安装收据。

```sh
sudo launchctl bootout system/com.zaura.clashov.network
sudo unlink /Library/LaunchDaemons/com.zaura.clashov.network.plist
sudo pkgutil --forget com.zaura.clashov.network
```

这些命令保留服务目录和个人配置。确认无需恢复网络后，可在访达中将上述服务目录移至废纸篓。若希望保留订阅供以后使用，请保留个人配置目录。
