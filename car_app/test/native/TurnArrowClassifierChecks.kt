package com.myyaris.my_yaris

import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

// Synthetic Navitime-style arrow rasters (stem from bottom, thick polyline + triangular head).
private fun segDist(px: Double, py: Double, ax: Double, ay: Double, bx: Double, by: Double): Double {
    val dx = bx - ax
    val dy = by - ay
    val l = dx * dx + dy * dy
    val t = if (l == 0.0) 0.0 else (((px - ax) * dx + (py - ay) * dy) / l).coerceIn(0.0, 1.0)
    return hypot(px - (ax + t * dx), py - (ay + t * dy))
}

private fun inTri(px: Double, py: Double, a: DoubleArray, b: DoubleArray, c: DoubleArray): Boolean {
    fun s(p1x: Double, p1y: Double, p2: DoubleArray, p3: DoubleArray) =
        (p1x - p3[0]) * (p2[1] - p3[1]) - (p2[0] - p3[0]) * (p1y - p3[1])
    val d1 = s(px, py, a, b)
    val d2 = s(px, py, b, c)
    val d3 = s(px, py, c, a)
    val neg = d1 < 0 || d2 < 0 || d3 < 0
    val pos = d1 > 0 || d2 > 0 || d3 > 0
    return !(neg && pos)
}

private fun arrow(points: List<Pair<Double, Double>>, headDeg: Double, size: Int = 64, stem: Double = 0.10, head: Double = 0.2, headLen: Double = 0.2): BooleanArray {
    val p = points.map { Pair(it.first * size, it.second * size) }
    val (ex, ey) = p.last()
    val a = Math.toRadians(headDeg)
    val ux = sin(a)
    val uy = -cos(a)
    val tip = doubleArrayOf(ex + ux * headLen * size, ey + uy * headLen * size)
    val b1 = doubleArrayOf(ex - uy * head * size, ey + ux * head * size)
    val b2 = doubleArrayOf(ex + uy * head * size, ey - ux * head * size)
    return BooleanArray(size * size) { i ->
        val x = (i % size).toDouble()
        val y = (i / size).toDouble()
        (0 until p.size - 1).any { k -> segDist(x, y, p[k].first, p[k].second, p[k + 1].first, p[k + 1].second) <= stem * size / 2 } ||
            inTri(x, y, tip, b1, b2)
    }
}

private fun turn(deg: Double, head: Double, arm: Double, stem: Double): BooleanArray {
    val a = Math.toRadians(deg)
    return arrow(listOf(0.5 to 0.95, 0.5 to 0.55, (0.5 + sin(a) * arm) to (0.55 - cos(a) * arm)), deg, stem = stem, head = head, headLen = 0.22)
}

fun main() {
    var assertions = 0
    fun expect(mask: BooleanArray, label: String) {
        val got = TurnArrowClassifier.classify(mask, 64, 64)
        check(got == label) { "expected $label got $got (theta=${TurnArrowClassifier.headingDegrees(mask, 64, 64)})" }
        assertions++
    }
    for (head in listOf(0.16, 0.22, 0.28)) for (arm in listOf(0.2, 0.32)) for (stem in listOf(0.08, 0.14)) {
        expect(turn(0.0, head, arm, stem), "直行")
        expect(turn(-45.0, head, arm, stem), "向左前方行驶")
        expect(turn(45.0, head, arm, stem), "向右前方行驶")
        expect(turn(-90.0, head, arm, stem), "左转")
        expect(turn(90.0, head, arm, stem), "右转")
    }
    for (side in listOf(1.0, -1.0)) for (stem in listOf(0.08, 0.12)) for (head in listOf(0.15, 0.2)) {
        expect(arrow(listOf((0.5 + 0.18 * side) to 0.95, (0.5 + 0.18 * side) to 0.3, (0.5 - 0.15 * side) to 0.3, (0.5 - 0.15 * side) to 0.55), 180.0, stem = stem, head = head), "掉头")
    }
    check(TurnArrowClassifier.classify(BooleanArray(64 * 64), 64, 64) == "")
    assertions++
    val white = 0xF5F5F5
    val dark = 0x24242A
    val blue = 0x326BD3
    for ((foreground, background) in listOf(white to blue, dark to white, blue to dark)) {
        for ((angle, label) in listOf(-90.0 to "左转", 0.0 to "直行", 90.0 to "右转")) {
            val mask = turn(angle, 0.22, 0.28, 0.12)
            val pixels = IntArray(64 * 64) { if (mask[it]) foreground else background }
            check(TurnArrowClassifier.classifyPixels(pixels, 64, 64) == label)
            assertions++
        }
    }
    val croppedStem = BooleanArray(64 * 64) { it % 64 in 29..35 }
    expect(croppedStem, "")
    expect(BooleanArray(64 * 64) { true }, "")
    check(TurnArrowClassifier.labelForDescription("次の交差点を右折") == "右转")
    check(TurnArrowClassifier.labelForDescription("直進") == "直行")
    check(TurnArrowClassifier.labelForDescription("進行方向") == "")
    check(TurnArrowClassifier.distanceReset(30, 180))
    check(!TurnArrowClassifier.distanceReset(180, 170))
    assertions += 5
    println("TurnArrowClassifier checks passed: $assertions assertions")
}
