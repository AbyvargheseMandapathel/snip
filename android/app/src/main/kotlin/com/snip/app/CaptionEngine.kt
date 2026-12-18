package com.snip.app

import android.app.Activity
import android.content.Intent
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * On-device auto-captions. Audio is decoded from the project's own clips,
 * split at pauses, and fed to Android's offline SpeechRecognizer (API 33+
 * accepts a PCM stream instead of the mic). Nothing leaves the device and no
 * model ships in the APK.
 */
@Suppress("UNCHECKED_CAST")
class CaptionEngine(private val activity: Activity, private val channel: MethodChannel) {
    private val ui = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    @Volatile private var cancelled = false
    private var recognizer: SpeechRecognizer? = null
    @Volatile private var fatalError: Int = 0

    private class Chunk(val pcm: ShortArray, val startMs: Double, val endMs: Double)

    fun cancel() {
        cancelled = true
        ui.post { recognizer?.cancel() }
    }

    fun transcribe(clips: List<Map<String, Any?>>, lang: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33) {
            return result.error("unsupported", "Auto-captions need Android 13 or newer. You can still add captions manually.", null)
        }
        if (!SpeechRecognizer.isRecognitionAvailable(activity)) {
            return result.error("unavailable", "No speech recognition service found on this device.", null)
        }
        cancelled = false
        fatalError = 0
        io.execute {
            try {
                val chunks = ArrayList<Chunk>()
                for (c in clips) {
                    if (cancelled) throw InterruptedException("cancelled")
                    chunks += chunkClip(c)
                }
                val out = ArrayList<Map<String, Any>>()
                var okChunks = 0
                for ((i, ch) in chunks.withIndex()) {
                    if (cancelled) throw InterruptedException("cancelled")
                    val text = recognize(ch.pcm, lang)
                    if (!text.isNullOrBlank()) {
                        okChunks++
                        out += splitLines(text.trim(), ch)
                    }
                    ui.post { channel.invokeMethod("progress", (i + 1).toDouble() / chunks.size) }
                }
                if (okChunks == 0 && fatalError != 0) {
                    val msg = when (fatalError) {
                        SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED, SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE ->
                            "The offline speech pack for $lang isn't installed. Download it in Settings > System > Languages > Speech."
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Microphone permission is required."
                        else -> "Speech recognizer failed (error $fatalError)."
                    }
                    ui.post { result.error("failed", msg, null) }
                } else {
                    ui.post { result.success(out) }
                }
            } catch (e: InterruptedException) {
                ui.post { result.error("cancelled", "Cancelled", null) }
            } catch (e: Throwable) {
                ui.post { result.error("failed", e.message ?: e.toString(), null) }
            }
        }
    }

    // ---------- recognition ----------

    private fun recognize(pcm: ShortArray, lang: String): String? {
        val latch = CountDownLatch(1)
        var text: String? = null
        val pipe = ParcelFileDescriptor.createPipe()
        val read = pipe[0]
        val write = pipe[1]
        ui.post {
            val r = if (SpeechRecognizer.isOnDeviceRecognitionAvailable(activity))
                SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            else SpeechRecognizer.createSpeechRecognizer(activity)
            recognizer = r
            r.setRecognitionListener(object : RecognitionListener {
                override fun onResults(results: android.os.Bundle?) {
                    text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                    latch.countDown()
                }

                override fun onError(error: Int) {
                    if (error != SpeechRecognizer.ERROR_NO_MATCH && error != SpeechRecognizer.ERROR_SPEECH_TIMEOUT) fatalError = error
                    latch.countDown()
                }

                override fun onReadyForSpeech(p: android.os.Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(v: Float) {}
                override fun onBufferReceived(b: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(p: android.os.Bundle?) {}
                override fun onEvent(t: Int, p: android.os.Bundle?) {}
            })
            val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang)
                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, read)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, 16000)
            }
            r.startListening(i)
        }
        Thread {
            try {
                val bb = ByteBuffer.allocate(pcm.size * 2).order(ByteOrder.LITTLE_ENDIAN)
                bb.asShortBuffer().put(pcm)
                ParcelFileDescriptor.AutoCloseOutputStream(write).use { it.write(bb.array()) }
            } catch (_: Throwable) {
            }
        }.start()
        latch.await(30, TimeUnit.SECONDS)
        ui.post { recognizer?.destroy(); recognizer = null }
        try { read.close() } catch (_: Throwable) {}
        return text
    }

    private fun splitLines(text: String, ch: Chunk): List<Map<String, Any>> {
        val words = text.split(Regex("\\s+")).filter { it.isNotEmpty() }
        val lines = ArrayList<String>()
        var cur = StringBuilder()
        var count = 0
        for (w in words) {
            if (count >= 5 || (cur.length + w.length) > 32) {
                lines += cur.toString().trim(); cur = StringBuilder(); count = 0
            }
            cur.append(w).append(' '); count++
        }
        if (cur.isNotBlank()) lines += cur.toString().trim()
        val total = max(1, lines.sumOf { it.length })
        val span = ch.endMs - ch.startMs
        var t = ch.startMs
        val out = ArrayList<Map<String, Any>>()
        for (l in lines) {
            val d = span * l.length / total
            out += mapOf("start" to t.toInt(), "end" to (t + d).toInt(), "text" to l)
            t += d
        }
        return out
    }

    // ---------- beat detection ----------

    /** Returns {beats: [ms in source time], bpm}. Onset envelope -> tempo by autocorrelation -> phase-locked grid. */
    fun beats(path: String, startMs: Long, durMs: Long, result: MethodChannel.Result) {
        io.execute {
            try {
                cancelled = false
                val pcm = decode16kMono(path, startMs, durMs)
                val hop = 160
                val n = pcm.size / hop - 5
                if (n < 100) {
                    ui.post { result.success(mapOf("beats" to emptyList<Int>(), "bpm" to 0.0)) }
                    return@execute
                }
                val e = DoubleArray(n) { i ->
                    var s = 0.0
                    for (k in i * hop until min(pcm.size, i * hop + 800)) s += pcm[k].toDouble() * pcm[k]
                    kotlin.math.ln(1.0 + sqrt(s / 800))
                }
                val onset = DoubleArray(n)
                for (i in 1 until n) onset[i] = max(0.0, e[i] - e[i - 1])
                // subtract local mean (adaptive threshold)
                val flat = DoubleArray(n) { i ->
                    val a = max(0, i - 50); val b = min(n, i + 50)
                    var m = 0.0; for (k in a until b) m += onset[k]
                    max(0.0, onset[i] - 1.3 * m / (b - a))
                }
                // autocorrelation: 60..180 bpm => lag 33..100 frames (10 ms each)
                var bestLag = 0; var bestV = 0.0; var sum = 0.0; var cnt = 0
                for (lag in 33..100) {
                    var v = 0.0
                    for (i in lag until n) v += flat[i] * flat[i - lag]
                    sum += v; cnt++
                    if (v > bestV) { bestV = v; bestLag = lag }
                }
                val mean = sum / cnt
                val out = ArrayList<Int>()
                var bpm = 0.0
                if (bestLag > 0 && bestV > mean * 1.25) {
                    bpm = 6000.0 / bestLag
                    var bestPh = 0; var bestS = -1.0
                    for (ph in 0 until bestLag) {
                        var sc = 0.0; var i = ph
                        while (i < n) { sc += flat[i]; i += bestLag }
                        if (sc > bestS) { bestS = sc; bestPh = ph }
                    }
                    var i = bestPh
                    while (i < n) { out += startMs.toInt() + i * 10; i += bestLag }
                } else {
                    // no stable tempo: fall back to raw onset peaks, >=300 ms apart
                    var last = -100
                    val thr = (flat.maxOrNull() ?: 0.0) * 0.35
                    for (i in 2 until n - 2) {
                        if (flat[i] > thr && flat[i] >= flat[i - 1] && flat[i] >= flat[i + 1] && i - last >= 30) {
                            out += startMs.toInt() + i * 10; last = i
                        }
                    }
                }
                ui.post { result.success(mapOf("beats" to out, "bpm" to bpm)) }
            } catch (t: Throwable) {
                ui.post { result.error("failed", t.message ?: t.toString(), null) }
            }
        }
    }

    // ---------- speech activity (for ducking) ----------

    /** Returns flat [startMs,endMs,...] of active (voiced) regions in SOURCE time. */
    fun activity(path: String, startMs: Long, durMs: Long, result: MethodChannel.Result) {
        io.execute {
            try {
                cancelled = false
                val pcm = decode16kMono(path, startMs, durMs)
                val frame = 320 // 20 ms
                val n = pcm.size / frame
                if (n < 5) {
                    ui.post { result.success(emptyList<Int>()) }
                    return@execute
                }
                val rms = DoubleArray(n) { f ->
                    var s = 0.0
                    for (i in f * frame until (f + 1) * frame) s += pcm[i].toDouble() * pcm[i]
                    sqrt(s / frame)
                }
                val sorted = rms.sorted()
                val floor = sorted[(n * 0.2).toInt()]
                val thr = max(180.0, max(floor * 3.0, sorted[n - 1] * 0.04))
                val gapFrames = 20 // bridge pauses < 400 ms
                val minFrames = 8 // ignore blips < 160 ms
                val out = ArrayList<Int>()
                var i = 0
                while (i < n) {
                    if (rms[i] >= thr) {
                        var end = i
                        var j = i
                        while (j < n && j - end <= gapFrames) { if (rms[j] >= thr) end = j; j++ }
                        if (end - i + 1 >= minFrames) { out += (startMs + i * 20L).toInt(); out += (startMs + (end + 1) * 20L).toInt() }
                        i = end + 1
                    } else i++
                }
                ui.post { result.success(out) }
            } catch (t: Throwable) {
                ui.post { result.error("failed", t.message ?: t.toString(), null) }
            }
        }
    }

    // ---------- audio decode + chunking ----------

    private fun chunkClip(c: Map<String, Any?>): List<Chunk> {
        val path = c["path"] as String
        val srcStart = (c["srcStartMs"] as Number).toLong()
        val srcDur = (c["srcDurMs"] as Number).toLong()
        val speed = (c["speed"] as Number).toDouble()
        val tlStart = (c["timelineStartMs"] as Number).toDouble()
        val pcm = decode16kMono(path, srcStart, srcDur)
        if (pcm.isEmpty()) return emptyList()
        val frame = 320 // 20 ms
        val nFrames = pcm.size / frame
        val rms = DoubleArray(nFrames) { f ->
            var s = 0.0
            for (i in f * frame until (f + 1) * frame) s += pcm[i].toDouble() * pcm[i]
            sqrt(s / frame)
        }
        val peak = rms.maxOrNull() ?: 0.0
        val thr = max(250.0, peak * 0.08)
        val maxF = 350 // 7 s
        val out = ArrayList<Chunk>()
        var f = 0
        while (f < nFrames) {
            var end = min(nFrames, f + maxF)
            if (end < nFrames) { // cut at the quietest frame in the last 2 s
                var best = end; var bv = Double.MAX_VALUE
                for (k in max(f + 50, end - 100) until end) if (rms[k] < bv) { bv = rms[k]; best = k }
                end = best + 1
            }
            var a = f; while (a < end && rms[a] < thr) a++
            var b = end - 1; while (b > a && rms[b] < thr) b--
            if (a < end && b >= a) {
                val pad = 8 // 160 ms
                val sa = max(0, a - pad) * frame
                val sb = min(nFrames, b + 1 + pad) * frame
                val slice = pcm.copyOfRange(sa, sb)
                val toTl = { sample: Int -> tlStart + (sample / 16.0) / speed }
                out += Chunk(slice, toTl(a * frame), toTl((b + 1) * frame))
            }
            f = end
        }
        return out
    }

    private fun decode16kMono(path: String, startMs: Long, durMs: Long): ShortArray {
        val ex = MediaExtractor()
        ex.setDataSource(path)
        var idx = -1
        for (i in 0 until ex.trackCount) {
            if (ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) { idx = i; break }
        }
        if (idx < 0) { ex.release(); return ShortArray(0) }
        ex.selectTrack(idx)
        val fmt = ex.getTrackFormat(idx)
        val codec = MediaCodec.createDecoderByType(fmt.getString(MediaFormat.KEY_MIME)!!)
        codec.configure(fmt, null, null, 0)
        codec.start()
        ex.seekTo(startMs * 1000, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        val startUs = startMs * 1000
        val endUs = (startMs + durMs) * 1000
        var sr = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var ch = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        var mono = ShortArray(1 shl 20)
        var n = 0
        val info = MediaCodec.BufferInfo()
        var inDone = false
        var outDone = false
        while (!outDone && !cancelled) {
            if (!inDone) {
                val ii = codec.dequeueInputBuffer(5000)
                if (ii >= 0) {
                    val buf = codec.getInputBuffer(ii)!!
                    val sz = ex.readSampleData(buf, 0)
                    if (sz < 0 || ex.sampleTime > endUs) {
                        codec.queueInputBuffer(ii, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); inDone = true
                    } else {
                        codec.queueInputBuffer(ii, 0, sz, ex.sampleTime, 0); ex.advance()
                    }
                }
            }
            val oi = codec.dequeueOutputBuffer(info, 5000)
            if (oi >= 0) {
                val ob = codec.getOutputBuffer(oi)!!
                ob.order(ByteOrder.LITTLE_ENDIAN)
                val sb = ob.asShortBuffer()
                val frames = sb.remaining() / ch
                for (k in 0 until frames) {
                    val tUs = info.presentationTimeUs + k * 1_000_000L / sr
                    var acc = 0
                    for (c in 0 until ch) acc += sb.get()
                    if (tUs < startUs || tUs >= endUs) continue
                    if (n == mono.size) mono = mono.copyOf(n * 2)
                    mono[n++] = (acc / ch).toShort()
                }
                codec.releaseOutputBuffer(oi, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outDone = true
            } else if (oi == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                val of = codec.outputFormat
                sr = of.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                ch = of.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            }
        }
        codec.stop(); codec.release(); ex.release()
        if (sr == 16000) return mono.copyOf(n)
        val outN = (n.toLong() * 16000 / sr).toInt()
        val res = ShortArray(outN)
        val ratio = sr / 16000.0
        for (i in 0 until outN) {
            val p = i * ratio
            val i0 = p.toInt()
            val i1 = min(n - 1, i0 + 1)
            val fr = p - i0
            res[i] = (mono[min(n - 1, i0)] * (1 - fr) + mono[i1] * fr).toInt().toShort()
        }
        return res
    }
}
