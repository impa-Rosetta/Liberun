# 给第二台手机做同样配置

目标：A 机（已配好、能正常跑）的状态，原样复制到 B 机（同系统）。
大部分设置是 adb 一条命令，只有 4 项必须手点。

---

## 0. 两个关键结论（先看这个）

**① 高德 Key 不用重新申请。**
Key 绑定的是 **包名 + 签名证书 SHA-1**，跟设备无关。只要 B 机装的是**同一个 APK**（同一个 debug 证书签的），
`dev.locationlab` + 同一 SHA-1，同一个 Key 就能用。
只有当你重新签名打包（换 keystore）时才需要申请新 Key。

**② 跑道参数不会自动同步。**
上一台的弯心/轨迹存在 App 私有目录里，B 机是空的。要跑同一条跑道，按 [§4](#4-把-a-机的跑道搬到-b-机) 传一次。

---

## 1. 一条命令配好（推荐）

```bash
# Git Bash / macOS / Linux
./scripts/provision.sh -a app/build/outputs/apk/debug/app-debug.apk --verify
```

```powershell
# Windows PowerShell
.\scripts\provision.ps1 -Apk app\build\outputs\apk\debug\app-debug.apk -Verify
```

脚本会自动完成并逐项校验：

| 步骤 | 内容 |
|---|---|
| 1 | 检查设备（型号/架构/SDK），可选安装 APK |
| 2 | 授予 `ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION` / `POST_NOTIFICATIONS` |
| 3 | `appops set … mock_location allow` + `settings put secure mock_location 1` |
| 3' | **检查还有谁持有 mock 授权**，有别的应用就打印撤销命令（乱跳的头号原因） |
| 4 | `appops set … RUN_IN_BACKGROUND allow` + 电池优化白名单 |
| 5 | 校验 `location_mode = 3` |
| 6 | 统计当前 mock provider 数（未注入时应为 0） |
| 7 | `--verify` 时跑一次定点注入：3 个 provider → 停止 → 清理为 0 |

最后输出 `PASS=n FAIL=m`，并把需要手点的 4 项再列一遍。

---

## 2. 必须手点的 4 项（adb 改不了）

B 机按顺序做：

1. **系统定位打开**：设置 → 位置信息 → 开
   → 校验 `adb shell settings get secure location_mode` 为 `3`
2. **关闭「提高精度」的 Wi-Fi/蓝牙扫描**：设置 → 位置信息 → 位置服务 → 提高精度 / Wi-Fi 扫描、蓝牙扫描 → 关
   （开着的话系统会用真实 Wi-Fi/基站再算一遍位置，和注入的打架）
3. **应用启动管理**：设置 → 电池 → 应用启动管理 → Liberun → 关闭「自动管理」→ 自启动 / 关联启动 / 后台活动 **全开**
4. **多任务加锁**：多任务界面 → Liberun 卡片 → 下拉加锁

另外两项只在装包时相关：

- **退出纯净模式**：设置 → 系统和更新 → 纯净模式 → 退出（否则 `adb install` 会被拦）
- **USB 调试授权**：插线后手机弹窗点「允许」，勾选始终允许（`adb devices` 显示 `unauthorized` 就是没点）

---

## 3. 逐条等价命令（不想用脚本时）

```bash
S=<B 机的 serial>
adb -s $S install -r -t app/build/outputs/apk/debug/app-debug.apk

adb -s $S shell pm grant dev.locationlab android.permission.ACCESS_FINE_LOCATION
adb -s $S shell pm grant dev.locationlab android.permission.ACCESS_COARSE_LOCATION
adb -s $S shell pm grant dev.locationlab android.permission.POST_NOTIFICATIONS   # API 33+ 才有

adb -s $S shell appops set dev.locationlab android:mock_location allow
adb -s $S shell settings put secure mock_location 1
adb -s $S shell appops query-op android:mock_location allow      # 只应有 dev.locationlab

adb -s $S shell appops set dev.locationlab RUN_IN_BACKGROUND allow
adb -s $S shell cmd deviceidle whitelist +dev.locationlab
```

验证：

```bash
adb -s $S shell am start -n dev.locationlab/.MainActivity --ez pin true --es pinLatStr 22.54 --es pinLonStr 114.05
sleep 6
adb -s $S shell dumpsys location | grep -c "provider \[mock\]"    # 3
adb -s $S shell am start -n dev.locationlab/.MainActivity --ez stop true
sleep 3
adb -s $S shell dumpsys location | grep -c "provider \[mock\]"    # 0
```

---

## 4. 把 A 机的跑道搬到 B 机

A 机上的轨迹参数存在：

```
/data/data/dev.locationlab/shared_prefs/track-inject.xml
键：lats / lons（逗号分隔）、speed（km/h）、clockwise、pinLat / pinLon
```

导出（debug 包可用 `run-as`）：

```bash
A=<A 机的 serial>
adb -s $A shell run-as dev.locationlab cat shared_prefs/track-inject.xml
```

拿到 `lats` / `lons` 两段数字后，在 B 机上直接用意图启动同一条轨迹：

```bash
B=<B 机的 serial>
LATS="30.xxxx,30.xxxx,..."      # 从上面 xml 里复制
LONS="120.xxxx,120.xxxx,..."
adb -s $B shell am start -n dev.locationlab/.MainActivity \
  --ez run true --es speed 12 \
  --es latsStr "$LATS" --es lonsStr "$LONS"
```

> 也可以在 B 机上用界面重新点两个弯心（选择弯心 → 点两下），结果等价。
> 注意 adb 传的坐标必须是 **WGS-84**：界面点选会自动反解成 WGS-84，`latsStr/lonsStr` 也按 WGS-84 解释。

---

## 5. B 机验收清单

| # | 检查 | 通过条件 |
|---|---|---|
| G1 | `adb devices -l` | 显示 `device` |
| G2 | `pm list packages dev.locationlab` | 有本应用，`versionName` 与 A 机一致 |
| G3 | `dumpsys package … \| grep ACCESS_FINE_LOCATION` | `granted` |
| G4 | `appops get … android:mock_location` | `allow`，且 `query-op` 只有本应用 |
| G5 | `settings get secure location_mode` | `3` |
| G6 | 注入后 `dumpsys location \| grep -c "provider \[mock\]"` | `3` |
| G7 | 停止后同上 | `0` |
| G8 | 通知栏 | 出现「计圈中 / x 米 · N 圈」，坐标随时间变化 |

全绿即可正常使用；再把第 2 节的 4 个界面开关做完，就不用管后台被杀的问题了。

---

## 6. 两台的差异点

| 项目 | 是否相同 | 说明 |
|---|---|---|
| APK / 签名 / 包名 | 相同 | 同一个文件直接装 |
| 高德 Key | 相同 | 绑定包名+签名，与设备无关 |
| 权限 / appops / 电池白名单 | 需在 B 上重做 | 脚本已完成 |
| 界面 4 个开关 | 需在 B 上重做 | 手点 |
| 跑道 / 弯心参数 | 各自独立 | 按 §4 传或重新点选 |
| 里程、圈数 | 各自独立 | 首次使用自动从 0 开始 |
