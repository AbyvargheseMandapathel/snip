package com.snip.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.MediaStore
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.Util
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.Brightness
import androidx.media3.effect.MatrixTransformation
import androidx.media3.effect.RgbMatrix
import androidx.media3.effect.Contrast
import androidx.media3.effect.HslAdjustment
import androidx.media3.effect.OverlayEffect
import androidx.media3.common.OverlaySettings
import androidx.media3.effect.SpeedChangeEffect
import androidx.media3.effect.StaticOverlaySettings
import androidx.media3.common.audio.SonicAudioProcessor
import androidx.media3.effect.Presentation
import androidx.media3.effect.RgbAdjustment
import androidx.media3.effect.ScaleAndRotateTransformation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.max

/** Bridge between the foreground service and the Flutter event channel. */
object ExportBridge {
    @Volatile var sink: ((Map<String, Any?>) -> Unit)? = null
    @Volatile var lastEvent: Map<String, Any?>? = null
    @Volatile var spec: Map<String, Any?>? = null
    fun emit(m: Map<String, Any?>) {
        lastEvent = m
        Handler(Looper.getMainLooper()).post { sink?.invoke(m) }
    }
}

@Suppress("UNCHECKED_CAST")
class ExportService : Service() {
    private var transformer: Transformer? = null
    private val main = Handler(Looper.getMainLooper())
    private var outFile: File? = null
    private var running = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            "cancel" -> {
                transformer?.cancel()
                finish()
            }
            else -> if (!running) {
                running = true
                startForegroundCompat(0)
                val spec = ExportBridge.spec
                if (spec == null) {
                    fail("No export spec")
                } else {
                    try {
                        begin(spec)
                    } catch (e: Throwable) {
                        fail(e.message ?: e.toString())
                    }
                }
            }
        }
        return START_NOT_STICKY
    }

    // ---------------- notification ----------------

    private fun buildNotification(percent: Int, text: String): Notification {
        val chan = "snip_export"
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(chan, "Video export", NotificationManager.IMPORTANCE_LOW))
        }
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, chan) else Notification.Builder(this)
        b.setContentTitle("Snip").setContentText(text)
            .setSmallIcon(applicationInfo.icon)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(100, percent, percent <= 0)
        return b.build()
    }

    private fun startForegroundCompat(percent: Int) {
        val n = buildNotification(percent, "Exporting video…")
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(77, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(77, n)
        }
    }

    // ---------------- composition ----------------

    private fun num(m: Map<String, Any?>, k: String): Double = (m[k] as Number).toDouble()

    private fun begin(spec: Map<String, Any?>) {
        val w = num(spec, "width").toInt()
        val h = num(spec, "height").toInt()
        val fps = num(spec, "fps").toInt()
        val hevc = spec["hevc"] as Boolean
        val bitrate = num(spec, "bitrate").toInt()

        val clips = spec["clips"] as List<Map<String, Any?>>
        val videoItems = ArrayList<EditedMediaItem>()
        var totalUs = 0L
        for (c in clips) {
            val path = c["path"] as String
            val image = c["image"] as Boolean
            val srcStart = num(c, "srcStartMs").toLong()
            val srcDur = num(c, "srcDurMs").toLong()
            val speed = num(c, "speed").toFloat()
            val volume = num(c, "volume").toFloat()
            val mb = MediaItem.Builder().setUri(Uri.fromFile(File(path)))
            if (image) {
                mb.setImageDurationMs(srcDur)
            } else {
                mb.setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionMs(srcStart)
                        .setEndPositionMs(srcStart + srcDur)
                        .build()
                )
            }
            val vfx = ArrayList<Effect>()
            val rot = (c["rotation"] as Number).toInt()
            val mirror = c["mirror"] as Boolean
            if (rot != 0 || mirror) {
                vfx.add(
                    ScaleAndRotateTransformation.Builder()
                        .setRotationDegrees(-rot.toFloat())
                        .setScale(if (mirror) -1f else 1f, 1f)
                        .build()
                )
            }
            val g = c["grade"] as Map<String, Any?>
            val br = num(g, "brightness").toFloat()
            val ct = num(g, "contrast").toFloat()
            val sat = num(g, "saturation").toFloat()
            val gr = num(g, "r").toFloat()
            val gg = num(g, "g").toFloat()
            val gb = num(g, "b").toFloat()
            if (sat != 0f) vfx.add(HslAdjustment.Builder().adjustSaturation(sat * 100f).build())
            if (gr != 1f || gg != 1f || gb != 1f) {
                vfx.add(RgbAdjustment.Builder().setRedScale(gr).setGreenScale(gg).setBlueScale(gb).build())
            }
            if (ct != 0f) vfx.add(Contrast(ct))
            if (br != 0f) vfx.add(Brightness(br))
            vfx.add(
                Presentation.createForWidthAndHeight(
                    w, h,
                    if (c["fill"] as Boolean) Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP else Presentation.LAYOUT_SCALE_TO_FIT
                )
            )
            val kfs = (c["keyframes"] as? List<Map<String, Any?>>)?.map { KF.from(it) }?.sortedBy { it.t } ?: emptyList()
            if (kfs.isNotEmpty()) {
                vfx.add(KeyframeTransform(kfs, w, h))
                if (kfs.any { it.o < 0.999 }) vfx.add(KeyframeOpacity(kfs))
            }
            val outUs = (srcDur * 1000L / speed).toLong()
            val afx = ArrayList<AudioProcessor>()
            if (!image && speed != 1f) {
                afx.add(SonicAudioProcessor().apply { setSpeed(speed); setPitch(1f) })
                vfx.add(0, SpeedChangeEffect(speed))
            }
            if (volume != 1f || num(c, "fadeInMs") > 0 || num(c, "fadeOutMs") > 0) afx.add(GainFadeProcessor(volume, (num(c, "fadeInMs") * 1000).toLong(), (num(c, "fadeOutMs") * 1000).toLong(), outUs))
            val eb = EditedMediaItem.Builder(mb.build()).setEffects(Effects(afx, vfx))
            if (image) eb.setFrameRate(fps)
            videoItems.add(eb.build())
            totalUs += outUs
        }

        // Overlays (text + stickers) are composition-level so they span clip boundaries.
        val texts = spec["texts"] as List<Map<String, Any?>>
        val overlays = texts.mapNotNull { t -> runCatching { TimedTextOverlay(this, t, w, h) }.getOrNull() }
        val compEffects = ArrayList<Effect>()
        if (overlays.isNotEmpty()) compEffects.add(OverlayEffect(overlays))

        val sequences = ArrayList<EditedMediaItemSequence>()
        sequences.add(EditedMediaItemSequence.Builder(videoItems).experimentalSetForceAudioTrack(true).build())

        // Background audio lanes
        val audio = spec["audio"] as List<Map<String, Any?>>
        for (lane in 0..3) {
            val items = audio.filter { (it["lane"] as Number).toInt() == lane }
                .sortedBy { num(it, "startMs") }
            if (items.isEmpty()) continue
            val b = EditedMediaItemSequence.Builder()
            var cursorUs = 0L
            for (a in items) {
                val srcStart = num(a, "srcStartMs").toLong()
                val srcDur = num(a, "srcDurMs").toLong()
                val speed = num(a, "speed").toFloat()
                var startUs = num(a, "startMs").toLong() * 1000L
                if (startUs < cursorUs) startUs = cursorUs
                val outUs = (srcDur * 1000L / speed).toLong()
                if (startUs - cursorUs > 0) b.addGap(startUs - cursorUs)
                val mi = MediaItem.Builder().setUri(Uri.fromFile(File(a["path"] as String)))
                    .setClippingConfiguration(
                        MediaItem.ClippingConfiguration.Builder()
                            .setStartPositionMs(srcStart).setEndPositionMs(srcStart + srcDur).build()
                    ).build()
                val vol = num(a, "volume").toFloat()
                val ap = ArrayList<AudioProcessor>()
                if (speed != 1f) ap.add(SonicAudioProcessor().apply { setSpeed(speed); setPitch(1f) })
                val duck = (a["duck"] as? List<Number>)?.map { it.toFloat() }?.toFloatArray()
                ap.add(GainFadeProcessor(vol, (num(a, "fadeInMs") * 1000).toLong(), (num(a, "fadeOutMs") * 1000).toLong(), outUs, duck))
                b.addItem(EditedMediaItem.Builder(mi).setRemoveVideo(true).setEffects(Effects(ap, emptyList())).build())
                cursorUs = startUs + outUs
            }
            sequences.add(b.build())
        }

        val composition = Composition.Builder(sequences)
            .setEffects(Effects(emptyList(), compEffects))
            .build()

        val tmp = File(cacheDir, "snip_${System.currentTimeMillis()}.mp4")
        outFile = tmp

        val enc = DefaultEncoderFactory.Builder(this)
            .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(bitrate).build())
            .setEnableFallback(true)
            .build()
        val t = Transformer.Builder(this)
            .setVideoMimeType(if (hevc) MimeTypes.VIDEO_H265 else MimeTypes.VIDEO_H264)
            .setEncoderFactory(enc)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    onDone(spec["name"] as? String ?: "Snip")
                }

                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                    fail(exportException.message ?: "Export failed (${exportException.errorCodeName})")
                }
            })
            .build()
        transformer = t
        t.start(composition, tmp.absolutePath)
        poll()
    }

    private fun poll() {
        val t = transformer ?: return
        if (!running) return
        val h = ProgressHolder()
        val state = t.getProgress(h)
        if (state == Transformer.PROGRESS_STATE_AVAILABLE) {
            val p = h.progress
            ExportBridge.emit(mapOf("type" to "progress", "progress" to p / 100.0))
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .notify(77, buildNotification(p, "Exporting… $p%"))
        }
        main.postDelayed({ poll() }, 400)
    }

    // ---------------- finish ----------------

    private fun onDone(name: String) {
        val f = outFile
        if (f == null || !f.exists()) return fail("Output missing")
        try {
            val uri = saveToGallery(f, name)
            ExportBridge.emit(mapOf("type" to "done", "path" to f.absolutePath, "uri" to uri.toString()))
        } catch (e: Throwable) {
            fail("Saved render but gallery copy failed: ${e.message}")
            return
        }
        finish()
    }

    private fun saveToGallery(f: File, name: String): Uri {
        val display = "Snip_${System.currentTimeMillis()}.mp4"
        val cv = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, display)
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            if (Build.VERSION.SDK_INT >= 29) {
                put(MediaStore.Video.Media.RELATIVE_PATH, Environment.DIRECTORY_MOVIES + "/Snip")
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
        }
        val res = contentResolver
        val uri = res.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, cv) ?: error("MediaStore insert failed")
        res.openOutputStream(uri)!!.use { out -> f.inputStream().use { it.copyTo(out) } }
        if (Build.VERSION.SDK_INT >= 29) {
            val u = ContentValues().apply { put(MediaStore.Video.Media.IS_PENDING, 0) }
            res.update(uri, u, null, null)
        }
        return uri
    }

    private fun fail(msg: String) {
        ExportBridge.emit(mapOf("type" to "error", "message" to msg))
        outFile?.takeIf { it.exists() }?.delete()
        finish()
    }

    private fun finish() {
        running = false
        main.removeCallbacksAndMessages(null)
        transformer = null
        if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE) else @Suppress("DEPRECATION") stopForeground(true)
        stopSelf()
    }
}

