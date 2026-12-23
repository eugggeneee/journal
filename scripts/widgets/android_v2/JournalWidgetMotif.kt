// Extracted decorative vectors from Journal-widgets-v2.penpot, source d80efad…
// Draw beneath native widget content; never embeds sample data.
package eugggeneee.journal

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import kotlin.math.min

object JournalWidgetMotif {
    private val layers = listOf(
        0.08f to floatArrayOf(0.310127f, 0.225316f, 0.281646f, 0.294937f, 0.217722f, 0.350633f, 0.160759f, 0.394937f, 0.137975f, 0.448734f, 0.140506f, 0.524684f, 0.133544f, 0.608861f, 0.090506f, 0.668987f, 0.015190f, 0.684177f, -0.067722f, 0.665823f, -0.135443f, 0.651899f, -0.191139f, 0.673418f, -0.250000f, 0.725316f, -0.321519f, 0.767722f, -0.394304f, 0.763924f, -0.450000f, 0.708228f, -0.484810f, 0.632278f, -0.518354f, 0.574684f, -0.573418f, 0.548734f, -0.653165f, 0.534177f, -0.727848f, 0.501266f, -0.763291f, 0.437342f, -0.748101f, 0.358228f, -0.709494f, 0.285443f, -0.689873f, 0.225316f, -0.709494f, 0.164557f, -0.748101f, 0.091772f, -0.763291f, 0.012658f, -0.727848f, -0.051266f, -0.653165f, -0.084177f, -0.573418f, -0.098734f, -0.518354f, -0.124684f, -0.484810f, -0.182278f, -0.450000f, -0.258228f, -0.394304f, -0.313924f, -0.321519f, -0.317722f, -0.250000f, -0.274684f, -0.191139f, -0.223418f, -0.135443f, -0.201899f, -0.067722f, -0.215823f, 0.015190f, -0.234177f, 0.090506f, -0.218987f, 0.133544f, -0.158861f, 0.140506f, -0.074684f, 0.137975f, 0.001266f, 0.160759f, 0.055063f, 0.217722f, 0.099367f, 0.281646f, 0.155063f),
        0.05f to floatArrayOf(0.163291f, 0.100000f, 0.153165f, 0.139873f, 0.125316f, 0.174051f, 0.090506f, 0.199367f, 0.059494f, 0.220886f, 0.037975f, 0.244304f, 0.025316f, 0.275316f, 0.014557f, 0.313924f, -0.003165f, 0.355063f, -0.031013f, 0.386709f, -0.068987f, 0.401266f, -0.110759f, 0.395570f, -0.150000f, 0.374684f, -0.182911f, 0.349367f, -0.211392f, 0.329747f, -0.241772f, 0.321519f, -0.277848f, 0.321519f, -0.320253f, 0.322152f, -0.363924f, 0.313924f, -0.398734f, 0.290506f, -0.417089f, 0.254430f, -0.417722f, 0.210759f, -0.405696f, 0.168354f, -0.392405f, 0.131646f, -0.386709f, 0.100000f, -0.392405f, 0.068354f, -0.405696f, 0.031646f, -0.417722f, -0.010759f, -0.417089f, -0.054430f, -0.398734f, -0.090506f, -0.363924f, -0.113924f, -0.320253f, -0.122152f, -0.277848f, -0.121519f, -0.241772f, -0.121519f, -0.211392f, -0.129747f, -0.182911f, -0.149367f, -0.150000f, -0.174684f, -0.110759f, -0.195570f, -0.068987f, -0.201266f, -0.031013f, -0.186709f, -0.003165f, -0.155063f, 0.014557f, -0.113924f, 0.025316f, -0.075316f, 0.037975f, -0.044304f, 0.059494f, -0.020886f, 0.090506f, 0.000633f, 0.125316f, 0.025949f, 0.153165f, 0.060127f),
    )

    /** Caller clips to the native system widget bounds. */
    fun draw(canvas: Canvas, x: Float, y: Float, w: Float, h: Float, color: Int) {
        val s = min(w, h)
        if (s <= 0f) return
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        for ((alpha, points) in layers) {
            val path = Path()
            path.moveTo(x + w + s * points[0], y + s * points[1])
            for (i in 2 until points.size step 2) {
                path.lineTo(x + w + s * points[i], y + s * points[i+1])
            }
            path.close()
            p.color = color
            p.alpha = (android.graphics.Color.alpha(color) * alpha + 0.5f).toInt()
            canvas.drawPath(path, p)
        }
    }
}
