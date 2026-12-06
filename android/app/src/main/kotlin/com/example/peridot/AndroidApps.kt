package io.github.nogringo.peridot

import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import java.io.ByteArrayOutputStream
import java.security.MessageDigest

private const val ICON_SIZE = 128

/**
 * Tells the app of [packageName] from another one that takes its name once it
 * is uninstalled. Stays the same when the app rotates its key.
 */
fun certificateOf(context: Context, packageName: String): String? {
    val signatures = try {
        signaturesOf(context.packageManager, packageName)
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }
    if (signatures.isNullOrEmpty()) return null
    val hashes = signatures.map { sha256(it.toByteArray()) }.sorted()
    return hashes.singleOrNull() ?: sha256(hashes.joinToString("").toByteArray())
}

private fun signaturesOf(packages: PackageManager, packageName: String): List<Signature>? {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return oldSignaturesOf(packages, packageName)
    val signing = packages
        .getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
        .signingInfo ?: return null
    return if (signing.hasMultipleSigners()) {
        signing.apkContentsSigners?.toList()
    } else {
        signing.signingCertificateHistory?.take(1)
    }
}

@Suppress("DEPRECATION", "PackageManagerGetSignatures")
private fun oldSignaturesOf(packages: PackageManager, packageName: String): List<Signature>? {
    val info: PackageInfo = packages.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
    return info.signatures?.toList()
}

private fun sha256(bytes: ByteArray): String =
    MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

/** The packages of the NIP-55 signers, without Peridot. */
fun otherSignerApps(context: Context): List<String> =
    context.packageManager
        .queryIntentActivities(Intent(Intent.ACTION_VIEW, Uri.parse("nostrsigner:")), 0)
        .map { it.activityInfo.packageName }
        .distinct()
        .minus(context.packageName)

fun describeApp(context: Context, packageName: String): Map<String, Any>? {
    val packages = context.packageManager
    val app = try {
        packages.getApplicationInfo(packageName, 0)
    } catch (_: PackageManager.NameNotFoundException) {
        return null
    }
    return mapOf(
        "package" to packageName,
        "name" to app.loadLabel(packages).toString(),
        "icon" to png(app.loadIcon(packages)),
    )
}

private fun png(icon: Drawable): ByteArray {
    val bitmap = Bitmap.createBitmap(ICON_SIZE, ICON_SIZE, Bitmap.Config.ARGB_8888)
    icon.setBounds(0, 0, ICON_SIZE, ICON_SIZE)
    icon.draw(Canvas(bitmap))
    return ByteArrayOutputStream()
        .also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        .toByteArray()
}
