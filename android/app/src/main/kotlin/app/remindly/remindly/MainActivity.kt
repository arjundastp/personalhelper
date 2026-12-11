package app.remindly.remindly

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.OpenableColumns
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * Hosts the Flutter UI. FlutterFragmentActivity is required by local_auth (fingerprint / screen lock).
 * All reminder logic is native; Flutter talks to it through the "remindly/native" channel using JSON strings.
 */
class MainActivity : FlutterFragmentActivity() {
    private lateinit var channel: MethodChannel
    private val main = Handler(Looper.getMainLooper())
    private var pendingPick: MethodChannel.Result? = null
    private var pendingBackup: MethodChannel.Result? = null
    private var pendingSpeech: MethodChannel.Result? = null
    private var pendingSave: Pair<MethodChannel.Result, String>? = null
    private var pendingNotifPermission: MethodChannel.Result? = null

    companion object {
        private const val REQ_PICK_AUDIO = 7001
        private const val REQ_NOTIF = 7002
        private const val REQ_BACKUP = 7003
        private const val REQ_RESTORE = 7004
        private const val REQ_SPEECH = 7005
        private const val REQ_SAVE_FILE = 7006
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "remindly/native")
        channel.setMethodCallHandler { call, result ->
            try {
                handle(call, result)
            } catch (e: Exception) {
                result.error("native_error", e.message, null)
            }
        }
        Store.onChanged = { main.post { runCatching { channel.invokeMethod("changed", null) } } }
        Notifs.ensureChannels(this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The Teams-notification reader was removed; delete any text it collected in older versions.
        java.io.File(filesDir, "teams_inbox.jsonl").delete()
        consumeIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        consumeIntent(intent)
    }

    /** Screen the Flutter side should open next ("sprint" or "sprintReview"); read once via takeLaunchAction. */
    private var launchAction: String? = null

    private fun consumeIntent(i: Intent?) {
        if (i?.getBooleanExtra("openSprintReview", false) == true) {
            launchAction = "sprintReview"
            // Opening the review answers the evening alert, so stop it ringing.
            if (AlarmService.current?.id == Sprint.RING_ID) AlarmService.send(this, AlarmService.ACTION_DISMISS)
            i.removeExtra("openSprintReview")
        } else if (i?.getStringExtra("openHealthLog") != null) {
            launchAction = "healthLog:" + i.getStringExtra("openHealthLog")
            i.removeExtra("openHealthLog")
        } else if (i?.getBooleanExtra("openAssistant", false) == true) {
            launchAction = if (i.getBooleanExtra("listen", false)) "assistantVoice" else "assistant"
            i.removeExtra("openAssistant")
            i.removeExtra("listen")
        } else if (i?.getBooleanExtra("openTeam", false) == true) {
            launchAction = "team"
            i.removeExtra("openTeam")
        } else if (i?.getBooleanExtra("openSprint", false) == true) {
            launchAction = "sprint"
            i.removeExtra("openSprint")
        }
        if (launchAction != null) main.postDelayed({ runCatching { channel.invokeMethod("changed", null) } }, 300)
        if (i?.getBooleanExtra("openHistory", false) == true) {
            main.postDelayed({ runCatching { channel.invokeMethod("openHistory", null) } }, 400)
        }
    }

