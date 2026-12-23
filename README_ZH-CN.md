<p align="center">
  <img src="Sources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="Facet" width="112" height="112">
</p>

<h1 align="center">Facet</h1>

<p align="center">
  <a href="https://github.com/lqvp/Facet/releases/latest"><img src="https://img.shields.io/badge/version-0.2.6-blue" alt="Version"></a>
  <a href="#下载"><img src="https://img.shields.io/badge/iOS-26.0%E2%80%9327.4%20beta-black?logo=apple" alt="Platform"></a>
  <a href="https://github.com/lqvp/Facet"><img src="https://img.shields.io/badge/Swift-SwiftUI-orange?logo=swift" alt="SwiftUI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPLv3-blue" alt="License"></a>
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README_ZH-CN.md">简体中文</a>
</p>

> **Fork 说明：** 本公开 fork 添加了 iOS 27.3 的 MobileGestalt 与 SIM APN 工具。ad-hoc 签名的 IPA（不是开发者签名）发布在[本 fork 的 Releases](https://github.com/lqvp/Facet/releases/latest)，并非上游发布。

适用于 iPhone 的系统自定义工具：钱包卡面、自定义应用图标、应用红点角标、状态栏覆盖、原生相机开关、系统调整、通话录音静音、快捷指令与控制中心小组件。支持 **iOS 26.0–27.4 beta** 以及**巨魔（TrollStore）设备**。由 [huamidev](https://github.com/huami1314) 开发。

## 功能

| 分类 | 工具与选项 |
| --- | --- |
| 钱包卡面 | 扫描钱包卡片、二级详情页、交互式拖动与双指缩放裁剪（`1536×969`）、50+ 内置卡面画廊、文字叠加、一键批量换卡面、自动备份与一键还原 |
| 隔空投送 | 解除「对所有人开放」10 分钟自动回退限制（国行与外版通用），支持一键切换所有人接收与还原 |
| 手表跨版配对 | 双向解除 `NanoRegistry` 版本限制：低系统 iPhone 免升级配对高版本新表，或高系统复活停更老表 |
| 液态玻璃定制 | 实时动态预览、Dock / 文件夹 / 小组件分区独立去亮边、去透明玻璃黑影、强制老旧或禁用液态玻璃的 App 开启液态玻璃、高光与边框微调 |
| CarPlay 壁纸 | 预览并原地替换车载 CarPlay 深色与浅色 `.cpbitmap` 壁纸（支持单张或批量替换），首次自动备份与一键还原 |
| 锁屏密码主题 | 导入 ZIP / `.passthm` 按键图案、预览十个数字、自动检查系统缓存、应用并校验备份、恢复已有图案，以及可选的 SpringBoard 刷新 |
| 自定义应用图标 | 扫描桌面应用、正方形拖动缩放裁剪、自动隐藏原应用并原地替换、单条或一键还原原始布局 |
| 应用红点角标 | 自定义任意 App 的桌面红点数字或文字，支持一键清除全部红点角标 |
| 状态栏 | 主/副卡运营商名称、网络制式（`5G` / `5GA` / `5G+` / `4G` / `LTE` / 卫星，iOS 27+）、蜂窝信号格数、时钟文字、电量百分比、Wi-Fi 格数、隐藏系统图标（VPN、定位、方向锁定、闹钟、静音铃铛、专注、蓝牙，iOS 27+）、一键还原 |
| 相机 | 已验证的原生相机隐藏开关（实时直方图、长焦画中画小窗、取景框专业参数指示器 / 快门速度 / 白平衡、前后双摄同时录像） |
| 系统调整 | 系统时间显示秒数（`HH:mm:ss`，日期与时间，不含状态栏）、状态栏显示构建号、冻结时钟图标秒针、Metal 性能 HUD、配件开发者模式 |
| 通话录音提示音 | 静音通话录音开始/结束提示音、自动备份与还原 |
| MobileGestalt | 读取 MobileGestalt 缓存 plist、可逆读写测试、修改区域代码（自动备份与还原）；巨魔版直接访问，沙盒版需要 App Group 权限 |
| SIM APN | 检查 `/private/var/wireless/Library/Preferences` 下与 APN 相关的 CommCenter plist、备份并删除所选文件，可选通过 CoreTelephony 探测/重置 UI 配置 APN（签名版需要 App Group，iOS 27.3+ 还需要 `com.apple.developer.siri`；CoreTelephony 重置通常需要 `com.apple.CommCenter.fine-grained`） |
| 快捷指令与控制中心 | 快捷指令动作（清空角标并注销、一键清除全部角标、清除单个应用角标、刷新 SpringBoard）与 iOS 18+ 控制中心小组件 |
| 刷新 SpringBoard | 内置 NeoSpring 刷新 |
| 诊断与多语言 | 内置运行日志；支持英文、简体中文、繁体中文 |

### 全开关操作与生效验证指引（PDF）

- **简体中文**：[`docs/Facet_Switches_Verification_Guide_ZH.pdf`](docs/Facet_Switches_Verification_Guide_ZH.pdf)
- **English**：[`docs/Facet_Switches_Verification_Guide_EN.pdf`](docs/Facet_Switches_Verification_Guide_EN.pdf)

### 锁屏密码主题（Passcode Theme）

打开「锁屏密码主题」。该工具使用与 Facet 其他工具一致的原生 Form 分组与操作行，支持简体中文、繁体中文与英文。

「Import Theme」接受包含完整 0–9 图片集的 ZIP 或 ZIP 格式 `.passthm` 文件，也支持 `en-2-A B C--white.png` 等 TelephonyUI 文件名。页面以紧凑网格显示十张实际按键图片；「文件」关闭后，导入进度与错误仍会显示。保存的主题仅包含按键图片，旧版保存的完整数字主题仍可读取。

1. 打开工具并导入主题。Facet 自动检查 `/private/var/mobile/Library/Caches` 下现有的 `TelephonyUI-8`、`TelephonyUI-9` 和 `TelephonyUI-10` PNG 缓存，检查过程中仍可导入。检查失败时显示原因及重试操作，正常流程不需要手动检查。导入主题与系统按键均就绪后，Apply 自动可用。
2. 选择右上角工具栏中的「Apply」，与 Facet 其他工具的布局保持一致。Facet 按现有图片尺寸准备图案，保存持久备份，写入替换图片并读回校验。失败时尝试恢复原数据，恢复失败也会明确报告。Apply 在浅色与深色外观下均使用原生工具栏样式。
3. Apply 或 Restore 成功后，结果提示框会像其他 Facet 工具一样提供「Refresh SpringBoard」和「Later」。请先检查锁屏；如果仍显示之前的图案，再选择「Refresh SpringBoard」，否则选择「Later」。只有明确点击刷新按钮才会执行刷新。操作失败时仅显示错误，不提供刷新选项。
4. 使用页面最底部最后一组的「Restore original passcode theme」恢复并验证保存的图案。首次备份是 Facet 修改前手机上已有的图片，可能来自其他主题应用，不一定是 Apple 出厂图案。

按键写入复用检查阶段获得的 Library 访问权限，不再强制为每个 TelephonyUI 目录重复申请。写入器在截断前核对打开文件的身份，处理中断及部分写入，检查同步错误，并保留事务读回与恢复。设备拒绝访问时，错误会标明失败的操作。缓存发现失败或不支持的布局也会阻止 Apply。

**设备反馈：** 一名用户报告，在运行 **iOS 27.3（构建号 24C65）的 iPhone 16 Pro** 上 Apply 成功，未刷新 SpringBoard 就看到了新图案。这是单一用户的实机反馈，不代表 Restore、可选刷新操作或其他设备与系统版本已经得到验证。文件读回校验确认的是已保存的字节，锁屏显示效果仍需在设备上检查。

#### 验证

在 macOS 13 或更高版本上使用 Swift 5.9+ 运行 `scripts/test-lock-screen.sh`，可验证压缩包解析、导入生命周期、主题保存及旧版完整按键主题迁移。首次运行会下载固定版本的 ZIPFoundation。

`scripts/test-keypad-artwork.sh` 在隔离的真实 macOS 文件上测试正式路径检查器与现有文件写入器，包括缩短内容后的替换、缺失文件不被创建、`/var` 别名，以及拒绝符号链接、目录和范围外路径；另有中断、部分写入及事务恢复失败测试。这些检查不执行 iOS 权限授予。

安装 Xcode、iOS Simulator 运行时与 XcodeGen 后，可运行 `scripts/test-keypad-ui.sh`。隔离测试应用使用正式页面和导入器，通过 Apple「文件」选择模拟 `.passthm` 与 ZIP 文件，检查取消后重开、无效文件保留旧主题，以及英语/越南语启动语言下均使用英文的功能文本。自动检查使用内存模拟缓存；专门启用的模拟写入用于验证成功/失败反馈和可选刷新回调，其中的成功提示只代表模拟文件。浅色/深色截图包括右上角已启用的 Apply 按钮与底部最后一组的 Restore 操作。测试应用不会写入设备缓存，也不会真正刷新 SpringBoard。完整应用启动、实机缓存写入、iCloud 与第三方文件提供器仍需另外验证。日志、源码哈希及截图保存在 `KEYPAD_UI_RESULT_DIR`（CI 默认 `$RUNNER_TEMP/facet-keypad-ui-results`）。

### SIM APN

打开 **工具 → SIM APN**。点按 **扫描** 检查 `/private/var/wireless/Library/Preferences`。访问状态会显示令牌来自直接书签授权还是 iOS 27.3+ 的 App Group 容器竞态、令牌路径，以及两者都失败时的失败阶段。文件列表会显示每个 APN 相关 plist 的权限、UID/GID、读写状态和顶层 APN 类键名。

**备份所选** 会把所选 plist 和 manifest 写入 `Documents/Facet/APN-backup-<timestamp>/`。**删除所选** 只有在备份中能找到每个所选文件、且 manifest 条目和大小都匹配时才会执行。删除成功后请重启设备：CommCenter 在重启前仍保留内存中的副本。**恢复所选备份** 会先写入同目录临时文件，再重命名覆盖目标并校验回读，恢复后的文件权限为 0644；文件归应用用户所有，而不是 `_wireless`，因此重启后请检查蜂窝网络设置。

删除需要对 `/private/var/wireless/Library/Preferences` 有写权限。工具会用无害的创建/删除探测检查该权限，并在系统拒绝时显示 errno。可选的 **CoreTelephony 重置** 部分调用与“设置”相同的私有 `resetUIConfiguredApns:completion:` / `resetAPNSettings:` 方法；这些方法通常需要 `com.apple.CommCenter.fine-grained`，普通签名 IPA 没有该权限，因此该部分会报告权限状态和错误，而不会假定成功。

## 系统兼容说明

- **支持范围**：目前仅支持 **iOS 26.0 – 27.4 beta** 以及**巨魔（TrollStore）设备**。
- **状态栏自动分流**：**iOS 16–26** 自动使用经典 `statusBarOverrides` 结构体；**iOS 27+** 自动使用 `StatusBarOverrides.archive`。
- **控制中心小组件**：需要 **iOS 18.0+**。
- **MobileGestalt 缓存**：巨魔版直接读写缓存。沙盒版需要带有 App Group（`com.apple.security.application-groups`）的描述文件，否则工具会提示没有可用的 App Group。iOS 27.3 及更高版本中，沙盒路径会在一次容器查询期间短暂替换 App Group 容器根目录。更改需重启设备后生效。
- **SIM APN**：签名版需要同一个 App Group；iOS 27.3+ 的 hotd0g 父级授权还需要 `com.apple.developer.siri`（或 VoiceShortcuts mach-lookup 例外）。工具把 App Group 竞态扩展到临时目录，其 `Library/Caches` 软链解析到 `/private/var/wireless/Library/Preferences`。如果竞态被中断，下次运行会先从保存的临时目录恢复真实的 App Group 容器，再删除临时数据。它会报告确切的授权阶段、令牌路径、文件权限/UID/GID 和 `access(W_OK)` 结果；`unlink` 失败时不会声称删除成功。CommCenter 需要重启才会忘记旧值。无沙盒的巨魔版可以直接访问这些文件。

## 截图

<p align="center">
  <img src="docs/facet-tools.png" alt="工具" width="22%">
  <img src="docs/app-card-list.png" alt="钱包卡面" width="22%">
  <img src="docs/statusbar-page.png" alt="状态栏" width="22%">
  <img src="docs/facet-about.png" alt="关于" width="22%">
</p>

## 下载

请在[本 fork 的 Releases](https://github.com/lqvp/Facet/releases/latest) 下载 IPA，标准工具无需 App Group 或配对文件；沙盒版使用 MobileGestalt 缓存工具需要 App Group（巨魔版不需要）。SIM APN 工具同样需要该 App Group，iOS 27.3+ 的签名版还需要 `com.apple.developer.siri`（或 VoiceShortcuts mach-lookup 例外）。

自签名时请确保 App 的 Bundle ID 与描述文件的 App ID 一致（或使用通配描述文件），也可以直接使用 SideStore、AltStore 或 LiveContainer 安装。

### 使用 xtool 在 Linux 上构建

xtool 1.x 无法直接打开 `Facet.xcodeproj`（Xcode 工程支持位于 2.0 beta，且需要安装 Xcode）。`scripts/build-xtool-ipa.sh` 会在临时目录中围绕 `Sources/` 生成 SwiftPM 构建工程，并将 ad-hoc 签名的 IPA 写入 `build/Facet-<version>-xtool-adhoc.ipa`。ad-hoc 签名会给应用和小组件扩展写入 `LC_CODE_SIGNATURE` load command，使 zsign/Feather 可以重新签名；它不是开发者签名。xtool 1.x 不编译资源目录，因此该构建包含应用图标 PNG 与本地化字符串，但不含 `Assets.car`（应用内的 AppMark 与 GitHubMark 图片会缺失）。完整构建请使用 GitHub Actions 的 Xcode 工作流。

## 鸣谢

- [lostfnm / Simon Münch — hotd0g](https://github.com/lostfnm/hotd0g)
- [YangJiiii / rooootdev — blobswap](https://github.com/YangJiiii/blobswap)
- [rooootdev — NeoSpring](https://github.com/rooootdev/neospring)
- [LinkPass888 — AirBeep](https://github.com/LinkPass888/AirBeep)
- [leminlimez — Nugget](https://github.com/leminlimez/Nugget)
- [leminlimez — CarCanvas](https://github.com/leminlimez/CarCanvas)
- [huami1314 — splork](https://github.com/huami1314/splork)
- [forcequitOS — worse_query](https://github.com/forcequitOS/worse_query)
- [huami1314 — GestaltX](https://github.com/huami1314/GestaltX)
