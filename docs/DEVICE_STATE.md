# 这台机器上改动过的设置清单（实测版）

设备：`HBP-AL00`（华为 Pura 70 Ultra）· HarmonyOS 4.2.0 · Android 12 兼容层 / API 31
应用：`dev.locationlab`（Liberun）

> **实测采集**：2026-12-03 · serial `2SX0224417000024` · `ro.product.cpu.abi=arm64-v8a` · `ro.boot.flash.locked=1`
> 下表「本机实测」列就是这台机器当前的真实值（不是期望值）。

标记说明：**必需** = 不改就用不了；**建议** = 影响稳定性；**仅安装** = 只在 adb 装包时需要。

---

## 1. 系统设置

| # | 项目 | 位置 | 本机实测 | 读取命令 | 级别 |
|---|---|---|---|---|---|
| 1 | 开发者选项 | 关于手机 → 连点版本号 7 次 | `1`（已开） | `settings get global development_settings_enabled` | 必需 |
| 2 | USB 调试 | 开发人员选项 → USB 调试 | `1`（已开，已授权本机） | `settings get global adb_enabled` / `adb devices` | 必需（装包/验证） |
| 3 | **模拟位置信息应用** | 开发人员选项 → 选 **Liberun** | `MOCK_LOCATION: allow` | `appops get dev.locationlab android:mock_location` | 必需 |
| 4 | 全局 mock 开关 | 随第 3 项写入 | **`0`**（实测为 0 也能正常注入，见下方说明） | `settings get secure mock_location` | 视 ROM |
| 5 | 系统定位开关 | 位置信息 | `3`（高精度开启） | `settings get secure location_mode` | 必需 |
| 6 | 位置服务「提高精度」/Wi-Fi、蓝牙扫描 | 位置信息 → 位置服务 | 华为定制项，adb 读不到 | — | 建议 |
| 7 | 电池优化白名单 | App 内按钮 / `cmd deviceidle whitelist +…` | 已加入 | `dumpsys deviceidle whitelist \| grep dev.locationlab` | 建议 |
| 8 | 应用启动管理 | 电池 → 应用启动管理 → Liberun → 关「自动管理」，三开关全开 | 华为定制项，adb 读不到 | — | 建议 |
| 9 | 多任务加锁 | 多任务界面 → 卡片下拉 | 无命令行接口 | — | 建议 |
| 10 | 纯净模式 | 系统和更新 → 纯净模式 | 已退出（否则 adb 装包被拦） | — | 仅安装 |

### 关于第 4 项（重要修正）

文档早期版本写「必须 `settings put secure mock_location 1`」。**这台机器实测是 `0`，注入完全正常**。

结论：

- 真正起作用的是 **AppOps `android:mock_location = allow`**（也就是开发者选项里选中本应用）
- `settings secure mock_location` 在不同 ROM 上含义不同，部分机型/版本需要它为 `1` 才放行
- 所以脚本里仍然会把它设成 `1`（无害），但**不要以为它是唯一条件**；判定标准只有一个：
  `dumpsys location | grep -c "provider \[mock\]"` 是否为 `3`

---

## 2. 应用权限（本机实测）

| 权限 | 实测 | 命令 |
|---|---|---|
| `ACCESS_FINE_LOCATION` | `granted=true` | `pm grant dev.locationlab android.permission.ACCESS_FINE_LOCATION` |
| `ACCESS_COARSE_LOCATION` | `granted=true` | `pm grant dev.locationlab android.permission.ACCESS_COARSE_LOCATION` |
| `POST_NOTIFICATIONS` | `granted=false`（API 31 上不需要，通知照样显示） | 可忽略 |
| `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_LOCATION` / `WAKE_LOCK` / `INTERNET` / `ACCESS_NETWORK_STATE` | 安装即授予 | 无需操作 |

---

## 3. AppOps（本机实测）

| AppOp | 实测 | 命令 |
|---|---|---|
| `android:mock_location` | `allow` | `appops set dev.locationlab android:mock_location allow` |
| `RUN_IN_BACKGROUND` | `allow` | `appops set dev.locationlab RUN_IN_BACKGROUND allow` |

### ⚠️ mock 授权清单实测有两项

```bash
adb shell appops query-op android:mock_location allow
#   uni.UNID654FA4          ← 第三方校园跑类应用，也持有 mock 授权
#   dev.locationlab         ← 本应用
```

mock 授权是**允许清单**，不是独占锁。目前本应用能正常跑，是因为那个应用没在运行；
**一旦它也被拉起来写定位，两边会交替广播 → 位置在两个坐标之间乱跳**。

要彻底避免（B 机配置时更要注意）：

```bash
# 二选一：撤销它的授权，或在使用 Liberun 期间确保它不在跑
adb shell appops set uni.UNID654FA4 android:mock_location default
adb shell am force-stop uni.UNID654FA4
```

---

## 4. App 运行期产生的状态

| 状态 | 说明 | 停止后 |
|---|---|---|
| test provider × 3 | `gps` / `network` / `fused`，`enabled=true`，每 500 ms 更新 | 全部 remove |
| `PARTIAL_WAKE_LOCK` | 名字 `LocationLab:inject` | 释放 |
| 前台服务 | `TrackInjectService`，`foregroundServiceType=location` | 停止 |
| 常驻通知 | id `41`：「计圈中 / x 米 · N 圈」 | 移除 |
| 看门狗闹钟 | `AlarmManager.setInexactRepeating`，**120 秒** → `InjectWatchdogReceiver` | 取消 |

