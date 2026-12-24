package com.luverse.fetchy

import android.content.Context
import android.webkit.MimeTypeMap
import android.util.Log
import android.os.SystemClock
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.URI
import java.net.URLDecoder
import java.net.URLEncoder
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference

// Morit media.analysis.engines.runtime._analyze_as_playlist: watch/mix URLs are one video.
internal fun analyzeAsPlaylist(uri: URI): Boolean {
    val host = uri.host.orEmpty().lowercase()
    val path = uri.path.orEmpty()
    if (isInstagramStory(uri) && !path.startsWith("/stories/highlights/") && Regex("/\\d+/?$").containsMatchIn(path)) return false
    return !(host == "youtu.be" || host.endsWith(".youtu.be") ||
        ((host == "youtube.com" || host.endsWith(".youtube.com")) &&
            (path.trimEnd('/') == "/watch" || listOf("/shorts/", "/live/", "/embed/", "/v/").any { path.startsWith(it) })))
}

internal fun isLocalAddress(ip: InetAddress): Boolean {
    val b = ip.address
    return ip.isAnyLocalAddress || ip.isLoopbackAddress || ip.isLinkLocalAddress || ip.isSiteLocalAddress || ip.isMulticastAddress ||
        (b.size == 4 && ((b[0].toInt() and 255) == 0 || (b[0].toInt() and 255) >= 224 || ((b[0].toInt() and 255) == 100 && (b[1].toInt() and 255) in 64..127))) ||
        (b.size == 16 && (b[0].toInt() and 254) == 252)
}

/** Blocking API: the runner supplies a worker thread and owns persistent job state. */
class Engine(private val context: Context, private val cookies: CookieVault) {
    internal class Active {
        val canceled = AtomicBoolean(false)
        val started = AtomicBoolean(false)
        @Volatile var connection: HttpURLConnection? = null
        /** Parallel range requests; [connection] tracks only the latest single request. */
        val ranges: MutableSet<HttpURLConnection> = ConcurrentHashMap.newKeySet()
        @Volatile var processId: String? = null
        @Volatile var nativeProcess: Process? = null
    }
    private val active = ConcurrentHashMap<String, Active>()
    private var bundledHash = ""
    private var version = ""
    private var ffmpegVersion = ""
    @Volatile private var initialized = false
    private val store = Store(context)
    private val failures = FailureLog(store)
    private val warm = WarmEngine(context)
    /** Engine checks still running for a link that was already answered from its public embed. */
    private val pending = ConcurrentHashMap<String, Pending>()
    private class Pending(val active: Active, val task: FutureTask<JSONObject>)

    private fun initialize() {
        if (initialized) return
        synchronized(INIT_LOCK) {
            if (initialized) return@synchronized
            YoutubeDL.init(context.applicationContext)
            FFmpeg.init(context.applicationContext)
            require(File(context.applicationInfo.nativeLibraryDir, "libfetchyqjs.so").canExecute()) { "Bundled QuickJS executable is missing" }
            val target = File(context.noBackupFilesDir, "youtubedl-android/yt-dlp/yt-dlp")
            val digest = MessageDigest.getInstance("SHA-256")
            context.assets.open("yt-dlp").use { input ->
                val buffer = ByteArray(65536)
                while (true) { val n = input.read(buffer); if (n < 0) break; digest.update(buffer, 0, n) }
            }
            bundledHash = digest.digest().joinToString("") { "%02x".format(it) }
            BundledPython.install(context, target, bundledHash)
            for ((asset, module) in mapOf("fetchy_instagram_story.py" to "fetchy_story.py", "fetchy_photos.py" to "fetchy_photos.py",
                "fetchy_posts.py" to "fetchy_posts.py")) {
                val extractor = File(context.noBackupFilesDir, "fetchy-extractors/instagram/yt_dlp_plugins/extractor/$module")
                val code = context.assets.open(asset).use { it.readBytes() }
                if (!extractor.isFile || !extractor.readBytes().contentEquals(code)) {
                    check(extractor.parentFile!!.isDirectory || extractor.parentFile!!.mkdirs())
                    val atomic = android.util.AtomicFile(extractor)
                    val stream = atomic.startWrite()
                    try { stream.write(code); atomic.finishWrite(stream) }
                    catch (error: Exception) { atomic.failWrite(stream); throw error }
                }
            }
            initialized = true
        }
    }

    /** Reading versions starts two processes, so do it once per installed bundle instead of beside the first check. */
    private fun versions() = synchronized(INIT_LOCK) {
        if (version.isEmpty()) {
            val saved = context.getSharedPreferences("engine-versions", Context.MODE_PRIVATE)
            val installed = "$bundledHash:${context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime}"
            if (saved.getString("installed", null) == installed) {
                ffmpegVersion = saved.getString("ffmpeg", "").orEmpty()
                version = saved.getString("ytDlp", "").orEmpty()
                if (version.isNotEmpty()) return@synchronized
            }
            val detected = YoutubeDL.execute(YoutubeDLRequest(emptyList<String>()).addOption("--version")).out.trim()
            ffmpegVersion = native("libffmpeg.so", listOf("-version"), Active(), 20000).second.lineSequence().firstOrNull().orEmpty()
            version = detected
            saved.edit().putString("installed", installed).putString("ytDlp", version).putString("ffmpeg", ffmpegVersion).apply()
        }
    }

    /** Start the engine process ahead of a link. Safe to call often. */
    fun warmUp() { if (initialized) warm.prepare() }

    fun info(): JSONObject = try {
        initialize()
        warm.prepare()
        versions()
        JSONObject().put("status", "ready").put("engine", "local").put("ytDlp", version)
            .put("python", "3.12").put("wrapper", "0.18.1").put("bundleSha256", bundledHash).put("ffmpegVersion", ffmpegVersion).put("quickjsVersion", "QuickJS-NG 0.17.0")
            .put("ffmpeg", File(context.applicationInfo.nativeLibraryDir, "libffmpeg.so").canExecute())
            .put("quickjs", File(context.applicationInfo.nativeLibraryDir, "libfetchyqjs.so").canExecute())
            .put("ffprobe", File(context.applicationInfo.nativeLibraryDir, "libffprobe.so").canExecute())
    } catch (e: Exception) { failures.record("engine_start", "", e); JSONObject().put("status", "unavailable").put("error", "Bundled media engine could not initialize") }

    private fun request(url: String?, analysis: Boolean = false, scripts: Boolean = true): YoutubeDLRequest {
        val cache = File(context.noBackupFilesDir, "extractor-cache")
        // The wrapper disables yt-dlp's player/EJS cache unless --cache-dir is explicit.
        // Keep reusable public player processing, without reducing clients or formats.
        synchronized(INFO_LOCK) {
            val files = cache.walkTopDown().filter { it.isFile }.sortedByDescending { it.lastModified() }.toList()
            var kept = 0L
            for (file in files) {
                kept += file.length()
                if (kept > 33554432 || System.currentTimeMillis() - file.lastModified() > 7 * 86400000L) file.delete()
            }
        }
        val source = url?.let(::canonicalMediaUrl)
        val req = (if (source == null) YoutubeDLRequest(emptyList<String>()) else YoutubeDLRequest(source)).addOption("--ignore-config").addOption("--no-update")
            .addOption("--cache-dir", cache.absolutePath)
            .addOption("--plugin-dirs", File(context.noBackupFilesDir, "fetchy-extractors").absolutePath)
            .addOption("--socket-timeout", if (analysis) 8 else 20).addOption("--retries", if (analysis) 1 else 3)
            .addOption("--extractor-retries", if (analysis) 0 else 3)
        // The wrapper appends its own QuickJS and the last value wins; commands follow all options.
        // Without any runtime yt-dlp also skips starting each one just to read its version.
        req.addCommands(if (scripts) listOf("--js-runtimes", "quickjs:${File(context.applicationInfo.nativeLibraryDir, "libfetchyqjs.so").absolutePath}")
            else listOf("--no-js-runtimes"))
        return req
    }

    private fun cookieFile(url: String): File? {
        val id = CookieVault.platformForUrl(url) ?: return null
        return cookies.temporary(id, UUID.randomUUID().toString())
    }

    private fun hash(value: String) = MessageDigest.getInstance("SHA-256").digest(value.toByteArray())
        .joinToString("") { "%02x".format(it) }

    /** Public metadata is independent of Python, format extraction and the download queue. */
    fun preview(rawUrl: String, id: String = "preview-${UUID.randomUUID()}"): JSONObject? {
        val a = active.computeIfAbsent(id) { Active() }
        check(a.started.compareAndSet(false, true)) { "Preview is already running" }
        val start = SystemClock.elapsedRealtime()
        val finished = AtomicBoolean(false)
        val deadline = Thread {
            try { Thread.sleep(8000); if (!finished.get()) cancel(id) } catch (_: InterruptedException) { }
        }.apply { isDaemon = true; start() }
        try {
            checkCanceled(a)
            val canonical = canonicalMediaUrl(rawUrl)
            val key = hash(canonical)
            val cached = store.get("previewCache", key)
            if (cached != null && System.currentTimeMillis() - cached.optLong("createdAt") in 0 until 600000) {
                return cached.getJSONObject("preview").put("sourceUrl", rawUrl.trim())
            }
            val uri = resolveShared(checkedUrl(canonical), a)
            val platform = mediaPlatform(uri)
            // Stories use authenticated extraction. Public post embeds cannot preview them.
            if (isInstagramStory(uri)) return null
            val preview = when {
                extension(uri.path) in MEDIA_EXTENSIONS -> JSONObject().put("title", File(uri.path).name)
                    .put("thumbnail", if (kind(extension(uri.path)) == "image") uri.toString() else "")
                platform == "YouTube" && !analyzeAsPlaylist(uri) -> {
                    val body = textResponse("https://www.youtube.com/oembed?format=json&url=${URLEncoder.encode(canonical, "UTF-8")}", a, 65536)
                    val data = JSONObject(body)
                    JSONObject().put("title", data.optString("title")).put("thumbnail", PreviewMetadata.safeImage(data.optString("thumbnail_url")))
                }
                platform in setOf("TikTok", "Vimeo") -> {
                    val endpoint = if (platform == "TikTok") "https://www.tiktok.com/oembed" else "https://vimeo.com/api/oembed.json"
                    try {
                        val data = JSONObject(textResponse("$endpoint?url=${URLEncoder.encode(canonical, "UTF-8")}", a, 65536))
                        JSONObject().put("title", data.optString("title").ifBlank { data.optString("author_name") })
                            .put("thumbnail", PreviewMetadata.safeImage(data.optString("thumbnail_url")))
                    } catch (_: Exception) {
                        checkCanceled(a)
                        PreviewMetadata.fromHtml(textResponse(canonical, a, 1048576)) ?: return null
                    }
                }
                platform == "Instagram" -> {
                    try {
                        val model = analyzeInstagram(uri, a)
                        JSONObject().put("title", model.optString("title")).put("thumbnail", model.getJSONArray("assets").optJSONObject(0)?.optString("thumbnail"))
                    } catch (_: Exception) {
                        checkCanceled(a)
                        PreviewMetadata.fromHtml(textResponse(canonical, a, 1048576)) ?: return null
                    }
                }
                platform == "X (Twitter)" && Regex("/status(?:es)?/\\d+").containsMatchIn(uri.path) -> {
                    val model = analyzeX(uri, a)
                    JSONObject().put("title", model.optString("title")).put("thumbnail", model.getJSONArray("assets").optJSONObject(0)?.optString("thumbnail"))
                }
                else -> PreviewMetadata.fromHtml(textResponse(canonical, a, 1048576)) ?: return null
            }
            checkCanceled(a)
            val image = preview.optString("thumbnail")
            if (image.isNotBlank()) runCatching { checkedUrl(image) }.onFailure { preview.put("thumbnail", "") }
            preview.put("sourceUrl", rawUrl.trim()).put("platform", platform)
            if (preview.optString("title").isBlank() && preview.optString("thumbnail").isBlank()) return null
            store.put("previewCache", JSONObject().put("id", key).put("createdAt", System.currentTimeMillis()).put("preview", preview))
            store.list("previewCache").sortedByDescending { it.optLong("createdAt") }.drop(32).forEach { store.delete("previewCache", it.getString("id")) }
            Log.i("FetchyPreview", "ready platform=$platform elapsedMs=${SystemClock.elapsedRealtime() - start}")
            return preview
        } catch (_: Exception) { return null }
        finally { finished.set(true); deadline.interrupt(); a.connection?.disconnect(); active.remove(id, a) }
    }

    private fun textResponse(url: String, a: Active, limit: Int): String {
        val conn = connect(url, JSONObject().put("User-Agent", "Mozilla/5.0"), a, 3000)
        try {
            if (conn.responseCode != 200) throw IOException("Public metadata is unavailable")
            require(!URI(conn.url.toString()).path.startsWith("/accounts/login")) { "Login redirect is not a preview" }
            return conn.inputStream.use { input ->
                val out = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(16384)
                while (out.size() < limit) {
                    checkCanceled(a)
                    val n = input.read(buffer, 0, minOf(buffer.size, limit - out.size()))
                    if (n < 0) break
                    out.write(buffer, 0, n)
                    // OG metadata is normally in the head. Avoid downloading the rest of a large page.
                    if (!url.endsWith("/embed/") && out.size() >= 16384 && out.toString("UTF-8").contains("</head>", true)) break
                }
                out.toString("UTF-8")
            }
        } finally { conn.disconnect(); a.connection = null }
    }

