package com.luverse.fetchy

import org.json.JSONArray
import org.json.JSONObject
import java.net.URI
import java.net.URLDecoder

internal fun JSONArray?.objects(): List<JSONObject> = if (this == null) emptyList() else (0 until length()).mapNotNull(::optJSONObject)

/** The second public X lookup answers in its own shape. This rewrites it into the one [Engine.parseXMedia] reads. */
internal fun vxTweet(root: JSONObject): JSONObject {
    fun media(post: JSONObject) = JSONObject().put("all", JSONArray(post.optJSONArray("media_extended").objects().map { item ->
        val size = item.optJSONObject("size")
        JSONObject().put("id", item.optString("id_str")).put("url", item.optString("url"))
            .put("type", if (item.optString("type") == "image") "photo" else item.optString("type"))
            .put("thumbnail_url", item.optString("thumbnail_url")).put("duration", item.optDouble("duration_millis", 0.0) / 1000)
            .put("width", size?.optInt("width") ?: 0).put("height", size?.optInt("height") ?: 0)
    }))
    val id = root.optString("tweetID")
    require(id.isNotEmpty()) { "X metadata is unavailable" }
    val tweet = JSONObject().put("id", id).put("text", root.optString("text")).put("created_timestamp", root.optLong("date_epoch")).put("media", media(root))
    root.optJSONObject("qrt")?.let { tweet.put("quote", JSONObject().put("media", media(it))) }
    return JSONObject().put("code", 200).put("tweet", tweet)
}

/** What a post shows: its own photos and videos, or those of the post it quotes when it has none. */
internal fun xPostMedia(tweet: JSONObject): List<JSONObject> =
    tweet.optJSONObject("media")?.optJSONArray("all").objects().ifEmpty {
        tweet.optJSONObject("quote")?.optJSONObject("media")?.optJSONArray("all").objects()
    }

/** Instagram shares a highlight as /s/ followed by "highlight:<number>" in Base64. */
internal fun sharedHighlight(path: String): String? {
    val code = Regex("^/s/([A-Za-z0-9_-]{16,64})=*/?$").matchEntire(path)?.groupValues?.get(1) ?: return null
    val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    var bits = 0; var held = 0
    val text = StringBuilder()
    for (char in code) {
        bits = (bits shl 6) or alphabet.indexOf(char); held += 6
        if (held >= 8) { held -= 8; text.append(((bits shr held) and 255).toChar()) }
        bits = bits and ((1 shl held) - 1)
    }
    return Regex("highlight:(\\d+)").matchEntire(text)?.groupValues?.get(1)
}

internal class StoryItem(val id: String, val video: Boolean, val url: String, val width: Int, val height: Int,
    val thumbnail: String, val duration: Double, val takenAt: Double)

/** Reads story items from Instagram's answer to the signed-in account. */
internal fun storyItems(items: List<JSONObject>): List<StoryItem> = items.mapNotNull { item ->
    val id = item.optString("pk").ifBlank { item.optString("id") }.substringBefore('_')
    val photo = item.optJSONObject("image_versions2")?.optJSONArray("candidates").objects().maxWithOrNull(
        compareBy<JSONObject> { !Regex("(?:^|_)c\\d").containsMatchIn(transform(it.optString("url"))) }.thenBy { it.optLong("width") * it.optLong("height") })
    val video = item.optJSONArray("video_versions").objects().maxByOrNull { it.optLong("width") * it.optLong("height") }
    // A still of a video is never offered as if it were a photo.
    val source = when (item.optInt("media_type")) { 1 -> photo; 2 -> video; else -> null } ?: return@mapNotNull null
    if (id.isEmpty() || source.optString("url").isEmpty()) return@mapNotNull null
    StoryItem(id, source === video, source.optString("url"), source.optInt("width"), source.optInt("height"),
        photo?.optString("url").orEmpty(), item.optDouble("video_duration", 0.0), item.optDouble("taken_at", Double.NaN))
}

private fun transform(url: String) = runCatching {
    URI(url).rawQuery.orEmpty().split('&').firstOrNull { it.startsWith("stp=") }?.substringAfter('=')?.let { URLDecoder.decode(it, "UTF-8") }
}.getOrNull().orEmpty()