/** Constant gain with linear fade-in / fade-out on 16-bit PCM. */
class GainFadeProcessor(
    private val gain: Float,
    private val fadeInUs: Long,
    private val fadeOutUs: Long,
    private val totalUs: Long,
    private val curve: FloatArray? = null, // ducking gains, clip-local, one per curveStepUs
    private val curveStepUs: Long = 50_000L,
) : BaseAudioProcessor() {
    private var frames = 0L

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT) {
            throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        }
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val ch = inputAudioFormat.channelCount
        val sr = inputAudioFormat.sampleRate
        val out = replaceOutputBuffer(inputBuffer.remaining())
        while (inputBuffer.remaining() >= 2 * ch) {
            val tUs = frames * 1_000_000L / sr
            var g = gain
            if (fadeInUs > 0 && tUs < fadeInUs) g *= tUs.toFloat() / fadeInUs
            if (fadeOutUs > 0 && totalUs > 0 && tUs > totalUs - fadeOutUs) {
                g *= max(0f, (totalUs - tUs).toFloat() / fadeOutUs)
            }
            if (curve != null && curve.isNotEmpty()) {
                val f = tUs.toDouble() / curveStepUs
                val i0 = f.toInt().coerceIn(0, curve.size - 1)
                val i1 = (i0 + 1).coerceAtMost(curve.size - 1)
                g *= (curve[i0] + (curve[i1] - curve[i0]) * (f - i0)).toFloat()
            }
            for (i in 0 until ch) {
                val s = inputBuffer.short
                out.putShort((s * g).toInt().coerceIn(-32768, 32767).toShort())
            }
            frames++
        }
        out.flip()
    }

    override fun onFlush() {
        frames = 0
    }
}