    override fun onDestroy() {
        Store.onChanged = null
        SoundHelper.stopPreview()
        super.onDestroy()
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val ctx = applicationContext
        when (call.method) {
            "sync" -> { Scheduler.resync(ctx, ringMissed = true); result.success(null) }
            "getReminders" -> {
                val arr = JSONArray()
                Store.reminders(ctx).forEach { arr.put(it.toJson()) }
                result.success(arr.toString())
            }
            "saveReminder" -> {
                val r = Reminder.fromJson(JSONObject(call.arguments as String))
                // A fresh edit clears any pending snooze of the old version.
                val saved = Scheduler.save(ctx, r.copy(snoozedUntil = null, snoozeAttempt = 0))
                result.success(saved.toJson().toString())
            }
            "deleteReminder" -> { Scheduler.remove(ctx, (call.arguments as Number).toInt()); result.success(null) }
            "setEnabled" -> {
                val id = call.argument<Int>("id")!!
                val enabled = call.argument<Boolean>("enabled")!!
                val r = Store.get(ctx, id)
                if (r == null) result.success(null) else {
                    var updated = r.copy(enabled = enabled, snoozedUntil = null, snoozeAttempt = 0)
                    // Re-enabling a finished one-time reminder whose time has passed: move it to the next day.
                    if (enabled && r.repeat.type == "once" && Recurrence.next(updated, System.currentTimeMillis()) == null) {
                        val now = java.time.LocalDateTime.now()
                        val todayAt = now.toLocalDate().atTime(r.hour, r.minute)
                        val date = if (todayAt.isAfter(now)) now.toLocalDate() else now.toLocalDate().plusDays(1)
                        updated = updated.copy(startDate = date.toString())
                    }
                    result.success(Scheduler.save(ctx, updated).toJson().toString())
                }
            }
            "previewOccurrences" -> {
                val r = Reminder.fromJson(JSONObject(call.argument<String>("reminder")!!))
                val count = call.argument<Int>("count") ?: 3
                result.success(JSONArray(Recurrence.upcoming(r, System.currentTimeMillis(), count)).toString())
            }
            "getSettings" -> result.success(Store.settings(ctx).toString())
            "getSprint" -> result.success(Store.sprint(ctx).toString())
            "saveSprint" -> {
                Store.saveSprint(ctx, JSONObject(call.arguments as String))
                Sprint.arm(ctx)
                result.success(null)
            }
            "backup" -> {
                pendingBackup?.success(null)
                pendingBackup = result
                val name = "DayMate-backup-${java.time.LocalDate.now()}.json"
                @Suppress("DEPRECATION")
                startActivityForResult(
                    Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("application/json")
                        .putExtra(Intent.EXTRA_TITLE, name),
                    REQ_BACKUP,
                )
            }
            "restore" -> {
                pendingBackup?.success(null)
                pendingBackup = result
                @Suppress("DEPRECATION")
                startActivityForResult(
                    Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"),
                    REQ_RESTORE,
                )
            }
            "shareText" -> {
                // Only on the user's tap: opens Android's share sheet with the text.
                val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                startActivity(Intent.createChooser(send, "Share"))
                result.success(null)
            }
            "getTeam" -> result.success(Store.team(ctx).toString())
            "saveTeam" -> { Store.saveTeam(ctx, JSONObject(call.arguments as String)); TeamAlert.arm(ctx); result.success(null) }
            "teamTestAlert" -> result.success(TeamAlert.test(ctx))
            "teamSignIn" -> Team.signIn(this) { r ->
                r.fold(
                    { result.success(JSONObject().put("ok", true).put("account", it).toString()) },
                    { result.success(JSONObject().put("ok", false).put("error", it.message ?: it.javaClass.simpleName).toString()) },
                )
            }
            "teamSignOut" -> { Thread { Team.signOut(ctx); main.post { result.success(null) } }.start() }
            "teamPull" -> Thread {
                val out = runCatching { Team.pullYesterday(ctx).put("ok", true) }
                    .getOrElse { JSONObject().put("ok", false).put("error", it.message ?: it.javaClass.simpleName) }
                main.post { result.success(out.toString()) }
            }.start()
            "notesGet" -> result.success(Notes.index(ctx))
            "notesSave" -> { Notes.saveIndex(ctx, call.arguments as String); result.success(null) }
            "inkGet" -> result.success(Notes.ink(ctx, (call.arguments as Number).toInt()))
            "inkSave" -> {
                val a = call.arguments as Map<*, *>
                Notes.saveInk(ctx, (a["id"] as Number).toInt(), a["json"] as String)
                result.success(null)
            }
            "inkDelete" -> { Notes.deleteInk(ctx, (call.arguments as Number).toInt()); result.success(null) }
            "aiStatus" -> Thread { val s = Assistant.status(); main.post { result.success(s) } }.start()
            "aiDownload" -> {
                Assistant.download { ok -> main.post { runCatching { channel.invokeMethod("aiDownloaded", ok) } } }
                result.success(null)
            }
            "aiGenerate" -> Thread {
                val out = runCatching { JSONObject().put("ok", true).put("text", Assistant.generate(call.arguments as String)) }
                    .getOrElse { JSONObject().put("ok", false).put("error", it.message ?: it.javaClass.simpleName) }
                main.post { result.success(out.toString()) }
            }.start()
            "speak" -> { Assistant.speak(ctx, call.arguments as String); result.success(null) }
            "stopSpeaking" -> { Assistant.stopSpeaking(); result.success(null) }
            "listen" -> {
                if (pendingSpeech != null) { result.success(null); return }
                val i = Intent(android.speech.RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE_MODEL, android.speech.RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(android.speech.RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                    .putExtra(android.speech.RecognizerIntent.EXTRA_PROMPT, "Ask DayMate")
                    .putExtra(android.speech.RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                try {
                    pendingSpeech = result
                    startActivityForResult(i, REQ_SPEECH)
                } catch (_: android.content.ActivityNotFoundException) {
                    pendingSpeech = null
                    result.error("no_recognizer", "No speech recognition on this phone", null)
                }
            }
            "setAlarm" -> {
                val a = call.arguments as Map<*, *>
                result.success(Assistant.setAlarm(ctx, (a["hour"] as Number).toInt(), (a["minute"] as Number).toInt(), a["label"] as? String ?: ""))
            }
            "setTimer" -> {
                val a = call.arguments as Map<*, *>
                result.success(Assistant.setTimer(ctx, (a["seconds"] as Number).toInt(), a["label"] as? String ?: ""))
            }
            "getHealth" -> result.success(Store.health(ctx).toString())
            "saveHealth" -> { Store.saveHealth(ctx, JSONObject(call.arguments as String)); Health.arm(ctx); result.success(null) }
            "imagesToPdf" -> {
                val a = call.arguments as Map<*, *>
                val pages = (a["pages"] as List<*>).map { it as ByteArray }
                Thread {
                    val out = runCatching { Health.imagesToPdf(ctx, a["name"] as String, pages) }.getOrNull()
                    main.post { result.success(out) }
                }.start()
            }
            "writeReport" -> {
                val a = call.arguments as Map<*, *>
                result.success(Health.writeText(ctx, a["name"] as String, a["text"] as String))
            }
            "shareFile" -> {
                // Only on the user's tap: opens Android's share sheet (WhatsApp, Gmail, Drive …) for the report.
                val a = call.arguments as Map<*, *>
                val f = java.io.File(a["path"] as String)
                val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.files", f)
                val send = Intent(Intent.ACTION_SEND).setType(a["mime"] as String).putExtra(Intent.EXTRA_STREAM, uri)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                startActivity(Intent.createChooser(send, "Share report").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                result.success(null)
            }
            "saveFileAs" -> {
                val a = call.arguments as Map<*, *>
                val f = java.io.File(a["path"] as String)
                pendingSave?.first?.success("cancelled")
                pendingSave = result to f.absolutePath
                @Suppress("DEPRECATION")
                startActivityForResult(
                    Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(a["mime"] as String).putExtra(Intent.EXTRA_TITLE, f.name),
                    REQ_SAVE_FILE,
                )
            }
            "pinWidget" -> result.success(runCatching { DayMateWidget.requestPin(ctx) }.getOrDefault(false))
            "widgetCount" -> result.success(DayMateWidget.count(ctx))
            "takeLaunchAction" -> { result.success(launchAction); launchAction = null }
            "saveSettings" -> { Store.saveSettings(ctx, JSONObject(call.arguments as String)); result.success(null) }
            "getHistory" -> result.success(Store.history(ctx).toString())
            "markHistorySeen" -> { Store.markHistorySeen(ctx); result.success(null) }
            "clearHistory" -> { Store.clearHistory(ctx); result.success(null) }
            "getSounds" -> {
                val out = JSONObject()
                out.put("app", SoundHelper.bundled())
                out.put("alarm", SoundHelper.system(ctx, "alarm"))
                out.put("ringtone", SoundHelper.system(ctx, "ringtone"))
                out.put("notification", SoundHelper.system(ctx, "notification"))
                result.success(out.toString())
            }
            "previewSound" -> result.success(SoundHelper.preview(ctx, call.arguments as String))
            "stopPreview" -> { SoundHelper.stopPreview(); result.success(null) }
            "pickAudioFile" -> {
                pendingPick?.success(null)
                pendingPick = result
                val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "audio/*"
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                }
                @Suppress("DEPRECATION")
                startActivityForResult(i, REQ_PICK_AUDIO)
            }
            "testAlarm" -> { TestAlarm.schedule(ctx, (call.arguments as? Number)?.toInt() ?: 5); result.success(null) }
            "permissions" -> result.success(permissionStatus().toString())
            "requestPermission" -> requestPermission(call.arguments as String, result)
            "deviceInfo" -> result.success(JSONObject().put("manufacturer", Build.MANUFACTURER).put("sdk", Build.VERSION.SDK_INT).toString())
            else -> result.notImplemented()
        }
    }

    // ---------------- permissions ----------------

    private fun permissionStatus(): JSONObject {
        val nm = getSystemService(NotificationManager::class.java)
        val am = getSystemService(AlarmManager::class.java)
        val pm = getSystemService(PowerManager::class.java)
        return JSONObject().apply {
            put("notifications", nm.areNotificationsEnabled())
            put("fullScreen", if (Build.VERSION.SDK_INT >= 34) nm.canUseFullScreenIntent() else true)
            put("exactAlarm", if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) am.canScheduleExactAlarms() else true)
            put("battery", pm.isIgnoringBatteryOptimizations(packageName))
            put("dnd", nm.isNotificationPolicyAccessGranted)
            put("overlay", Settings.canDrawOverlays(this@MainActivity))
        }
    }

    private fun requestPermission(name: String, result: MethodChannel.Result) {
        val pkg = Uri.parse("package:$packageName")
        fun open(i: Intent) {
            runCatching { startActivity(i) }.onFailure {
                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg))
            }
            result.success(null)
        }
        when (name) {
            "notifications" -> {
                if (Build.VERSION.SDK_INT >= 33 &&
                    checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
                    shouldAskNotificationsInline()
                ) {
                    pendingNotifPermission = result
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIF)
                } else {
                    open(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
                }
            }
            "fullScreen" -> if (Build.VERSION.SDK_INT >= 34) open(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, pkg)) else result.success(null)
            "exactAlarm" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) open(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, pkg)) else result.success(null)
            "battery" -> {
                @Suppress("BatteryLife")
                open(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, pkg))
            }
            "dnd" -> open(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
            "overlay" -> open(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, pkg))
            "appSettings" -> open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg))
            else -> result.success(null)
        }
    }

    private var askedNotificationsOnce = false
    private fun shouldAskNotificationsInline(): Boolean {
        // The system dialog can be shown until the user denies twice; after that open settings instead.
        if (!askedNotificationsOnce) { askedNotificationsOnce = true; return true }
        return shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_NOTIF) { pendingNotifPermission?.success(null); pendingNotifPermission = null }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_SAVE_FILE) {
            val (res, path) = pendingSave ?: return
            pendingSave = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) { res.success("cancelled"); return }
            val ok = runCatching { contentResolver.openOutputStream(uri, "wt")!!.use { out -> java.io.File(path).inputStream().use { it.copyTo(out) } } }.isSuccess
            res.success(if (ok) "saved" else "failed")
            return
        }
        if (requestCode == REQ_SPEECH) {
            val res = pendingSpeech ?: return
            pendingSpeech = null
            val text = data?.getStringArrayListExtra(android.speech.RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
            res.success(if (resultCode == RESULT_OK) text else null)
            return
        }
        if (requestCode == REQ_BACKUP || requestCode == REQ_RESTORE) {
            val res = pendingBackup ?: return
            pendingBackup = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) { res.success("cancelled"); return }
            val outcome = runCatching {
                if (requestCode == REQ_BACKUP) {
                    contentResolver.openOutputStream(uri, "wt")!!.use { it.write(Store.exportJson(this).toByteArray()) }
                    "saved"
                } else {
                    val text = contentResolver.openInputStream(uri)!!.use { it.readBytes().toString(Charsets.UTF_8) }
                    if (Store.importJson(this, text)) {
                        // Re-arm every alarm from the restored data, without ringing old ones.
                        Scheduler.resync(this, ringMissed = false)
                        "restored"
                    } else "invalid"
                }
            }.getOrElse { "failed" }
            res.success(outcome)
            return
        }
        if (requestCode != REQ_PICK_AUDIO) return
        val res = pendingPick ?: return
        pendingPick = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) { res.success(null); return }
        runCatching { contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION) }
        var name = "Custom sound"
        runCatching {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) name = c.getString(0).substringBeforeLast('.')
            }
        }
        res.success(JSONObject().put("uri", uri.toString()).put("title", name).put("group", "file").toString())
    }
}
