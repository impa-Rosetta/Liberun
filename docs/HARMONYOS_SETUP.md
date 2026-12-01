# 鸿蒙 / HarmonyOS 4.2.0 设置指南

本文以 **华为 Pura 70 Ultra（HBP-AL00，HarmonyOS 4.2.0，Android 12 兼容层 / API 31）** 为实测基准，
逐项给出菜单路径与 adb 等价命令。其他 EMUI / HarmonyOS 4.x 机型路径基本一致，个别入口名称略有差别。

> HarmonyOS NEXT（纯血鸿蒙 5.x）没有 Android 兼容层，**本应用无法安装**，本文不适用。

---

## 0. 先确认系统定位本身是开着的

这一步最容易被跳过，但**关掉系统定位开关，测试 provider 也会被系统停用**，所有 App 只会拿到缓存或真实位置。

```
设置 → 位置信息 → 打开
```

```bash
adb shell settings get secure location_mode      # 期望 3（高精度）
```

顺手把「提高精度」用到的 Wi-Fi/蓝牙扫描关掉（否则系统会用真实 Wi-Fi/基站再算一遍位置，和注入的位置打架）：

```
设置 → 位置信息 → 位置服务 → 提高精度 / Wi-Fi 扫描、蓝牙扫描 → 关
```

---
## 1. 打开开发者选项

```
设置 → 关于手机 → 版本号（连点 7 次）→ 输入锁屏密码 → 提示「您已处于开发者模式」
```

验证（adb 已连接后）：

```bash
adb shell settings get global development_settings_enabled   # 期望 1
```

---

## 2. 打开 USB 调试并授权本机

```
设置 → 系统和更新 → 开发人员选项 → USB 调试（打开）
```

插线后手机会弹「是否允许 USB 调试？」，勾选 **始终允许使用这台计算机进行调试** → 允许。

```bash
adb devices          # 期望看到 "<serial>  device"
adb devices          # 若显示 "unauthorized"：解锁手机并在弹窗点「允许」
adb kill-server && adb start-server   # 弹窗没出现时重启 adb 服务再插拔一次
```

---

## 3. 关闭「纯净模式」（否则装不上第三方 APK）

```
设置 → 系统和更新 → 纯净模式 → 退出纯净模式
```

不关闭时的典型报错：

```
adb: failed to install ... INSTALL_FAILED_VERIFICATION_FAILURE
adb: failed to install ... Failure [INSTALL_FAILED_ABORTED: User rejected permissions]
```

> `INSTALL_FAILED_ABORTED: User rejected permissions` 也可能是系统弹了「是否安装」确认框而没人点。
> 重跑 `adb install` 并**在手机上点允许**即可。

---

## 4. 把 Liberun 设为「模拟位置信息应用」（核心一步）

```
设置 → 系统和更新 → 开发人员选项 → 选择模拟位置信息应用 → Liberun
```

- 列表里没有 Liberun：先正常启动一次 App 并授予位置权限，再回来看
- 该设置只允许同时选中一个 App；换选会顶掉原来的

adb 等价命令（两者等效，命令方式在自动化里更可靠）：

```bash
adb shell appops set dev.locationlab android:mock_location allow
adb shell settings put secure mock_location 1
adb shell appops get dev.locationlab android:mock_location    # 期望: android:mock_location: allow
```

---

## 5. 位置与通知权限

```
设置 → 应用和服务 → 应用管理 → Liberun → 权限 → 位置信息 → 仅使用期间允许 + 打开「精确位置」
设置 → 通知 → Liberun → 允许通知
```

```bash
adb shell pm grant dev.locationlab android.permission.ACCESS_FINE_LOCATION
adb shell pm grant dev.locationlab android.permission.ACCESS_COARSE_LOCATION
adb shell pm grant dev.locationlab android.permission.POST_NOTIFICATIONS      # Android 13+ 需要
```

---

## 6. 后台保活（决定「会不会过一会儿就失效」）

HarmonyOS 的后台管控比原生 Android 严格，三件事都要做：

**① 电池优化白名单**

```
设置 → 电池 → 更多电池设置 → 休眠时始终保持网络连接（可开可不开）
设置 → 电池 → 应用启动管理 → Liberun → 关闭「自动管理」
```

或直接用 App 内按钮：**主界面 → 后台保活 → 加入电池优化白名单**。

```bash
adb shell cmd deviceidle whitelist +dev.locationlab
```

**② 应用启动管理改为手动**

在第一步的同一个页面里，关闭「自动管理」后会展开三个开关，**全部打开**：

```
自启动  ✓
关联启动 ✓
后台活动 ✓
```

**③ 最近任务加锁**

```
多任务界面（从底部上滑停住）→ 找到 Liberun 卡片 → 下拉或点锁图标
```

**④（可选）锁定屏幕常亮**：计圈期间可开「设置 → 显示和亮度 → 休眠 → 永不」，或

```bash
adb shell svc power stayon true
```

### 判断是否真的在后台运行

- 通知栏常驻「Liberun 计圈中 / x 米 · N 圈」
- 通知副标题里的坐标每 0.5 秒在变
- 我们的实现里还有「停顿 N 次」计数：**N 一直不涨**说明没被系统冻结过

```bash
adb shell dumpsys notification --noredact | grep -E '米 ·|配速'
```

---

## 7. 常见华为专属问题

| 现象 | 原因 | 处理 |
|---|---|---|
| `dumpsys location` 里没有 `[mock]` | AppOps 未生效 | 重做第 4 节；必要时重启手机 |
| 提示「测试源已存在，请检查上次清理状态」 | 系统里残留了旧测试源（撤销授权或强杀进程后可能留下） | 重启手机；或在开发者选项里把「模拟位置信息应用」切成别的 App 再切回来 |
| 定位过一段时间不变 | 被系统冻结/回收 | 第 6 节三项全做；App 被杀后会自动续跑（里程从上次继续） |
| 点按钮没反应 | 应用市场/录屏/投屏类 App 持有输入过滤 | `adb shell am force-stop com.tencent.android.qqdownloader`（按实际包名替换）或重启 |
| 地图白屏/网格 | 高德 Key 未配置或与包名/签名不匹配 | 见 [AMAP_KEY.md](AMAP_KEY.md) |
| `adb install` 超时不动 | 手机弹了安装确认框 | 解锁手机点「允许」，或重跑安装 |

---

## 8. 一键自检脚本（HarmonyOS）

```bash
set -e
echo "== 1. 设备 =="; adb devices -l
echo "== 2. 架构/系统 =="; adb shell getprop ro.product.cpu.abi; adb shell getprop ro.build.version.sdk
echo "== 3. 已安装 =="; adb shell dumpsys package dev.locationlab | grep -E 'versionName|lastUpdateTime'
echo "== 4. 模拟位置应用 =="; adb shell appops get dev.locationlab android:mock_location
echo "== 5. 位置权限 =="; adb shell dumpsys package dev.locationlab | grep ACCESS_FINE_LOCATION
echo "== 6. 电池白名单 =="; adb shell dumpsys deviceidle whitelist | grep dev.locationlab || echo "未加入"
echo "== 7. 当前测试源 =="; adb shell dumpsys location | grep -c "provider \[mock\]"
```

期望：2 是 `arm64-v8a`；4 是 `allow`；7 在注入前为 `0`、注入中为 `3`。