/**
 * Text / sticker overlay rendered to a bitmap (stroke, shadow, background and
 * alignment all match the Flutter preview), shown only inside its time range.
 */
@Suppress("UNCHECKED_CAST")
class TimedTextOverlay(private val ctx: Context, private val t: Map<String, Any?>, private val outW: Int, private val outH: Int) : BitmapOverlay() {
    private val startUs = (t["startMs"] as Number).toLong() * 1000L
    private val durMs = (t["durMs"] as Number).toLong()
    private val endUs = startUs + durMs * 1000L
    private val fullText = t["text"] as String
    private val anim = (t["anim"] as? String) ?: "none"
    private val px = (t["size"] as Number).toFloat() * outH
    private val dx = (t["dx"] as Number).toFloat()
    private val dy = (t["dy"] as Number).toFloat()
    private val rot = (t["rotation"] as Number).toFloat()
    private val empty: Bitmap = Bitmap.createBitmap(2, 2, Bitmap.Config.ARGB_8888)
    private val hidden: OverlaySettings = StaticOverlaySettings.Builder().setScale(0f, 0f).build()

    // Same easing curves as Flutter's Curves.easeOutBack / easeOutCubic.
    private val easeBack = android.view.animation.PathInterpolator(0.175f, 0.885f, 0.32f, 1.275f)
    private val easeCubic = android.view.animation.PathInterpolator(0.215f, 0.61f, 0.355f, 1.0f)

