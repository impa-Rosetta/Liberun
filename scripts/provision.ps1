# 一台手机装好之后，给第二台（同系统）做同样配置
# 用法：
#   .\scripts\provision.ps1
#   .\scripts\provision.ps1 -Serial 2SX0224417000024 -Apk app-debug.apk -Verify
param(
  [string]$Serial,
  [string]$Apk,
  [switch]$Verify
)

$ErrorActionPreference = 'Stop'
$APP = 'dev.locationlab'

function Get-Adb { (Get-Command adb -ErrorAction SilentlyContinue).Source }
if (-not (Get-Adb)) { Write-Host 'FAIL 找不到 adb（安装 platform-tools 并加入 PATH）'; exit 1 }

if (-not $Serial) {
  $Serial = ((adb devices) | Select-String '\sdevice$' | ForEach-Object { ($_ -split '\s+')[0] } | Select-Object -First 1)
}
if (-not $Serial) {
  Write-Host 'FAIL 没有可用设备（adb devices 显示 unauthorized 时，请在手机上点「允许 USB 调试」）'
  exit 1
}

function A { param([string]$cmd) (adb -s $Serial shell $cmd 2>&1) -join "`n" }
$pass = 0; $fail = 0
function Chk([string]$name, [bool]$ok, [string]$hint) {
  if ($ok) { Write-Host "PASS $name"; $script:pass++ }
  else { Write-Host "FAIL $name $hint"; $script:fail++ }
}

Write-Host '== 设备 =='
$model = A 'getprop ro.product.model'; Write-Host "model=$model"
$sdk   = A 'getprop ro.build.version.sdk'; Write-Host "sdk=$sdk"
$abi   = A 'getprop ro.product.cpu.abi'; Write-Host "abi=$abi"
if ($abi -notmatch 'arm') { Write-Host 'WARN 非 ARM 设备：高德地图会加载失败（注入仍可用）' }

Write-Host "`n== 1. 安装 =="
if ($Apk) {
  $r = (adb -s $Serial install -r -t $Apk 2>&1) -join "`n"
  Write-Host $r
}
$installed = (A "pm list packages $APP") -match "^package:$APP$"
Chk "已安装 $APP" $installed '（用 -Apk app-debug.apk 安装；鸿蒙需先退出纯净模式）'
if ($installed) { Write-Host ('  ' + ((A "dumpsys package $APP") -split "`n" | Select-String 'versionName' | Select-Object -First 1)) }

Write-Host "`n== 2. 权限 =="
A "pm grant $APP android.permission.ACCESS_FINE_LOCATION" | Out-Null
A "pm grant $APP android.permission.ACCESS_COARSE_LOCATION" | Out-Null
A "pm grant $APP android.permission.POST_NOTIFICATIONS" | Out-Null   # API 33+ 才有
$fine = (A "dumpsys package $APP") -match 'ACCESS_FINE_LOCATION: granted'
Chk 'ACCESS_FINE_LOCATION granted' $fine ''

Write-Host "`n== 3. 模拟位置应用 =="
A "appops set $APP android:mock_location allow" | Out-Null
A "settings put secure mock_location 1" | Out-Null
$mock = A "appops get $APP android:mock_location"
Chk "mock_location = allow" ($mock -match 'allow') "(实际: $mock)"
$sec = A "settings get secure mock_location"
Chk "secure mock_location = 1" ($sec.Trim() -eq '1') "(实际: $sec)"

Write-Host "`n-- 已获得 mock 授权的应用（应只有 $APP）--"
$mockers = (A 'appops query-op android:mock_location allow') -split "`n" | Where-Object { $_.Trim() }
$mockers | ForEach-Object { Write-Host "  $_" }
$extra = $mockers | Where-Object { $_.Trim() -ne $APP -and $_.Trim() -ne '' }
if ($extra) {
  Write-Host 'WARN 还有其它应用持有 mock 授权，它们若在运行会让定位乱跳。撤销命令：'
  $extra | ForEach-Object { Write-Host ("    adb -s $Serial shell appops set " + $_.Trim() + ' android:mock_location default') }
}

Write-Host "`n== 4. 后台 =="
A "appops set $APP RUN_IN_BACKGROUND allow" | Out-Null
A "cmd deviceidle whitelist +$APP" | Out-Null
$white = (A 'dumpsys deviceidle whitelist') -match [regex]::Escape($APP)
Chk '电池优化白名单' $white ''

Write-Host "`n== 5. 系统定位开关 =="
$lm = (A 'settings get secure location_mode').Trim()
Chk 'location_mode = 3' ($lm -eq '3') "(实际: $lm，需要在系统设置里打开定位)"

Write-Host "`n== 6. 当前 mock provider 数（未注入时应为 0）=="
Write-Host ('  ' + ((A 'dumpsys location') -split "`n" | Select-String 'provider \[mock\]').Count)

if ($Verify) {
  Write-Host "`n== 7. 定点注入验证（6 秒后自动停止）=="
  A "am start -n $APP/.MainActivity --ez pin true --es pinLatStr 22.54 --es pinLonStr 114.05" | Out-Null
  Start-Sleep 6
  $n = ((A 'dumpsys location') -split "`n" | Select-String 'provider \[mock\]').Count
  Chk '三个 provider 已顶替' ($n -eq 3) "(实际: $n，看 adb logcat -s LocationLabInject:I)"
  (A 'dumpsys location') -split "`n" | Select-String 'last location' | Select-Object -First 1 | ForEach-Object { Write-Host "  $_" }
  A "am start -n $APP/.MainActivity --ez stop true" | Out-Null
  Start-Sleep 3
  $m = ((A 'dumpsys location') -split "`n" | Select-String 'provider \[mock\]').Count
  Chk '已清理' ($m -eq 0) "(实际: $m)"
}

Write-Host "`n== 汇总 =="
Write-Host "PASS=$pass FAIL=$fail"
Write-Host ''
Write-Host '还需要在手机界面上手工完成 4 项（adb 改不了）：'
Write-Host '  1) 系统定位开关打开：设置 → 位置信息'
Write-Host '  2) 关闭「提高精度」里的 Wi-Fi/蓝牙扫描：设置 → 位置信息 → 位置服务'
Write-Host '  3) 应用启动管理 → Liberun → 关闭「自动管理」，自启动/关联启动/后台活动 全开'
Write-Host '  4) 多任务界面给 Liberun 加锁'
if ($fail -ne 0) { exit 1 }
