package dev.locationlab

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlinx.coroutines.delay
import java.util.Locale

/**
 * 定点页：把本机定位固定在选中的坐标上，界面与计圈页一致（统计 + 地图 + 圆形按钮）。
 */
@Composable
internal fun PointPinScreen(onClose: () -> Unit) {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var localPin by remember { mutableStateOf(TrackInjectState.pinPoint) }
    var picking by remember { mutableStateOf(false) }
    var running by remember { mutableStateOf(TrackInjectState.mode == "pin" && TrackInjectState.running) }
    var elapsed by remember { mutableStateOf(TrackInjectState.elapsedSeconds) }
    var agreed by remember { mutableStateOf(false) }
    val pin = localPin

    LaunchedEffect(Unit) {
        while (true) {
            running = TrackInjectState.running && TrackInjectState.pinPoint != null
            elapsed = if (running) TrackInjectState.elapsedSeconds else 0.0
            if (running && TrackInjectState.pinPoint != null) localPin = TrackInjectState.pinPoint
            delay(500)
        }
    }

    Box(Modifier.fillMaxSize().background(Glass.Page)) {
        Box(Modifier.fillMaxWidth().height(300.dp).background(Glass.ambient))
        Column(Modifier.fillMaxSize()) {
            Spacer(Modifier.windowInsetsPadding(WindowInsets.statusBars))
            GlassTopBar("Liberun", "定点") {
                TextButton(onClose) { Text("返回", color = Glass.Tint, fontSize = 14.sp) }
            }
            Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {

                ContentCard {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(
                                pin?.let { String.format(Locale.ROOT, "%.6f, %.6f", it.latitude, it.longitude) }
                                    ?: "还没有选择位置",
                                fontSize = if (pin != null) 16.sp else 14.sp,
                                fontWeight = if (pin != null) FontWeight.Medium else FontWeight.Normal,
                                color = if (pin != null) Glass.Label else Glass.TertiaryLabel,
                            )
                            // 系统定位统一是 WGS-84，高德地图显示的是 GCJ-02，同一个点两套数字差 500~700 米。
                            // 两行都写出来，方便和高德地图里的坐标直接对照。
                            pin?.let {
                                Text(
                                    String.format(
                                        Locale.ROOT, "GCJ-02  %.6f, %.6f（高德地图显示值）",
                                        wgsToGcj(it).latitude, wgsToGcj(it).longitude,
                                    ),
                                    fontSize = 11.sp,
                                    color = Glass.TertiaryLabel,
                                )
                            }
                            Text(formatClock(elapsed), fontSize = 26.sp, fontWeight = FontWeight.Medium, color = Glass.Label)
                        }
                        OutlinedButton(
                            onClick = { picking = true },
                            shape = RoundedCornerShape(22.dp),
                            modifier = Modifier.height(42.dp),
                        ) { Text(if (pin == null) "选择位置" else "重选", fontSize = 13.sp, color = Glass.SecondaryLabel) }
                    }
                }

                Box(
                    Modifier
                        .fillMaxWidth()
                        .weight(1f)
                        .clip(RoundedCornerShape(22.dp))
                        .background(Color.White),
                ) {
                    val target = pin
                    if (target == null) {
                        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                            Text("选择位置后会在这里显示地图", fontSize = 13.sp, color = Glass.TertiaryLabel)
                        }
                    } else if (agreed) {
                        AndroidView(
                            modifier = Modifier.fillMaxSize(),
                            factory = { ctx ->
                                AmapPanel(ctx, lifecycle, target, onPick = {}, report = {}, replayMode = true)
                            },
                            update = { panel ->
                                panel.drawTrack(listOf(target))
                                panel.drawLive(target, null)
                            },
                            onRelease = AmapPanel::release,
                        )
                    } else {
                        Column(
                            Modifier.fillMaxSize().padding(20.dp),
                            verticalArrangement = Arrangement.Center,
                            horizontalAlignment = Alignment.CenterHorizontally,
                        ) {
                            Text("实时地图需要加载高德底图", fontSize = 14.sp, color = Glass.SecondaryLabel)
                            Spacer(Modifier.height(12.dp))
                            Button({ agreed = true }, shape = RoundedCornerShape(22.dp), modifier = Modifier.height(44.dp)) {
                                Text("加载地图", fontSize = 14.sp)
                            }
                        }
                    }
                }

                Box(Modifier.fillMaxWidth().padding(vertical = 12.dp), contentAlignment = Alignment.Center) {
                    Box(
                        Modifier
                            .size(92.dp)
                            .clip(CircleShape)
                            .background(
                                Brush.verticalGradient(
                                    if (pin == null) listOf(Color(0xFFC7CBD6), Color(0xFFAFB4C2))
                                    else listOf(Color(0xFF5B7BF0), Color(0xFF3B54CC)),
                                ),
                            )
                            .clickable(enabled = pin != null) {
                                val target = pin ?: return@clickable
                                if (running) {
                                    TrackInjectService.stop(context.applicationContext)
                                    running = false
                                } else {
                                    TrackInjectService.startPin(context.applicationContext, target)
                                    running = true
                                }
                            },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            if (running) "结束" else "开始",
                            color = Color.White,
                            fontSize = 17.sp,
                            fontWeight = FontWeight.SemiBold,
                        )
                    }
                }
            }
        }
    }

    if (picking) {
        MapPicker(
            point = pin,
            verify = false,
            onVerify = {},
            onPick = { picked ->
                localPin = picked
                picking = false
                if (running) TrackInjectService.startPin(context.applicationContext, picked)
            },
            status = "",
            onClose = { picking = false },
            trackNodes = pin?.let { listOf(it) } ?: emptyList(),
            onUndo = { localPin = null },
            trackHint = if (pin == null) "点地图选择要固定的位置" else "已选中 · 继续点可改位置",
        )
    }
}

/** 纯计时：00:00:00 */
private fun formatClock(seconds: Double): String {
    val total = seconds.toLong().coerceAtLeast(0)
    return "%02d:%02d:%02d".format(total / 3600, (total % 3600) / 60, total % 60)
}

