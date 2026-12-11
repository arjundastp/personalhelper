package app.remindly.remindly

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Paint
import android.graphics.pdf.PdfDocument
import android.os.Build
import org.json.JSONObject
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * Health (blood pressure), phone side: the morning/night "check your BP" reminders and the
 * doctor's PDF report. The readings are kept by the Flutter side under "health" in [Store].
 */
object Health {
    const val KIND_MORNING = "health_morning"
    const val KIND_NIGHT = "health_night"
    private const val CH = "daymate_health_v1"
    private const val NOTIF_ID = 43_001

    private fun code(kind: String) = if (kind == KIND_MORNING) 900_201 else 900_202

    private fun pending(ctx: Context, kind: String, flags: Int): PendingIntent? = PendingIntent.getBroadcast(
        ctx, code(kind),
        Intent(ctx, AlarmReceiver::class.java).setAction("app.remindly.HEALTH.$kind").putExtra("kind", kind),
        flags or PendingIntent.FLAG_IMMUTABLE,
    )

    /** (Re)arms the two daily reminders from the saved Health settings. */
    fun arm(ctx: Context) {
        val h = Store.health(ctx)
        val on = h.optBoolean("enabled", false)
        val am = ctx.getSystemService(AlarmManager::class.java)
        val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || am.canScheduleExactAlarms()
        for ((kind, onKey, minKey, def) in listOf(
            Quad(KIND_MORNING, "morningOn", "morningMin", 8 * 60),
            Quad(KIND_NIGHT, "nightOn", "nightMin", 21 * 60),
        )) {
            val at = if (on && h.optBoolean(onKey, true)) Sprint.nextAt(h.optInt(minKey, def), (1..7).toSet(), System.currentTimeMillis()) else null
            if (at == null) {
                pending(ctx, kind, PendingIntent.FLAG_NO_CREATE)?.let { am.cancel(it); it.cancel() }
                continue
            }
            val op = pending(ctx, kind, PendingIntent.FLAG_UPDATE_CURRENT)!!
            if (canExact) am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, op) else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, op)
        }
    }

    private data class Quad(val kind: String, val onKey: String, val minKey: String, val def: Int)

    fun onFired(ctx: Context, kind: String) {
        val h = Store.health(ctx)
        arm(ctx)
        if (!h.optBoolean("enabled", false)) return
        val slot = if (kind == KIND_MORNING) "morning" else "night"
        if (loggedToday(h, slot)) return // already done: no nudge
        val nm = ctx.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CH) == null) {
            nm.createNotificationChannel(NotificationChannel(CH, "Blood pressure", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "Morning and night reminders to check your blood pressure"
            })
        }
        val open = PendingIntent.getActivity(
            ctx, NOTIF_ID,
            Intent(ctx, MainActivity::class.java).putExtra("openHealthLog", slot).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val n = Notification.Builder(ctx, CH)
            .setSmallIcon(R.drawable.ic_stat_reminder)
            .setContentTitle("Time to check your blood pressure")
            .setContentText(if (slot == "morning") "Morning reading · tap to log it" else "Night reading · tap to log it")
            .setColor(0xFF00A884.toInt())
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        runCatching { nm.notify(NOTIF_ID, n) }
    }

    private fun loggedToday(h: JSONObject, slot: String): Boolean {
        val today = LocalDate.now()
        val arr = h.optJSONArray("readings") ?: return false
        for (i in 0 until arr.length()) {
            val r = arr.optJSONObject(i) ?: continue
            val d = Instant.ofEpochMilli(r.optLong("at")).atZone(ZoneId.systemDefault()).toLocalDate()
            if (d == today && r.optString("slot") == slot) return true
        }
        return false
    }

    // ================================================================ PDF report

    /**
     * Turns report page images (A4, drawn by the app so they look exactly like the preview) into one
     * PDF file and returns its path. Pages are placed full-size on A4 (595 × 842 points).
     */
    fun imagesToPdf(ctx: Context, name: String, pages: List<ByteArray>): String {
        val doc = PdfDocument()
        pages.forEachIndexed { i, bytes ->
            val bmp = android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return@forEachIndexed
            val page = doc.startPage(PdfDocument.PageInfo.Builder(595, 842, i + 1).create())
            page.canvas.drawBitmap(bmp, null, android.graphics.Rect(0, 0, 595, 842), Paint(Paint.FILTER_BITMAP_FLAG))
            doc.finishPage(page)
            bmp.recycle()
        }
        val f = File(reportsDir(ctx), safe(name))
        f.outputStream().use { doc.writeTo(it) }
        doc.close()
        return f.absolutePath
    }

    private fun reportsDir(ctx: Context) = File(ctx.cacheDir, "reports").apply {
        mkdirs()
        // Shared reports are temporary: anything older than a day is removed.
        listFiles()?.forEach { if (System.currentTimeMillis() - it.lastModified() > 24 * 3600_000L) it.delete() }
    }

    private fun safe(name: String) = name.replace(Regex("[^A-Za-z0-9._-]"), "_")

    // ================================================================ files

    fun writeText(ctx: Context, name: String, text: String): String {
        val f = File(reportsDir(ctx), safe(name))
        f.writeText(text)
        return f.absolutePath
    }
}
