package com.snip.app

import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/** Wraps Android's on-device TextToSpeech: list voices, speak, render to a WAV file. */
class TtsEngine(private val ctx: Context) {
    private val ui = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var ready = false
    private val waiting = ArrayList<(Boolean) -> Unit>()
    private val jobs = ConcurrentHashMap<String, Pair<MethodChannel.Result, String>>()

    private fun ensure(cb: (Boolean) -> Unit) {
        if (ready) return cb(true)
        waiting += cb
        if (tts != null) return
        tts = TextToSpeech(ctx) { status ->
            ready = status == TextToSpeech.SUCCESS
            if (ready) {
                tts!!.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String?) {}
                    override fun onDone(id: String?) {
                        val j = jobs.remove(id) ?: return
                        ui.post { j.first.success(j.second) }
                    }

                    @Deprecated("Deprecated in Java")
                    override fun onError(id: String?) {
                        val j = jobs.remove(id) ?: return
                        ui.post { j.first.error("tts", "Speech synthesis failed", null) }
                    }
                })
            }
            ui.post { waiting.forEach { it(ready) }; waiting.clear() }
        }
    }

    fun voices(result: MethodChannel.Result) = ensure { ok ->
        if (!ok) return@ensure result.error("tts", "No text-to-speech engine is installed", null)
        val list = (tts!!.voices ?: emptySet<Voice>()).map {
            mapOf(
                "name" to it.name,
                "locale" to it.locale.toLanguageTag(),
                "quality" to it.quality,
                "network" to it.isNetworkConnectionRequired,
                "missing" to (it.features?.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) == true),
            )
        }
        result.success(list)
    }

    private fun configure(voice: String?, rate: Double, pitch: Double) {
        val t = tts!!
        if (voice != null) t.voices?.firstOrNull { it.name == voice }?.let { t.voice = it }
        t.setSpeechRate(rate.toFloat())
        t.setPitch(pitch.toFloat())
    }

    fun speak(text: String, voice: String?, rate: Double, pitch: Double, result: MethodChannel.Result) = ensure { ok ->
        if (!ok) return@ensure result.error("tts", "No text-to-speech engine is installed", null)
        configure(voice, rate, pitch)
        tts!!.speak(text, TextToSpeech.QUEUE_FLUSH, null, "preview")
        result.success(null)
    }

    fun stop() {
        tts?.stop()
    }

    fun synthesize(text: String, voice: String?, rate: Double, pitch: Double, path: String, result: MethodChannel.Result) = ensure { ok ->
        if (!ok) return@ensure result.error("tts", "No text-to-speech engine is installed", null)
        configure(voice, rate, pitch)
        val id = "u" + System.nanoTime()
        jobs[id] = result to path
        val r = tts!!.synthesizeToFile(text, Bundle(), File(path), id)
        if (r != TextToSpeech.SUCCESS) {
            jobs.remove(id)
            result.error("tts", "Could not start speech synthesis", null)
        }
    }

    fun shutdown() {
        tts?.shutdown()
        tts = null
        ready = false
    }
}
