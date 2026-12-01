# 定位乱跳 / 用不了：完整设置清单与排查手册

换了机器、自己申请了高德 Key，却出现「定位乱跳」——**99% 不是 Key 的问题**。
Key 只影响地图瓦片能不能显示，一点不影响注入本身。下面是按顺序要做的全部设置，以及乱跳的分类排查。

> 快速自检：把 [第 2 节](#2-一键诊断脚本) 的脚本跑一遍，贴输出即可定位问题。

---

## 0. 先分清是哪一种「乱」

| 症状 | 最可能的原因 | 跳到哪一节 |
|---|---|---|
| 地图空白/网格/只有水印，但 App 里的数字在动 | 高德 Key 没配好 | [§1.12](#112-高德-key)、[§3](#3-乱跳排查表) |
| 位置在**两个点之间来回跳**（一会儿跑道、一会儿真实位置） | 有第二个模拟位置应用在抢，或某个 provider 没被顶替 | [§1.6](#116-设为模拟位置应用必须唯一)、[§4.1](#41-两个-app-抢同一个-provider) |
| 位置**整体偏移** 400–600 米（跑道画在河对岸） | 坐标系混用（WGS-84 / GCJ-02） | [§4.3](#43-整体偏移-400600-米) |
| 位置每隔几秒**跳一段**（不连续但方向对） | 进程被冻结/回收后又续跑 | [§1.9](#119-后台保活三件套必须做) |
| 位置完全不动，系统还是真实定位 | 没设为模拟位置应用 / 系统定位开关被关 | [§1.1](#111-系统定位开关必须开着)、[§1.6](#116-设为模拟位置应用必须唯一) |
| 轨迹对，但速度/朝向乱 | 速度参数单位错了（要 km/h，不是 m/s） | [§3](#3-乱跳排查表) |

---

## 1. 必做设置清单（14 项）

### 1.1 系统定位开关必须开着

```
设置 → 位置信息 → 打开
```

**关掉定位开关，测试 provider 也会被系统停用**，于是所有 App 拿到的是缓存或真实值——这是最容易被忽略的一条。

```bash
adb shell settings get secure location_mode     # 期望 3（高精度）
```

### 1.2 关掉「提高精度」的 Wi-Fi/蓝牙扫描（推荐）

```
设置 → 位置信息 → 位置服务 → 提高精度 / Wi-Fi 扫描、蓝牙扫描 → 关
```

开着时系统会用真实 Wi-Fi/基站再算一遍位置（尤其影响 `fused`），和注入的位置打架。

### 1.3 确认包名没被改

高德 Key 绑定包名，改包名 = Key 立刻失效。

```bash
adb shell dumpsys package dev.locationlab | grep -m1 versionName
aapt2 dump badging app-debug.apk | head -1        # 期望 package: name='dev.locationlab'
```

如果你改过 `applicationId`，**Key 必须按新包名重新申请**。

### 1.4 授予精确位置权限

```bash
adb shell pm grant dev.locationlab android.permission.ACCESS_FINE_LOCATION
adb shell pm grant dev.locationlab android.permission.ACCESS_COARSE_LOCATION
```

```bash
adb shell dumpsys package dev.locationlab | grep -E 'ACCESS_(FINE|COARSE)_LOCATION: granted'
```

### 1.5 授予通知权限（Android 13+）

前台服务没有通知也能跑，但会被系统更快回收，表现为「过一会儿就不动了」。

```bash
adb shell pm grant dev.locationlab android.permission.POST_NOTIFICATIONS
```

### 1.6 设为模拟位置应用（**必须唯一**）

```
设置 → 系统和更新 → 开发人员选项 → 选择模拟位置信息应用 → Liberun
```

或命令行（等效）：

```bash
adb shell appops set dev.locationlab android:mock_location allow
adb shell settings put secure mock_location 1
```

**关键检查**：系统里同时只能有一个「模拟位置应用」在生效，但**已经授予过权限的其它 App 仍然可以继续写位置**。这就是「来回跳」的头号原因。

```bash
adb shell appops get dev.locationlab android:mock_location      # 期望 allow
adb shell appops query-op android:mock_location allow           # 只应该出现 dev.locationlab
```

如果还列出别的包（旧的模拟定位 App、某运动 App 的模拟功能、旧版本），先卸载/停用它们：

```bash
adb shell am force-stop <那个包名>
adb uninstall <那个包名>
```

### 1.7 确认三个 provider 都被顶替

```bash
adb shell dumpsys location | grep -c "provider \[mock\]"        # 期望 3
adb shell logcat -d -s LocationLabInject:I | tail -3
# 期望: start gps:OK network:OK fused:OK ...
```

如果是 `fused:IllegalArgumentException` 之类，见 [§4.2](#42-fused-顶替不了)。

### 1.8 App 内状态卡要显示「注入中」

主界面状态卡出现 **「部分失败」** 说明至少一个 provider 没建起来，界面右上角通知也会写「部分失败」。这时读那个 provider 的 App 会拿到真实定位。

### 1.9 后台保活三件套（必须做）

```
设置 → 电池 → 应用启动管理 → Liberun → 关闭「自动管理」→ 自启动/关联启动/后台活动 全开
设置 → 应用和服务 → 应用管理 → Liberun → 耗电管理 → 允许后台活动
多任务界面 → Liberun 卡片 → 下拉加锁
```

```bash
adb shell cmd deviceidle whitelist +dev.locationlab
adb shell dumpsys deviceidle whitelist | grep dev.locationlab
```

被冻结/回收后恢复，位置会从上次进度继续——如果同时还有别的 App 在写位置，就是你看到的「跳」。

### 1.10 清掉旧的运行状态

如果之前装过旧版本、或注入被强杀过，会残留「上次里程」并在启动时自动续跑，看起来像「一上来就在中途」。

```bash
adb shell am force-stop dev.locationlab
adb shell pm clear dev.locationlab          # 清数据（会清掉已保存的轨迹与里程）
```

### 1.11 参数单位别填错

- **配速**：`6:30` 表示 6 分 30 秒/公里（不是 6.5 公里/小时）
- **速度（adb `--es speed`）**：单位是 **km/h**
- 改完参数后必须**重新点「开始计圈」**，否则服务还是用上一组参数

### 1.12 高德 Key

| 检查项 | 正确做法 |
|---|---|
| 平台 | 创建 Key 时必须选 **Android 平台** |
| 包名 | 与应用 `applicationId` 完全一致 |
| SHA-1 | 用**你本机**构建用的证书：`keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android | grep SHA1`，去掉冒号后填 |
| 写入位置 | `local.properties` 里的 `AMAP_API_KEY=...`（**不要带 BOM**） |
| 生效方式 | 改完 Key **必须重新构建 + 重装**，只改文件不重建无效 |
| 校验 | 打开地图界面，能看到街道底图即成功；`adb logcat -d | grep -i amap` 看鉴权错误 |

常见鉴权错误：`INVALID_USER_SCODE`（SHA-1 不匹配）、`USERKEY_PLAT_NOMATCH`（平台选错）、`INVALID_USER_KEY`（Key 错或刚建未生效）。

> Windows 上用 PowerShell 写 `local.properties` 极易带上 BOM，导致 Key 读不到：
> ```powershell
> [IO.File]::WriteAllText("local.properties", "sdk.dir=C\:\\Android\\Sdk`nAMAP_API_KEY=你的Key", (New-Object Text.UTF8Encoding($false)))
> ```

### 1.13 首次使用要点一次「加载地图」

高德要求隐私授权（`updatePrivacyShow/Agree` 已在代码里内置），但界面首次仍需点击同意，否则地图不渲染。

### 1.14 不要反复切换「模拟位置信息应用」

切换会把我们注册的 test provider 移除。切回来之后要**重新点开始计圈**。

---

## 2. 一键诊断脚本

```bash
#!/usr/bin/env bash
APP=dev.locationlab
S=$(adb devices | awk 'NR>1 && $2=="device"{print $1; exit}')
A() { adb -s "$S" shell "$@"; }

echo "== 1 系统定位 =="; A settings get secure location_mode
echo "== 2 包名/版本 =="; A dumpsys package $APP | grep -m1 versionName
echo "== 3 位置权限 =="; A dumpsys package $APP | grep -E 'ACCESS_(FINE|COARSE)_LOCATION: granted'
echo "== 4 mock 授权 =="; A appops get $APP android:mock_location
echo "== 5 其它模拟定位 App =="; A appops query-op android:mock_location allow
echo "== 6 secure mock_location =="; A settings get secure mock_location
echo "== 7 电池白名单 =="; A dumpsys deviceidle whitelist | grep -c $APP
echo "== 8 当前 mock provider 数 =="; A dumpsys location | grep -c 'provider \[mock\]'
echo "== 9 注入日志 =="; adb -s "$S" logcat -d -s LocationLabInject:I | tail -5
echo "== 10 高德鉴权 =="; adb -s "$S" logcat -d | grep -iE 'amap|INVALID_USER|USERKEY' | tail -5
```

判读：

- 1 不是 `3` → 打开定位
- 3 没有 `granted` → 补权限
- 4 不是 `allow` → 补 mock 授权
- **5 出现了本 App 以外的包 → 这就是「来回跳」的原因**
- 8 不是 `3` → 有 provider 没顶替，看 9 的日志
- 10 有 `INVALID_USER_SCODE` → Key 与签名不匹配

---

## 3. 乱跳排查表

| 现象 | 原因 | 处理 |
|---|---|---|
| 两点之间来回跳 | 第二个模拟定位 App 在写同一个 provider | 卸载/停用并撤销其 mock 授权；重启手机 |
| 大部分时间对，偶尔跳回真实位置 | 某个 provider（多为 `fused`）没顶替 | 看日志确认哪个失败；见 §4.2 |
| 每隔几秒往前跳一段 | 进程被冻结后恢复（看门狗续跑） | 做 §1.9；把「停顿 N 次」降下来 |
| 位置一直在真实点，不动 | 没设为模拟位置应用 | §1.6 |
| 轨迹在跑，但只有部分 App 看到 | 那个 App 用 HMS 自有定位通道 | 见 §4.4，test provider 影响不到它 |
| 偏移几百米 | 坐标系混用 | 见 §4.3 |
| 速度忽高忽低/朝向乱转 | speed 单位错、或配速填成 `6.5`（本意 6'30"） | §1.11 |
| 地图白屏但注入正常 | Key 问题 | §1.12 |

---

## 4. 原理解释

### 4.1 两个 App 抢同一个 provider

Android 的 `LocationManager` 对每个 provider 只有一套测试源。两个被授权 `android:mock_location` 的应用都在调
`setTestProviderLocation`，系统就按调用顺序交替广播 → 接收端看到的位置在两者之间跳。
**mock 授权是「允许清单」，不是「独占锁」**，所以必须保证只有一个在跑。

### 4.2 fused 顶替不了

`gps` / `network` 是 AOSP 标准 provider，测试源一定建得起来；`fused` 由 GMS 或厂商服务（HMS）注册，
有些系统拒绝替换。本应用对三个 provider **各自独立 try/catch**：`fused` 失败不影响 `gps`/`network`，
但读 `fused` 的 App（很多地图/运动 App 默认读它）会拿到真实定位。

判断：

```bash
adb shell logcat -d -s LocationLabInject:I | grep -o 'fused:[A-Za-z]*'
adb shell dumpsys location | sed -n '/^    fused provider/,+2p'
```

处理：优先让接收端读 `gps`（多数 App 会自动回退）；或换一台 `fused` 可被顶替的机型验证。

### 4.3 整体偏移 400–600 米

`LocationManager` 里的坐标是 **WGS-84**，高德地图显示的是 **GCJ-02**，两者差几百米。
本项目的约定：

```
地图上点击 → 反解成 WGS-84 存下来 → 注入系统（WGS-84）→ 绘制时再用 CoordinateConverter 转 GCJ-02
```

如果你自己改了代码（比如把 AMap 的 `LatLng` 直接当结果存起来），偏移就会出现。
保持「内部一律 WGS-84，只在绘制前转换」这条规则即可。

### 4.4 有些 App 收不到，属正常

华为 HMS 自有的定位通道（`com.huawei.lbs` 内部计算的 fused 位置）、以及少数自带定位 SDK 的 App，
不走 `LocationManager` 的 provider，所以 test provider 对它们无效。这类 App 无论跑圈还是定点都会显示真实位置。

### 4.5 为什么「停顿 N 次」会涨

系统冻结进程时注入暂停；恢复后我们从上次进度继续（里程持久化），中间那段时间是空缺。
所以「位置跳了一段」而不是「跳回起点」——这是预期行为，不是 bug。

---

## 5. 最短路径复现

```bash
adb shell pm grant dev.locationlab android.permission.ACCESS_FINE_LOCATION
adb shell appops set dev.locationlab android:mock_location allow
adb shell settings put secure mock_location 1
adb shell cmd deviceidle whitelist +dev.locationlab
adb shell appops query-op android:mock_location allow       # 确认只有本 App
adb shell am start -n dev.locationlab/.MainActivity --ez pin true --es pinLatStr 22.54 --es pinLonStr 114.05
sleep 6
adb shell dumpsys location | grep -c 'provider \[mock\]'    # 必须是 3
```

三个 provider 都在、且只有本 App 被授权，就不会再乱跳。
