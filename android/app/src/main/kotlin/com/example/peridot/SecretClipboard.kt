package io.github.nogringo.peridot

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle

// ClipDescription.EXTRA_IS_SENSITIVE, which needs API 33.
private const val EXTRA_IS_SENSITIVE = "android.content.extra.IS_SENSITIVE"

fun copySecret(context: Context, secret: String) {
    val clip = ClipData.newPlainText("", secret)
    clip.description.extras = PersistableBundle().apply { putBoolean(EXTRA_IS_SENSITIVE, true) }
    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
}
