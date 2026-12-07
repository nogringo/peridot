package io.github.nogringo.peridot

import android.content.Intent
import android.os.Bundle

class MainActivity : SharedEngineActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A recreated activity keeps the intent of a link it already opened.
        if (savedInstanceState == null) openLink(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openLink(intent)
    }

    private fun openLink(intent: Intent) {
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val link = intent.data?.takeIf { it.scheme == "nostrconnect" } ?: return
        SignerEngine.send(this, "link", mapOf("link" to link.toString()))
    }

    // The link is an app to connect, not a page to open.
    override fun shouldHandleDeeplinking() = false
}