    fun analyze(rawUrl: String, id: String = "analysis-${UUID.randomUUID()}", fullFormats: Boolean = false): JSONObject {
        val a = active.computeIfAbsent(id) { Active() }
        check(a.started.compareAndSet(false, true)) { "Analysis is already running" }
        val start = SystemClock.elapsedRealtime()
        try {
            checkCanceled(a)
            val url = rawUrl.trim()
            val revision = cookies.revision()
            val key = hash("10:${canonicalMediaUrl(url)}:$revision:$fullFormats")
            val cached = store.get("analysisCache", key)
            if (cached != null && System.currentTimeMillis() - cached.optLong("createdAt") in 0 until 600000) {
                Log.i("FetchyAnalysis", "cache_hit elapsedMs=${SystemClock.elapsedRealtime() - start}")
                return cached.getJSONObject("analysis").put("sourceUrl", url)
            }
            val result = analyzeInternal(url, a, fullFormats)
            checkCanceled(a)
            // Bound both row count and response size; cached CDN URLs are reanalyzed on expiry.
            if (result.toString().toByteArray().size <= 524288) {
                store.put("analysisCache", JSONObject().put("id", key).put("createdAt", System.currentTimeMillis()).put("analysis", result))
                store.list("analysisCache").sortedByDescending { it.optLong("createdAt") }.drop(8).forEach { store.delete("analysisCache", it.getString("id")) }
            }
            Log.i("FetchyAnalysis", "analyzed platform=${result.optString("platform")} elapsedMs=${SystemClock.elapsedRealtime() - start} assets=${result.getJSONArray("assets").length()}")
            return result
        } finally { a.connection?.disconnect(); active.remove(id, a) }
    }

    fun clearAnalysisCache() {
        for (type in listOf("analysisCache", "previewCache")) store.list(type).forEach { store.delete(type, it.getString("id")) }
        File(context.noBackupFilesDir, "resolved-media").deleteRecursively()
        File(context.noBackupFilesDir, "extractor-cache").deleteRecursively()
        File(context.noBackupFilesDir, "subtitle-sources").deleteRecursively()
    }

    /** Share links hold a token instead of the post address; the site redirects to the real one. */
    private fun resolveShared(uri: URI, a: Active): URI {
        fun shared(link: URI) = link.host in setOf("v.douyin.com", "naver.me") || (mediaPlatform(link) == "Instagram" && link.path.startsWith("/share/"))
        if (!shared(uri)) return uri
        val connection = connect(uri.toString(), JSONObject().put("User-Agent", "Mozilla/5.0"), a, 3000)
        try {
            return checkedUrl(canonicalMediaUrl(connection.url.toString())).also { require(!shared(it)) { "Shared post redirect is unavailable" } }
        } finally { connection.disconnect(); a.connection = null }
    }

    private fun analyzeInternal(rawUrl: String, running: Active?, fullFormats: Boolean = false): JSONObject {
        val uri = resolveShared(checkedUrl(canonicalMediaUrl(rawUrl)), running ?: Active())
        val platform = mediaPlatform(uri)
        if (extension(uri.path) in MEDIA_EXTENSIONS) {
            val a = running ?: Active()
            val conn = connect(uri.toString(), JSONObject(), a)
            try {
                if (conn.responseCode !in 200..299) throw IOException("Media server refused the request")
                val head = conn.inputStream.use { it.readBytesLimited() }
                verify(head, conn.contentType ?: "", kind(extension(uri.path)))
                val ext = extension(uri.path)
                val fmt = format("direct", "Original", ext, kind(ext), 0, conn.contentLengthLong, false)
                    .put("directUrl", uri.toString())
                val formats = JSONArray().put(fmt)
                if (kind(ext) != "image") for (audioExt in listOf("m4a", "mp3", "opus")) {
                    formats.put(format("direct-audio-$audioExt", audioExt.uppercase(), audioExt, "audio", 0, 0, false)
                        .put("directUrl", uri.toString()).put("sourceExt", ext).put("inputKind", kind(ext)).put("extractAudio", true))
                }
                return result(uri.toString(), platform, File(uri.path).name, JSONArray().put(
                    JSONObject().put("id", "direct").put("title", File(uri.path).name).put("kind", kind(ext))
                        .put("thumbnail", if (kind(ext) == "image") uri.toString() else "").put("formats", formats)))
            } finally { conn.disconnect(); a.connection = null }
        }
        // Morit tries FxTwitter first. Only the public post ID goes to these lookups;
        // cookies remain local and every download still uses the original CDN.
        val xPost = platform == "X (Twitter)" && Regex("/status(?:es)?/\\d+").containsMatchIn(uri.path)
        val authenticatedX = xPost && cookies.hasXSession()
        if (xPost) {
            val a = running ?: Active()
            try { return analyzeX(uri, a) }
            catch (e: Exception) { checkCanceled(a); Log.i("FetchyAnalysis", "x_metadata_fallback"); failures.record("x_lookup", platform, e) }
        }
        initialize()
        val quickYouTube = platform == "YouTube" && !analyzeAsPlaylist(uri) && !fullFormats
        fun extract(api: String = "", source: URI = uri, useCookies: Boolean = api != "syndication",
            quick: Boolean = false, owner: Active = running ?: Active()): JSONObject {
            val req = request(source.toString(), analysis = true, scripts = !quick).addOption("--dump-single-json").addOption("--skip-download")
                // We list every format ourselves; the default choice would start FFmpeg to see if it can merge.
                .addOption("-f", "b/bv/ba")
            // The HLS list costs a request and repeats the same qualities without the fast range transfer.
            // YouTube reports its bot and login checks this way; keep that reason instead of "no formats".
            if (!xPost && platform != "YouTube") req.addOption("--ignore-no-formats-error")
            if (quick) req.addOption("--extractor-args", "youtube:player_client=visionos;player_skip=js;skip=hls,dash")
            if (analyzeAsPlaylist(uri)) req.addOption("--yes-playlist").addOption("--playlist-end", 100)
            else req.addOption("--no-playlist")
            if (api.isNotEmpty()) req.addOption("--extractor-args", "twitter:api=$api")
            return JSONObject(execute(req, owner, "analysis-${UUID.randomUUID()}", uri.toString(),
                useCookies = useCookies, timeoutMs = ANALYSIS_LIMIT_MS).out)
        }
        if (xPost && !authenticatedX) {
            try { return parseExtractedMedia(uri, platform, extract("syndication"), "syndication") }
            catch (e: Exception) { running?.let(::checkCanceled); failures.record("x_public", platform, e) }
        }
        if (quickYouTube) {
            // This client lists every quality without solving YouTube's JavaScript, which takes about
            // ten seconds. It has no account support, so private and restricted videos continue below.
            try {
                val root = extract(useCookies = false, quick = true).put("fetchyRanges", true)
                if (!root.optBoolean("is_live")) return parseExtractedMedia(uri, platform, root)
            } catch (e: Exception) { running?.let(::checkCanceled); failures.record("youtube_quick", platform, e) }
        }
        val instagramPost = platform == "Instagram" && !isInstagramStory(uri) && !fullFormats
        var engineCheck: Pending? = null
        if (instagramPost) {
            val a = running ?: Active()
            val started = SystemClock.elapsedRealtime()
            fun startCheck() = Active().let { own ->
                Pending(own, FutureTask { parseExtractedMedia(uri, platform, extract(owner = own)) }).also {
                    Thread(it.task, "fetchy-instagram").apply { isDaemon = true; start() }
                }
            }
            // A reel is always a video, so its better formats are needed whatever the embed says.
            if (Regex("instagram\\.com/(?:[^/?#]+/)?(?:reels?|tv)/").containsMatchIn(rawUrl)) engineCheck = startCheck()
            val embed = try { analyzeInstagram(uri, a) } catch (e: Exception) {
                if (a.canceled.get()) engineCheck?.let(::stop)
                checkCanceled(a); failures.record("instagram_embed", platform, e); null
            }
            if (embed != null) {
                val assets = embed.getJSONArray("assets")
                // Embedded photos are the originals, and the media API caps them at the same size or smaller.
                if ((0 until assets.length()).all { assets.getJSONObject(it).getString("kind") == "image" }) {
                    engineCheck?.let(::stop); return embed
                }
                val check = engineCheck ?: startCheck()
                val result = try { await(check, a, INSTAGRAM_WAIT_MS - (SystemClock.elapsedRealtime() - started)) }
                    catch (e: Exception) { checkCanceled(a); failures.record("engine", platform, e); return embed }
                if (result != null) return result.also { preferLargerInstagramPhotos(uri, it, a, embed) }
                // Show the post now. The download takes the better stream once the check has finished.
                pending.values.forEach(::stop); pending.clear()
                pending[instagramKey(uri)] = check
                return withAutomaticQuality(embed)
            }
        }
        val analysis = try {
            engineCheck?.let { await(it, running ?: Active(), ANALYSIS_LIMIT_MS) ?: throw IOException("Media analysis timed out") }
                ?: parseExtractedMedia(uri, platform, extract())
        } catch (error: Exception) {
            running?.let(::checkCanceled)
            // The fallbacks below may succeed; keep the first reason for diagnostics either way.
            if (platform in setOf("Instagram", "Vimeo")) failures.record("engine", platform, error)
            if (platform == "Instagram" && (!isInstagramStory(uri) || uri.path.startsWith("/stories/highlights/")) &&
                cookies.list().any { it.optString("platform") == "instagram" && it.optInt("activeCount") > 0 }) {
                try {
                    return parseExtractedMedia(uri, platform, extract(useCookies = false)).also {
                        if (instagramPost) preferLargerInstagramPhotos(uri, it, running ?: Active())
                    }
                } catch (e: Exception) { running?.let(::checkCanceled); failures.record("instagram_signed_out", platform, e) }
            }
            if (isInstagramStory(uri) && FailureKind.from(error) != FailureKind.MISSING) {
                try { return analyzeStory(uri, running ?: Active()) }
                catch (e: Exception) {
                    running?.let(::checkCanceled); failures.record("instagram_story", platform, e)
                    if (FailureKind.from(e) == FailureKind.MISSING) throw safeError(e, running)
                }
            }
            vimeoPlayerUrl(uri)?.let { player ->
                try {
                    return parseExtractedMedia(uri, platform, extract(source = player)).also { result ->
                        val assets = result.getJSONArray("assets")
                        for (i in 0 until assets.length()) assets.getJSONObject(i).put("vimeoPlayer", true)
                    }
                } catch (_: Exception) { running?.let(::checkCanceled) }
            }
            throw safeError(error, running)
        }
        if (instagramPost) preferLargerInstagramPhotos(uri, analysis, running ?: Active())
        return analysis
    }

    private fun vimeoPlayerUrl(uri: URI): URI? {
        if (uri.host !in setOf("vimeo.com", "www.vimeo.com") || uri.rawQuery != null) return null
        val id = Regex("^/(\\d+)/?$").matchEntire(uri.path)?.groupValues?.get(1) ?: return null
        return URI("https://player.vimeo.com/video/$id")
    }

    private fun instagramKey(uri: URI) = uri.path.trim('/').substringAfter('/').substringBefore('/')

    private fun stop(check: Pending) {
        check.active.canceled.set(true); check.task.cancel(true); check.active.processId?.let(::destroy)
    }

    /** Null when the time runs out; the check itself keeps running. */
    private fun await(check: Pending, a: Active, limitMs: Long): JSONObject? {
        val until = SystemClock.elapsedRealtime() + limitMs
        while (true) {
            if (a.canceled.get() || Thread.currentThread().isInterrupted) { stop(check); checkCanceled(a) }
            val left = until - SystemClock.elapsedRealtime()
            if (left <= 0 && !check.task.isDone) return null
            try { return check.task.get(left.coerceIn(1, 100), TimeUnit.MILLISECONDS) }
            catch (_: java.util.concurrent.TimeoutException) { /* Poll so cancellation stays immediate. */ }
            catch (e: java.util.concurrent.ExecutionException) { throw e.cause as? Exception ?: e }
        }
    }

    private fun withAutomaticQuality(embed: JSONObject): JSONObject {
        val assets = embed.getJSONArray("assets")
        for (i in 0 until assets.length()) {
            val asset = assets.getJSONObject(i)
            if (asset.getString("kind") != "video") continue
            val formats = asset.getJSONArray("formats")
            val rows = (0 until formats.length()).map(formats::getJSONObject)
            val automatic = format("automatic", "설정 화질 자동 선택", "mp4", "video", 0, 0, true).put("automatic", true)
                .put("originalFallback", JSONObject(rows.first().toString()))
            asset.put("formats", JSONArray(listOf(automatic) + rows))
        }
        return embed
    }

