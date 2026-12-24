package com.luverse.fetchy

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.net.http.SslError
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.View
import android.webkit.*
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/** Cookies a site sets only for a signed-in account. Sites missing here can only be checked by asking them. */
private val SESSION_COOKIES = mapOf(
    "instagram" to listOf("sessionid"), "threads" to listOf("sessionid"), "tiktok" to listOf("sessionid"), "douyin" to listOf("sessionid"),
    "x" to listOf("auth_token"), "facebook" to listOf("c_user", "xs"), "youtube" to listOf("LOGIN_INFO"), "reddit" to listOf("reddit_session"),
    "pinterest" to listOf("_auth"), "twitch" to listOf("auth-token"), "bilibili" to listOf("SESSDATA"), "naver" to listOf("NID_AUT", "NID_SES"),
    "soop" to listOf("AuthTicket"), "vk" to listOf("remixsid"), "ok" to listOf("AUTHCODE"), "soundcloud" to listOf("oauth_token"),
    "vimeo" to listOf("is_logged_in"), "bandcamp" to listOf("js_logged_in"),
)

/** Null when [platform] has no known session cookie; otherwise their values, or an empty string when signed out. */
internal fun sessionMarker(platform: String, headers: List<String>): String? {
    val names = SESSION_COOKIES[platform] ?: return null
    // A site may keep one empty or zeroed cookie per host after signing out, so every host is looked at.
    val found = names.map { name ->
        headers.asSequence().flatMap { it.splitToSequence(';') }.map { it.trim() }.filter { it.startsWith("$name=") }
            .map { it.substringAfter('=').trim('"') }.firstOrNull { it.isNotBlank() && it != "0" && it != "deleted" } ?: return ""
    }
    return found.joinToString("|")
}

internal class LoginViewFactory(private val messenger: BinaryMessenger) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val options = args as? Map<*, *>
        return LoginView(context, MethodChannel(messenger, "com.luverse.fetchy/login/$viewId"),
            CookieVault.platformId(options?.get("platform")?.toString().orEmpty()), options?.get("fresh") == true)
    }
}

/** The site's own sign-in page. Nothing is injected; only the site's cookies are read, to notice that signing in is done. */
@SuppressLint("SetJavaScriptEnabled")
private class LoginView(context: Context, private val channel: MethodChannel, private val platform: String, fresh: Boolean) : PlatformView {
    private val web = WebView(context)
    private val handler = Handler(Looper.getMainLooper())
    // Google finishes a sign-in by passing through its page for the person's country.
    private val googleSignIn = Regex("accounts\\.google\\.(com?\\.)?[a-z]{2}")
    private var loading = true
    private var failed = false
    private var refused = false
    private var triedFront = false
    private var lastMarker = ""
    private val watch = object : Runnable {
        override fun run() {
            val marker = sessionMarker(platform, CookieVault.browserCookies(platform)).orEmpty()
            if (marker.isNotEmpty() && marker != lastMarker) channel.invokeMethod("session", null)
            lastMarker = marker
            handler.postDelayed(this, 1000)
        }
    }

    init {
        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            if (Build.VERSION.SDK_INT >= 26) safeBrowsingEnabled = true
        }
        CookieManager.getInstance().setAcceptCookie(true)
        CookieManager.getInstance().setAcceptThirdPartyCookies(web, false)
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                // Human checks run in frames from other hosts; only the page itself has to stay on the site.
                if (!request.isForMainFrame || permitted(request.url)) return false
                channel.invokeMethod("blocked", null)
                return true
            }
            @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
            override fun shouldOverrideUrlLoading(view: WebView, url: String) = !permitted(Uri.parse(url))
            override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
                loading = true
                failed = false
                refused = false
                if (!permitted(Uri.parse(url))) {
                    view.stopLoading()
                    channel.invokeMethod("blocked", null)
                } else report(url)
            }
            override fun onPageCommitVisible(view: WebView, url: String) { loading = false; failed = failed || refused; report(url) }
            override fun onPageFinished(view: WebView, url: String) { loading = false; report(url) }
            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) { loading = false; failed = true; report(request.url.toString()) }
            }
            override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
                if (!request.isForMainFrame || response.statusCode < 400) return
                // A site that is turning visitors away often still opens its front page, which leads to the same form.
                if (!triedFront && request.url.toString() == CookieVault.signInUrl(platform)) {
                    triedFront = true
                    this@LoginView.handler.post { web.loadUrl(CookieVault.loginUrl(platform)) }
                } else if (response.statusCode == 429 || response.statusCode >= 500) {
                    refused = true; loading = false; failed = true; report(request.url.toString())
                }
            }
            override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
                handler.cancel()
                loading = false; failed = true; report(view.url.orEmpty())
            }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "back" -> { val back = web.canGoBack(); if (back) web.goBack(); result.success(back) }
                "reload" -> { triedFront = false; if (web.url.isNullOrBlank()) open() else web.reload(); result.success(null) }
                else -> result.notImplemented()
            }
        }
        if (fresh) CookieVault.clearBrowser(platform)
        open()
        handler.postDelayed(watch, 500)
    }

    private fun open() = web.loadUrl(CookieVault.signInUrl(platform))
    private fun permitted(uri: Uri) = uri.scheme == "https" && uri.userInfo == null && uri.port in listOf(-1, 443) &&
        uri.host?.let { CookieVault.allowed(platform, it) || (platform == "youtube" && it.matches(googleSignIn)) } == true
    private fun report(url: String) = channel.invokeMethod("page", mapOf("host" to Uri.parse(url).host, "loading" to loading, "failed" to failed))

    override fun getView(): View = web
    override fun dispose() {
        handler.removeCallbacksAndMessages(null)
        channel.setMethodCallHandler(null)
        web.stopLoading()
        web.webViewClient = WebViewClient()
        web.destroy()
    }
}
