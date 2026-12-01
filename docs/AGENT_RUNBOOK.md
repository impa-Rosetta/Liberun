# Liberun — Agent Deployment Runbook

目标读者：**能执行 shell 命令的自动化 agent**（或严格照抄命令的人）。
读完本文应能在一台陌生手机上完成：环境检查 → 安装 → 授权 → 注入验证 → 还原，并给出机器可读结论。

约定：

- `APP=dev.locationlab`，入口 `dev.locationlab/.MainActivity`
- 所有命令可重复执行（幂等）；**失败时不要跳过，按 §8 处理**
- 需要人工操作的步骤统一标 **[HUMAN]**
- 结束时必须满足 §7 的还原要求

---

## 0. 前置检查（不通过就不要往下走）

```bash
echo "PW=$(pwd)"
adb version                                   # 需要 platform-tools（任意较新版本）
adb devices -l                                # 需要一行以 "device" 结尾

SERIAL=$(adb devices | awk 'NR>1 && $2=="device"{print $1; exit}')
echo "SERIAL=$SERIAL"
adb -s "$SERIAL" shell getprop ro.product.cpu.abi        # 期望含 arm64 或 armeabi
adb -s "$SERIAL" shell getprop ro.build.version.sdk      # 期望 >= 26
adb -s "$SERIAL" shell getprop ro.build.version.release
adb -s "$SERIAL" shell getprop ro.build.version.ota      # 鸿蒙会显示形如 HBP-AL00 4.2.0.x
adb -s "$SERIAL" shell settings get secure location_mode # 期望 3；为 0 时测试源会被系统停用
```

判定表：

| 检查 | 通过条件 | 不通过怎么办 |
|---|---|---|
| `adb devices` | 状态 `device` | 见 §8「unauthorized / offline」 |
| `ro.product.cpu.abi` | `arm64-v8a` 或 `armeabi-v7a` | x86 设备/模拟器：地图不可用，只能验注入 |
| `ro.build.version.sdk` | ≥ 26 | 系统太老，停止部署 |
| 纯血鸿蒙（`ro.build.version.sdk` 为空 / 无 `init.svc.adbd`） | — | HarmonyOS NEXT 无法安装，停止 |

构建侧（只有在需要自己编译时才检查）：

```bash
java -version            # 17 或 21
echo "$ANDROID_HOME"     # 指向含 platforms/android-35 的 SDK
ls "$ANDROID_HOME/build-tools/35.0.0/aapt2"*
```

---

## 1. 记录原始状态（用于还原）

```bash
SNAP=snapshot-$(date +%s).txt
{
  echo "appops=$(adb -s "$SERIAL" shell appops get "$APP" android:mock_location 2>&1)"
  echo "secure_mock=$(adb -s "$SERIAL" shell settings get secure mock_location 2>&1)"
  echo "mock_apps=$(adb -s "$SERIAL" shell appops query-op android:mock_location allow 2>&1)"
  echo "installed=$(adb -s "$SERIAL" shell pm list packages "$APP" 2>&1)"
  echo "version=$(adb -s "$SERIAL" shell dumpsys package "$APP" 2>&1 | grep versionName)"
  echo "battery_whitelist=$(adb -s "$SERIAL" shell dumpsys deviceidle whitelist 2>&1 | grep "$APP")"
} | tee "$SNAP"
```

**必须**保留 `mock_apps`（原有的模拟位置应用列表）与 `secure_mock`，§7 要按它们还原。

---

## 2. 取得 APK

三条路，按可用性选一条：

```bash
# A. 已有产物
APK=app/build/outputs/apk/debug/app-debug.apk

# B. 本地构建
printf 'sdk.dir=%s\n' "$ANDROID_HOME" > local.properties
[ -n "$AMAP_API_KEY" ] && printf 'AMAP_API_KEY=%s\n' "$AMAP_API_KEY" >> local.properties
./gradlew :app:assembleDebug

# C. 依赖已缓存时离线构建
./gradlew --offline :app:assembleDebug
```

构建门禁 **G1**：

```bash
"$ANDROID_HOME/build-tools/35.0.0/aapt2" dump badging "$APK" | head -1
# 通过条件：包含 package: name='dev.locationlab' 与 minSdkVersion:'26'
```

---

## 3. 安装

```bash
adb -s "$SERIAL" install -r -t "$APK"
```