    /** The finished background check for this post, reduced to the format the quality setting asks for. */
    private fun pendingVideo(job: JSONObject, quality: Int, a: Active): JSONObject? {
        val uri = URI(canonicalMediaUrl(job.getString("sourceUrl")))
        val check = pending.remove(instagramKey(uri)) ?: return null
        val asset = job.getJSONObject("asset")
        val result = try { await(check, a, 15000) } catch (_: Exception) { checkCanceled(a); null }
        if (result == null) { stop(check); return null }
        val assets = result.getJSONArray("assets")
        val rows = (0 until assets.length()).map(assets::getJSONObject)
        val match = rows.firstOrNull { it.optString("extractorId").isNotEmpty() && it.optString("extractorId") == asset.optString("extractorId") }
            ?: rows.singleOrNull() ?: return null
        val formats = match.getJSONArray("formats")
        val videos = (0 until formats.length()).map(formats::getJSONObject)
            .filter { it.optString("kind") == "video" && it.optInt("height") > 0 && !it.optBoolean("silent") }
        val chosen = automaticVideo(videos.map { it.optInt("height") to it.optLong("bitrate") }, quality)?.let(videos::get) ?: return null
        asset.put("resolvedInfo", match.optString("resolvedInfo")).put("extractorId", match.optString("extractorId"))
        return chosen
    }

    private fun preferLargerInstagramPhotos(uri: URI, analysis: JSONObject, a: Active, known: JSONObject? = null) {
        fun photos(result: JSONObject): List<JSONObject> {
            val assets = result.getJSONArray("assets")
            return (0 until assets.length()).map(assets::getJSONObject).filter { it.optString("kind") == "image" }
        }
        fun area(format: JSONObject) = format.optLong("width") * format.optLong("height")
        val originals = photos(analysis)
        if (originals.isEmpty()) return
        // Public embeds sometimes expose the uncapped source while the media API caps photos at 1080px.
        val embed = try { photos(known ?: analyzeInstagram(uri, a)).associateBy { it.optString("extractorId") } }
        catch (_: Exception) { checkCanceled(a); return }
        for (asset in originals) {
            val id = asset.optString("extractorId").takeIf { it.isNotBlank() } ?: continue
            val candidate = embed[id]?.getJSONArray("formats")?.getJSONObject(0) ?: continue
            val formats = asset.getJSONArray("formats")
            val selected = formats.getJSONObject(0)
            if (candidate.optString("ext") != selected.optString("ext") || area(candidate) <= area(selected)) continue
            formats.put(0, candidate.put("id", selected.getString("id")))
            asset.put("width", candidate.getInt("width")).put("height", candidate.getInt("height"))
        }
    }

    @JvmName("parseExtractedMedia")
    internal fun parseExtractedMedia(uri: URI, platform: String, root: JSONObject, extractorApi: String = ""): JSONObject {
        val entries = root.optJSONArray("entries") ?: JSONArray().put(root)
        val assets = JSONArray()
        for (i in 0 until entries.length()) {
            val entry = entries.optJSONObject(i) ?: continue
            val fs = JSONArray()
            val rawFormats = entry.optJSONArray("formats") ?: JSONArray()
            fun streams(f: JSONObject): Pair<Boolean, Boolean> {
                val v = f.optString("vcodec").takeUnless { it in setOf("", "null") }
                val ac = f.optString("acodec").takeUnless { it in setOf("", "null") }
                val ext = f.optString("ext")
                // Many sites omit codec names, some also dimensions (LinkedIn, Telegram). As in yt-dlp, a missing
                // name means unknown, not absent; only an explicit "none" does. finish() checks the saved file.
                val video = if (v != null) v != "none" else ext in setOf("mp4", "webm", "mkv", "mov", "ts", "avi")
                val audio = if (ac != null) ac != "none" else (v == null && video) || f.optDouble("abr", 0.0) > 0 ||
                    (v == "none" && (ext in setOf("m4a", "mp3", "opus", "ogg", "wav", "flac", "aac") ||
                        f.optString("protocol") in setOf("m3u8", "m3u8_native")))
                return video to audio
            }
            val audio = (0 until rawFormats.length()).mapNotNull { rawFormats.optJSONObject(it) }
                .lastOrNull { streams(it) == (false to true) && !it.optBoolean("has_drm") &&
                    it.optString("format_id").matches(Regex("[A-Za-z0-9_.-]+")) }
            for (j in 0 until rawFormats.length()) {
                val f = rawFormats.optJSONObject(j) ?: continue
                if (f.optBoolean("has_drm") || f.optString("format_id").isEmpty()) continue
                if (isInstagramStory(uri) && entry.optBoolean("fetchy_story_image") && f.optString("format_id") == "fetchy-story-image") {
                    val source = instagramMediaUri(f.getString("url"))
                    val ext = extension(source.path)
                    require(ext in IMAGE_EXTENSIONS) { "Invalid Instagram story image extension" }
                    fs.put(format("fetchy-story-image", "Original", ext, "image", f.optInt("height"), f.optLong("filesize"), false)
                        .put("width", f.optInt("width")).put("directUrl", source.toString())
                        .put("headers", JSONObject().put("Referer", "https://www.instagram.com/")))
                    continue
                }
                if (entry.optBoolean("fetchy_original_image") && f.optString("format_id") == "fetchy-image") {
                    val source = originalPhotoUrl(platform, f.getString("url"))
                    val ext = f.getString("ext")
                    require(ext in IMAGE_EXTENSIONS) { "Unsupported original image format" }
                    fs.put(format("fetchy-image", "Original", ext, "image", f.optInt("height"), f.optLong("filesize"), false)
                        .put("width", f.optInt("width")).put("directUrl", source)
                        .put("headers", publicHeaders(f.optJSONObject("http_headers") ?: entry.optJSONObject("http_headers"))))
                    continue
                }
                val (isVideo, isAudio) = streams(f)
                if (!isVideo && !isAudio) continue
                val id = f.getString("format_id")
                if (!id.matches(Regex("[A-Za-z0-9_.-]+"))) continue
                val merge = isVideo && f.optString("acodec") == "none" && audio != null
                val selector = if (merge) "$id+${audio!!.getString("format_id")}" else id
                val ext = if (merge) "mkv" else f.optString("ext", "mp4")
                val h = if (f.optInt("width") > 0 && f.optInt("height") > 0) minOf(f.getInt("width"), f.getInt("height")) else f.optInt("height", 0)
                val size = f.optLong("filesize", f.optLong("filesize_approx", 0))
                fs.put(format(id, if (isVideo) (if (h > 0) "${h}p" else "Original") + (if (f.optString("acodec") == "none" && !merge) " (silent)" else "") else "${f.optInt("abr")} kbps",
                    ext, if (isVideo) "video" else "audio", h, if (merge) 0 else size, merge)
                    .put("selector", selector).put("fps", f.optDouble("fps", 0.0)).put("width", f.optInt("width", 0))
                    .put("bitrate", (1000 * f.optDouble("vbr", f.optDouble("tbr", 0.0))).toLong())
                    .put("silent", isVideo && f.optString("acodec") == "none" && !merge)
                    // Codec names are often missing, so this is set only when the site says there is sound.
                    .put("sound", isVideo && (merge || f.optString("acodec") !in setOf("", "null", "none"))))
                val source = httpSource(f, entry, if (isVideo) "video" else "audio", platform, root.optBoolean("fetchyRanges"))
                val audioSource = if (merge) httpSource(audio!!, entry, "audio", platform, root.optBoolean("fetchyRanges")) else null
                if (source != null) {
                    val selected = fs.getJSONObject(fs.length() - 1)
                    if (!merge) selected.put("directUrl", source.getString("directUrl")).put("headers", source.getJSONObject("headers"))
                        .also { if (source.has("rangeSize")) it.put("rangeSize", source.getLong("rangeSize")) }
                    else if (audioSource != null) selected.put("directSources", JSONArray().put(source).put(audioSource))
                }
                if (!isVideo || (audio == null && isVideo && isAudio)) for (out in listOf("m4a", "mp3", "opus")) {
                    val converted = format("$id-$out", out.uppercase(), out, "audio", 0, 0, false)
                        .put("selector", id).put("extractAudio", true)
                    if (source != null) converted.put("directUrl", source.getString("directUrl")).put("headers", source.getJSONObject("headers"))
                        .put("sourceExt", source.getString("ext")).put("inputKind", if (isVideo) "video" else "audio")
                        .also { if (source.has("rangeSize")) it.put("rangeSize", source.getLong("rangeSize")) }
                    fs.put(converted)
                }
            }
            if (fs.length() == 0 && rawFormats.length() == 0 && entry.optString("url").isNotEmpty()) {
                val ext = entry.optString("ext", extension(URI(entry.getString("url")).path))
                if (ext in MEDIA_EXTENSIONS) fs.put(format("direct", "Original", ext, kind(ext), 0, 0, false)
                    .put("directUrl", checkedUrl(entry.getString("url")).toString()).put("headers", publicHeaders(entry.optJSONObject("http_headers"))))
            }
            if (fs.length() == 0) continue
            if (extractorApi.isNotEmpty()) for (j in 0 until fs.length()) fs.getJSONObject(j).put("extractorApi", extractorApi)
            val title = entry.optString("title", root.optString("title", "Media"))
            // TikTok's anonymous session cookies belong to extraction+transfer in one process.
            val resolved = if (platform == "TikTok") "" else saveResolvedInfo(uri.toString(), entry)
            val asset = JSONObject().put("id", "${entry.optString("id", "item")}:${if (root.has("entries")) entry.optInt("playlist_index", i + 1) else 0}")
                .put("extractorId", entry.optString("id"))
                .put("title", title).put("kind", fs.getJSONObject(0).getString("kind"))
                .put("thumbnail", entry.optString("thumbnail"))
                .put("duration", entry.optDouble("duration", 0.0)).put("width", entry.optInt("width", 0)).put("height", entry.optInt("height", 0)).put("fps", entry.optDouble("fps", 0.0))
                .put("playlistIndex", if (root.has("entries")) entry.optInt("playlist_index", i + 1) else 0).put("formats", fs)
                .put("resolvedInfo", resolved)
            sourceMediaDate(entry.optDouble("timestamp", root.optDouble("timestamp", Double.NaN)), entry.optString("upload_date", root.optString("upload_date")))?.let { asset.put("sourceTimestamp", it) }
            attachExtras(uri.toString(), entry, asset)
            assets.put(asset)
        }
        if (assets.length() == 0) throw IOException("No supported original media formats")
        return result(uri.toString(), platform, root.optString("title", "Media"), assets)
    }

    private fun attachExtras(url: String, entry: JSONObject, asset: JSONObject) {
        for (key in listOf("artist", "album", "track", "creator")) entry.optString(key).takeIf { it.isNotBlank() && it != "null" }?.let { asset.put(key, it.take(240)) }
        val sources = JSONArray(); val choices = JSONArray()
        for ((key, automatic) in listOf("subtitles" to false, "automatic_captions" to true)) {
            val languages = entry.optJSONObject(key) ?: continue
            for (language in languages.keys().asSequence().toList().sorted()) {
                if (!language.matches(Regex("[A-Za-z0-9_.-]{1,64}")) || language == "live_chat") continue
                val formats = languages.optJSONArray(language) ?: continue
                val source = (0 until formats.length()).mapNotNull { formats.optJSONObject(it) }
                    .filter { it.optString("ext") in setOf("vtt", "srt", "ass", "ssa") }
                    .sortedBy { if (it.optString("ext") == "vtt") 0 else 1 }.firstOrNull() ?: continue
                val uri = runCatching { URI(source.getString("url")) }.getOrNull() ?: continue
                if (uri.scheme != "https" || uri.host.isNullOrBlank() || uri.rawUserInfo != null || uri.port !in listOf(-1, 443)) continue
                choices.put(JSONObject().put("language", language).put("name", source.optString("name", language)).put("automatic", automatic))
                sources.put(JSONObject().put("language", language).put("automatic", automatic).put("url", uri.toString()).put("ext", source.getString("ext"))
                    .put("headers", publicHeaders(entry.optJSONObject("http_headers"))))
            }
        }
        asset.put("subtitles", choices)
        if (sources.length() == 0) return
        val wrapper = JSONObject().put("createdAt", System.currentTimeMillis()).put("source", hash(canonicalMediaUrl(url)))
            .put("revision", cookies.revision()).put("assetId", asset.getString("id")).put("sources", sources)
        val bytes = wrapper.toString().toByteArray(); if (bytes.size > 2097152) return
        val directory = File(context.noBackupFilesDir, "subtitle-sources").apply { mkdirs() }
        val key = hash("${canonicalMediaUrl(url)}:${asset.getString("id")}:${cookies.revision()}")
        val atomic = android.util.AtomicFile(File(directory, "$key.json")); val stream = atomic.startWrite()
        try { stream.write(bytes); atomic.finishWrite(stream) } catch (error: Exception) { atomic.failWrite(stream); throw error }
        directory.listFiles()?.filter { it.extension == "json" }?.sortedByDescending { it.lastModified() }?.drop(31)?.forEach { it.delete() }
        asset.put("subtitleSource", key)
    }

