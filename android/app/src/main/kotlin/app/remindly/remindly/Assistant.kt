package app.remindly.remindly

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.provider.AlarmClock
import android.speech.tts.TextToSpeech
import com.google.mlkit.genai.common.DownloadCallback
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.GenerateContentRequest
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.java.GenerativeModelFutures
import java.util.Locale
import java.util.concurrent.TimeUnit

/**
 * DayMate assistant, phone side. Everything here runs on the phone:
 * - Gemini Nano through ML Kit GenAI (Prompt API), when the phone offers it;
 * - Android text-to-speech for spoken answers;
 * - the Clock app's standard "set alarm" / "set timer" requests.
 * Voice input uses Android's speech recogniser (started from [MainActivity]).
 */
object Assistant {
    @Volatile private var model: GenerativeModelFutures? = null
    @Volatile var downloading = false
        private set
    private var tts: TextToSpeech? = null
    private var ttsReady = false

    private fun client(): GenerativeModelFutures =
        model ?: GenerativeModelFutures.from(Generation.getClient()).also { model = it }

    /** "available" | "downloadable" | "downloading" | "unavailable". */
    fun status(): String = runCatching {
        when (client().checkStatus().get(10, TimeUnit.SECONDS)) {
            FeatureStatus.AVAILABLE -> "available"
            FeatureStatus.DOWNLOADING -> "downloading"
            FeatureStatus.DOWNLOADABLE -> if (downloading) "downloading" else "downloadable"
            else -> "unavailable"
        }
    }.getOrDefault("unavailable")

    /** Starts the one-time system download of the on-device model (managed by Android, not stored in DayMate). */
    fun download(onDone: (Boolean) -> Unit) {
        if (downloading) return
        downloading = true
        runCatching {
            client().download(object : DownloadCallback {
                override fun onDownloadStarted(bytesToDownload: Long) {}
                override fun onDownloadProgress(totalBytesDownloaded: Long) {}
                override fun onDownloadCompleted() { downloading = false; onDone(true) }
                override fun onDownloadFailed(e: GenAiException) { downloading = false; onDone(false) }
            })
        }.onFailure { downloading = false; onDone(false) }
    }

    /** One short answer from the on-device model. Call off the main thread. */
    fun generate(prompt: String): String {
        val request = GenerateContentRequest.Builder(TextPart(prompt)).apply {
            temperature = 0.2f
            maxOutputTokens = 320
        }.build()
        val res = client().generateContent(request).get(60, TimeUnit.SECONDS)
        return res.candidates.firstOrNull()?.text?.trim().orEmpty()
    }

    // ---------------- speech out ----------------

    fun speak(ctx: Context, text: String) {
        val say = text.replace(Regex("[*_#`•]"), " ").take(600)
        val t = tts
        if (t != null && ttsReady) {
            t.speak(say, TextToSpeech.QUEUE_FLUSH, null, "daymate")
            return
        }
        tts = TextToSpeech(ctx.applicationContext) { status ->
            ttsReady = status == TextToSpeech.SUCCESS
            if (ttsReady) {
                tts?.language = Locale.getDefault().takeIf { tts?.isLanguageAvailable(it) ?: -1 >= 0 } ?: Locale.ENGLISH
                tts?.speak(say, TextToSpeech.QUEUE_FLUSH, null, "daymate")
            }
        }
    }

    fun stopSpeaking() { runCatching { tts?.stop() } }

    // ---------------- Clock app ----------------

    /** Asks the Clock app to set an alarm without opening it. False if no Clock app accepts it. */
    fun setAlarm(ctx: Context, hour: Int, minute: Int, label: String): Boolean = start(
        ctx,
        Intent(AlarmClock.ACTION_SET_ALARM)
            .putExtra(AlarmClock.EXTRA_HOUR, hour)
            .putExtra(AlarmClock.EXTRA_MINUTES, minute)
            .putExtra(AlarmClock.EXTRA_MESSAGE, label.ifBlank { "DayMate" })
            .putExtra(AlarmClock.EXTRA_SKIP_UI, true),
    )

    /** Asks the Clock app to start a countdown timer without opening it. */
    fun setTimer(ctx: Context, seconds: Int, label: String): Boolean = start(
        ctx,
        Intent(AlarmClock.ACTION_SET_TIMER)
            .putExtra(AlarmClock.EXTRA_LENGTH, seconds)
            .putExtra(AlarmClock.EXTRA_MESSAGE, label.ifBlank { "DayMate" })
            .putExtra(AlarmClock.EXTRA_SKIP_UI, true),
    )

    private fun start(ctx: Context, i: Intent): Boolean = try {
        ctx.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }
}