- 输出 `Success` → 通过
- 输出 `INSTALL_FAILED_ABORTED: User rejected permissions` → **[HUMAN]** 手机上出现了安装确认框，重跑命令并让用户点「允许」；鸿蒙还需要关闭「纯净模式」（见 [HARMONYOS_SETUP](HARMONYOS_SETUP.md) §3）
- 输出 `INSTALL_FAILED_UPDATE_INCOMPATIBLE` → 签名不同，先 `adb uninstall "$APP"` 再装（会丢数据）
- 输出 `INSTALL_FAILED_INSUFFICIENT_STORAGE` → 清理空间

门禁 **G2**：

```bash
adb -s "$SERIAL" shell dumpsys package "$APP" | grep -E 'versionName|lastUpdateTime'
```

---

## 4. 配置（全自动，不需要点屏幕）

```bash
adb -s "$SERIAL" shell pm grant "$APP" android.permission.ACCESS_FINE_LOCATION
adb -s "$SERIAL" shell pm grant "$APP" android.permission.ACCESS_COARSE_LOCATION
adb -s "$SERIAL" shell pm grant "$APP" android.permission.POST_NOTIFICATIONS      # API 33+ 才有；失败可忽略
adb -s "$SERIAL" shell appops set "$APP" android:mock_location allow
adb -s "$SERIAL" shell settings put secure mock_location 1
adb -s "$SERIAL" shell cmd deviceidle whitelist +"$APP"
adb -s "$SERIAL" shell appops set "$APP" RUN_IN_BACKGROUND allow
```

门禁 **G3**：

```bash
adb -s "$SERIAL" shell appops get "$APP" android:mock_location   # 期望: allow
```

华为/鸿蒙还需要用户手动做两件事，**[HUMAN]**：

1. 设置 → 电池 → 应用启动管理 → Liberun → 关闭「自动管理」→ 三个开关全开
2. 最近任务里给 Liberun 加锁

（不做也能跑，但锁屏/后台一段时间后可能被系统回收；我们的看门狗会在 2 分钟内兜底拉起。）

---

## 5. 验证注入

### 5.1 定点（最省事，先跑这个）

```bash
adb -s "$SERIAL" shell am start -n "$APP/.MainActivity" \
  --ez pin true --es pinLatStr 22.540000 --es pinLonStr 114.050000
sleep 6
adb -s "$SERIAL" shell dumpsys location | grep -c "provider \[mock\]"     # 期望 3
```

读回系统发布给 App 的位置（带 `mock` 与卫星字段）：

```bash
adb -s "$SERIAL" shell dumpsys location | sed -n '/^    gps provider/,+4p'
# 期望包含： mock {Bundle[{satellites=9, maxCn0=25, meanCn0=16}]}  以及 enabled=true
```

门禁 **G4**（坐标冻结 + 计时递增，且"活着"）：

```bash
adb -s "$SERIAL" shell uiautomator dump /sdcard/u.xml >/dev/null
adb -s "$SERIAL" shell cat /sdcard/u.xml | grep -oE '30\.[0-9]+, 120\.[0-9]+' | head -1
sleep 6
adb -s "$SERIAL" shell uiautomator dump /sdcard/u.xml >/dev/null
adb -s "$SERIAL" shell cat /sdcard/u.xml | grep -oE '30\.[0-9]+, 120\.[0-9]+' | head -1
# 两次读数差应 < 1 米（定点带 ±0.3 m 微动）；界面上的 00:00:xx 必须递增
```

同时用 `dumpsys` 看 `vel`：定点模式应约 0.4–0.8 m/s（不是 0，也不是 3+）。

### 5.2 跑圈（验证引擎 + 配速 + 朝向）

```bash
LATS="22.539700,22.539700,22.539900,22.540200,22.540500,22.540700,22.540700,22.540500,22.540200,22.539900,22.539700"
LONS="114.049700,114.050300,114.050600,114.050600,114.050600,114.050300,114.049700,114.049400,114.049400,114.049400,114.049700"
adb -s "$SERIAL" shell am start -n "$APP/.MainActivity" \
  --ez run true --es speed 12 --es latsStr "$LATS" --es lonsStr "$LONS"
sleep 6
adb -s "$SERIAL" logcat -d -s LocationLabInject:I | tail -3
# 期望: start gps:OK network:OK fused:OK lap=<米数> pin=false
```

门禁 **G5**：速度/朝向随时间变化

```bash
for i in 1 2 3; do
  adb -s "$SERIAL" shell dumpsys location \
    | sed -n '/^    gps provider/,+3p' | grep -o 'vel=[0-9.]* bear=[0-9.]*'
  sleep 10
done
# 期望：vel ≈ speed/3.6（12 km/h → ~3.3），bear 三次不完全相同
```

