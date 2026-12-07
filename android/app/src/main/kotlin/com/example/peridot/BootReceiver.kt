package io.github.nogringo.peridot

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Starts [RelayService] again after a reboot or an update of Peridot. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = RelayService.startIfNeeded(context)
}
