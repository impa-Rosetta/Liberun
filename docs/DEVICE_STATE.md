# 这台机器上改动过的设置清单

设备：`HBP-AL00`（华为 Pura 70 Ultra）· HarmonyOS 4.2.0 · API 31
应用：`dev.locationlab`（Liberun）

标记说明：**必需** = 不改就用不了；**建议** = 影响稳定性；**仅安装** = 只在 adb 装包时需要。

---

## 1. 系统设置

| # | 项目 | 位置 | 期望值 | 读取命令 | 级别 |
|---|---|---|---|---|---|
| 1 | 开发者选项 | 设置 → 关于手机 → 连点版本号 7 次 | 开启 | `settings get global development_settings_enabled` → `1` | 必需 |
| 2 | USB 调试 | 开发人员选项 → USB 调试 | 开启并授权本机 | `settings get global adb_enabled` → `1`；`adb devices` 显示 `device` | 必需（adb 装包/验证） |
| 3 | **模拟位置信息应用** | 开发人员选项 → 选择模拟位置信息应用 → **Liberun** | 选中 Liberun | `appops get dev.locationlab android:mock_location` → `allow` | 必需 |
| 4 | 全局 mock 开关 | 随第 3 项自动写入 | `1` | `settings get secure mock_location` → `1` | 必需 |
| 5 | 系统定位开关 | 设置 → 位置信息 | 开启 | `settings get secure location_mode` → `3` | 必需（关掉会停用测试源） |
| 6 | 位置服务「提高精度」/Wi-Fi、蓝牙扫描 | 设置 → 位置信息 → 位置服务 | 建议关闭 | 华为定制项，adb 读不到 | 建议 |
| 7 | 电池优化白名单 | App 内「后台保活 → 加入电池优化白名单」，或命令行 | 已加入 | `cmd deviceidle whitelist \| grep dev.locationlab` | 建议 |
| 8 | 应用启动管理 | 设置 → 电池 → 应用启动管理 → Liberun → 关闭「自动管理」→ 自启动/关联启动/后台活动全开 | 三项全开 | 华为定制项，adb 改不了 | 建议 |
| 9 | 多任务加锁 | 多任务界面 → Liberun 卡片下拉加锁 | 已加锁 | 无命令行 | 建议 |
| 10 | 纯净模式 | 设置 → 系统和更新 → 纯净模式 | 退出 | 无命令行 | 仅安装 |

> ⚠️ 第 3 项是**全局单值 + 允许清单**：系统允许你「选择」一个应用，但之前授权过的其它应用**仍然有效**。
> 所以务必确认清单里只有本应用：
> ```bash
> adb shell appops query-op android:mock_location allow
> ```

---

## 2. 应用权限（`pm grant` 授权的）

| 权限 | 期望 | 命令 |
|---|---|---|
| `android.permission.ACCESS_FINE_LOCATION` | granted | `adb shell pm grant dev.locationlab android.permission.ACCESS_FINE_LOCATION` |
| `android.permission.ACCESS_COARSE_LOCATION` | granted | `adb shell pm grant dev.locationlab android.permission.ACCESS_COARSE_LOCATION` |
| `android.permission.POST_NOTIFICATIONS` | API 33+ 才有；**本机 API 31 不存在**，grant 会失败但不影响 | 可忽略 |
| `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_LOCATION` / `WAKE_LOCK` / `INTERNET` / `ACCESS_NETWORK_STATE` | 安装即授予（普通权限） | 无需操作 |

检查：

```bash
adb shell dumpsys package dev.locationlab | grep -E 'ACCESS_(FINE|COARSE)_LOCATION: granted'
```

---

## 3. AppOps（影响后台与 mock）

| AppOp | 期望 | 命令 |
|---|---|---|
| `android:mock_location` | `allow` | `adb shell appops set dev.locationlab android:mock_location allow` |
| `RUN_IN_BACKGROUND` | `allow` | `adb shell appops set dev.locationlab RUN_IN_BACKGROUND allow` |

---

## 4. App 运行期产生的状态（不是「设置」，但会留在系统里）

| 状态 | 说明 | 停掉注入后 |
|---|---|---|
| test provider × 3 | `gps` / `network` / `fused`，`enabled=true`，每 500 ms 更新 | `removeTestProvider` 全部移除 |
| `PARTIAL_WAKE_LOCK` | 名为 `LocationLab:inject` | 释放 |
| 前台服务 | `TrackInjectService`，类型 `location` | 停止 |
| 常驻通知 | 通知 id `41`（「计圈中 / x 米 · N 圈」） | 移除 |
| 看门狗闹钟 | `AlarmManager.setInexactRepeating`，**120 秒**一次 → `InjectWatchdogReceiver` | 停掉注入时取消 |

检查：

```bash
adb shell dumpsys location | grep -c "provider \[mock\]"     # 运行中 3 / 停止后 0
adb shell dumpsys window | grep -i wakelock | head -2
adb shell dumpsys alarm | grep -c InjectWatchdog
```

---

## 5. 应用内存储（`/data/data/dev.locationlab/shared_prefs/track-inject.xml`）

App 自己写入的键（也是「续跑」的依据）：