通知栏也应出现 `x 米 · N 圈` 与 `配速 m'ss"`：

```bash
adb -s "$SERIAL" shell dumpsys notification --noredact | grep -E '米 ·|配速'
```

### 5.3 停止并确认清理

```bash
adb -s "$SERIAL" shell am start -n "$APP/.MainActivity" --ez stop true
sleep 3
adb -s "$SERIAL" shell dumpsys location | grep -c "provider \[mock\]"    # 期望 0
adb -s "$SERIAL" logcat -d -s LocationLabInject:I | tail -1
# 期望: stop gps:已移除 network:已移除 fused:已移除
```

门禁 **G6**：无崩溃

```bash
adb -s "$SERIAL" logcat -d -b crash | tail -20     # 期望空
```

---

## 6. 视觉验证（可选，需要敲屏幕）

```bash
adb -s "$SERIAL" shell am start -n "$APP/.MainActivity"
adb -s "$SERIAL" exec-out screencap -p > main.png     # 屏幕必须亮着，否则是纯黑
```

- 屏幕熄灭时 `mCurrentFocus` 为 `null`、截图全黑 → 先 `adb shell input keyevent KEYCODE_WAKEUP`
- 地图首次使用需要点「同意并加载高德地图」：`uiautomator dump` 找到该文本的 bounds 再 `input tap <cx> <cy>`
- 计圈页验收：统计卡有公里/时长/配速；地图上有淡色计划轨迹 + **深色粗线实际轨迹** + 会转向的箭头；圆形按钮为「结束」

---

## 7. 还原（必须执行）

```bash
adb -s "$SERIAL" shell am start -n "$APP/.MainActivity" --ez stop true
sleep 2

# 还原模拟位置应用：把原本的 mock 应用写回（从 §1 的 snapshot 里取），没有就清空
adb -s "$SERIAL" shell appops set "$APP" android:mock_location default
adb -s "$SERIAL" shell settings put secure mock_location "${ORIGINAL_SECURE_MOCK:-0}"
# 若 snapshot 里 mock_apps 有值，例如 uni.UNID654FA4：
# adb -s "$SERIAL" shell appops set uni.UNID654FA4 android:mock_location allow

adb -s "$SERIAL" shell appops set "$APP" RUN_IN_BACKGROUND default
adb -s "$SERIAL" shell cmd deviceidle whitelist -"$APP"

# 需要卸载时（会丢 App 数据）
# adb -s "$SERIAL" uninstall "$APP"
```

还原校验：

```bash
adb -s "$SERIAL" shell dumpsys location | grep -c "provider \[mock\]"    # 必须为 0
adb -s "$SERIAL" shell appops get "$APP" android:mock_location           # 期望 default 或 no-op
```

---

## 8. 错误矩阵

| 现象 | 诊断命令 | 处理 |
|---|---|---|
| `adb: device unauthorized` | `adb devices` | **[HUMAN]** 解锁手机点「允许 USB 调试」；仍不行：`adb kill-server && adb start-server`，重新插拔，或撤销 USB 调试授权后重连 |
| `adb: no devices/emulators found` | `adb devices -l` | 换线/换口；确认 `USB 调试` 已开（鸿蒙还需关闭纯净模式不影响 adb） |
| `am start` → `Unknown option: --ed` | `adb shell am` | Android 12 的 `am` 不支持 `--ed`，本手册统一用 `--es` 字符串 |
| 注入后 `mock provider = 0` | `adb logcat -d -s LocationLabInject:I` | 日志会写每个 provider 的结果：`SecurityException` → 回 §4；`跑道点不足` → extras 没带上 |
| UI 提示「测试源已存在」 | `adb shell dumpsys location \| grep 'provider \['` | 系统里残留旧测试源：重启手机，或把「模拟位置信息应用」切到别的 App 再切回来 |
| 注入几分钟后失效 | `adb shell dumpsys notification --noredact \| grep 停顿` | 系统冻结/回收：做 §4 的保活三件套；看门狗 2 分钟内会自动拉起（里程从上次继续） |
| 定点模式定位像"没生效" | `dumpsys location` 看 `vel` 是否 ≈0.5 | 新版已给微动；若仍被接收端丢弃，说明对方用 HMS 自有通道（不受 test provider 影响） |
| 地图白屏/网格/水印 | `adb logcat -d \| grep -i amap` | Key 未配 / 平台选错 / SHA-1 不匹配，见 [AMAP_KEY](AMAP_KEY.md) §6 |
| `aapt2: command not found` | `ls $ANDROID_HOME/build-tools` | 装 Build Tools 35.0.0，或改用当前已装版本的 aapt2 |
| 构建报 `SDK location not found` | `cat local.properties` | 写入 `sdk.dir=...`（Windows 路径需转义，如 `C\:\\Users\\me\\Android\\Sdk`） |

