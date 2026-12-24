# 心火 · iOS 端（自研版 v1.0.0）

iPhone 端只做两件事：**用手机蓝牙读手环的心率广播（0x180D / 0x2A37）**，**通过局域网 POST 给电脑上的「心火」**。
替代 PulseOSC（¥6）：代码全部在我们自己手里，后续加功能只改这个工程。

> 前置条件始终只有两个：手环开启「心率广播 / Share HR」；手机和电脑在同一个路由器下。
>
> 命名说明：App 在 iPhone 桌面和界面里显示为「心火」；Xcode 工程、target、bundle id 与 IPA 文件名仍沿用内部代号 `BandHeart`，不影响使用与后续升级。

---

## 一、功能

- 扫描附近 BLE 设备，优先显示带 **♥（支持 0x180D）** 的手环；手动点选连接
- 订阅标准心率测量 `0x2A37`，解析 8/16 位心率、接触检测、RR 间期；可选显示电量（`0x180F / 0x2A19`）
- 每收到一帧心率即 `POST` 到电脑端 `http://<电脑IP>:18181/hr`，JSON 含 `bpm / ts / device / source`
- 电脑地址可在 App 内修改（默认 `http://192.168.1.23:18181/hr`，自动补全 `http://` 与 `/hr`）
- 「发送测试」按钮：不依赖手环，直接发 72 BPM 验证手机 → 电脑链路
- 自动重连上次设备；连接中断 3 秒后自动重连
- 保持屏幕常亮（可选）；`bluetooth-central` 后台模式
- 运行日志面板（连接、订阅、发送结果、延迟、失败原因）
- 不联网、无第三方 SDK、无统计、无账号

## 二、代码结构

```
ios/
├─ BandHeart/
│  ├─ BandHeartApp.swift         入口（SwiftUI App）
│  ├─ ContentView.swift          界面：心率卡片 / 发送状态 / 设备列表 / 日志
│  ├─ HeartRateManager.swift     CoreBluetooth：扫描、连接、订阅、自动重连
│  ├─ RelayClient.swift          URLSession：POST JSON 到电脑 + 计数 / 延迟
│  ├─ HeartLogic.swift           纯逻辑：0x2A37 解析、JSON 构造、地址规范化
│  ├─ Info.plist                 蓝牙 / 本地网络 / ATS / 后台模式 权限说明
│  └─ Assets.xcassets            应用图标
├─ BandHeartTests/main.swift     纯 Swift 逻辑测试（不依赖模拟器）
├─ project.yml                   XcodeGen 工程描述
├─ .github/workflows/ios.yml     GitHub Actions：跑测试 + 云端 macOS 编译未签名 IPA
├─ scripts/build_ios_app.ps1     一键构建脚本（登录 → 建仓库 → 推送 → 等编译 → 下载 IPA）
├─ build_ios_app.bat             双击入口
└─ out/                          脚本下载的 BandHeart-unsigned.ipa 在这里（不入库）
```

数据流：

```
小米手环 11 ──BLE 0x2A37──▶ HeartRateManager ──▶ ContentView 显示
                                     │
                                     └─▶ RelayClient ──HTTP POST /hr──▶ 电脑端「心火」
```

## 三、装到 iPhone（Windows、没有 Mac 也能做）

iPhone 只能运行签名的 App。这里用 **GitHub 的 macOS 机器免费编译出未签名 IPA**，再用免费 Apple ID 在 Windows 上签名安装。

### 第 1 步：云端编译出 IPA

**一键脚本（推荐）**

双击 `build_ios_app.bat`，脚本会：

1. 检查 GitHub 登录（没登录会自动打开浏览器，输入 8 位验证码授权）
2. 在 `ios/` 里初始化 git、推送到你的 GitHub
3. 新建**公开**仓库 `xinhuo-ios` 并推送（公开仓库的 macOS 构建分钟数免费）
4. 等待 Actions 跑完测试与编译（首次约 5–10 分钟）
5. 下载产物到 `ios/out/BandHeart-unsigned.ipa` 并打印 SHA256

