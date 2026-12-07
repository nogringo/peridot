package io.github.nogringo.peridot

import android.app.Activity
import android.app.KeyguardManager
import android.hardware.biometrics.BiometricManager.Authenticators
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Asks the user of [activity] to prove who they are, for Dart. */
class DeviceAuth(private val activity: Activity) {
    private var channel: MethodChannel? = null
    private var pending: MethodChannel.Result? = null
    private var cancellation: CancellationSignal? = null

    fun listen(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "peridot/auth").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "confirm") {
                    confirm(call.arguments as String, result)
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    /** Another activity may listen next. */
    fun stop() {
        channel?.setMethodCallHandler(null)
        channel = null
        cancellation?.cancel()
        answer(REFUSED)
    }

    private fun confirm(title: String, result: MethodChannel.Result) {
        if (pending != null) return result.success(REFUSED)
        val keyguard = activity.getSystemService(KeyguardManager::class.java)
        if (!keyguard.isDeviceSecure) return result.success("notSetUp")

        pending = result
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) return showPrompt(title)
        // Before Android 11, a BiometricPrompt cannot always fall back to the PIN.
        @Suppress("DEPRECATION")
        activity.startActivityForResult(
            keyguard.createConfirmDeviceCredentialIntent(title, null),
            REQUEST_CODE,
        )
    }

    @RequiresApi(Build.VERSION_CODES.R)
    private fun showPrompt(title: String) {
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) =
                answer(CONFIRMED)

            override fun onAuthenticationError(code: Int, message: CharSequence) = answer(REFUSED)
        }
        BiometricPrompt.Builder(activity)
            .setTitle(title)
            .setAllowedAuthenticators(
                Authenticators.BIOMETRIC_STRONG or Authenticators.DEVICE_CREDENTIAL,
            )
            .build()
            .authenticate(
                CancellationSignal().also { cancellation = it },
                activity.mainExecutor,
                callback,
            )
    }

    /** Whether the result is the one of [confirm]. */
    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST_CODE) return false
        answer(if (resultCode == Activity.RESULT_OK) CONFIRMED else REFUSED)
        return true
    }

    private fun answer(result: String) {
        pending?.success(result)
        pending = null
        cancellation = null
    }

    private companion object {
        const val CONFIRMED = "confirmed"
        const val REFUSED = "refused"
        const val REQUEST_CODE = 0xA07
    }
}