    internal fun subtitleSource(job: JSONObject, a: Active, refresh: Boolean = false): JSONObject {
        val selection = job.getJSONObject("subtitle")
        var asset = job.getJSONObject("asset")
        if (refresh) {
            val list = analyzeInternal(job.getString("sourceUrl"), a, fullFormats = true).getJSONArray("assets")
            asset = (0 until list.length()).map { list.getJSONObject(it) }.firstOrNull { it.getString("id") == asset.getString("id") }
                ?: throw IOException("Selected asset is no longer available")
        }
        val key = asset.optString("subtitleSource"); require(key.matches(Regex("[a-f0-9]{64}"))) { "Subtitle source unavailable" }
        val wrapper = JSONObject(File(context.noBackupFilesDir, "subtitle-sources/$key.json").readText())
        require(wrapper.getString("source") == hash(canonicalMediaUrl(job.getString("sourceUrl"))) && wrapper.getString("revision") == cookies.revision() && wrapper.getString("assetId") == asset.getString("id"))
        require(System.currentTimeMillis() - wrapper.getLong("createdAt") in 0 until 3600000) { "Subtitle source expired" }
        val sources = wrapper.getJSONArray("sources")
        return (0 until sources.length()).map { sources.getJSONObject(it) }.firstOrNull {
            it.getString("language") == selection.getString("language") && it.getBoolean("automatic") == selection.getBoolean("automatic")
        } ?: throw IOException("Selected subtitle language is unavailable")
    }

    private fun httpSource(format: JSONObject, entry: JSONObject, kind: String, platform: String, ranges: Boolean): JSONObject? {
        // TikTok's session cookies require the existing extractor transport.
        if (platform == "TikTok") return null
        // YouTube slows one long request to playback speed, but serves short ranges at full speed.
        val size = format.optLong("filesize", -1)
        if (platform == "YouTube" && (!ranges || size <= 0 || format.optString("protocol") != "https")) return null
        if (format.optString("cookies").isNotBlank() || entry.optString("cookies").isNotBlank()) return null
        if (format.optString("protocol") !in setOf("http", "https") || format.optString("ext") !in MEDIA_EXTENSIONS) return null
        val headers = format.optJSONObject("http_headers") ?: entry.optJSONObject("http_headers") ?: JSONObject()
        if (headers.keys().asSequence().any { it.lowercase() in setOf("cookie", "authorization", "proxy-authorization") }) return null
        val url = runCatching { URI(format.getString("url")) }.getOrNull() ?: return null
        if (url.scheme !in setOf("http", "https") || url.host.isNullOrBlank() || url.rawUserInfo != null || url.port !in listOf(-1, 80, 443)) return null
        return JSONObject().put("directUrl", url.toString()).put("headers", publicHeaders(headers)).put("kind", kind)
            .put("ext", format.getString("ext")).put("sizeBytes", size)
            .also { if (platform == "YouTube") it.put("rangeSize", size) }
    }

    private fun analyzeInstagram(uri: URI, a: Active): JSONObject {
        val shortcode = uri.path.trim('/').substringAfter('/').substringBefore('/')
        val html = textResponse("https://www.instagram.com/p/$shortcode/embed/", a, 1048576)
        return parseInstagramEmbed(uri, html)
    }

    @JvmName("parseInstagramEmbed")
    internal fun parseInstagramEmbed(uri: URI, html: String): JSONObject {
        val shortcode = uri.path.trim('/').substringAfter('/').substringBefore('/')
        val encoded = Regex("\"contextJSON\"\\s*:\\s*(\"(?:[^\"\\\\]|\\\\.)*\")").find(html)?.groupValues?.get(1)
            ?: throw IOException("Instagram embed has no media data")
        val context = JSONObject(org.json.JSONTokener(encoded).nextValue() as String)
        require(context.optJSONObject("context")?.optBoolean("copyright_blocked", false) != true) { "Instagram media is restricted" }
        val media = context.getJSONObject("gql_data").getJSONObject("shortcode_media")
        require(media.getString("shortcode") == shortcode) { "Instagram embed belongs to another post" }
        val children = media.optJSONObject("edge_sidecar_to_children")?.optJSONArray("edges")
        require(children == null || children.length() in 1..100) { "Invalid Instagram carousel" }
        val nodes = if (children == null) listOf(media) else (0 until children.length()).map { children.getJSONObject(it).getJSONObject("node") }
        val assets = JSONArray()
        val caption = media.optJSONObject("edge_media_to_caption")?.optJSONArray("edges")?.optJSONObject(0)?.optJSONObject("node")?.optString("text")
        val title = caption?.takeIf { it.isNotBlank() }?.take(300)
            ?: media.optJSONObject("owner")?.optString("username")?.takeIf { it.isNotBlank() }?.let { "Instagram · $it" } ?: "Instagram"
        for ((index, node) in nodes.withIndex()) {
            val type = node.optString("__typename")
            val video = node.opt("is_video") == true && (type.isEmpty() || type == "GraphVideo")
            val dimensions = node.optJSONObject("dimensions") ?: JSONObject()
            val width = dimensions.optInt("width")
            val height = dimensions.optInt("height")
            val fs = JSONArray()
            val headers = JSONObject().put("Referer", "https://www.instagram.com/")
            if (video) {
                val url = instagramMediaUri(node.getString("video_url"))
                // Graph dimensions describe the display canvas, not this encoded stream.
                // Leave resolution unknown until ffprobe; otherwise portrait posts lose the default selection.
                fs.put(format("embed-original", "임베드 영상", "mp4", "video", 0, 0, false)
                    .put("directUrl", url.toString()).put("headers", headers))
                for (ext in listOf("m4a", "mp3", "opus")) fs.put(format("embed-audio-$ext", ext.uppercase(), ext, "audio", 0, 0, false)
                    .put("directUrl", url.toString()).put("headers", headers).put("extractAudio", true).put("sourceExt", "mp4").put("inputKind", "video"))
            } else {
                require(node.opt("is_video") == false && (type.isEmpty() || type == "GraphImage")) { "Unsupported Instagram media" }
                // Explicit GraphImage original only. Never promote an OG/video thumbnail to a download.
                val image = originalInstagram(node.optString("display_url")) ?: throw IOException("Instagram image is not an original")
                fs.put(format("original", "Original", extension(URI(image).path), "image", height, 0, false).put("width", width)
                    .put("directUrl", image).put("headers", headers))
            }
            val assetId = node.optString("shortcode", shortcode).takeIf { it.isNotEmpty() } ?: shortcode
            assets.put(JSONObject().put("id", "$assetId:${if (children == null) 0 else index + 1}")
                .put("extractorId", node.optString("shortcode").takeIf { it.isNotBlank() }
                    ?: instagramExtractorId(node.optString("id")).ifBlank { if (children == null) shortcode else "" })
                .put("title", title).put("kind", if (video) "video" else "image").put("formats", fs)
                .put("thumbnail", PreviewMetadata.safeImage(node.optString("display_url"))).put("duration", node.optDouble("video_duration", 0.0))
                .put("playlistIndex", if (children == null) 0 else index + 1)
                .put("width", if (video) 0 else width).put("height", if (video) 0 else height).also { asset ->
                    sourceMediaDate(node.optDouble("taken_at_timestamp", media.optDouble("taken_at_timestamp", Double.NaN)))?.let { asset.put("sourceTimestamp", it) }
                })
        }
        return result(uri.toString(), "Instagram", title, assets).put("analysisProvider", "instagram_embed")
    }

    /** Resolved extractor data is private, bounded, short-lived and never sent over the bridge. */
    private fun saveResolvedInfo(url: String, entry: JSONObject): String {
        if (entry.optBoolean("is_live") || (entry.optJSONArray("formats")?.length() ?: 0) == 0) return ""
        val info = JSONObject(entry.toString())
        fun scrub(value: Any?) {
            when (value) {
                is JSONObject -> value.keys().asSequence().toList().forEach { key ->
                    if (key.lowercase() in setOf("cookie", "cookies", "cookiejar", "cookie_jar", "authorization", "proxy-authorization") || key.startsWith("__")) value.remove(key)
                    else scrub(value.opt(key))
                }
                is JSONArray -> for (i in 0 until value.length()) scrub(value.opt(i))
            }
        }
        scrub(info)
        listOf("requested_downloads", "requested_formats", "requested_subtitles", "requested_entries", "url", "format_id", "format", "filepath", "_filename").forEach { info.remove(it) }
        val wrapper = JSONObject().put("createdAt", System.currentTimeMillis()).put("source", hash(canonicalMediaUrl(url)))
            .put("cookies", cookies.revision()).put("info", info)
        val bytes = wrapper.toString().toByteArray()
        if (bytes.size > 2097152) return ""
        val directory = File(context.noBackupFilesDir, "resolved-media").apply { mkdirs() }
        val key = hash("${canonicalMediaUrl(url)}:${info.optString("id")}:${cookies.revision()}")
        synchronized(INFO_LOCK) {
            val temporary = File(directory, "$key.tmp")
            temporary.writeBytes(bytes)
            check(temporary.renameTo(File(directory, "$key.json"))) { "Cannot cache resolved media" }
            directory.listFiles()?.filter { it.extension == "json" }?.sortedByDescending { it.lastModified() }?.drop(8)?.forEach { it.delete() }
        }
        return key
    }

    private fun resolvedInfo(job: JSONObject): JSONObject? = runCatching {
        val key = job.getJSONObject("asset").optString("resolvedInfo")
        if (!key.matches(Regex("[a-f0-9]{64}"))) return null
        val file = File(context.noBackupFilesDir, "resolved-media/$key.json")
        val wrapper = synchronized(INFO_LOCK) { JSONObject(file.readText()) }
        require(System.currentTimeMillis() - wrapper.getLong("createdAt") in 0 until 3600000)
        require(wrapper.getString("source") == hash(canonicalMediaUrl(job.getString("sourceUrl"))) && wrapper.getString("cookies") == cookies.revision())
        val info = wrapper.getJSONObject("info")
        require(info.getString("id") == job.getJSONObject("asset").getString("extractorId"))
        val formats = info.getJSONArray("formats")
        val ids = (0 until formats.length()).map { formats.getJSONObject(it).optString("format_id") }.toSet()
        require(job.getJSONObject("selection").getString("selector").split('+').all { it in ids })
        info.remove("webpage_url") // A stale cached URL must return to our exact asset/format validation.
        info
    }.getOrNull()

    private fun analyzeX(uri: URI, a: Active): JSONObject {
        val status = Regex("/status(?:es)?/(\\d+)(?:/|$)").find(uri.path)?.groupValues?.get(1)
            ?: throw IOException("X post ID is missing")
        fun lookup(name: String, read: (JSONObject) -> JSONObject): Pending = Active().let { own ->
            Pending(own, FutureTask { parseXMedia(uri, read(publicJson("https://api.$name.com/i/status/$status", own, 4000))).put("analysisProvider", name) }).also {
                Thread(it.task, "fetchy-x").apply { isDaemon = true; start() }
            }
        }
        // X hides sensitive posts from visitors, so for those these two are the only public answers.
        // Ad blockers and some networks refuse one of them, or never answer; the second one does not wait for that.
        // Only the first one lists every quality, so its answer is preferred while it is not late.
        val began = SystemClock.elapsedRealtime()
        fun spent() = SystemClock.elapsedRealtime() - began
        val first = lookup("fxtwitter") { it }
        val open = mutableListOf(first)
        var second: Pending? = null
        var spare: JSONObject? = null
        var error: Exception = IOException("X metadata request timed out")
        try {
            while (spent() < X_LOOKUP_LIMIT_MS) {
                for (check in open.toList()) {
                    try {
                        val answer = await(check, a, 50) ?: continue
                        if (check === first) return answer
                        spare = answer; open.remove(check)
                    } catch (e: Exception) {
                        checkCanceled(a)
                        error = e; open.remove(check)
                        if (check === first) failures.record("x_first_lookup", "X (Twitter)", e)
                    }
                }
                spare?.let { if (first !in open || spent() > X_PREFERRED_MS) return it }
                if (second == null && (open.isEmpty() || spent() > X_HEAD_START_MS)) {
                    second = lookup("vxtwitter", ::vxTweet).also { open.add(it) }
                } else if (open.isEmpty()) break
            }
            throw error
        } finally { open.forEach(::stop) }
    }

    private fun publicJson(url: String, a: Active, timeoutMs: Int, headers: JSONObject = JSONObject().put("User-Agent", "Fetchy/1.0")): JSONObject {
        val conn = connect(url, headers.put("Accept", "application/json"), a, timeoutMs)
        try {
            if (conn.responseCode != 200) throw IOException("Metadata HTTP request failed (HTTP Error ${conn.responseCode})")
            val text = conn.inputStream.use { input ->
                val out = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                while (true) {
                    checkCanceled(a)
                    val n = input.read(buffer); if (n < 0) break
                    require(out.size() + n <= 4194304) { "Metadata response is too large" }
                    out.write(buffer, 0, n)
                }
                out.toString("UTF-8")
            }
            return JSONObject(text)
        } finally { conn.disconnect(); a.connection = null }
    }

