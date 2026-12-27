package com.mistyozai.peerx

import android.content.Context
import android.content.Intent
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import java.io.File
import java.io.FileOutputStream
import kotlin.concurrent.thread

/**
 * Voice message to text, on this phone only. Uses Android's on-device
 * recognizer (Android 13 and later, on phones that have it). If the phone
 * can't do it offline, it says so: the audio is never sent anywhere.
 */
object Transcriber {
    private val main = Handler(Looper.getMainLooper())

    /** [done] gets the text, or null and a reason: unavailable, downloading, empty, failed. */
    fun transcribe(ctx: Context, path: String, lang: String?, done: (String?, String?) -> Unit) {
        if (Build.VERSION.SDK_INT < 33) return done(null, "unavailable")
        if (!SpeechRecognizer.isOnDeviceRecognitionAvailable(ctx)) return done(null, "unavailable")
        thread(name = "peerx-transcribe") {
            val pcm = try {
                decode(path, File(ctx.cacheDir, "transcribe-${System.nanoTime()}.pcm"))
            } catch (e: Exception) {
                null
            }
            if (pcm == null) {
                main.post { done(null, "failed") }
                return@thread
            }
            main.post { recognize(ctx, pcm, lang, done) }
        }
    }

    private class Pcm(val file: File, val rate: Int, val channels: Int, val ms: Long)

    /** The voice message (AAC in .m4a) as raw 16-bit PCM in [out]. */
    private fun decode(path: String, out: File): Pcm? {
        val ex = MediaExtractor()
        ex.setDataSource(path)
        var track = -1
        for (i in 0 until ex.trackCount) {
            if (ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) { track = i; break }
        }
        if (track < 0) { ex.release(); return null }
        ex.selectTrack(track)
        val fmt = ex.getTrackFormat(track)
        var rate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channels = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        val ms = if (fmt.containsKey(MediaFormat.KEY_DURATION)) fmt.getLong(MediaFormat.KEY_DURATION) / 1000 else 0L
        val codec = MediaCodec.createDecoderByType(fmt.getString(MediaFormat.KEY_MIME)!!)
        codec.configure(fmt, null, null, 0)
        codec.start()
        val info = MediaCodec.BufferInfo()
        var inputDone = false
        var outputDone = false
        FileOutputStream(out).use { os ->
            while (!outputDone) {
                if (!inputDone) {
                    val inIdx = codec.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val buf = codec.getInputBuffer(inIdx)!!
                        val n = ex.readSampleData(buf, 0)
                        if (n < 0) {
                            codec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(inIdx, 0, n, ex.sampleTime, 0)
                            ex.advance()
                        }
                    }
                }
                val outIdx = codec.dequeueOutputBuffer(info, 10_000)
                if (outIdx >= 0) {
                    if (info.size > 0) {
                        val buf = codec.getOutputBuffer(outIdx)!!
                        val bytes = ByteArray(info.size)
                        buf.position(info.offset)
                        buf.get(bytes)
                        os.write(bytes)
                    }
                    codec.releaseOutputBuffer(outIdx, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
                } else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val f = codec.outputFormat
                    rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                }
            }
        }
        codec.stop()
        codec.release()
        ex.release()
        return Pcm(out, rate, channels, ms)
    }

    @androidx.annotation.RequiresApi(33)
    private fun recognize(ctx: Context, pcm: Pcm, lang: String?, done: (String?, String?) -> Unit) {
        val rec = try {
            SpeechRecognizer.createOnDeviceSpeechRecognizer(ctx)
        } catch (e: Exception) {
            pcm.file.delete()
            return done(null, "unavailable")
        }
        val fd = ParcelFileDescriptor.open(pcm.file, ParcelFileDescriptor.MODE_READ_ONLY)
        val words = StringBuilder()
        var finished = false
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            if (!lang.isNullOrEmpty()) putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang)
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, fd)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, pcm.channels)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, pcm.rate)
            // Keep going past pauses, to the end of the file.
            putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE)
        }

        fun finish(code: String?) {
            if (finished) return
            finished = true
            try { rec.destroy() } catch (_: Exception) {}
            try { fd.close() } catch (_: Exception) {}
            pcm.file.delete()
            val text = words.toString().trim()
            when {
                text.isNotEmpty() -> done(text, null)
                code == "downloading" -> {
                    // Ask the phone to fetch the offline model for next time.
                    try { SpeechRecognizer.createOnDeviceSpeechRecognizer(ctx).apply { triggerModelDownload(intent); main.postDelayed({ destroy() }, 2000) } } catch (_: Exception) {}
                    done(null, "downloading")
                }
                else -> done(null, code ?: "empty")
            }
        }

        fun add(b: Bundle?) {
            val best = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim()
            if (!best.isNullOrEmpty()) {
                if (words.isNotEmpty()) words.append(' ')
                words.append(best)
            }
        }

        rec.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onPartialResults(partialResults: Bundle?) {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
            override fun onSegmentResults(segmentResults: Bundle) = add(segmentResults)
            override fun onEndOfSegmentedSession() = finish(null)
            override fun onResults(results: Bundle?) {
                add(results)
                finish(null)
            }
            override fun onError(error: Int) {
                finish(when (error) {
                    SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "empty"
                    SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "downloading"
                    SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED -> "unavailable"
                    else -> "failed"
                })
            }
        })
        // A ceiling, in case the recognizer never says it's finished.
        main.postDelayed({ finish("failed") }, 30_000 + pcm.ms * 2)
        try {
            rec.startListening(intent)
        } catch (e: Exception) {
            finish("failed")
        }
    }
}
