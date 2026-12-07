package io.github.nogringo.peridot

import android.content.Context
import android.content.Intent
import android.view.SurfaceHolder
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.engine.FlutterEngine

/** Shows the engine of [SignerEngine], which leaves the activity that had it. */
abstract class SharedEngineActivity : FlutterActivity(), SurfaceHolder.Callback {
    private var isEvicted = false
    private var isRecreating = false
    private var hasSurface = false
    private var resumesOnSurface = false
    private val deviceAuth = DeviceAuth(this)

    override fun provideFlutterEngine(context: Context): FlutterEngine = SignerEngine.get(context)

    // The app that opens the activity could choose these three with the extras of its intent.
    override fun getCachedEngineId(): String? = null
    override fun getCachedEngineGroupId(): String? = null
    override fun shouldDestroyEngineWithHost() = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        deviceAuth.listen(flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        deviceAuth.stop()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (deviceAuth.onActivityResult(requestCode, resultCode)) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun detachFromFlutterEngine() {
        super.detachFromFlutterEngine()
        isEvicted = true
    }

    override fun onStart() {
        super.onStart()
        takeEngineBack()
    }

    // On a split screen, the evicted activity stays started.
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) takeEngineBack()
    }

    private fun takeEngineBack() {
        if (!isEvicted || isRecreating) return
        isRecreating = true
        recreate()
    }

    // Flutter crashes when a page transition starts without a surface, with Impeller on
    // OpenGL ES: it only hears that the activity is resumed once there is one.
    override fun onResume() {
        resumesOnSurface = !hasSurface
        super.onResume()
        RelayService.startIfNeeded(this)
    }

    override fun onPause() {
        resumesOnSurface = false
        super.onPause()
    }

    override fun shouldDispatchAppLifecycleState() = !resumesOnSurface

    override fun onFlutterSurfaceViewCreated(flutterSurfaceView: FlutterSurfaceView) {
        flutterSurfaceView.holder.addCallback(this)
    }

    override fun surfaceCreated(holder: SurfaceHolder) {
        hasSurface = true
        if (!resumesOnSurface) return
        resumesOnSurface = false
        if (isEvicted) return
        flutterEngine?.lifecycleChannel?.run {
            if (hasWindowFocus()) aWindowIsFocused()
            appIsResumed()
        }
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {}

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        hasSurface = false
    }
}
