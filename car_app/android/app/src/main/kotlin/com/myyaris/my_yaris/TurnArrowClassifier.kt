package com.myyaris.my_yaris

import kotlin.math.abs
import kotlin.math.atan2

/**
 * Pure (Android-free) classifier for CAR NAVITIME turn arrow icons.
 *
 * The arrow stem always enters from the bottom of the icon. We flood-fill (8-connected BFS)
 * through the arrow foreground starting from the stem base, so every pixel gets its
 * geodesic distance along the arrow body. The arrow head is then the set of pixels
 * farthest along the body (>= 80% of max), and the "neck" is the mid-body band (45-65%).
 * The neck -> head vector gives the final heading of the arrow.
 *
 * This replaces the v2.4.3 "farthest Euclidean pixels" tip detector, which locked onto an
 * arrow-head barb on 90-degree turn icons and reported ~0-15 degrees, i.e. "直行" for
 * every left/right turn and U-turn.
 */
object TurnArrowClassifier {

    /** Heading angle in degrees: 0 = up, -90 = left, +90 = right, +-180 = down. Null if unusable. */
    fun headingDegrees(mask: BooleanArray, w: Int, h: Int): Double? {
        if (w < 8 || h < 8 || mask.size < w * h) return null
        var minY = h
        var maxY = -1
        var count = 0
        for (i in 0 until w * h) {
            if (mask[i]) {
                val y = i / w
                if (y < minY) minY = y
                if (y > maxY) maxY = y
                count++
            }
        }
        if (count < 14) return null
        val bh = maxY - minY + 1
        val baseCutoffY = maxY - maxOf(bh * 0.10, 1.0)

        val dist = IntArray(w * h) { -1 }
        val queue = IntArray(count)
        var head = 0
        var tail = 0
        for (i in 0 until w * h) {
            if (mask[i] && i / w >= baseCutoffY) {
                dist[i] = 0
                queue[tail++] = i
            }
        }
        if (tail == 0) return null
        var maxD = 0
        while (head < tail) {
            val cur = queue[head++]
            val cx = cur % w
            val cy = cur / w
            val nd = dist[cur] + 1
            for (dy in -1..1) {
                val ny = cy + dy
                if (ny < 0 || ny >= h) continue
                for (dx in -1..1) {
                    if (dx == 0 && dy == 0) continue
                    val nx = cx + dx
                    if (nx < 0 || nx >= w) continue
                    val ni = ny * w + nx
                    if (mask[ni] && dist[ni] < 0) {
                        dist[ni] = nd
                        if (nd > maxD) maxD = nd
                        queue[tail++] = ni
                    }
                }
            }
        }
        if (maxD < 4) return null

        val headMin = 0.80 * maxD
        val neckLo = 0.45 * maxD
        val neckHi = 0.65 * maxD
        var hx = 0.0
        var hy = 0.0
        var hc = 0
        var nx = 0.0
        var ny = 0.0
        var nc = 0
        for (i in 0 until w * h) {
            val d = dist[i]
            if (d < 0) continue
            if (d >= headMin) {
                hx += i % w; hy += i / w; hc++
            } else if (d >= neckLo && d < neckHi) {
                nx += i % w; ny += i / w; nc++
            }
        }
        if (hc == 0 || nc == 0) return null
        hx /= hc; hy /= hc; nx /= nc; ny /= nc
        return Math.toDegrees(atan2(hx - nx, ny - hy))
    }

    fun labelForHeading(theta: Double): String {
        val a = abs(theta)
        val isLeft = theta < 0
        return when {
            a < 22.0 -> "直行"
            a < 62.0 -> if (isLeft) "向左前方行驶" else "向右前方行驶"
            a <= 125.0 -> if (isLeft) "左转" else "右转"
            else -> "掉头"
        }
    }

    fun classify(mask: BooleanArray, w: Int, h: Int): String {
        val theta = headingDegrees(mask, w, h) ?: return ""
        return labelForHeading(theta)
    }
}