    /** Morit's FxTwitter media.all parser, with CDN validation and stable selection IDs. */
    @JvmName("parseXMedia") // Instrumentation also runs against the release APK.
    internal fun parseXMedia(uri: URI, root: JSONObject): JSONObject {
        require(root.optInt("code") == 200) { "X metadata is unavailable" }
        val tweet = root.getJSONObject("tweet")
        val status = Regex("/status(?:es)?/(\\d+)(?:/|$)").find(uri.path)?.groupValues?.get(1)
            ?: throw IOException("X post ID is missing")
        require(tweet.optString("id") == status) { "X metadata post ID does not match" }
        val title = tweet.optString("text").ifBlank { "X $status" }
        val requested = Regex("/(video|photo)/(\\d+)/?$").find(uri.path)
        val listed = xPostMedia(tweet)
        // X numbers photos and videos together: /video/2 is the second item of the post, not its second video.
        val items = if (requested == null) listed else {
            val types = if (requested.groupValues[1] == "photo") setOf("photo") else setOf("video", "gif")
            val index = (requested.groupValues[2].toIntOrNull() ?: 0) - 1
            listOfNotNull(listed.getOrNull(index)?.takeIf { it.optString("type") in types }
                ?: listed.filter { it.optString("type") in types }.getOrNull(index))
        }
        val assets = JSONArray()
        for (item in items) {
            val type = item.optString("type")
            if (type !in setOf("photo", "video", "gif")) continue
            val fs = JSONArray()
            val variants = LinkedHashMap<String, JSONObject>()
            for (key in listOf("formats", "variants")) {
                val entries = item.optJSONArray(key) ?: continue
                for (j in 0 until entries.length()) {
                    val variant = entries.optJSONObject(j) ?: continue
                    if (variant.optString("container") == "mp4" || variant.optString("content_type") == "video/mp4") {
                        xCdnUrl(variant.optString("url"), false)?.let { variants.putIfAbsent(it, variant) }
                    }
                }
            }
            if (type == "photo") {
                val image = xCdnUrl(item.optString("url"), true) ?: continue
                val ext = extension(URI(image).path).takeIf { it in IMAGE_EXTENSIONS }
                    ?: query(URI(image))["format"]?.takeIf { it in IMAGE_EXTENSIONS } ?: continue
                fs.put(format("original", "Original", ext, "image", item.optInt("height"), 0, false).put("directUrl", image))
            } else {
                if (variants.isEmpty()) xCdnUrl(item.optString("url"), false)?.let { variants[it] = JSONObject() }
                val videos = variants.map { (url, variant) ->
                    val size = Regex("/vid/(?:[A-Za-z0-9_-]+/)?(\\d+)x(\\d+)/").find(URI(url).path)
                    val width = size?.groupValues?.get(1)?.toIntOrNull() ?: item.optInt("width")
                    val tall = size?.groupValues?.get(2)?.toIntOrNull() ?: item.optInt("height")
                    // "1080p" names the shorter side, also for portrait videos.
                    val height = if (width > 0 && tall > 0) minOf(width, tall) else tall
                    format("mp4-${shortHash(URI(url).path)}", if (height > 0) "${height}p" else "Original", "mp4", "video", height, 0, false)
                        .put("width", width).put("bitrate", variant.optLong("bitrate")).put("directUrl", url)
                }.sortedWith(compareByDescending<JSONObject> { it.optInt("height") }.thenByDescending { it.optLong("bitrate") })
                videos.forEach(fs::put)
                if (type == "video" && videos.isNotEmpty()) for (ext in listOf("m4a", "mp3", "opus")) {
                    fs.put(format("audio-$ext", ext.uppercase(), ext, "audio", 0, 0, false)
                        .put("directUrl", videos.first().getString("directUrl")).put("sourceExt", "mp4")
                        .put("inputKind", "video").put("extractAudio", true))
                }
            }
            if (fs.length() == 0) continue
            val identity = item.optString("id").ifBlank { URI(fs.getJSONObject(0).getString("directUrl")).path }
            assets.put(JSONObject().put("id", "x-$status-${shortHash(identity)}").put("title", title)
                .put("kind", if (type == "photo") "image" else "video").put("formats", fs)
                .put("thumbnail", xCdnUrl(item.optString("thumbnail_url"), null) ?: if (type == "photo") fs.getJSONObject(0).getString("directUrl") else "")
                .put("width", item.optInt("width")).put("height", item.optInt("height")).put("duration", item.optDouble("duration", 0.0)).also { asset ->
                    sourceMediaDate(tweet.optDouble("created_timestamp", Double.NaN))?.let { asset.put("sourceTimestamp", it) }
                })
        }
        if (assets.length() == 0) throw IOException("No supported X media")
        return result(uri.toString(), "X (Twitter)", title, assets).put("analysisProvider", "fxtwitter")
    }

    /** A second way to a story for a signed-in account: the page's own requests, sent as the browser that signed in. */
    private fun analyzeStory(uri: URI, a: Active): JSONObject {
        val (owner, story) = Regex("^/stories/([A-Za-z0-9._]+)(?:/(\\d+))?/?$").matchEntire(uri.path)!!.destructured
        val api = "https://www.instagram.com/api/v1"
        val cookie = cookies.cookiesFor("instagram", URI("$api/"))
        if (cookie["sessionid"].isNullOrBlank()) throw IOException("login required")
        val browser = runCatching { android.webkit.WebSettings.getDefaultUserAgent(context) }.getOrDefault("Mozilla/5.0")
        fun ask(path: String): JSONObject {
            val headers = JSONObject().put("User-Agent", browser).put("X-IG-App-ID", "936619743392459").put("X-Requested-With", "XMLHttpRequest")
                .put("Referer", uri.toString()).put("Cookie", cookie.entries.joinToString("; ") { "${it.key}=${it.value}" })
            cookie["csrftoken"]?.let { headers.put("X-CSRFToken", it) }
            return publicJson("$api/$path", a, 8000, headers)
        }
        fun reel(id: String) = ask("feed/reels_media/?reel_ids=${java.net.URLEncoder.encode(id, "UTF-8")}").optJSONObject("reels")?.optJSONObject(id)
        val rows = when {
            owner == "highlights" -> {
                val all = reel("highlight:$story")?.optJSONArray("items").objects()
                val wanted = query(uri)["story_media_id"]
                all.filter { it.optString("pk") == wanted }.ifEmpty { all }
            }
            story.isNotEmpty() -> ask("media/$story/info/").optJSONArray("items").objects()
                .filter { it.optJSONObject("user")?.optString("username").equals(owner, true) }
            else -> {
                val id = ask("users/web_profile_info/?username=$owner").optJSONObject("data")?.optJSONObject("user")?.optString("id").orEmpty()
                require(id.isNotEmpty() && id.all(Char::isDigit)) { "Story owner is unavailable" }
                reel(id)?.optJSONArray("items").objects()
            }
        }
        val items = storyItems(rows).take(100)
        if (items.isEmpty()) throw IOException("Story not found or expired")
        val title = "Instagram · ${rows.firstNotNullOfOrNull { it.optJSONObject("user")?.optString("username")?.takeIf(String::isNotBlank) } ?: owner}"
        val assets = JSONArray()
        for ((index, item) in items.withIndex()) {
            val url = instagramMediaUri(item.url).toString()
            val headers = JSONObject().put("Referer", "https://www.instagram.com/")
            val height = minOf(item.width, item.height)
            val fs = JSONArray()
            if (item.video) {
                fs.put(format("story-video", if (height > 0) "${height}p" else "Original", "mp4", "video", height, 0, false)
                    .put("width", item.width).put("directUrl", url).put("headers", headers))
                for (ext in listOf("m4a", "mp3", "opus")) fs.put(format("story-audio-$ext", ext.uppercase(), ext, "audio", 0, 0, false)
                    .put("directUrl", url).put("headers", headers).put("extractAudio", true).put("sourceExt", "mp4").put("inputKind", "video"))
            } else {
                val ext = extension(URI(url).path).takeIf { it in IMAGE_EXTENSIONS } ?: "jpg"
                fs.put(format("story-image", "Original", ext, "image", item.height, 0, false).put("width", item.width).put("directUrl", url).put("headers", headers))
            }
            assets.put(JSONObject().put("id", "story-${item.id}").put("extractorId", instagramExtractorId(item.id)).put("title", title)
                .put("kind", if (item.video) "video" else "image").put("formats", fs).put("thumbnail", PreviewMetadata.safeImage(item.thumbnail))
                .put("duration", item.duration).put("playlistIndex", if (items.size == 1) 0 else index + 1)
                .put("width", item.width).put("height", item.height).also { asset ->
                    sourceMediaDate(item.takenAt)?.let { asset.put("sourceTimestamp", it) }
                })
        }
        return result(uri.toString(), "Instagram", title, assets).put("analysisProvider", "instagram_story")
    }

    private fun shortHash(value: String) = MessageDigest.getInstance("SHA-256").digest(value.toByteArray())
        .take(12).joinToString("") { "%02x".format(it) }

    private fun xCdnUrl(raw: String, image: Boolean?): String? = runCatching {
        val u = URI(raw)
        require(u.scheme == "https" && u.rawUserInfo == null && u.port in listOf(-1, 443))
        require(when (image) {
            true -> u.host == "pbs.twimg.com" && u.path.startsWith("/media/")
            false -> u.host == "video.twimg.com" && extension(u.path) == "mp4"
            null -> u.host == "pbs.twimg.com"
        })
        raw
    }.getOrNull()

