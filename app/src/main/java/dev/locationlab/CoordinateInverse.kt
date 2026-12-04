package dev.locationlab

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/** Inverts a local, smooth map offset by repeatedly correcting the forward error. */
internal fun invertMapOffset(target: Point, forward: (Point) -> Point): Point? {
    var guess = target
    repeat(12) {
        val mapped = forward(guess)
        val latitudeError = target.latitude - mapped.latitude
        val longitudeError = (target.longitude - mapped.longitude + 540) % 360 - 180
        if (abs(latitudeError) < 1e-7 && abs(longitudeError) < 1e-7) return guess
        val latitude = guess.latitude + latitudeError
        if (latitude !in -90.0..90.0) return null
        guess = Point(latitude, (guess.longitude + longitudeError + 540) % 360 - 180)
    }
    return null
}

/* ---------------------------------------------------------------------------
 * WGS-84 → GCJ-02（火星坐标）
 *
 * 系统定位（包括本项目注入进 test provider 的值）统一是 WGS-84；
 * 高德 / 腾讯 / 百度（BD-09，另转）等国内地图显示的坐标是 GCJ-02。
 * 同一个物理点，两套坐标在深圳一带差 500~700 米，所以「定点页的数字」和
 * 「高德地图里看到的坐标」对不上是坐标系差异，不是定位跑偏。
 * 这里给界面一个纯数学的换算，方便两边直接对数字，不依赖高德 SDK。
 * ------------------------------------------------------------------------- */

private const val GCJ_A = 6378245.0
private const val GCJ_EE = 0.00669342162296594323

private fun outOfChina(point: Point): Boolean =
    point.longitude !in 72.004..137.8347 || point.latitude !in 0.8293..55.8271

private fun transformLat(x: Double, y: Double): Double {
    var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
    ret += (20.0 * sin(6.0 * x * Math.PI) + 20.0 * sin(2.0 * x * Math.PI)) * 2.0 / 3.0
    ret += (20.0 * sin(y * Math.PI) + 40.0 * sin(y / 3.0 * Math.PI)) * 2.0 / 3.0
    ret += (160.0 * sin(y / 12.0 * Math.PI) + 320 * sin(y * Math.PI / 30.0)) * 2.0 / 3.0
    return ret
}

private fun transformLon(x: Double, y: Double): Double {
    var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
    ret += (20.0 * sin(6.0 * x * Math.PI) + 20.0 * sin(2.0 * x * Math.PI)) * 2.0 / 3.0
    ret += (20.0 * sin(x * Math.PI) + 40.0 * sin(x / 3.0 * Math.PI)) * 2.0 / 3.0
    ret += (150.0 * sin(x / 12.0 * Math.PI) + 300.0 * sin(x / 30.0 * Math.PI)) * 2.0 / 3.0
    return ret
}

/** WGS-84 坐标 → GCJ-02（高德地图显示用的那种坐标）。 */
internal fun wgsToGcj(point: Point): Point {
    if (outOfChina(point)) return point
    val dLat = transformLat(point.longitude - 105.0, point.latitude - 35.0)
    val dLon = transformLon(point.longitude - 105.0, point.latitude - 35.0)
    val radLat = point.latitude / 180.0 * Math.PI
    val magic = 1 - GCJ_EE * sin(radLat) * sin(radLat)
    val sqrtMagic = sqrt(magic)
    val latitude = point.latitude + (dLat * 180.0) / ((GCJ_A * (1 - GCJ_EE)) / (magic * sqrtMagic) * Math.PI)
    val longitude = point.longitude + (dLon * 180.0) / (GCJ_A / sqrtMagic * cos(radLat) * Math.PI)
    return Point(latitude, longitude)
}