    private var cachedN = -1
    private var cachedBmp: Bitmap = empty
    private val fullBmp: Bitmap by lazy { render(fullText) }

    private fun localMs(us: Long) = (us - startUs) / 1000f
    private fun k(us: Long) = (localMs(us) / 350f).coerceIn(0f, 1f)

    /** Characters visible for the typewriter effect (matches the preview). */
    private fun typedCount(us: Long): Int {
        val span = max(300f, minOf(1500f, (durMs / 2).toFloat()))
        return (fullText.length * (localMs(us) / span)).coerceIn(0f, fullText.length.toFloat()).toInt()
    }

    override fun getBitmap(presentationTimeUs: Long): Bitmap {
        if (presentationTimeUs !in startUs until endUs) return empty
        if (anim != "typewriter") return fullBmp
        val n = typedCount(presentationTimeUs)
        if (n == 0) return empty
        if (n != cachedN) {
            cachedBmp = render(fullText.substring(0, n))
            cachedN = n
        }
        return cachedBmp
    }

    override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings {
        if (presentationTimeUs !in startUs until endUs) return hidden
        val kk = k(presentationTimeUs)
        var alpha = 1f
        var scale = 1f
        var slideNdc = 0f
        when (anim) {
            "fade" -> alpha = kk
            "pop" -> {
                scale = 0.5f + 0.5f * easeBack.getInterpolation(kk)
                alpha = kk.coerceIn(0f, 1f)
            }
            "slide_up" -> {
                alpha = kk
                // preview slides up from px*1.5 below; NDC spans 2 units over the frame height
                slideNdc = (1f - easeCubic.getInterpolation(kk)) * px * 1.5f * 2f / outH
            }
        }
        return StaticOverlaySettings.Builder()
            .setOverlayFrameAnchor(dx, -dy)
            .setBackgroundFrameAnchor(dx, -dy - slideNdc)
            .setRotationDegrees(-rot)
            .setScale(scale, scale)
            .setAlphaScale(alpha)
            .build()
    }

