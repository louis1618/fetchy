package com.luverse.fetchy

import org.json.JSONObject
import java.util.UUID

/** Turns an error into text that is safe to export: no links, IDs, titles, cookies or file paths. */
internal fun sanitizedFailure(error: Throwable): String =
    generateSequence(error) { it.cause?.takeIf { next -> next !== it } }.take(4)
        .joinToString(" < ") { "${it.javaClass.simpleName}: ${sanitizedText(it.message.orEmpty())}" }.take(600)

internal fun sanitizedText(raw: String): String {
    var text = raw.lineSequence().map { it.trim() }.filter { it.isNotEmpty() }.toList()
        // A Python traceback only matters for its final line.
        .let { lines -> lines.filter { it.startsWith("ERROR:") }.ifEmpty { lines } }.takeLast(2).joinToString(" ")
    fun strip(pattern: String, value: String) { text = Regex(pattern, RegexOption.IGNORE_CASE).replace(text, value) }
    strip("\\b(?:cookie|set-cookie|authorization|proxy-authorization)\\b\\s*[:=].*", "[header]")
    strip("[a-z][a-z0-9+.-]*://[^\\s\"'<>]+", "[url]")
    // Apostrophes inside words are not quotes. A missing module name is the one quoted value worth keeping.
    strip("(?<!module named )(?<!\\w)[\"'“‘][^\"'”’]*[\"'”’](?!\\w)", "[text]")
    strip("(?<![\\w.])/(?:[^\\s/:]+/)+[^\\s:,;]*", "[path]")
    strip("[\\w.+-]+@[\\w-]+(?:\\.[\\w-]+)+", "[email]")
    // yt-dlp writes "[Extractor] post-id: reason".
    strip("(\\[[\\w:+.-]+\\])\\s+[^\\s:]+:", "$1 [id]:")
    strip("\\b[\\w.-]+=[^\\s;,&]+", "[value]")
    strip("[a-z0-9_%+/=-]{24,}|\\b\\d{8,}\\b", "[token]")
    return text.replace(Regex("\\s+"), " ").trim().take(300)
}

/** Recent failures from every stage, including link checks that never become a download job. */
internal class FailureLog(private val store: Store) {
    fun record(stage: String, platform: String, error: Throwable, elapsedMs: Long = -1) {
        val kind = FailureKind.from(error)
        if (kind == FailureKind.CANCELED) return
        // Recording must never replace the original failure.
        runCatching {
            store.put("failureLog", JSONObject().put("id", UUID.randomUUID().toString()).put("at", System.currentTimeMillis())
                .put("stage", stage).put("platform", platform).put("code", kind.code).put("detail", sanitizedFailure(error)).put("elapsedMs", elapsedMs))
            store.list("failureLog").sortedByDescending { it.optLong("at") }.drop(LIMIT).forEach { store.delete("failureLog", it.getString("id")) }
        }
    }
    fun recent(): List<JSONObject> = store.list("failureLog").sortedBy { it.optLong("at") }.takeLast(LIMIT).map { it.apply { remove("id") } }
    companion object {
        private const val LIMIT = 40
        fun platform(url: String): String = runCatching { mediaPlatform(java.net.URI(canonicalMediaUrl(url.trim()))) }.getOrDefault("unknown")
    }
}
