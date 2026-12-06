package io.github.nogringo.peridot

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import io.flutter.embedding.engine.FlutterEngine
import org.json.JSONArray
import org.json.JSONObject

/**
 * Shows the user the NIP-55 requests of the app that opened it, in the task of
 * that app, and returns the answers once it has them all.
 */
class Nip55Activity : SharedEngineActivity() {
    private class Call(val intent: Intent, var answer: Map<*, *>? = null)

    private val calls = mutableListOf<Call>()
    private var isOpen = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        isOpen = true

        val retained = lastNonConfigurationInstance as? List<*>
        if (retained == null) {
            calls += Call(intent)
        } else {
            retained.filterIsInstanceTo(calls, Call::class.java)
        }
        calls.filter { it.answer == null }.forEach(::open)
    }

    override fun onRetainNonConfigurationInstance(): Any = calls

    /** Each request of a batch comes as its own intent. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val call = Call(intent)
        calls += call
        if (isOpen) open(call)
    }

    private fun open(call: Call) {
        // Null for a web page, which nothing identifies.
        val app = callingPackage?.takeIf { it != packageName }
        val certificate = app?.let { certificateOf(this, it) }
        if (certificate == null) return finish()

        val arguments = mapOf(
            "package" to app,
            "certificate" to certificate,
            "type" to call.intent.getStringExtra("type"),
            "payload" to payloadOf(call.intent),
            "pubkey" to call.intent.getStringExtra("pubkey"),
            "currentUser" to call.intent.getStringExtra("current_user"),
            "permissions" to call.intent.getStringExtra("permissions"),
        )
        SignerEngine.send(this, "open", arguments) { answer ->
            // Once closed, Dart refuses the calls, which open again if the activity does.
            if (isOpen) {
                call.answer = answer ?: REJECTED
                if (calls.all { it.answer != null }) finish()
            }
        }
    }

    /** Raw in NIP-55, though some apps encode it. */
    private fun payloadOf(intent: Intent): String {
        val raw = intent.dataString.orEmpty().substringAfter(':')
        val isRaw = raw.trimStart().startsWith('{') ||
            intent.getStringExtra("type").orEmpty().endsWith("_encrypt")
        return if (isRaw) raw else Uri.decode(raw)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        super.cleanUpFlutterEngine(flutterEngine)
        isOpen = false
        SignerEngine.send(this, "close")
    }

    /** Going back without an answer refuses the requests. */
    override fun finish() {
        setResult(RESULT_OK, calls.singleOrNull()?.let(::resultOf) ?: resultsOf(calls))
        super.finish()
    }

    private fun resultOf(call: Call) = Intent().apply {
        for ((key, value) in extrasOf(call)) {
            if (key == "rejected") putExtra(key, true) else putExtra(key, value)
        }
    }

    private fun resultsOf(calls: List<Call>): Intent {
        val results = calls.map { call ->
            JSONObject().apply {
                for ((key, value) in extrasOf(call)) put(key, if (key == "rejected") true else value)
            }
        }
        return Intent().putExtra("results", JSONArray(results).toString())
    }

    private fun extrasOf(call: Call): Map<String, String> = buildMap {
        for ((key, value) in call.answer ?: REJECTED) put("$key", "$value")
        call.intent.getStringExtra("id")?.let { put("id", it) }
        put("package", packageName)
    }

    // The data of the intent is the payload, not a page to open.
    override fun shouldHandleDeeplinking() = false

    private companion object {
        val REJECTED = mapOf("rejected" to "true")
    }
}