---

## 9. 一键脚本

### bash（Linux / macOS / Git Bash）

```bash
#!/usr/bin/env bash
set -uo pipefail
APP=dev.locationlab
S=$(adb devices | awk 'NR>1 && $2=="device"{print $1; exit}')
[ -z "${S:-}" ] && { echo "NO_DEVICE"; exit 2; }
A() { adb -s "$S" shell "$@"; }

pass=0; fail=0
chk() { if eval "$2" >/dev/null 2>&1; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }

chk G1_arch "A getprop ro.product.cpu.abi | grep -qE 'arm'"
chk G2_installed "A dumpsys package $APP | grep -q versionName"
A appops set "$APP" android:mock_location allow
A settings put secure mock_location 1
chk G3_appops "A appops get $APP android:mock_location | grep -q allow"

A am start -n "$APP/.MainActivity" --ez pin true --es pinLatStr 22.54 --es pinLonStr 114.05
sleep 6
chk G4_pin "test \"\$(A dumpsys location | grep -c 'provider \[mock\]')\" -eq 3"

A am start -n "$APP/.MainActivity" --ez stop true
sleep 3
chk G5_clean "test \"\$(A dumpsys location | grep -c 'provider \[mock\]')\" -eq 0"
chk G6_nocrash "test -z \"\$(adb -s $S logcat -d -b crash | tail -5)\""

echo "RESULT pass=$pass fail=$fail"
[ "$fail" -eq 0 ] || exit 1
```

### PowerShell（Windows）

```powershell
$APP='dev.locationlab'
$S = (adb devices | Select-String '\sdevice$' | ForEach-Object { ($_ -split '\s+')[0] } | Select-Object -First 1)
if (-not $S) { 'NO_DEVICE'; exit 2 }
function A { param([string]$cmd) adb -s $S shell $cmd }
$fail = 0
function Chk { param($name,$ok) if ($ok) { "PASS $name" } else { "FAIL $name"; $script:fail++ } }

Chk 'G1_arch'      ((A 'getprop ro.product.cpu.abi') -match 'arm')
Chk 'G2_installed' ((A "dumpsys package $APP") -match 'versionName')
A "appops set $APP android:mock_location allow" | Out-Null
A 'settings put secure mock_location 1' | Out-Null
Chk 'G3_appops'    ((A "appops get $APP android:mock_location") -match 'allow')
A "am start -n $APP/.MainActivity --ez pin true --es pinLatStr 22.54 --es pinLonStr 114.05" | Out-Null
Start-Sleep 6
Chk 'G4_pin'       (((A 'dumpsys location') | Select-String 'provider \[mock\]').Count -eq 3)
A "am start -n $APP/.MainActivity --ez stop true" | Out-Null
Start-Sleep 3
Chk 'G5_clean'     (((A 'dumpsys location') | Select-String 'provider \[mock\]').Count -eq 0)
Chk 'G6_nocrash'   (-not (adb -s $S logcat -d -b crash | Select-Object -Last 5))
"RESULT fail=$fail"
```

---

## 10. 机器可读结论（建议输出）

```json
{
  "serial": "2SX0224417000024",
  "device": { "model": "HBP-AL00", "sdk": 31, "abi": "arm64-v8a", "os": "HarmonyOS 4.2.0" },
  "apk": { "installed": true, "versionName": "0.1.0" },
  "config": { "mock_appops": "allow", "secure_mock": "1", "battery_whitelist": true },
  "gates": { "G1": "pass", "G2": "pass", "G3": "pass", "G4": "pass", "G5": "pass", "G6": "pass" },
  "artifacts": { "screenshots": ["main.png"], "snapshot": "snapshot-1733.txt" },
  "restored": true
}
```

---

## 11. Agent 守则

1. **永远以 `--ez stop true` 结束**，并校验 `mock provider = 0`
2. 改任何全局状态前先做 §1 快照，结束按 §7 还原
3. 不要在用户的主力机上长时间保持注入；验证完就停
4. 不要提交 `local.properties`（含高德 Key）、签名文件与本地产物
5. 需要人工操作时明确输出 `[HUMAN]` 提示，不要静默失败
6. 长 `latsStr` 可能被某些 ADB 前端截断：自动测试用 ≤40 个点，或改走界面