    fun download(job: JSONObject, workDir: File, onProgress: (String, Int, Long, Long) -> Unit): File {
        val id = job.getString("id")
        val a = active.computeIfAbsent(id) { Active() }
        check(a.started.compareAndSet(false, true)) { "Job is already running" }
        try {
            checkCanceled(a)
            checkedUrl(job.getString("sourceUrl"))
            check(workDir.isDirectory || workDir.mkdirs()) { "Cannot create download directory" }
            val settings = job.optJSONObject("settings") ?: JSONObject()
            if (!settings.optBoolean("resume", true)) {
                workDir.listFiles()?.filter { it.name.startsWith("media.") || it.name.startsWith("converted.") }?.forEach { it.deleteRecursively() }
                File(workDir, "streams").deleteRecursively()
            }
            val selection = job.getJSONObject("selection")
            require(selection.getString("id") == job.getString("formatId")) { "Selected format does not match job" }
            require(job.getJSONObject("asset").getString("id") == job.getString("assetId")) { "Selected asset does not match job" }
            var selected = selection
            if (selected.optBoolean("automatic")) {
                require(job.optString("platform") == "Instagram" && selected.optString("kind") == "video")
                initialize()
                val fallback = selected.optJSONObject("originalFallback")
                val resolved = pendingVideo(job, settings.optInt("quality", 1080), a) ?: try {
                    val req = request(job.getString("sourceUrl"), true).addOption("--dump-single-json").addOption("--skip-download")
                        .addOption("-f", automaticVideoSelector(settings.optInt("quality", 1080)))
                        .addOption("--format-sort", automaticVideoSort(settings.optInt("quality", 1080))).addOption("--format-sort-force")
                    val asset = job.getJSONObject("asset"); val index = asset.optInt("playlistIndex")
                    if (index > 0) req.addOption("--playlist-items", index) else req.addOption("--no-playlist")
                    asset.optString("extractorId").takeIf { it.matches(Regex("[A-Za-z0-9_.:-]+")) }?.let { req.addOption("--match-filter", "id = '$it'") }
                    val root = JSONObject(execute(req, a, "auto-${UUID.randomUUID()}", job.getString("sourceUrl"), timeoutMs = 10000).out)
                    val entries = root.optJSONArray("entries")
                    val entry = if (entries == null) root else (0 until entries.length()).mapNotNull { entries.optJSONObject(it) }.firstOrNull() ?: error("Selected asset unavailable")
                    val chosen = entry.optJSONArray("requested_formats")?.optJSONObject(0)?.optString("format_id") ?: entry.getString("format_id")
                    val fresh = parseExtractedMedia(checkedUrl(job.getString("sourceUrl")), "Instagram", entry).getJSONArray("assets").getJSONObject(0)
                    asset.put("resolvedInfo", fresh.optString("resolvedInfo")).put("extractorId", fresh.optString("extractorId"))
                    val fs = fresh.getJSONArray("formats")
                    (0 until fs.length()).map { fs.getJSONObject(it) }.first { it.optString("kind") == "video" && it.optString("id") == chosen }
                } catch (error: Exception) {
                    checkCanceled(a); if (fallback == null) throw error
                    job.put("warnings", JSONArray().put("자동 화질을 확인하지 못해 제공된 원본을 저장합니다. 실제 해상도는 완료 후 표시됩니다."))
                    fallback
                }
                selection.keys().asSequence().toList().forEach { selection.remove(it) }
                resolved.keys().forEach { selection.put(it, resolved.get(it)) }
                selection.put("id", job.getString("formatId")); selected = selection
            }
            fun completed(source: File): File {
                val output = finish(source, selected, settings, a, onProgress, job)
                MediaExtras(this).subtitles(job, workDir, a, onProgress)
                return output
            }
            if (selected.optString("directUrl").isNotEmpty() || selected.has("directSources")) {
                val source = try { downloadSources(selected, workDir, a, settings, onProgress) }
                catch (e: Expired) {
                    checkCanceled(a)
                    val raw = job.getString("sourceUrl")
                    val previousAsset = job.getJSONObject("asset")
                    val fromEmbed = selection.optString("id").startsWith("embed-") ||
                        (job.optString("platform") == "Instagram" && !selection.has("selector") &&
                            selection.optString("id") in setOf("original", "automatic"))
                    val fresh = (if (fromEmbed) analyzeInstagram(checkedUrl(canonicalMediaUrl(raw)), a)
                        else analyzeInternal(raw, a, fullFormats = selection.has("selector") && job.optString("platform") != "YouTube")).getJSONArray("assets")
                    val asset = (0 until fresh.length()).map { fresh.getJSONObject(it) }.firstOrNull { it.getString("id") == job.getString("assetId") }
                        ?: throw IOException("Selected asset is no longer available")
                    val formats = asset.getJSONArray("formats")
                    val idToRefresh = if (job.getString("formatId") == "automatic" && fromEmbed) "embed-original" else job.getString("formatId")
                    val refreshed = (0 until formats.length()).map { formats.getJSONObject(it) }.firstOrNull {
                        it.getString("id") == idToRefresh ||
                            (idToRefresh == "automatic" && it.optString("selector") == selection.optString("selector"))
                    }
                        ?: throw IOException("Selected format is no longer available")
                    require(refreshed.optString("kind") == selection.optString("kind") && refreshed.optString("ext") == selection.optString("ext") &&
                        refreshed.optString("selector") == selection.optString("selector")) { "Selected format changed" }
                    // Keep the original reference: Runtime reads its validated metadata.
                    selection.keys().asSequence().toList().forEach { selection.remove(it) }
                    refreshed.keys().forEach { selection.put(it, refreshed.get(it)) }
                    selection.put("id", job.getString("formatId"))
                    selected = selection
                    previousAsset.put("resolvedInfo", asset.optString("resolvedInfo"))
                    if (selected.has("directUrl") || selected.has("directSources")) {
                        try { downloadSources(selected, workDir, a, settings, onProgress) }
                        catch (expired: Expired) { if (!selected.has("selector")) throw expired else null }
                    } else null
                }
                if (source != null) return completed(source)
            }
            initialize()
            val automatic = selected.optBoolean("automatic")
            require(!automatic || (selected.optString("kind") == "video" && job.optString("platform") == "Instagram")) { "Invalid automatic format" }
            val selector = if (automatic) automaticVideoSelector(settings.optInt("quality", 1080)) else selected.getString("selector")
            require(automatic || selector.matches(Regex("[A-Za-z0-9_.-]+(?:\\+[A-Za-z0-9_.-]+)*"))) { "Invalid exact format selector" }
            val anonymousX = selected.optString("extractorApi") == "syndication" && !cookies.hasXSession()
            val ext = selected.getString("ext")
            fun downloadRequest(info: File?): YoutubeDLRequest {
                val source = job.getString("sourceUrl")
                val player = if (job.getJSONObject("asset").optBoolean("vimeoPlayer")) vimeoPlayerUrl(URI(source)) else null
                val req = request(if (info == null) player?.toString() ?: source else null).addOption("-f", selector)
                .addOption("--newline").addOption("--progress").addOption("--continue").addOption("--no-overwrites")
                .addOption("--concurrent-fragments", 3).addOption("--abort-on-unavailable-fragments").addOption("--fragment-retries", 3)
                .addOption("-o", File(workDir, "media.%(ext)s").absolutePath)
                .addOption("--print", "after_move:FETCHY_FILE:%(filepath)s")
                .addOption("--progress-template", "download:FETCHY_BYTES:%(progress.downloaded_bytes)s:%(progress.total_bytes)s:%(progress.total_bytes_estimate)s")
                if (automatic) req.addOption("--format-sort", automaticVideoSort(settings.optInt("quality", 1080))).addOption("--format-sort-force")
                if (anonymousX) req.addOption("--extractor-args", "twitter:api=syndication")
                val index = job.getJSONObject("asset").optInt("playlistIndex", 0)
                val extractorId = job.getJSONObject("asset").optString("extractorId")
                if (extractorId.isNotEmpty()) {
                    require(extractorId.matches(Regex("[A-Za-z0-9_.:-]+"))) { "Unsupported extractor asset ID" }
                    req.addOption("--match-filter", "id = '$extractorId'")
                }
                if (index > 0) req.addOption("--yes-playlist").addOption("--playlist-items", index) else req.addOption("--no-playlist")
                require(ext.matches(Regex("[a-z0-9]{2,5}"))) { "Invalid extension" }
                if (selected.optBoolean("extractAudio")) {
                    require(ext in setOf("m4a", "mp3", "opus")) { "Unsupported audio output" }
                    req.addOption("--extract-audio").addOption("--audio-format", ext)
                } else if (selected.optBoolean("needsMerge")) req.addOption("--merge-output-format", ext)
                if (info != null) req.addOption("--load-info-json", info.absolutePath)
                return req
            }
            // Loaded Vimeo info can retry the original watch page instead of the public player.
            val info = if (job.getJSONObject("asset").optBoolean("vimeoPlayer")) null else resolvedInfo(job)
            val infoFile = info?.let { File(workDir, "resolved-info.json").apply { writeText(it.toString()) } }
            var bytes = 0L; var total = selected.optLong("sizeBytes", -1).takeIf { it > 0 } ?: -1L
            var stage = "running"
            fun runDownload(source: File?) = execute(downloadRequest(source), a, "fetchy-${UUID.randomUUID()}", job.getString("sourceUrl"), useCookies = !anonymousX) { _, _, line ->
                if (line.startsWith("FETCHY_BYTES:")) {
                    val p = line.split(':'); bytes = p.getOrNull(1)?.toLongOrNull() ?: bytes
                    total = p.getOrNull(2)?.toLongOrNull() ?: p.getOrNull(3)?.toLongOrNull() ?: total
                }
                if (line.startsWith("[Merger]") || line.startsWith("[VideoRemuxer]") || line.startsWith("[Fixup")) stage = "merging"
                if (line.startsWith("[ExtractAudio]") || line.startsWith("[VideoConvertor]")) stage = "converting"
                onProgress(stage, if (total > 0) ((bytes * 100 / total).toInt()).coerceIn(0, 99) else -1, bytes, total)
            }
            val downloadStart = SystemClock.elapsedRealtime()
            val response = try {
                try {
                    runDownload(infoFile).also { if (infoFile != null) Log.i("FetchyDownload", "resolved_info_reused elapsedMs=${SystemClock.elapsedRealtime() - downloadStart}") }
                } catch (error: Exception) {
                    checkCanceled(a)
                    if (infoFile == null || !Regex("(?i)(HTTP Error (401|403|404|410)|requested format.*not available)").containsMatchIn(error.message.orEmpty())) throw error
                    Log.i("FetchyDownload", "resolved_info_expired_exact_format_retry")
                    runDownload(null)
                }
            } finally { infoFile?.delete() }
            checkCanceled(a)
            val path = response.out.lineSequence().lastOrNull { it.startsWith("FETCHY_FILE:") }?.removePrefix("FETCHY_FILE:")
                ?: throw IOException("Media engine did not produce a final file")
            val file = File(path).canonicalFile
            require(file.parentFile == workDir.canonicalFile && file.isFile && file.length() > 0) { "Invalid output file" }
            // yt-dlp ignores merge-output-format when the selected source already contains both streams.
            require(automatic || file.extension.lowercase() == ext ||
                (selected.optBoolean("needsMerge") && file.extension.lowercase() in setOf("mp4", "mkv", "webm", "mov"))) { "Media engine produced a different output format" }
            onProgress("saving", 99, file.length(), file.length())
            verify(file.inputStream().use { it.readBytesLimited() }, mime(file, selected.getString("kind")), selected.getString("kind"))
            return completed(file)
        } catch (e: Exception) { throw safeError(e, a) }
        finally { a.connection?.disconnect(); active.remove(id, a) }
    }

    private fun execute(req: YoutubeDLRequest, a: Active, id: String, url: String, useCookies: Boolean = true,
        timeoutMs: Long = 0, callback: ((Float, Long, String) -> Unit)? = null): com.yausername.youtubedl_android.YoutubeDLResponse {
        val calledAt = SystemClock.elapsedRealtime()
        val spare = warm.take()
        val processId = spare?.token ?: id
        a.processId = processId
        var cookie: File? = null
        val done = AtomicBoolean(false)
        val timedOut = AtomicBoolean(false)
        val lastError = AtomicReference("")
        val startedAt = SystemClock.elapsedRealtime()
        val watcher = Thread {
            while (!done.get()) {
                if (timeoutMs > 0 && SystemClock.elapsedRealtime() - startedAt >= timeoutMs) timedOut.set(true)
                if (a.canceled.get() || timedOut.get()) a.processId?.let(::destroy)
                try { Thread.sleep(100) } catch (_: InterruptedException) { break }
            }
        }.apply { isDaemon = true; start() }
        try {
            checkCanceled(a)
            cookie = if (useCookies) cookieFile(url) else null
            cookie?.let { req.addOption("--cookies", it.absolutePath) }
            // A unique argv token lets cancellation identify our Python process in /proc.
            req.addOption("--progress-template", "postprocess:FETCHY_PROCESS:$id")
            val response = spare?.let { ready ->
                warm.run(ready, req.buildCommand(), callback?.let { report -> { line: String ->
                    if (line.startsWith("ERROR:")) lastError.set(line.take(4096))
                    if (a.canceled.get()) destroy(processId) else report(-1f, -1L, line)
                } })
            } ?: run {
                checkCanceled(a)
                if (timedOut.get()) throw IOException("Media analysis timed out")
                a.processId = id
                YoutubeDL.execute(req, id, callback != null) { p, eta, line ->
                    // With redirected stderr the wrapper can throw an empty message.
                    // Keep only the last error for classification/expiry retry; never log raw extractor output.
                    if (line.startsWith("ERROR:")) lastError.set(line.take(4096))
                    if (a.canceled.get()) destroy(id) else callback?.invoke(p, eta, line)
                }
            }
            Log.i("FetchyEngine", "finished warm=${spare != null} waitedMs=${startedAt - calledAt} elapsedMs=${SystemClock.elapsedRealtime() - startedAt} bytes=${response.out.length}")
            checkCanceled(a)
            if (timedOut.get()) throw IOException("Media analysis timed out")
            return response
        } catch (e: Exception) {
            if (timedOut.get() && !a.canceled.get()) throw IOException("Media analysis timed out")
            if (e.message.isNullOrBlank() && lastError.get().isNotEmpty()) throw IOException(lastError.get())
            throw e
        } finally { done.set(true); watcher.interrupt(); a.processId = null; cookie?.delete(); spare?.process?.destroy(); warm.prepare() }
    }

    fun reserve(id: String) { check(active.putIfAbsent(id, Active()) == null) { "Job is already reserved" } }
    fun discardReservation(id: String) { active[id]?.takeIf { !it.started.get() }?.let { active.remove(id, it) } }

    fun cancel(id: String) {
        active[id]?.let { it.canceled.set(true); it.connection?.disconnect(); it.ranges.forEach(HttpURLConnection::disconnect); it.nativeProcess?.destroy(); it.processId?.let(::destroy) }
    }

    private fun destroy(id: String) {
        // The wrapper's pstree shell command uses a job ID and is unreliable on Android.
        // /proc identifies only our uniquely tagged command, then kills descendants first.
        runCatching {
            val processes = File("/proc").listFiles()?.mapNotNull { dir ->
                val pid = dir.name.toIntOrNull() ?: return@mapNotNull null
                val stat = runCatching { File(dir, "stat").readText() }.getOrNull() ?: return@mapNotNull null
                val parent = stat.substringAfterLast(") ").split(' ').getOrNull(1)?.toIntOrNull() ?: return@mapNotNull null
                Triple(pid, parent, runCatching { File(dir, "cmdline").readText() }.getOrDefault(""))
            } ?: emptyList()
            fun killTree(pid: Int) {
                processes.filter { it.second == pid }.forEach { killTree(it.first) }
                android.os.Process.killProcess(pid)
            }
            processes.filter { it.third.split('\u0000').contains("postprocess:FETCHY_PROCESS:$id") }.forEach { killTree(it.first) }
        }
        YoutubeDL.destroyProcessById(id)
    }

    private fun downloadSources(selection: JSONObject, dir: File, a: Active, settings: JSONObject, progress: (String, Int, Long, Long) -> Unit): File {
        val sources = selection.optJSONArray("directSources") ?: return if (selection.has("rangeSize")) ranged(listOf(selection to dir), a, progress).single() else direct(selection, dir, a, progress)
        require(sources.length() == 2 && selection.optBoolean("needsMerge") && selection.getString("kind") == "video") { "Invalid selected stream pair" }
        require(sources.getJSONObject(0).getString("kind") == "video" && sources.getJSONObject(1).getString("kind") == "audio") { "Invalid selected stream types" }
        val rows = (0 until sources.length()).map { sources.getJSONObject(it) }
        val total = if (rows.all { it.optLong("sizeBytes") > 0 }) rows.sumOf { it.getLong("sizeBytes") } else -1L
        var downloaded = 0L
        val folders = rows.indices.map { File(dir, "streams/$it").apply { check(isDirectory || mkdirs()) } }
        val files = if (rows.all { it.has("rangeSize") }) ranged(rows.zip(folders), a, progress) else rows.mapIndexed { index, source ->
            direct(source, folders[index], a) { _, _, bytes, _ ->
                val sum = downloaded + bytes
                progress("running", if (total > 0) (sum * 100 / total).toInt().coerceIn(0, 99) else -1, sum, total)
            }.also { downloaded += it.length() }
        }
        checkCanceled(a)
        initialize()
        val ext = selection.getString("ext")
        require(ext in setOf("mp4", "mkv", "webm")) { "Invalid selected merge container" }
        val bytes = files.sumOf { it.length() }
        progress("merging", 98, bytes, bytes)
        // Merge straight into the container to be saved; finish() would otherwise rewrite the whole file again.
        val wanted = settings.optString("videoFormat", "mp4").takeIf { it in setOf("mp4", "mkv", "webm") }
        val output = listOfNotNull(wanted, ext).distinct().map { File(dir, "media.$it") }.firstOrNull { target ->
            native("libffmpeg.so", listOf("-v", "error", "-nostdin", "-y", "-i", files[0].absolutePath,
                "-i", files[1].absolutePath, "-map", "0:v:0", "-map", "1:a:0", "-c", "copy", target.absolutePath), a, 3600000).first == 0
        } ?: throw IOException("Selected media stream merge failed")
        Log.i("FetchyDownload", "resolved_http_streams_merged")
        return output
    }

