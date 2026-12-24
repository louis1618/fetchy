package com.luverse.fetchy

import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.view.textclassifier.TextClassifier
import java.net.URI

/** A media link copied in another app. Each copy is offered once, and nothing but a supported link leaves here. */
internal class CopiedLink(private val context: Context) {
    private val seen = context.getSharedPreferences("copied-link", Context.MODE_PRIVATE)

    fun take(): String? {
        val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val about = clipboard.primaryClipDescription ?: return null
        // Everything that can be ruled out without reading is, because Android tells people about each read.
        if (!about.hasMimeType("text/*") || about.extras?.getBoolean("android.content.extra.IS_SENSITIVE") == true) return null
        val copiedAt = if (Build.VERSION.SDK_INT >= 26) about.timestamp else 0L
        if (copiedAt != 0L && copiedAt == seen.getLong("at", 0L)) return null
        if (Build.VERSION.SDK_INT >= 31 && about.classificationStatus == ClipDescription.CLASSIFICATION_COMPLETE &&
            about.getConfidenceScore(TextClassifier.TYPE_URL) <= 0f) return null
        val text = clipboard.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString()
        seen.edit().putLong("at", copiedAt).apply()
        val link = copiedMediaLink(text.orEmpty()) ?: return null
        if (link == seen.getString("link", null)) return null
        done(link)
        return link
    }

    /** A link that was already checked, by any way in, is not offered again. */
    fun done(link: String) = seen.edit().putString("link", link).apply()
}

internal fun copiedMediaLink(text: String): String? {
    val link = Regex("https?://[^\\s<>]+").find(text.take(4000))?.value ?: return null
    return link.takeIf { runCatching { mediaPlatform(URI(it)) != "Web page" }.getOrDefault(false) }
}