| 键 | 类型 | 含义 |
|---|---|---|
| `running` | boolean | 是否有注入会话（决定被杀后是否自动续跑） |
| `distance` | float | 已跑里程（每 10 秒持久化一次） |
| `lats` / `lons` | string | 上次的轨迹折线（逗号分隔） |
| `speed` | float | 上次的配速（km/h） |
| `clockwise` | boolean | 是否顺时针 |
| `pinLat` / `pinLon` | float | 定点模式的坐标 |

查看 / 清除：

```bash
adb shell run-as dev.locationlab cat shared_prefs/track-inject.xml     # 仅 debug 包可用
adb shell pm clear dev.locationlab                                     # 一键清空（会丢配置）
```

App 内的可调参数（不属于系统设置）：单圈 400 m、半径、直道、弯道形状、配速（分:秒/公里）、顺时针开关、选择的两个弯心位置。

---

## 6. 我在本机执行过的 adb 操作（历史）

**持久性改动（当前仍然生效）**

```bash
pm grant dev.locationlab android.permission.ACCESS_FINE_LOCATION
pm grant dev.locationlab android.permission.ACCESS_COARSE_LOCATION
appops set dev.locationlab android:mock_location allow
settings put secure mock_location 1
cmd deviceidle whitelist +dev.locationlab
install -r -t app-debug.apk            # 多次覆盖安装
```

**临时 / 测试用（不改变最终状态）**

```bash
am start -n dev.locationlab/.MainActivity --ez pin true --es pinLatStr ... --es pinLonStr ...
am start -n dev.locationlab/.MainActivity --ez run true --es speed ... --es latsStr ... --es lonsStr ...
am start -n dev.locationlab/.MainActivity --ez stop true          # 每次验证后都执行
am crash dev.locationlab                                          # 测试续跑
am force-stop dev.locationlab                                     # 重启应用
logcat -c                                                         # 清日志缓冲
input keyevent KEYCODE_WAKEUP / input tap <x> <y>                 # 唤醒屏幕、点「加载地图」
screencap / uiautomator dump / dumpsys ...                        # 只读
```

> 注意：`appops ... mock_location` **没有被撤销**，仍是 `allow`；`mock_location` 仍是 `1`。
> 每次验证结束只做了「停止注入 + 确认 `mock provider = 0`」，没有回滚授权。

---

## 7. 构建环境与本地配置（不属于设备，但换机复现需要）

| 项目 | 本机值 | 说明 |
|---|---|---|
| JDK | Eclipse Adoptium **JDK 21** (`C:\Program Files\Eclipse Adoptium\jdk-21.0.12.101-hotspot`) | `JAVA_HOME` 指向它 |
| Gradle 缓存 | `GRADLE_USER_HOME=G:\noRun\.gradle\user-home` | 复用依赖，支持 `--offline` |
| 镜像开关 | `LOCATIONLAB_GRADLE_MIRROR=1` | 走国内镜像 |
| `local.properties` | `sdk.dir=...` + `AMAP_API_KEY=fbdac9e1...0635` | **不入库**，每台机器自己填 |
| 高德 Key 绑定 | 包名 `dev.locationlab` + 本机 debug 证书 SHA-1 | 换机器必须重申请 |
| git 配置 | `http.proxy=127.0.0.1:7890`、`http.sslBackend=openssl`、`http.version=HTTP/1.1` | 仅影响本仓库推送 |
| GitHub 凭据 | Windows 凭据管理器 `git:https://github.com`（用户 `impa-Rosetta`） | 系统级存储 |
| APK 输出 | `app/build/outputs/apk/debug/app-debug.apk` | `minSdk 26 / target 35 / arm64-v8a+armeabi-v7a` |

---

## 8. 换机 / 给别人复现：按这个顺序做

```bash
# 1) 装包
adb install -r -t app-debug.apk

# 2) 权限
adb shell pm grant dev.locationlab android.permission.ACCESS_FINE_LOCATION
adb shell pm grant dev.locationlab android.permission.ACCESS_COARSE_LOCATION
adb shell pm grant dev.locationlab android.permission.POST_NOTIFICATIONS   # API 33+ 才有

# 3) mock 授权（等价于开发者选项里手动选）
adb shell appops set dev.locationlab android:mock_location allow
adb shell settings put secure mock_location 1
adb shell appops query-op android:mock_location allow     # 确认只有本 App

# 4) 后台
adb shell cmd deviceidle whitelist +dev.locationlab
adb shell appops set dev.locationlab RUN_IN_BACKGROUND allow

# 5) 验证
adb shell dumpsys location | grep -c "provider \[mock\]"   # 3
```

再加上界面上的：系统定位开关打开、鸿蒙「应用启动管理」三个开关、多任务加锁。

---

## 9. 一键还原（把这台机器恢复干净）

```bash
adb shell am start -n dev.locationlab/.MainActivity --ez stop true
adb shell appops set dev.locationlab android:mock_location default
adb shell settings put secure mock_location 0
adb shell appops set dev.locationlab RUN_IN_BACKGROUND default
adb shell cmd deviceidle whitelist -dev.locationlab
adb shell pm clear dev.locationlab
# 如需卸载：
# adb uninstall dev.locationlab

adb shell dumpsys location | grep -c "provider \[mock\]"     # 必须 0
```

系统 UI 里再手工恢复：开发者选项里的「模拟位置信息应用」改回无、电池「应用启动管理」恢复自动管理、多任务解锁。
