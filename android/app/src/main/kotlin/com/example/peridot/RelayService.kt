package io.github.nogringo.peridot

import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat

/**
 * Keeps Peridot running once its activities are closed, for the apps that
 * reach it over relays. Dart says when there are some, see [setNeeded].
 *
 * Call it on the main thread.
 */
class RelayService : Service() {
    private val mainHandler = Handler(Looper.getMainLooper())

    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        // Also called for the network that is there when the service starts.
        override fun onAvailable(network: Network) {
            mainHandler.post { SignerEngine.send(applicationContext, "connect") }
        }
    }

    override fun onCreate() {
        super.onCreate()
        getSystemService(ConnectivityManager::class.java)
            .registerDefaultNetworkCallback(networkCallback)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        isStarting = false
        try {
            startForeground(NOTIFICATION_ID, createNotification())
        } catch (e: IllegalStateException) {
            Log.w(TAG, "Not allowed in the foreground", e)
            stopSelf()
            return START_NOT_STICKY
        }
        isRunning = isNeeded(this)
        if (!isRunning) stopSelf()
        return START_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        getSystemService(ConnectivityManager::class.java)
            .unregisterNetworkCallback(networkCallback)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createNotification(): Notification {
        NotificationManagerCompat.from(this).createNotificationChannel(
            NotificationChannelCompat.Builder(CHANNEL_ID, NotificationManagerCompat.IMPORTANCE_LOW)
                .setName(getString(R.string.background_channel))
                .setShowBadge(false)
                .build(),
        )
        val openPeridot = PendingIntent.getActivity(
            this,
            0,
            packageManager.getLaunchIntentForPackage(packageName),
            PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(getString(R.string.background_notification))
            .setContentIntent(openPeridot)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val TAG = "RelayService"
        private const val CHANNEL_ID = "background"
        private const val NOTIFICATION_ID = 1
        private const val NEEDED = "isNeeded"

        private var isStarting = false
        private var isRunning = false

        private fun preferences(context: Context) =
            context.getSharedPreferences("relay_service", Context.MODE_PRIVATE)

        private fun isNeeded(context: Context) = preferences(context).getBoolean(NEEDED, false)

        /** Starts or stops the service, and remembers it for [startIfNeeded]. */
        fun setNeeded(context: Context, isNeeded: Boolean) {
            preferences(context).edit().putBoolean(NEEDED, isNeeded).apply()
            if (isNeeded) return startIfNeeded(context)
            // Android crashes an app that stops a service before its startForeground:
            // one that is starting stops by itself.
            if (!isRunning) return
            // Not in onDestroy, which comes after a start that follows at once.
            isRunning = false
            context.stopService(Intent(context, RelayService::class.java))
        }

        /** Does nothing when Android refuses, as it does from the background. */
        fun startIfNeeded(context: Context) {
            if (isStarting || isRunning || !isNeeded(context)) return
            try {
                ContextCompat.startForegroundService(
                    context,
                    Intent(context, RelayService::class.java),
                )
                isStarting = true
            } catch (e: IllegalStateException) {
                Log.w(TAG, "Not started", e)
            }
        }
    }
}