    private fun render(text: String): Bitmap {
        val tf = try {
            Typeface.createFromAsset(ctx.assets, "flutter_assets/assets/fonts/" + (t["font"] as String))
        } catch (_: Throwable) {
            Typeface.DEFAULT_BOLD
        }
        val sticker = t["sticker"] as Boolean
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = px
            typeface = if (sticker) Typeface.DEFAULT else tf
            color = (t["color"] as Number).toInt()
        }
        val maxW = (outW * 0.9f).toInt()
        val align = when ((t["align"] as Number).toInt()) {
            0 -> Layout.Alignment.ALIGN_NORMAL
            2 -> Layout.Alignment.ALIGN_OPPOSITE
            else -> Layout.Alignment.ALIGN_CENTER
        }
        val layout = StaticLayout.Builder.obtain(text, 0, text.length, paint, maxW)
            .setAlignment(align).setLineSpacing(0f, 1.0f).build()
        var tw = 0f
        for (i in 0 until layout.lineCount) tw = max(tw, layout.getLineWidth(i))
        val bg = (t["bgColor"] as Number).toInt()
        val stroke = (t["strokeWidth"] as Number).toFloat()
        val padX = if (bg != 0 && !sticker) px * 0.4f else px * 0.12f
        val padY = if (bg != 0 && !sticker) px * 0.15f else px * 0.12f
        val w = (tw + padX * 2 + px * 0.2f).toInt().coerceAtLeast(4)
        val h = (layout.height + padY * 2 + px * 0.2f).toInt().coerceAtLeast(4)
        val bm = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val cv = Canvas(bm)
        if (bg != 0 && !sticker) {
            val bp = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = bg }
            cv.drawRoundRect(0f, 0f, w.toFloat(), h.toFloat(), px * 0.25f, px * 0.25f, bp)
        }
        // Layout width is maxW; shift so lines are centred in the tight bitmap.
        val offX = (w - maxW) / 2f + (if (align == Layout.Alignment.ALIGN_CENTER) 0f else 0f)
        cv.save()
        cv.translate(offX + (if (align == Layout.Alignment.ALIGN_NORMAL) (maxW - tw) / 2f else if (align == Layout.Alignment.ALIGN_OPPOSITE) -(maxW - tw) / 2f else 0f), (h - layout.height) / 2f)
        if (!sticker && (t["shadow"] as Boolean)) paint.setShadowLayer(px * 0.08f, px * 0.03f, px * 0.05f, 0xAA000000.toInt())
        if (stroke > 0 && !sticker) {
            val sp = TextPaint(paint).apply {
                style = Paint.Style.STROKE
                strokeJoin = Paint.Join.ROUND
                strokeWidth = stroke * px * 0.35f
                color = (t["strokeColor"] as Number).toInt()
                clearShadowLayer()
            }
            StaticLayout.Builder.obtain(text, 0, text.length, sp, maxW).setAlignment(align).build().draw(cv)
        }
        layout.draw(cv)
        cv.restore()
        return bm
    }
}

/** Animatable transform sample; mirrors Dart's Keyframe.sample (smoothstep). */
class KF(val t: Long, val x: Float, val y: Float, val s: Float, val r: Float, val o: Float) {
    companion object {
        fun from(m: Map<String, Any?>) = KF(
            (m["t"] as Number).toLong(), (m["x"] as Number).toFloat(), (m["y"] as Number).toFloat(),
            (m["s"] as Number).toFloat(), (m["r"] as Number).toFloat(), (m["o"] as Number).toFloat()
        )

        fun sample(ks: List<KF>, t: Long): KF {
            if (t <= ks.first().t) return ks.first()
            if (t >= ks.last().t) return ks.last()
            for (i in 0 until ks.size - 1) {
                val a = ks[i]; val b = ks[i + 1]
                if (t in a.t..b.t) {
                    val u = (t - a.t).toFloat() / (b.t - a.t)
                    val e = u * u * (3 - 2 * u)
                    fun l(p: Float, q: Float) = p + (q - p) * e
                    return KF(t, l(a.x, b.x), l(a.y, b.y), l(a.s, b.s), l(a.r, b.r), l(a.o, b.o))
                }
            }
            return ks.last()
        }
    }
}

class KeyframeTransform(private val ks: List<KF>, private val w: Int, private val h: Int) : MatrixTransformation {
    override fun getMatrix(presentationTimeUs: Long): android.graphics.Matrix {
        val k = KF.sample(ks, presentationTimeUs / 1000)
        val m = android.graphics.Matrix()
        m.postScale(k.s, k.s)
        // rotate in pixel space so non-square canvases don't shear
        m.postScale(w / 2f, h / 2f)
        m.postRotate(-k.r)
        m.postScale(2f / w, 2f / h)
        m.postTranslate(k.x, -k.y)
        return m
    }
}

class KeyframeOpacity(private val ks: List<KF>) : RgbMatrix {
    override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray {
        val o = KF.sample(ks, presentationTimeUs / 1000).o.coerceIn(0f, 1f)
        return floatArrayOf(o, 0f, 0f, 0f, 0f, o, 0f, 0f, 0f, 0f, o, 0f, 0f, 0f, 0f, 1f)
    }
}