> 脚本使用随工程附带的 `tools/gh/bin/gh.exe`（GitHub CLI 2.108.0）。若仓库名 `xinhuo-ios` 已被你占用，脚本会直接复用。
> 仓库里的 `ios.yml` 有两个任务：`Logic tests`（用 macOS 的 swiftc 跑纯逻辑测试）和 `Build unsigned IPA`（XcodeGen 生成工程 → `xcodebuild` 无签名编译 → 打包 IPA → artifact）。

**手动方式（不想用脚本）**

1. GitHub 新建一个公开仓库（例如 `xinhuo-ios`）。
2. 把 `ios/` 目录**里面的全部内容**上传到仓库根目录（`.github`、`BandHeart`、`project.yml` 等要直接在根目录）。
3. 打开仓库 **Actions → iOS Build**，等绿色对勾。
4. 点进这次运行，页面底部 **Artifacts → BandHeart-unsigned-ipa**，下载解压得到 `BandHeart-unsigned.ipa`。

### 第 2 步：签名并安装到 iPhone

1. Windows 安装 [Sideloadly](https://sideloadly.io)（免费）。
2. 安装 **Apple 官网下载的 iTunes**（不是 Microsoft Store 版），它提供 Sideloadly 需要的 `Apple Mobile Device Support` USB 驱动。
3. iPhone 用数据线连电脑，解锁并点「信任此电脑」。
4. 打开 Sideloadly：IPA 拖入 `BandHeart-unsigned.ipa`，Apple ID 填你自己的（免费账号即可），设备选你的 iPhone，点 **Start**；按提示输入密码 / 双重认证验证码。
5. 手机上：**设置 → 通用 → VPN 与设备管理 → 开发者 App → 你的 Apple ID → 信任**。
6. 若提示需要开发者模式：**设置 → 隐私与安全性 → 开发者模式 → 打开**，重启后确认。
7. 首次打开 App：允许 **蓝牙** 和 **本地网络**。

> **免费 Apple ID 的限制**：签名 7 天后过期，App 打不开，重新用 Sideloadly 覆盖安装同一个 IPA 即可（数据仍在）。可在 Sideloadly 里开启自动刷新（保持电脑开机且和手机同一个 WiFi）。同一账号最多同时装 3 个自签 App。
> 有付费开发者账号（$99/年）或 Mac + Xcode 的话，直接用 Xcode 打开工程选真机运行即可；`project.yml` 已配好，`brew install xcodegen && xcodegen generate`。

## 四、使用步骤

1. **手环**：亮屏 → 上滑进应用列表 → 设置 → 心率广播 / Share HR → 开启。
2. **iPhone**：打开「心火」→ 在「附近设备」里找带 **♥** 标记的 `Xiaomi Smart Band 11 …` → 点「连接」。
   - 若列表里没有手环：把手环靠近手机、确认广播已开；把「小米运动健康」从后台划掉再点「重新扫描」。
3. **电脑**：运行 `dist\XinHuo.exe`，右键小窗勾选「网络接收模式（手机中转）」（或 `XinHuo.exe --net`），首次防火墙弹窗点「允许」。
4. **验证链路**：先在 App 的「发送到电脑」区域点「**发送测试**」，电脑小窗应立即显示 **72**；成功后再看真实心率。
   - 失败时看 App 内「运行日志」与 `HTTP xxx` 提示；并检查手机 **设置 → 隐私与安全性 → 本地网络** 是否允许本 App。
5. 连接成功后 App 顶部显示绿色「接收中」，电脑小窗同步显示 BPM。

## 五、常见问题

| 现象 | 处理 |
|---|---|
| 设备列表里没有手环 | 确认已开启「心率广播」；退出/划掉「小米运动健康」；手环靠近手机；点「重新扫描」。手环若没有广播 `0x180D`，列表里仍会显示名字，但带 ♥ 的才支持标准心率服务 |
| 已连接但一直「等待心率数据…」 | 确认订阅成功（看日志「心率通知已开启」）；戴紧手环，在手腕上打开一次心率测量或开始一次自由训练；确认手环没有同时连别的设备 |
| 发送测试失败 / 一直失败 | 手机和电脑必须同一路由器；检查 App 里地址是否是电脑当前 IP（电脑端右键「网络模式设置…」里可复制）；Windows 防火墙放行 XinHuo（心火）的专用网络；检查 iOS 设置里本 App 的「本地网络」权限 |
| 电脑小窗几秒后又变回「等待手机推送…」 | iOS 锁屏或切后台可能暂停 App。保持 App 前台、屏幕常亮；`bluetooth-central` 已配置，但系统仍可能挂起前台以外的网络请求。也可在电脑端 `/` 接口确认收到数据 |
| 电脑 IP 变了 | 在 App 的地址栏改成新的 `http://IP:18181/hr`；电脑端用「网络模式设置…」核对 |
| App 图标变灰 / 提示未受信任 | 7 天签名过期，或没在「VPN 与设备管理」里信任开发者证书。重新用 Sideloadly 安装 / 信任 |
| Sideloadly 找不到设备 | 装 Apple 官网版 iTunes（先卸载 Microsoft Store 版）；换数据线 / USB 口；解锁手机点信任 |
| Actions 编译失败 | 打开仓库 Actions 页面看红色步骤日志，把报错发我即可；`build-log` artifact 里有完整 xcodebuild 输出 |

## 六、已验证与未验证（如实说明）

- **已验证（本机可做的）**：
  - `HeartLogic` 的 38 个用例（8/16 位心率、接触位、能量字段偏移、RR 间期、截断包、越界值、JSON 字段、地址规范化）已在 Linux 的 Swift 5.9 编译器上编译并全部通过（见 `logic_test_report.txt`）。
  - 所有 Swift 源文件做了语法解析检查；`Info.plist`、`project.yml`、GitHub Actions workflow YAML 均已通过解析校验；PowerShell 脚本通过 PowerShell 语法解析。
- **未验证（需要真机 / 云端 macOS）**：
  - 当前环境是 Windows 且没有 Mac，**SwiftUI / CoreBluetooth 部分尚未经过 Xcode 真正编译**，首次 `git push` 后的 Actions 构建是第一次完整编译；若报错，把日志发我，我修到绿。
  - 没有 iPhone + 真实手环 11，**BLE 扫描 / 连接 / 收数与 iOS 真机上的实际表现未实测**。
  - 免费 Apple ID 签名 7 天过期是 Apple 的规则，程序无法绕过；Sideloadly 自动续签是否生效取决于电脑是否常开、同网。

## 七、后续可加的功能

代码按职责拆开，新增功能基本不用动其它层：

- **更多上行数据**：`RR` 间期、电量、接触状态已在 `HeartSample` 里，只需扩展 `HeartLogic.makePayload`
- **电脑地址自动发现**：在 XinHuo 上广播 `_bandheart._tcp`，App 端用 `NWBrowser` 或 Bonjour 自动找电脑，不用手填 IP
- **多电脑 / 多地址**：`RelayClient` 改成地址数组即可
- **阈值提醒**：`ContentView` 监听 `bpm`，超过阈值时用 `UINotificationFeedbackGenerator` 震动或本地通知
- **历史与图表**：Swift Charts 画最近 60 秒曲线，与电脑小窗保持一致
- **OSC 直发**：电脑端已支持 UDP 18181 的 OSC，`RelayClient` 可加一个 UDP 发送实现
- **桌面小组件 / 灵动岛**：ActivityKit（需要付费开发者账号或真机调试权限）