    private class Expired : IOException("Media link expired")

    private fun stopRanges(pool: java.util.concurrent.ExecutorService, a: Active) {
        pool.shutdownNow(); a.ranges.forEach { it.disconnect() }
        // Runs after cancellation too, when this thread may already be interrupted.
        val interrupted = Thread.interrupted()
        try { pool.awaitTermination(5, TimeUnit.SECONDS) } finally { if (interrupted) Thread.currentThread().interrupt() }
    }

    /** Downloads files of known size as parallel ranges. Finished ranges survive a pause or restart. */
    private fun ranged(rows: List<Pair<JSONObject, File>>, a: Active, progress: (String, Int, Long, Long) -> Unit): List<File> {
        class Part(val file: Int, val index: Int, val start: Long, val end: Long)
        class Target(val source: JSONObject, val output: File) {
            val partial = File(output.path + ".part"); val meta = File(output.path + ".ranges.json")
            val url: String = source.getString("directUrl"); val size = source.getLong("rangeSize")
            val finished: MutableSet<Int> = ConcurrentHashMap.newKeySet()
            fun save() = synchronized(this) { meta.writeText(JSONObject().put("url", url).put("size", size).put("done", JSONArray(finished.toList())).toString()) }
        }
        val targets = rows.map { (source, dir) ->
            val ext = source.optString("sourceExt", source.getString("ext")); require(ext in MEDIA_EXTENSIONS) { "Unsupported direct media extension" }
            Target(source, File(dir, "media.$ext"))
        }
        val parts = targets.flatMapIndexed { file, target ->
            if (target.output.isFile && target.output.length() == target.size && !target.meta.exists()) return@flatMapIndexed emptyList<Part>()
            checkedUrl(target.url)
            val old = runCatching { JSONObject(target.meta.readText()) }.getOrNull()
            if (old != null && old.optString("url") == target.url && old.optLong("size") == target.size && target.partial.length() == target.size)
                old.getJSONArray("done").let { done -> for (i in 0 until done.length()) target.finished.add(done.getInt(i)) }
            else java.io.RandomAccessFile(target.partial, "rw").use { it.setLength(0); it.setLength(target.size) }
            target.save()
            (0L until target.size step RANGE_BYTES).mapIndexed { index, start -> Part(file, index, start, minOf(start + RANGE_BYTES, target.size) - 1) }
        }
        val total = targets.sumOf { it.size }
        val waiting = parts.filter { it.index !in targets[it.file].finished }
        val bytes = AtomicLong(total - waiting.sumOf { it.end - it.start + 1 })
        fun fetch(part: Part) {
            val target = targets[part.file]
            var got = 0L
            for (attempt in 0..2) {
                checkCanceled(a)
                var complete = false
                var conn: HttpURLConnection? = null
                try {
                    val from = part.start + got
                    conn = connect(target.url, JSONObject((target.source.optJSONObject("headers") ?: JSONObject()).toString()).put("Range", "bytes=$from-${part.end}"), a)
                    a.ranges.add(conn)
                    // Any other answer means this link no longer serves the file we measured: ask for a new one.
                    if (conn.responseCode != 206 || conn.getHeaderField("Content-Range") != "bytes $from-${part.end}/${target.size}") throw Expired()
                    conn.inputStream.use { input -> java.io.RandomAccessFile(target.partial, "rw").use { out ->
                        out.seek(from)
                        val buffer = ByteArray(65536)
                        while (true) {
                            checkCanceled(a); val n = input.read(buffer); if (n < 0) break
                            if (part.start + got + n > part.end + 1) throw IOException("Invalid partial response")
                            out.write(buffer, 0, n); got += n
                            val sum = bytes.addAndGet(n.toLong())
                            synchronized(targets) { progress("running", (sum * 100 / total).toInt().coerceIn(0, 99), sum, total) }
                        }
                    } }
                    if (got != part.end - part.start + 1) throw IOException("Incomplete media response; partial file retained")
                    target.finished.add(part.index); target.save()
                    complete = true
                    return
                } catch (e: Expired) { throw e }
                catch (e: IOException) { checkCanceled(a); if (attempt == 2) throw e }
                finally { conn?.let { a.ranges.remove(it); if (!complete) it.disconnect() } } // A finished one is reused.
            }
        }
        val pool = Executors.newFixedThreadPool(RANGE_CONNECTIONS)
        try {
            val results = waiting.map { part -> pool.submit { fetch(part) } }
            for (result in results) try { result.get() }
                catch (e: java.util.concurrent.ExecutionException) { throw e.cause as? Exception ?: e }
        } catch (e: Expired) {
            // A preallocated file looks complete to yt-dlp's --continue, so it must not outlive its link.
            stopRanges(pool, a); targets.forEach { it.partial.delete(); it.meta.delete() }
            throw e
        } finally { stopRanges(pool, a) }
        checkCanceled(a)
        return targets.map { target ->
            if (target.meta.exists()) {
                verify(target.partial.inputStream().use { it.readBytesLimited() }, "", target.source.optString("inputKind", target.source.getString("kind")))
                if (!target.partial.renameTo(target.output)) throw IOException("Cannot finalize media file")
                target.meta.delete()
            }
            target.output
        }.also { progress("saving", 99, total, total) }
    }

    private fun direct(s: JSONObject, dir: File, a: Active, progress: (String, Int, Long, Long) -> Unit): File {
        val ext = s.optString("sourceExt", s.getString("ext")); require(ext in MEDIA_EXTENSIONS) { "Unsupported direct media extension" }
        val partial = File(dir, "media.$ext.part")
        val output = File(dir, "media.$ext")
        val meta = File(dir, "media.$ext.resume.json")
        if (output.isFile && output.length() > 0 && !meta.exists()) {
            progress("saving", 99, output.length(), output.length())
            return output
        }
        val url = s.getString("directUrl")
        if (originalInstagram(url) != null) checkedUrl(url)
        val old = runCatching { JSONObject(meta.readText()) }.getOrNull()
        val offset = if (old != null && old.optString("url") == url && old.optString("etag").isNotEmpty() && !old.optString("etag").startsWith("W/")) partial.length() else 0L
        val headers = JSONObject((s.optJSONObject("headers") ?: JSONObject()).toString())
        if (offset > 0) { headers.put("Range", "bytes=$offset-").put("If-Range", old!!.getString("etag")) }
        val conn = connect(url, headers, a)
        try {
            val code = conn.responseCode
            if (code in setOf(401, 403, 404, 410)) throw Expired()
            if (code != 200 && code != 206) throw IOException("Media HTTP request failed ($code)")
            val etag = conn.getHeaderField("ETag") ?: ""
            var total = conn.contentLengthLong
            val append = code == 206 && offset > 0
            if (code == 206) {
                val match = Regex("bytes (\\d+)-(\\d+)/(\\d+)").matchEntire(conn.getHeaderField("Content-Range") ?: "")
                    ?: throw IOException("Invalid partial response")
                val start = match.groupValues[1].toLong(); val end = match.groupValues[2].toLong(); total = match.groupValues[3].toLong()
                require(start == offset && end >= start && end < total && (conn.contentLengthLong < 0 || conn.contentLengthLong == end - start + 1)) { "Invalid resume range" }
                if (append) require(etag.isNotEmpty() && etag == old!!.optString("etag")) { "Media changed during resume" }
            }
            if (!append) partial.outputStream().close()
            meta.writeText(JSONObject().put("url", url).put("etag", etag).toString())
            val type = conn.contentType ?: ""
            if (type.contains("html", true) || type.contains("json", true)) throw IOException("Server returned a page instead of media")
            var bytes = if (append) offset else 0L
            conn.inputStream.use { input ->
                java.io.FileOutputStream(partial, append).use { out ->
                    val buffer = ByteArray(65536)
                    var first = true
                    while (true) {
                        checkCanceled(a); val n = input.read(buffer); if (n < 0) break
                        if (first && !append && n >= 16) verify(buffer.copyOf(n.coerceAtMost(512)), type, s.optString("inputKind", s.getString("kind")))
                        first = false; out.write(buffer, 0, n); bytes += n
                        progress("running", if (total > 0) (bytes * 100 / total).toInt().coerceIn(0, 99) else -1, bytes, total)
                    }
                    out.fd.sync()
                }
            }
            checkCanceled(a)
            if (total >= 0 && bytes != total) throw IOException("Incomplete media response; partial file retained")
            verify(partial.inputStream().use { it.readBytesLimited() }, type, s.optString("inputKind", s.getString("kind")))
            progress("saving", 99, bytes, bytes)
            if (!partial.renameTo(output)) throw IOException("Cannot finalize media file")
            meta.delete(); progress("saving", 99, bytes, bytes); return output
        } finally { conn.disconnect(); a.connection = null }
    }

    /** Output conversion preserves the exact downloaded streams; no quality fallback. */
    private fun finish(source: File, selection: JSONObject, settings: JSONObject, a: Active,
                       progress: (String, Int, Long, Long) -> Unit, job: JSONObject): File {
        initialize()
        var file = source
        val expected = selection.getString("kind")
        if (expected == "video") {
            val ext = settings.optString("videoFormat", "mp4")
            require(ext in setOf("mp4", "mkv", "webm")) { "Unsupported video container" }
            if (file.extension != ext) {
                progress("merging", 95, file.length(), file.length())
                val target = File(file.parentFile, "converted.$ext")
                val prefix = listOf("-v", "error", "-nostdin", "-y", "-i", file.absolutePath, "-map", "0:v:0", "-map", "0:a:0?")
                val remux = native("libffmpeg.so", prefix + listOf("-c", "copy", target.absolutePath), a, 3600000)
                if (remux.first != 0) {
                    checkCanceled(a)
                    progress("converting", 95, file.length(), file.length())
                    val codecs = if (ext == "webm") listOf("-c:v", "libvpx-vp9", "-c:a", "libopus") else listOf("-c:v", "libx264", "-c:a", "aac")
                    if (native("libffmpeg.so", prefix + codecs + listOf(target.absolutePath), a, 3600000).first != 0) throw IOException("Video conversion failed")
                }
                file = target
            }
        }
        if (expected == "audio" && selection.optBoolean("extractAudio") &&
            (selection.optString("inputKind") == "video" || file.extension != selection.getString("ext"))) {
            val ext = selection.getString("ext")
            val codec = when (ext) { "m4a" -> "aac"; "mp3" -> "libmp3lame"; "opus" -> "libopus"; else -> error("Unsupported audio conversion") }
            val target = File(file.parentFile, "converted.$ext")
            progress("converting", 95, file.length(), file.length())
            if (native("libffmpeg.so", listOf("-v", "error", "-nostdin", "-y", "-i", file.absolutePath,
                    "-map", "0:a:0", "-vn", "-c:a", codec, target.absolutePath), a, 3600000).first != 0)
                throw IOException("Audio conversion failed; source has no supported audio track")
            file = target
        }
        checkCanceled(a)
        progress("saving", 99, file.length(), file.length())
        if (expected == "audio" && (settings.optBoolean("audioMetadata", true) || settings.optBoolean("audioCover", true))) {
            try { file = MediaExtras(this).audio(file, job, a, progress) }
            catch (_: Exception) {
                checkCanceled(a)
                val warnings = job.optJSONArray("warnings") ?: JSONArray().also { job.put("warnings", it) }
                warnings.put("오디오 정보를 적용하지 못했습니다. 원본 오디오는 저장합니다.")
            }
        }
        val probe = native("libffprobe.so", listOf("-v", "error", "-show_streams", "-show_format", "-of", "json", file.absolutePath), a, 120000)
        if (probe.first != 0) throw IOException("Media stream validation failed")
        val info = JSONObject(probe.second)
        val streams = info.optJSONArray("streams") ?: throw IOException("Media has no streams")
        val rows = (0 until streams.length()).map { streams.getJSONObject(it) }
        val video = rows.firstOrNull { it.optString("codec_type") == "video" }
        val metadata = JSONObject().put("duration", info.optJSONObject("format")?.optDouble("duration", 0.0) ?: 0.0)
        val tags = info.optJSONObject("format")?.optJSONObject("tags")
        val audioTags = rows.firstOrNull { it.optString("codec_type") == "audio" }?.optJSONObject("tags")
        for (key in listOf("title", "artist", "album")) (tags?.optString(key)?.takeIf { it.isNotBlank() } ?: audioTags?.optString(key)?.takeIf { it.isNotBlank() })?.let { metadata.put(key, it) }
        video?.let { metadata.put("width", it.optInt("width")).put("height", it.optInt("height"))
            val rate = it.optString("avg_frame_rate").split('/')
            val fps = if (rate.size == 2) (rate[0].toDoubleOrNull() ?: 0.0) / (rate[1].toDoubleOrNull() ?: 0.0) else 0.0
            if (fps.isFinite() && fps > 0) metadata.put("fps", fps)
        }
        selection.put("mediaMetadata", metadata)
        val hasAudio = rows.any { it.optString("codec_type") == "audio" }
        val videos = rows.filter { it.optString("codec_type") == "video" }
        val moving = videos.any { it.optJSONObject("disposition")?.optInt("attached_pic", 0) != 1 }
        val containers = info.optJSONObject("format")?.optString("format_name").orEmpty().split(',').toSet()
        val still = containers.any { it in setOf("apng", "avif", "gif", "heif", "image2", "image2pipe", "jpeg_pipe", "png_pipe", "webp_pipe") }
        require(when (expected) {
            "audio" -> hasAudio && !moving
            "image" -> videos.any { it.optString("codec_name") in setOf("mjpeg", "png", "webp", "gif", "av1", "hevc") } && !hasAudio
            "video" -> moving && !still && (!selection.optBoolean("needsMerge") || hasAudio)
            else -> false
        }) { "Completed media does not contain the selected streams" }
        // Same whole-file packet integrity check used by Morit, plus a short decode, reading the file once.
        val streamsOnly = listOf("-map", "0:v:0?", "-map", "0:a:0?")
        val integrity = listOf("-v", "error", "-nostdin", "-xerror", "-i", file.absolutePath) +
            streamsOnly + listOf("-c", "copy", "-f", "null", "-") + listOf("-t", "3") + streamsOnly + listOf("-f", "null", "-")
        if (native("libffmpeg.so", integrity, a, 120000).first != 0) throw IOException("Media integrity validation failed")
        checkCanceled(a)
        progress("saving", 99, file.length(), file.length())
        return file
    }

