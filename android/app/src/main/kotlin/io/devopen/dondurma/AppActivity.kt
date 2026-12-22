package io.devopen.dondurma

import android.app.Activity
import android.app.ActivityManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import java.io.FileNotFoundException
import java.lang.ref.WeakReference
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The Flutter activity. It has no launcher entry of its own: the launcher
 * opens it through the `.MainActivity` alias (the default icon, the name the
 * app's launcher entry has always had, so pinned icons survive updates) or a
 * `.LauncherIcon_<id>` alias (Settings > App icon).
 */
class AppActivity : FlutterActivity() {
    companion object {
        // Text handed over by ShareActivity, read once (#67). It lives in
        // memory only, so an activity recreated after process death or from
        // Recents never sees an old share again.
        @Volatile
        var pendingShare: String? = null

        // Distinct from the plugins' request codes (file_selector,
        // share_plus); their results still go through super.
        private const val SAVE_FILE_REQUEST = 7301
        private const val OPEN_FILE_REQUEST = 7302

        // The launcher icon picked in Settings, applied once the app leaves
        // the screen: disabling the alias that started the task ends the
        // task. Process-wide, so a recreated activity still applies it.
        @Volatile
        private var pendingIcon: Pair<String, List<String>>? = null

        // The activity that runs the app. The launcher, a widget and a
        // notification start tasks Android keeps apart in Recents; opening an
        // old card would run a second engine on the same files (#79).
        private var running: WeakReference<AppActivity>? = null
    }

    // Closing at once in favor of the running activity.
    private var duplicate = false

    override fun onCreate(savedInstanceState: Bundle?) {
        val other = running?.get()?.takeIf {
            it.taskId != taskId && !it.isFinishing && !it.isDestroyed
        }
        duplicate = other != null
        super.onCreate(savedInstanceState)
        if (other == null) {
            running = WeakReference(this)
            return
        }
        // Finished before onStart, which would start Dart on the idle engine.
        finishAndRemoveTask()
        // A widget row or a notification still opens its article; a card
        // reopened from Recents only repeats the intent it once had.
        val fromHistory = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !fromHistory) other.onNewIntent(intent)
        getSystemService(ActivityManager::class.java).appTasks
            .firstOrNull { taskIdOf(it) == other.taskId }
            ?.moveToFront()
    }

    @Suppress("DEPRECATION") // taskId exists from API 29 on.
    private fun taskIdOf(task: ActivityManager.AppTask): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) task.taskInfo.taskId else task.taskInfo.id

    // By default Flutter runs Dart, and so opens the app's files, as soon as
    // it creates the engine. A duplicate gets one that runs nothing.
    override fun provideFlutterEngine(context: Context): FlutterEngine? =
        if (duplicate) FlutterEngine(context, null, false) else super.provideFlutterEngine(context)

    override fun shouldDestroyEngineWithHost(): Boolean =
        duplicate || super.shouldDestroyEngineWithHost()

    override fun onDestroy() {
        if (running?.get() === this) running = null
        super.onDestroy()
    }

    // Set while an activity started from here (save dialog, share sheet,
    // browser, picker) covers the app: its onStop is not the user leaving.
    private var childActivityOpen = false

    private var shareChannel: MethodChannel? = null

    // The bytes of an export waiting for the user to pick where it goes.
    private var pendingSave: Pair<ByteArray, MethodChannel.Result>? = null

    // The byte limit and result of an import waiting for the user to pick
    // a file.
    private var pendingOpen: Pair<Long, MethodChannel.Result>? = null

    // Dart opens widget links itself. The manifest switch for this sits on
    // this activity, but Flutter reads the entry the app was started by: a
    // launcher alias has none, so Flutter routed the link too, to the home
    // screen, over the article just opened.
    override fun shouldHandleDeeplinking(): Boolean = false

    // home_widget drops a tap that comes before Dart listens. Kept as the
    // activity's intent, it is what Dart then asks for as the launch link.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION) setIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        if (duplicate) return
        super.configureFlutterEngine(flutterEngine)
        shareChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "io.devopen.dondurma/share",
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method == "initialText") {
                    result.success(pendingShare)
                    pendingShare = null
                } else {
                    result.notImplemented()
                }
            }
        }
        // Launcher icon (Settings > App icon): one activity-alias per icon in
        // the manifest, exactly one enabled.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "io.devopen.dondurma/app_icon",
        ).setMethodCallHandler { call, result ->
            val ids = call.argument<List<String>>("ids")
            if (ids.isNullOrEmpty()) {
                result.error("args", "ids is required", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "currentIcon" -> result.success(currentIcon(ids))
                "setIcon" -> {
                    val id = call.argument<String>("id")
                    if (id == null || id !in ids) {
                        result.error("args", "unknown icon $id", null)
                        return@setMethodCallHandler
                    }
                    pendingIcon = id to ids
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Exports saved through the system "save as" dialog (Storage
        // Access Framework): no storage permission, any provider.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "io.devopen.dondurma/files",
        ).setMethodCallHandler { call, result ->
            if (call.method == "openFile") {
                openFile(call.argument<List<String>>("mimeTypes"), call.argument<Number>("maxBytes"), result)
                return@setMethodCallHandler
            }
            if (call.method != "saveFile") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (pendingSave != null) {
                result.error("busy", "A save dialog is already open", null)
                return@setMethodCallHandler
            }
            val name = call.argument<String>("name")
            val mimeType = call.argument<String>("mimeType")
            val bytes = call.argument<ByteArray>("bytes")
            if (name == null || mimeType == null || bytes == null) {
                result.error("args", "name, mimeType and bytes are required", null)
                return@setMethodCallHandler
            }
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = mimeType
                putExtra(Intent.EXTRA_TITLE, name)
            }
            pendingSave = bytes to result
            try {
                startActivityForResult(intent, SAVE_FILE_REQUEST)
            } catch (e: ActivityNotFoundException) {
                pendingSave = null
                result.error("unavailable", e.message, null)
            }
        }
    }

    // The default icon keeps the launcher entry's old name.
    private fun iconAlias(id: String): ComponentName {
        val pkg = AppActivity::class.java.`package`!!.name
        val name = if (id == "default") "MainActivity" else "LauncherIcon_$id"
        return ComponentName(this, "$pkg.$name")
    }

    override fun startActivityForResult(intent: Intent, requestCode: Int, options: Bundle?) {
        childActivityOpen = true
        try {
            super.startActivityForResult(intent, requestCode, options)
        } catch (e: RuntimeException) {
            childActivityOpen = false
            throw e
        }
    }

    override fun onStop() {
        super.onStop()
        if (isChangingConfigurations || childActivityOpen) return
        val (id, ids) = pendingIcon ?: return
        try {
            setIcon(id, ids)
            pendingIcon = null
        } catch (e: Exception) {
            // Kept pending; the saved choice is handed over again at launch.
        }
    }

    // The new entry is enabled before the others go, so the app always has
    // a launcher entry (ShareActivity and notifications resolve it).
    // DONT_KILL_APP keeps the process alive; the launcher catches up on its
    // own time. Setting a state a component already has is a no-op.
    private fun setIcon(id: String, ids: List<String>) {
        val pm = packageManager
        pm.setComponentEnabledSetting(
            iconAlias(id),
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )
        for (other in ids) {
            if (other == id) continue
            pm.setComponentEnabledSetting(
                iconAlias(other),
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
    }

    // A theme alias is off unless enabled at runtime; the default one is on
    // unless disabled. A themed entry wins if a switch was cut short.
    private fun currentIcon(ids: List<String>): String {
        val pm = packageManager
        return ids.firstOrNull { id ->
            id != "default" &&
                pm.getComponentEnabledSetting(iconAlias(id)) ==
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        } ?: "default"
    }

    // Imports read through the system "open" dialog (Storage Access
    // Framework) to the end of the stream, whatever size the provider
    // reports (D-2), and never past maxBytes.
    private fun openFile(mimeTypes: List<String>?, maxBytes: Number?, result: MethodChannel.Result) {
        if (pendingOpen != null) {
            result.error("busy", "A file dialog is already open", null)
            return
        }
        if (maxBytes == null || maxBytes.toLong() <= 0) {
            result.error("args", "maxBytes is required", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            if (!mimeTypes.isNullOrEmpty()) {
                putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
            }
        }
        pendingOpen = maxBytes.toLong() to result
        try {
            startActivityForResult(intent, OPEN_FILE_REQUEST)
        } catch (e: ActivityNotFoundException) {
            pendingOpen = null
            result.error("unavailable", e.message, null)
        }
    }

    private fun finishOpen(resultCode: Int, data: Intent?) {
        val (maxBytes, result) = pendingOpen ?: return
        pendingOpen = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null) // cancelled
            return
        }
        // Off the main thread: a backup can be tens of megabytes.
        Thread {
            val outcome = try {
                val stream = contentResolver.openInputStream(uri)
                    ?: throw FileNotFoundException("no stream")
                Result.success(stream.use { BoundedRead.readAll(it, maxBytes) })
            } catch (e: Exception) {
                Result.failure(e)
            }
            runOnUiThread {
                outcome.fold(
                    { result.success(it) },
                    { e ->
                        val code = when (e) {
                            is BoundedRead.TooLargeException -> "tooLarge"
                            is SecurityException -> "permission"
                            else -> "io"
                        }
                        result.error(code, e.javaClass.simpleName, null)
                    },
                )
            }
        }.start()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == OPEN_FILE_REQUEST) {
            finishOpen(resultCode, data)
            return
        }
        if (requestCode != SAVE_FILE_REQUEST) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val (bytes, result) = pendingSave ?: return
        pendingSave = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null) // cancelled
            return
        }
        try {
            contentResolver.openOutputStream(uri, "w").use { stream ->
                checkNotNull(stream).write(bytes)
            }
            result.success(true)
        } catch (e: Exception) {
            result.success(false)
        }
    }

    // A share while the app runs brings the task to the front.
    override fun onResume() {
        super.onResume()
        childActivityOpen = false
        val text = pendingShare ?: return
        val channel = shareChannel ?: return
        pendingShare = null
        channel.invokeMethod("shared", text)
    }
}
