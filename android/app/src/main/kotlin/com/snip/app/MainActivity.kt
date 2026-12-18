package com.snip.app

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import java.io.ByteArrayOutputStream
import android.media.MediaRecorder
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "snip/export").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    @Suppress("UNCHECKED_CAST")
                    ExportBridge.spec = call.arguments as Map<String, Any?>
                    ExportBridge.lastEvent = null
                    val i = Intent(this, ExportService::class.java).setAction("start")
                    startForegroundService(i)
                    result.success(null)
                }
                "cancel" -> {
                    startService(Intent(this, ExportService::class.java).setAction("cancel"))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Off-main-thread frame extraction for timeline thumbnails (no lag while scrubbing).
        val pool = Executors.newFixedThreadPool(2)
        val ui = Handler(Looper.getMainLooper())
        MethodChannel(messenger, "snip/thumbs").setMethodCallHandler { call, result ->
            if (call.method != "frame") return@setMethodCallHandler result.notImplemented()
            val path = call.argument<String>("path")!!
            val ms = (call.argument<Number>("timeMs") ?: 0).toLong()
            val height = (call.argument<Number>("height") ?: 160).toInt()
            pool.execute {
                var bytes: ByteArray? = null
                val r = MediaMetadataRetriever()
                try {
                    r.setDataSource(path)
                    var bmp = r.getFrameAtTime(ms * 1000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    if (bmp != null) {
                        val w = (bmp.width * height.toFloat() / bmp.height).toInt().coerceAtLeast(1)
                        val sc = Bitmap.createScaledBitmap(bmp, w, height, true)
                        if (sc !== bmp) bmp.recycle()
                        bmp = sc
                        val bo = ByteArrayOutputStream()
                        bmp.compress(Bitmap.CompressFormat.JPEG, 60, bo)
                        bytes = bo.toByteArray()
                        bmp.recycle()
                    }
                } catch (_: Throwable) {
                } finally {
                    try { r.release() } catch (_: Throwable) {}
                }
                ui.post { result.success(bytes) }
            }
        }

        val capCh = MethodChannel(messenger, "snip/captions")
        val captions = CaptionEngine(this, capCh)
        capCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "transcribe" -> captions.transcribe(
                    call.argument<List<Map<String, Any?>>>("clips")!!,
                    call.argument<String>("lang") ?: "en-US",
                    result
                )
                "cancel" -> { captions.cancel(); result.success(null) }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "snip/beats").setMethodCallHandler { call, result ->
            if (call.method == "activity") {
                captions.activity(
                    call.argument<String>("path")!!,
                    (call.argument<Number>("startMs") ?: 0).toLong(),
                    (call.argument<Number>("durMs") ?: 0).toLong(),
                    result
                )
            } else if (call.method == "detect") {
                captions.beats(
                    call.argument<String>("path")!!,
                    (call.argument<Number>("startMs") ?: 0).toLong(),
                    (call.argument<Number>("durMs") ?: 0).toLong(),
                    result
                )
            } else result.notImplemented()
        }

        // Voiceover recorder (AAC/m4a, mono, 44.1 kHz).
        var rec: MediaRecorder? = null
        MethodChannel(messenger, "snip/voice").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> try {
                    rec?.let { try { it.release() } catch (_: Throwable) {} }
                    val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(this) else @Suppress("DEPRECATION") MediaRecorder()
                    r.setAudioSource(MediaRecorder.AudioSource.MIC)
                    r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                    r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                    r.setAudioChannels(1)
                    r.setAudioSamplingRate(44100)
                    r.setAudioEncodingBitRate(128000)
                    r.setOutputFile(call.argument<String>("path")!!)
                    r.prepare()
                    r.start()
                    rec = r
                    result.success(null)
                } catch (e: Throwable) {
                    rec = null
                    result.error("record", e.message ?: "Could not start recording", null)
                }
                "level" -> result.success(try { rec?.maxAmplitude ?: 0 } catch (_: Throwable) { 0 })
                "stop" -> {
                    val r = rec
                    rec = null
                    try {
                        r?.stop()
                        result.success(true)
                    } catch (e: Throwable) {
                        result.success(false) // stopped too quickly: no valid data
                    } finally {
                        try { r?.release() } catch (_: Throwable) {}
                    }
                }
                else -> result.notImplemented()
            }
        }

        val tts = TtsEngine(applicationContext)
        MethodChannel(messenger, "snip/tts").setMethodCallHandler { call, result ->
            val text = call.argument<String>("text") ?: ""
            val voice = call.argument<String>("voice")
            val rate = call.argument<Double>("rate") ?: 1.0
            val pitch = call.argument<Double>("pitch") ?: 1.0
            when (call.method) {
                "voices" -> tts.voices(result)
                "speak" -> tts.speak(text, voice, rate, pitch, result)
                "stop" -> { tts.stop(); result.success(null) }
                "synthesize" -> tts.synthesize(text, voice, rate, pitch, call.argument<String>("path")!!, result)
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "snip/export_events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, events: EventChannel.EventSink) {
                ExportBridge.sink = { events.success(it) }
            }

            override fun onCancel(args: Any?) {
                ExportBridge.sink = null
            }
        })
    }
}