本机实测：未注入时 `provider [mock]` 计数 = **0**。

---

## 5. 应用内存储（`/data/data/dev.locationlab/shared_prefs/track-inject.xml`）

本机实测内容（坐标已略，避免位置外泄）：

```xml
<boolean name="running"  value="false" />
<float   name="distance" value="6378.153" />     <!-- 上次累计里程（米） -->
<string name="lats">…98 个点…</string>            <!-- 上次的跑道折线 -->
<string name="lons">…98 个点…</string>
<float   name="speed"    value="9.230769" />      <!-- 上次配速 km/h（= 6'30"/km） -->
<boolean name="clockwise" value="false" />
```

查看 / 清除：

```bash
adb shell run-as dev.locationlab cat shared_prefs/track-inject.xml   # 仅 debug 包可用
adb shell pm clear dev.locationlab                                   # 清空（会丢配置）
```

> 换机时想复用同一条跑道：把 `lats` / `lons` 抠出来，在 B 机用
> `am start … --ez run true --es latsStr "<lats>" --es lonsStr "<lons>"` 下发即可（详见 [PROVISION.md](PROVISION.md)）。

---

## 6. 执行过的 adb 操作（历史）

**持久性改动（当前仍然生效）**

```bash
pm grant dev.locationlab android.permission.ACCESS_FINE_LOCATION
pm grant dev.locationlab android.permission.ACCESS_COARSE_LOCATION
appops set dev.locationlab android:mock_location allow
cmd deviceidle whitelist +dev.locationlab
appops set dev.locationlab RUN_IN_BACKGROUND allow
install -r -t app-debug.apk            # 多次覆盖安装
```

`settings put secure mock_location 1` 曾经执行过，但当前值已被系统/其它应用改回 `0`，且不影响功能。

**临时 / 测试用（不改变最终状态）**

```bash
am start -n dev.locationlab/.MainActivity --ez pin true --es pinLatStr … --es pinLonStr …
am start -n dev.locationlab/.MainActivity --ez run true --es speed … --es latsStr … --es lonsStr …
am start -n dev.locationlab/.MainActivity --ez stop true     # 每次验证后都执行
am crash dev.locationlab / am force-stop dev.locationlab     # 测续跑、重启
logcat -c
input keyevent KEYCODE_WAKEUP / input tap <x> <y>
screencap / uiautomator dump / dumpsys …                     # 只读
adb kill-server && adb start-server                          # 重新触发 USB 授权弹窗
```

---

## 7. 构建环境与本地配置

| 项目 | 本机值 | 说明 |
|---|---|---|
| JDK | Eclipse Adoptium **JDK 21**（`C:\Program Files\Eclipse Adoptium\jdk-21.0.12.101-hotspot`） | `JAVA_HOME` |
| Gradle 缓存 | `GRADLE_USER_HOME=G:\noRun\.gradle\user-home` | 支持 `--offline` |
| 镜像开关 | `LOCATIONLAB_GRADLE_MIRROR=1` | 国内 Maven 镜像 |
| `local.properties` | `sdk.dir=C:\Users\ROG\AppData\Local\Android\Sdk` + `AMAP_API_KEY=fbdac9e1…0635`（32 位） | **不入库** |
| APK 签名（debug） | SHA-1 `fccf4fd0a4039cdb20d21d8d649a235a85bf5d9c`<br>SHA-256 `fe952fc8…a7715` | 高德 Key 绑定的就是这组值 + 包名 |
| 已装版本 | `versionName=0.1.0`，首次安装 `2026-11-26 15:49:29`，最后更新 `2026-11-29 18:08:51` | — |
| APK 输出 | `app/build/outputs/apk/debug/app-debug.apk` | `minSdk 26 / target 35 / arm64-v8a + armeabi-v7a` |
| git | `http.proxy=127.0.0.1:7890`、`http.sslBackend=openssl`、`http.version=HTTP/1.1` | 仅影响推送 |
| GitHub 凭据 | Windows 凭据管理器 `git:https://github.com`（用户 `impa-Rosetta`） | 系统级 |

---

## 8. 换机 / 给别人复现

一键脚本（推荐）：

```bash
./scripts/provision.sh -a app/build/outputs/apk/debug/app-debug.apk --verify
```

```powershell
.\scripts\provision.ps1 -Apk app\build\outputs\apk\debug\app-debug.apk -Verify
```

细节（必点的 4 项界面开关、跑道参数迁移、8 点验收清单）见 [PROVISION.md](PROVISION.md)。

---

## 9. 一键还原

```bash
adb shell am start -n dev.locationlab/.MainActivity --ez stop true
adb shell appops set dev.locationlab android:mock_location default
adb shell settings put secure mock_location 0
adb shell appops set dev.locationlab RUN_IN_BACKGROUND default
adb shell cmd deviceidle whitelist -dev.locationlab
adb shell pm clear dev.locationlab
# adb uninstall dev.locationlab

adb shell dumpsys location | grep -c "provider \[mock\]"     # 必须 0
```

界面侧再恢复：开发者选项里的「模拟位置信息应用」改回无、电池「应用启动管理」恢复自动管理、多任务解锁。
