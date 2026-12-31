package com.yash.xpenc

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

private const val SCREEN_SECURITY_CHANNEL = "xpenc/screen_security"

/**
 * Host activity for the XPENC Flutter app.
 *
 * SMS capture — paused, not deleted
 * ---------------------------------
 * This activity used to expose a `money_manager/sms` MethodChannel that read
 * the SMS inbox (READ_SMS) so bank messages could be parsed into review cards.
 * Google Play Protect blocks direct-download APKs that request SMS permissions
 * — users had to pause Play Protect just to install the app — so the
 * permission and the channel were removed in 1.1.0.
 *
 * The Dart capture pipeline (parser, dedupe, Review Inbox) is untouched and
 * still sits behind the `MessageSource` interface. When capture returns in a
 * Play-compliant form (e.g. a NotificationListenerService source), implement a
 * new source there; the git history of this file has the old channel code.
 *
 * Extends FlutterFragmentActivity (not FlutterActivity) because the passcode
 * lock's biometric unlock (`local_auth`) needs a FragmentActivity to host the
 * system biometric prompt.
 *
 * Screenshot blocking
 * --------------------
 * `xpenc/screen_security` toggles `FLAG_SECURE` on this window — Android's
 * own screenshot/screen-recording block, which also blanks the app's
 * recent-apps thumbnail. No permission needed; it's a window flag, not a
 * capability grant. Dart side: `ScreenSecurity` in
 * `lib/core/security/screen_security.dart`, driven by
 * `Settings.preventScreenshots` (GitHub #15).
 *
 * High refresh rate
 * -----------------
 * Many Android phones hold an app at 60 Hz unless it asks for more, even on
 * a 90/120 Hz panel. [requestHighRefreshRate] picks the display's fastest
 * mode at the current resolution, so scrolling and the Glass theme's motion
 * run at the panel's full rate. The system still overrides it where it
 * should (battery saver, thermal limits), and LTPO panels still idle down
 * when nothing moves — Flutter only draws frames while something changes.
 *
 * Permissions
 * -----------
 * `xpenc/permissions` lives in [PermissionsChannel] — created here as a field
 * because its result launcher must be registered before the activity starts.
 *
 * Connector
 * ---------
 * `xpenc/connector` lives in [ConnectorChannel]: on the device, it reads
 * the friends list the Connector app shares and a backup it pulled from
 * another device, and tells Connector when that backup was taken in.
 *
 * Opened files
 * ------------
 * A shared message or an opened add-on reaches Dart through the
 * `receive_sharing_intent` plugin, which reads this activity's intent during
 * `super.onCreate`. [dropHandledFile] keeps it from getting the same one twice.
 *
 * Share targets
 * -------------
 * `xpenc/share_targets` lives in [ShareTargetsChannel]: Share → WhatsApp /
 * Messages hands the statement file straight to that app.
 */
class MainActivity : FlutterFragmentActivity() {
    private val permissions = PermissionsChannel(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        dropHandledFile(savedInstanceState)
        super.onCreate(savedInstanceState)
        requestHighRefreshRate()
        // Not when Android recreates the activity: that intent was handled.
        if (savedInstanceState == null) ConnectorChannel.takeAiLaunch(intent)
    }

    /**
     * Android starts the activity with its old intent again when it brings
     * XPENC back: from Recents, or after closing it for memory. A file or
     * message in it was handled the first time, and XPENC may not be allowed
     * to read the file any more, which would crash the plugin. So this start
     * becomes a plain one.
     */
    private fun dropHandledFile(savedInstanceState: Bundle?) {
        val again = savedInstanceState != null ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!again) return
        when (intent.action) {
            Intent.ACTION_VIEW, Intent.ACTION_SEND ->
                intent = Intent(this, MainActivity::class.java)
                    .setAction(Intent.ACTION_MAIN)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        ConnectorChannel.takeAiLaunch(intent)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        // A display mode can change while away (resolution switch, external
        // display); re-pick on return.
        if (hasFocus) requestHighRefreshRate()
    }

    private fun requestHighRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        @Suppress("DEPRECATION")
        val display = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display
        } else {
            windowManager.defaultDisplay
        }) ?: return
        val current = display.mode
        val best = display.supportedModes
            .filter {
                it.physicalWidth == current.physicalWidth &&
                    it.physicalHeight == current.physicalHeight
            }
            .maxByOrNull { it.refreshRate } ?: return
        val attrs = window.attributes
        if (attrs.preferredDisplayModeId == best.modeId) return
        attrs.preferredDisplayModeId = best.modeId
        window.attributes = attrs
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        permissions.attach(flutterEngine.dartExecutor.binaryMessenger)
        ConnectorChannel(applicationContext)
            .attach(flutterEngine.dartExecutor.binaryMessenger)
        ShareTargetsChannel(this)
            .attach(flutterEngine.dartExecutor.binaryMessenger)
        SpeechChannel(applicationContext)
            .attach(flutterEngine.dartExecutor.binaryMessenger)
        SmsChannel(applicationContext)
            .attach(flutterEngine.dartExecutor.binaryMessenger)
        BackupFilesChannel(applicationContext)
            .attach(flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SCREEN_SECURITY_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecure" -> {
                    val secure = call.arguments as? Boolean ?: false
                    if (secure) {
                        window.setFlags(
                            WindowManager.LayoutParams.FLAG_SECURE,
                            WindowManager.LayoutParams.FLAG_SECURE,
                        )
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
