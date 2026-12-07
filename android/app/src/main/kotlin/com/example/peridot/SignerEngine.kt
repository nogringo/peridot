package io.github.nogringo.peridot

import android.content.Context
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * The only Flutter engine of the process, for the activities, [Nip55Provider]
 * and [RelayService]: two would each have their own rules and quotas.
 *
 * Call it on the main thread.
 */
object SignerEngine {
    private const val TAG = "SignerEngine"

    private var engine: FlutterEngine? = null
    private lateinit var channel: MethodChannel

    /** What waits for Dart to listen, null once it does. */
    private var waiting: MutableList<() -> Unit>? = mutableListOf()

    fun get(context: Context): FlutterEngine =
        engine ?: create(context.applicationContext).also { engine = it }

    private fun create(context: Context): FlutterEngine {
        val created = FlutterEngine(context)
        channel = MethodChannel(created.dartExecutor.binaryMessenger, "peridot/nip55")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "ready" -> {
                    val sends = waiting.orEmpty()
                    waiting = null
                    result.success(null)
                    sends.forEach { it() }
                }
                "app" -> result.success(describeApp(context, call.arguments as String))
                "signerApps" -> result.success(
                    otherSignerApps(context).mapNotNull { describeApp(context, it) },
                )
                "copySecret" -> {
                    copySecret(context, call.arguments as String)
                    result.success(null)
                }
                "runInBackground" -> {
                    RelayService.setNeeded(context, call.arguments as Boolean)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        created.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        return created
    }

    /** Calls [method] in Dart, in order. [onAnswer] gets null when it failed. */
    fun send(
        context: Context,
        method: String,
        arguments: Map<String, String?>? = null,
        onAnswer: (Map<*, *>?) -> Unit = {},
    ) {
        get(context)
        val send = {
            channel.invokeMethod(method, arguments, object : MethodChannel.Result {
                override fun success(result: Any?) = onAnswer(result as? Map<*, *>)

                override fun error(code: String, message: String?, details: Any?) {
                    Log.w(TAG, "$method: $message")
                    onAnswer(null)
                }

                override fun notImplemented() = onAnswer(null)
            })
        }
        waiting?.add(send) ?: send()
    }
}
