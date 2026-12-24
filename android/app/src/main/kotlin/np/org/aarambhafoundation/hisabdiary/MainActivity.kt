package np.org.aarambhafoundation.hisabdiary

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hisabdiary/widgets").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        HisabWidget.save(context, call.arguments as String)
                        result.success(null)
                    }
                    "takeLink" -> result.success(takeLink(intent))
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        takeLink(intent)?.let { channel?.invokeMethod("open", it) }
    }

    /** The widget tap carried by [intent], handed over only once. */
    private fun takeLink(intent: Intent?): String? {
        // Reopening from the recent apps list replays the old tap.
        if (intent == null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        val link = intent.getStringExtra(HisabWidget.LINK)
        intent.removeExtra(HisabWidget.LINK)
        return link
    }
}
