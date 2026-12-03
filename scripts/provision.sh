#!/usr/bin/env bash
# Liberun 一键配置脚本（第二台/更多台手机通用）
# 用法：
#   ./scripts/provision.sh                 # 自动选唯一在线设备
#   ./scripts/provision.sh -s SERIAL       # 指定设备
#   ./scripts/provision.sh -a app-debug.apk # 顺带安装 APK
#   ./scripts/provision.sh --verify        # 附带一次定点注入验证（会自动停止）
set -uo pipefail

APP=dev.locationlab
SERIAL=""
APK=""
VERIFY=0

while [ $# -gt 0 ]; do
  case "$1" in
    -s|--serial) SERIAL="$2"; shift 2 ;;
    -a|--apk)    APK="$2";    shift 2 ;;
    --verify)    VERIFY=1;    shift ;;
    -h|--help)   sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "未知参数: $1"; exit 2 ;;
  esac
done

command -v adb >/dev/null || { echo "FAIL 找不到 adb（请装 platform-tools 并加入 PATH）"; exit 1; }

if [ -z "$SERIAL" ]; then
  SERIAL=$(adb devices | awk 'NR>1 && $2=="device"{print $1; exit}')
fi
[ -z "$SERIAL" ] && { echo "FAIL 没有可用的设备（adb devices 出现 unauthorized 时，请在手机上点「允许 USB 调试」）"; exit 1; }

A() { adb -s "$SERIAL" shell "$@"; }
pass=0; fail=0
chk() { # chk 名称 命令...
  local name="$1"; shift
  if out=$("$@" 2>&1) && [ -n "${out// /}" ]; then
    if printf '%s' "$out" | grep -qvE '^\s*$'; then echo "PASS $name"; pass=$((pass+1)); return 0; fi
  fi
  echo "FAIL $name"; fail=$((fail+1)); return 1
}

echo "== 设备 =="
A getprop ro.product.model | tr -d '\r' | sed 's/^/model=/'
A getprop ro.build.version.sdk | tr -d '\r' | sed 's/^/sdk=/'
ABI=$(A getprop ro.product.cpu.abi | tr -d '\r')
echo "abi=$ABI"
case "$ABI" in arm64*|armeabi*) ;; *) echo "WARN 该设备不是 ARM，高德地图会加载失败（注入仍可用）" ;; esac

echo
echo "== 1. 安装 =="
if [ -n "$APK" ]; then
  adb -s "$SERIAL" install -r -t "$APK" || { echo "FAIL 安装失败（鸿蒙需先退出「纯净模式」，或手机弹窗没点允许）"; }
fi
if A pm list packages | grep -q "^package:$APP$"; then
  echo "PASS 已安装 $APP"
  A dumpsys package $APP | grep -m1 versionName | tr -d '\r' | sed 's/^/  /'
  pass=$((pass+1))
else
  echo "FAIL 未安装 $APP（用 -a app-debug.apk 安装）"; fail=$((fail+1))
fi

echo
echo "== 2. 权限 =="
A pm grant $APP android.permission.ACCESS_FINE_LOCATION   2>/dev/null
A pm grant $APP android.permission.ACCESS_COARSE_LOCATION 2>/dev/null
A pm grant $APP android.permission.POST_NOTIFICATIONS     2>/dev/null   # API 33+ 才有，失败可忽略
if A dumpsys package $APP | grep -q 'ACCESS_FINE_LOCATION: granted'; then
  echo "PASS ACCESS_FINE_LOCATION granted"; pass=$((pass+1))
else
  echo "FAIL ACCESS_FINE_LOCATION 未授予"; fail=$((fail+1))
fi

echo
echo "== 3. 模拟位置应用 =="
A appops set $APP android:mock_location allow
A settings put secure mock_location 1
MOCK=$(A appops get $APP android:mock_location | tr -d '\r')
case "$MOCK" in *allow*) echo "PASS mock_location = allow"; pass=$((pass+1)) ;; *) echo "FAIL mock_location: $MOCK"; fail=$((fail+1)) ;; esac
SM=$(A settings get secure mock_location | tr -d '\r')
[ "$SM" = "1" ] && { echo "PASS secure mock_location = 1"; pass=$((pass+1)); } || { echo "FAIL secure mock_location=$SM"; fail=$((fail+1)); }

echo
echo "-- 已获得 mock 授权的应用（应当只有 $APP）--"
MOCKERS=$(A appops query-op android:mock_location allow | tr -d '\r')
echo "$MOCKERS" | sed 's/^/  /'
if printf '%s\n' "$MOCKERS" | grep -qv -e '^$' -e "^$APP$"; then
  echo "WARN 还有其它应用持有 mock 授权 —— 它们若在运行，会让定位在两点之间乱跳："
  printf '%s\n' "$MOCKERS" | grep -v "^$APP$" | sed 's/^/    adb -s '"$SERIAL"' shell appops set /;s/$/ android:mock_location default/'
fi

echo
echo "== 4. 后台 =="
A appops set $APP RUN_IN_BACKGROUND allow
A cmd deviceidle whitelist +$APP
A dumpsys deviceidle whitelist | grep -q $APP && { echo "PASS 电池优化白名单"; pass=$((pass+1)); } || { echo "FAIL 电池优化白名单"; fail=$((fail+1)); }

echo
echo "== 5. 系统定位开关 =="
LM=$(A settings get secure location_mode | tr -d '\r')
[ "$LM" = "3" ] && { echo "PASS location_mode = 3"; pass=$((pass+1)); } || { echo "FAIL location_mode=$LM（需要在系统设置里打开定位）"; fail=$((fail+1)); }

echo
echo "== 6. 当前 mock provider 数（未注入时应为 0）=="
A dumpsys location | grep -c 'provider \[mock\]' | tr -d '\r' | sed 's/^/  /'

if [ "$VERIFY" = "1" ]; then
  echo
  echo "== 7. 定点注入验证（6 秒后自动停止）=="
  A am start -n $APP/.MainActivity --ez pin true --es pinLatStr 22.54 --es pinLonStr 114.05 >/dev/null
  sleep 6
  N=$(A dumpsys location | grep -c 'provider \[mock\]' | tr -d '\r')
  [ "$N" = "3" ] && { echo "PASS 三个 provider 已顶替"; pass=$((pass+1)); } || { echo "FAIL 只顶替了 $N 个（看 adb logcat -s LocationLabInject:I）"; fail=$((fail+1)); }
  A dumpsys location | sed -n '/^    gps provider/,+3p' | grep 'last location' | tr -d '\r' | sed 's/^/  /'
  A am start -n $APP/.MainActivity --ez stop true >/dev/null
  sleep 3
  M=$(A dumpsys location | grep -c 'provider \[mock\]' | tr -d '\r')
  [ "$M" = "0" ] && { echo "PASS 已清理"; pass=$((pass+1)); } || { echo "FAIL 清理后仍有 $M 个 mock provider"; fail=$((fail+1)); }
fi

echo
echo "== 汇总 =="
echo "PASS=$pass FAIL=$fail"
echo
echo "还需要在手机界面上手工完成 4 项（adb 改不了）："
echo "  1) 系统定位开关打开：设置 → 位置信息"
echo "  2) 关闭「提高精度」里的 Wi-Fi/蓝牙扫描：设置 → 位置信息 → 位置服务"
echo "  3) 应用启动管理 → Liberun → 关闭「自动管理」，自启动/关联启动/后台活动 全开"
echo "  4) 多任务界面给 Liberun 加锁"
[ "$fail" -eq 0 ] || exit 1