    internal fun native(binary: String, args: List<String>, a: Active, timeoutMs: Long): Pair<Int, String> {
        checkCanceled(a)
        val executable = File(context.applicationInfo.nativeLibraryDir, binary)
        require(executable.canExecute()) { "Bundled media validation executable is missing" }
        val builder = ProcessBuilder(listOf(executable.absolutePath) + args).redirectErrorStream(true)
        val root = File(context.noBackupFilesDir, "youtubedl-android/packages")
        builder.environment()["LD_LIBRARY_PATH"] = listOf("ffmpeg", "python").joinToString(":") { File(root, "$it/usr/lib").absolutePath }
        val process = builder.start()
        a.nativeProcess = process
        val output = java.io.ByteArrayOutputStream()
        val reader = Thread {
            runCatching { process.inputStream.use { input ->
                val buffer = ByteArray(8192)
                while (true) { val n = input.read(buffer); if (n < 0) break; synchronized(output) {
                    val keep = n.coerceAtMost((1024 * 1024 - output.size()).coerceAtLeast(0)); output.write(buffer, 0, keep)
                } }
            } }
        }.apply { isDaemon = true; start() }
        val start = android.os.SystemClock.elapsedRealtime()
        try {
            while (true) {
                checkCanceled(a)
                val code = try { process.exitValue() } catch (_: IllegalThreadStateException) { null }
                if (code != null) { reader.join(2000); return code to synchronized(output) { output.toString("UTF-8") } }
                if (android.os.SystemClock.elapsedRealtime() - start > timeoutMs) throw IOException("Media processing timed out")
                Thread.sleep(15)
            }
        } finally { process.destroy(); a.nativeProcess = null; reader.join(1000) }
    }

    internal fun connect(raw: String, supplied: JSONObject, a: Active, timeoutMs: Int = 20000): HttpURLConnection {
        var uri = checkedUrl(raw)
        val headers = mutableMapOf<String, String>()
        supplied.keys().forEach { key ->
            val value = supplied.optString(key)
            require(!key.contains('\r') && !key.contains('\n') && !value.contains('\r') && !value.contains('\n')) { "Invalid media headers" }
            if (key.lowercase() !in setOf("host", "content-length", "connection")) headers[key] = value
        }
        var retried = false
        var hop = 0
        while (hop <= 5) {
            checkCanceled(a)
            val conn = uri.toURL().openConnection() as HttpURLConnection
            conn.instanceFollowRedirects = false; conn.connectTimeout = timeoutMs; conn.readTimeout = timeoutMs
            conn.setRequestProperty("Accept-Encoding", "identity")
            headers.forEach { (k, v) -> conn.setRequestProperty(k, v) }; a.connection = conn
            try {
                checkCanceled(a)
                if (conn.responseCode !in setOf(301, 302, 303, 307, 308)) return conn
                if (hop == 5) throw IOException("Too many media redirects")
                val next = checkedUrl(uri.resolve(conn.getHeaderField("Location") ?: throw IOException("Missing redirect location")).toString())
                if (!uri.host.equals(next.host, true) || uri.port != next.port || uri.scheme != next.scheme) {
                    headers.keys.removeAll { it.equals("Authorization", true) || it.equals("Cookie", true) || it.equals("Proxy-Authorization", true) }
                }
                if (originalInstagram(raw) != null && originalInstagram(next.toString()) == null) throw IOException("Instagram redirect is not an original image")
                uri = next
            } catch (e: Exception) {
                conn.disconnect()
                // Phones often lose the first attempt while switching networks or between IPv6 and IPv4.
                if (retried || (e !is java.net.ConnectException && e !is java.net.NoRouteToHostException)) throw e
                retried = true
                checkCanceled(a); Thread.sleep(300)
                continue
            }
            conn.disconnect()
            hop++
        }
        throw IOException("Too many media redirects")
    }

    internal fun checkedUrl(raw: String): URI {
        val uri = try { URI(raw) } catch (_: Exception) { throw IOException("Invalid media URL") }
        require(uri.scheme?.lowercase() in setOf("http", "https") && !uri.host.isNullOrEmpty() && uri.rawUserInfo == null) { "Only HTTP(S) URLs without credentials are supported" }
        require(uri.port in listOf(-1, 80, 443)) { "Unsupported URL port" }
        val addresses = InetAddress.getAllByName(uri.host)
        require(addresses.isNotEmpty() && addresses.none(::isLocalAddress)) { "Local and private network URLs are not supported" }
        return uri
    }

    private fun instagramMediaUri(raw: String): URI {
        val url = URI(raw)
        require(url.scheme == "https" && url.rawUserInfo == null && url.port in listOf(-1, 443) &&
            (url.host.orEmpty().endsWith(".cdninstagram.com") || url.host.orEmpty().matches(Regex("instagram\\.[a-z0-9-]+\\.fna\\.fbcdn\\.net")))) { "Invalid Instagram media host" }
        return url
    }

    private fun originalInstagram(raw: String): String? = runCatching {
        val u = URI(raw); val q = query(u)
        require(u.scheme == "https" && u.rawUserInfo == null && u.port in listOf(-1, 443) &&
            u.host.matches(Regex("instagram\\.[a-z0-9-]+\\.fna\\.fbcdn\\.net|scontent(?:-[a-z0-9-]+)?\\.cdninstagram\\.com")) && extension(u.path) in setOf("jpg", "jpeg", "png", "webp"))
        require(listOf("oh", "oe", "ig_cache_key").all { !q[it].isNullOrEmpty() })
        q["stp"]?.takeIf { it.isNotEmpty() }?.let {
            require(it.matches(Regex("dst-(?:jpg|webp)(?:_[a-z0-9.]+)*")) && !Regex("(?:^|_)(?:c\\d|[sp]\\d+x\\d+)").containsMatchIn(it))
        }
        raw.substringBefore('#')
    }.getOrNull()
    private fun query(u: URI): Map<String, String> {
        val pairs = u.rawQuery?.split('&')?.map { p ->
            URLDecoder.decode(p.substringBefore('='), "UTF-8") to URLDecoder.decode(p.substringAfter('=', ""), "UTF-8")
        } ?: emptyList()
        require(pairs.map { it.first }.distinct().size == pairs.size) { "Duplicate query keys" }
        return pairs.toMap()
    }

    fun mime(file: File, kind: String): String = when (file.extension.lowercase()) {
        "webm" -> if (kind == "audio") "audio/webm" else "video/webm"
        "m4a" -> "audio/mp4"; "opus" -> "audio/ogg"; "mkv" -> "video/x-matroska"
        else -> MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase()) ?: when (kind) {
            "image" -> "image/jpeg"; "audio" -> "audio/mpeg"; "video" -> "video/mp4"; else -> "application/octet-stream"
        }
    }
    private fun java.io.InputStream.readBytesLimited(): ByteArray {
        val buffer = ByteArray(512)
        var count = 0
        while (count < buffer.size) { val n = read(buffer, count, buffer.size - count); if (n < 0) break; count += n }
        return buffer.copyOf(count)
    }
    private fun verify(b: ByteArray, type: String, kind: String) {
        require(b.isNotEmpty()) { "Empty media response" }
        val text = b.toString(Charsets.UTF_8).trimStart().lowercase()
        require(!type.contains("html", true) && !type.contains("json", true) && !text.startsWith("<") && !text.startsWith("{") && !text.startsWith("[")) { "Server returned a page instead of media" }
        fun at(offset: Int, value: String) = b.size >= offset + value.length && String(b, offset, value.length, Charsets.ISO_8859_1) == value
        val image = (b.size >= 3 && b[0] == 0xff.toByte() && b[1] == 0xd8.toByte() && b[2] == 0xff.toByte()) ||
            (b.size >= 8 && b[0] == 0x89.toByte() && at(1, "PNG\r\n\u001a\n")) || at(0, "GIF8") || (at(0, "RIFF") && at(8, "WEBP")) ||
            (at(4, "ftyp") && (at(8, "avif") || at(8, "heic") || at(8, "mif1")))
        val media = at(4, "ftyp") || at(0, "OggS") || at(0, "ID3") || at(0, "fLaC") || (at(0, "RIFF") && (at(8, "WAVE") || at(8, "AVI "))) ||
            (b.size >= 4 && b[0] == 0x1a.toByte() && b[1] == 0x45.toByte() && b[2] == 0xdf.toByte() && b[3] == 0xa3.toByte()) ||
            (b.size >= 2 && b[0] == 0xff.toByte() && (b[1].toInt() and 0xe0) == 0xe0) || (b.size >= 189 && b[0] == 0x47.toByte() && b[188] == 0x47.toByte())
        require(if (kind == "image") image else media) { "Unrecognized media signature" }
        val base = type.substringBefore(';').lowercase()
        require(base.isEmpty() || base in setOf("application/octet-stream", "binary/octet-stream", "application/ogg") || base.startsWith("$kind/") || (kind == "audio" && base == "video/mp4")) { "Unexpected media content type" }
    }
    internal fun checkCanceled(a: Active) { if (a.canceled.get() || Thread.currentThread().isInterrupted) throw DownloadFailure(FailureKind.CANCELED) }
    private fun safeError(e: Exception, a: Active?): IOException = DownloadFailure(
        if (a?.canceled?.get() == true || e is YoutubeDL.CanceledException || e is InterruptedException) FailureKind.CANCELED else FailureKind.from(e), e)
    private fun publicHeaders(input: JSONObject?): JSONObject {
        val output = JSONObject()
        input?.keys()?.forEach { key ->
            if (key.lowercase() in setOf("user-agent", "referer", "accept", "origin")) output.put(key, input.getString(key))
        }
        return output
    }
    private fun extension(path: String) = path.substringAfterLast('.', "").lowercase()
    private fun kind(ext: String) = when (ext) { in IMAGE_EXTENSIONS -> "image"; in setOf("mp3", "m4a", "opus", "ogg", "wav", "flac", "aac") -> "audio"; else -> "video" }
    private fun format(id: String, label: String, ext: String, kind: String, height: Int, size: Long, merge: Boolean) =
        JSONObject().put("id", id).put("label", label).put("ext", ext).put("kind", kind).put("height", height).put("sizeBytes", size.coerceAtLeast(0)).put("needsMerge", merge)
    private fun result(url: String, platform: String, title: String, assets: JSONArray) = JSONObject().put("sourceUrl", url).put("platform", platform).put("title", title).put("assets", assets)

    companion object {
        private val INIT_LOCK = Any()
        private val INFO_LOCK = Any()
        // First checks measured about 20 seconds on a real phone; 30 left no room for a slow start or connection.
        private const val ANALYSIS_LIMIT_MS = 90000L
        /** How long an Instagram video waits for its better formats before the embedded one is shown. */
        private const val INSTAGRAM_WAIT_MS = 2500L
        private const val X_HEAD_START_MS = 800L
        private const val X_PREFERRED_MS = 1800L
        private const val X_LOOKUP_LIMIT_MS = 6000L
        private const val RANGE_BYTES = 4194304L
        private const val RANGE_CONNECTIONS = 4
    }
}
