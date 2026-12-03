<div align="center">

# Liberun

**把你的手机定位，变成一条一直在跑的跑道，或者一个钉死的点。**

一个基于 Android 官方 mock-location（test provider）机制的小工具：在高德地图上点两个弯道弯心，
自动拟合出约 400 米的闭合跑道，然后持续顶替 `gps` / `network` / `fused`，并配一个计圈页。

![platform](https://img.shields.io/badge/platform-Android%208.0%2B-3DDC84?logo=android&logoColor=white)
![ui](https://img.shields.io/badge/UI-Jetpack%20Compose-4285F4?logo=jetpackcompose&logoColor=white)
![map](https://img.shields.io/badge/map-高德地图%20AMap-1A73E8)
![glass](https://img.shields.io/badge/material-Liquid%20Glass-8B5CF6)
![min](https://img.shields.io/badge/minSdk-26-lightgrey)
![status](https://img.shields.io/badge/state-beta-orange)

</div>

<div align="center">
<table>
<tr>
<td align="center"><img src="docs/screenshots/home.jpg" width="230"><br><sub><b>主界面</b> · 选弯心 / 定点</sub></td>
<td align="center"><img src="docs/screenshots/run.jpg" width="230"><br><sub><b>计圈页</b> · 实时轨迹</sub></td>
<td align="center"><img src="docs/screenshots/pin.jpg" width="230"><br><sub><b>定点页</b> · 坐标 + 计时</sub></td>
<td align="center"><img src="docs/screenshots/guide.jpg" width="230"><br><sub><b>教学页</b> · 三步上手</sub></td>
</tr>
</table>
</div>

---

## 这是什么

- 🏟 **跑圈模式**：地图上点两个弯道圆心 → 拟合两直道 + 两弯道的闭环（单圈/半径/直道/弯道形状可校准）→ 持续注入
- 📍 **定点模式**：把定位钉在一个坐标上，附带计时器
- 🧭 **像真的**：横向随机游走换道、弯道切内、GPS 抖动、配速随机起伏 + 偶尔降速
- 🎛 **顶替三源**：`gps` / `network` / `fused` 同时接管，并补 `satellites / maxCn0 / meanCn0 / speed / bearing`
- 🛡 **后台稳**：前台服务 + 唤醒锁 + 看门狗 + 里程持久化，进程被杀后按上次进度续跑
- 🧹 **自愈清理**：建源前先清残留，停止时无条件移除三个 provider

> ⚠️ 仅用于**自有设备、自有测试场景**的定位能力测试。注入期间本机所有 App 读到的定位都会改变，停止后立即恢复。

---

## 🚀 快速开始（3 步）

```bash
# 1) 装 APK（或自己构建，见下文）
adb install -r -t Liberun-debug.apk

# 2) 授权 + 设为模拟位置应用（一条命令搞定，等价于开发者选项里手动选）
adb shell pm grant dev.locationlab android.permission.ACCESS_FINE_LOCATION
adb shell appops set dev.locationlab android:mock_location allow
adb shell settings put secure mock_location 1
adb shell cmd deviceidle whitelist +dev.locationlab

# 3) 启动
adb shell am start -n dev.locationlab/.MainActivity
```

然后在 App 里：**选择弯心** → 地图上点两个弯道圆心 → **开始计圈**。

- 鸿蒙 / 华为用户：务必先看 [鸿蒙设置指南](docs/HARMONYOS_SETUP.md)（纯净模式、应用启动管理、任务加锁）
- 地图要自己申请 Key：[高德 Key 申请](docs/AMAP_KEY.md)（不申请也能测注入，地图可选 OSM）

---

## 📚 文档导航

| 文档 | 给谁看 | 内容 |
|---|---|---|
| [**用户手册**](docs/USER_GUIDE.md) | 使用者 | 安装、首次配置、跑圈/定点全流程、参数校准、FAQ、清理 |
| [**鸿蒙设置指南**](docs/HARMONYOS_SETUP.md) | 华为/鸿蒙用户 | HarmonyOS 4.2.0 逐项菜单路径 + adb 等价命令 + 自检脚本 |
| [**高德 Key 申请**](docs/AMAP_KEY.md) | 首次构建者 | 实名、建 Key、取 SHA-1、鉴权失败对照表 |
| [**给第二台手机配置**](docs/PROVISION.md) | 多机/换机的人 | 一键脚本（`scripts/provision.*`）、必点 4 项、跑道参数迁移、验收清单 |
| [**本机状态清单**](docs/DEVICE_STATE.md) | 想核对/迁移设置的人 | 我在这台机器上改过的全部系统设置、权限、AppOps、存储键与 adb 操作 |
| [**故障排查**](docs/TROUBLESHOOTING.md) | 定位乱跳 / 用不了的人 | 14 项必做设置、乱跳分类、一键诊断脚本、原理解释 |
| [**Agent 部署手册**](docs/AGENT_RUNBOOK.md) | 自动化 agent | 前置检查 → 快照 → 安装 → 配置 → 验证（G1–G6）→ 还原，含错误矩阵与一键脚本 |
| [**长测记录**](docs/LONGTEST.md) | 想了解稳定性的人 | 12 分钟单调性长测 + 崩溃续跑实测数据 |
| [AGENTS.md](AGENTS.md) | agent 入口 | 项目事实、adb 控制面、禁止事项 |

---

## 📱 兼容性

| 环境 | 支持 | 说明 |
|---|---|---|
| Android 8.0–11（API 26–30） | ✅ | 走旧版 `addTestProvider` 重载 |
| Android 12 / 13 / 14 / 15（API 31–35） | ✅ | 走 `ProviderProperties` 分支 |
| HarmonyOS 4.x / EMUI（如 Pura 70 Ultra，API 31） | ✅ | 需额外做后台保活，见鸿蒙指南 |
| HarmonyOS NEXT（纯血鸿蒙 5.x） | ❌ | 无 AOSP 兼容层，装不上 |
| x86 模拟器 / Intel 设备 | ⚠️ | 高德 3D 地图只有 ARM `.so`，地图页无法加载（注入本身可用） |

```
minSdkVersion 26 · targetSdkVersion 35 · abiFilters arm64-v8a / armeabi-v7a
```

---

## 🧩 工作原理

```mermaid
flowchart LR
    A["高德地图<br/>点两个弯心"] --> B["standardTrack<br/>拟合闭环"]
    B --> C["TrackInjectService<br/>500 ms 节拍"]
    C --> D["addTestProvider<br/>gps / network / fused"]
    D --> E["系统与所有 App<br/>读到的定位"]
    C --> F["RunScreen<br/>实时轨迹 + 箭头"]
    C --> G["通知栏<br/>里程 / 圈数 / 配速"]
```

- 需要 App 被系统指定为「模拟位置信息应用」（AppOps `android:mock_location`）
- 位置每 500 ms 发布一次，字段含 `accuracy / speed / bearing / altitude / extras`
- 停止时 `removeTestProvider` 三个 provider，定位立刻回到真实值

---

## 🗂 目录结构

```
app/src/main/java/dev/locationlab/
├── MainActivity.kt            单页入口（含 adb 控制面）
├── TrackInjectScreen.kt       主界面：选弯心 / 参数 / 开始计圈
├── RunScreen.kt               计圈页：统计 + 实时地图 + 实际轨迹
├── PointPinScreen.kt          定点页：坐标 + 计时 + 结束
├── GuideScreen.kt             教学页
├── StandardTrack.kt           两弯心 → 闭环拟合（单圈/半径/直道/弯道形状）
├── CampusRun.kt               折线闭环、按弧长取点
├── TrackInject.kt             前台服务：三源顶替、随机游走轨迹、自愈清理、里程持久化
├── InjectWatchdogReceiver.kt  看门狗（只在服务不在时才拉起）
├── MapPicker.kt / AmapPanel.kt  高德选点与绘制
├── Glass.kt                   液态玻璃组件（Haze 背景模糊）
└── DeviceLocation.kt / Route.kt / CoordinateInverse.kt  辅助
```

---

## 🛠 自己构建

```bash
# 工具链：JDK 17 或 21（21 已验证）+ Android SDK Platform 35 + Build Tools 35.0.0
export JAVA_HOME=/path/to/jdk-21          # 构建用的 JDK
export GRADLE_USER_HOME=~/.gradle         # 可选：复用依赖缓存，之后可加 --offline
export LOCATIONLAB_GRADLE_MIRROR=1        # 可选：国内 Maven 镜像

printf 'sdk.dir=%s\n' "$ANDROID_HOME" > local.properties
[ -n "$AMAP_API_KEY" ] && printf 'AMAP_API_KEY=%s\n' "$AMAP_API_KEY" >> local.properties

./gradlew :app:assembleDebug
# 产物: app/build/outputs/apk/debug/app-debug.apk
```

- 首次构建需要联网拉依赖；之后可加 `--offline`
- **`local.properties` 不能带 UTF-8 BOM**，否则 Key 读不到（Windows PowerShell 常见坑，见 [AMAP_KEY.md](docs/AMAP_KEY.md)）
- 没填 Key 也能构建，只是地图降级为 OpenStreetMap

---

## ⚠️ 已知限制

- 完美几何与真实运动仍有差距：目前是"随机游走 + 抖动"的近似，不是真人 GPS 原始数据
- 接收端若自判 mock（例如某些校园跑 App 会显式检查 `isMock()`），需要在接收端侧处理，本项目只保证系统层定位
- 华为 HMS 自有的定位通道（`com.huawei.lbs` 内部计算）不受 test provider 影响
- 前台服务在极端内存压力下仍可能被回收，看门狗每 2 分钟兜底一次

---

## 📄 声明

本项目仅供**自有设备的定位能力测试与学习**使用。请遵守所在平台、学校/单位的规定，不要用于任何违规用途。
使用本工具产生的一切后果由使用者自行承担。
