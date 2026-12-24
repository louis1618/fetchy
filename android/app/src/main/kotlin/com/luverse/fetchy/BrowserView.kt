package com.luverse.fetchy

import android.content.Context
import android.graphics.Bitmap
import android.os.Build
import android.view.View
import android.webkit.SslErrorHandler
import android.net.http.SslError
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.net.URI
import java.net.URLDecoder

private val instagramHosts = setOf("instagram.com", "www.instagram.com", "m.instagram.com")
private val pinterestHosts = setOf(
    "pinterest.com", "www.pinterest.com", "pinterest.co.kr", "www.pinterest.co.kr",
    "pinterest.jp", "www.pinterest.jp", "pinterest.co.uk", "www.pinterest.co.uk",
)
private val instagramPost = Regex("^/(?:[A-Za-z0-9_.]+/)?(?:p|reel|reels|tv)/([A-Za-z0-9_-]+)/?$")
private val pinterestPin = Regex("^/pin/([0-9]+)/?$")

internal fun browserPage(value: String): URI? {
    val uri = runCatching { URI(value) }.getOrNull() ?: return null
    return uri.takeIf {
        it.scheme == "https" && it.rawUserInfo == null && it.port in listOf(-1, 443) &&
            it.host?.lowercase() in instagramHosts + pinterestHosts
    }
}

internal fun browserPost(value: String): String? {
    val uri = browserPage(value) ?: return null
    return if (uri.host.lowercase() in instagramHosts) {
        instagramPost.matchEntire(uri.rawPath.orEmpty())?.let { "https://www.instagram.com/p/${it.groupValues[1]}/" }
    } else {
        pinterestPin.matchEntire(uri.rawPath.orEmpty())?.let { "https://www.pinterest.com/pin/${it.groupValues[1]}/" }
    }
}

internal fun browserLoginReturn(value: String, requestedPost: String?): String? {
    val uri = browserPage(value) ?: return null
    if (requestedPost == null || uri.host.lowercase() !in instagramHosts ||
        uri.rawPath.orEmpty().trimEnd('/') != "/accounts/login") return null
    val encoded = uri.rawQuery.orEmpty().split('&').firstOrNull { it.startsWith("next=") }
        ?.substringAfter('=') ?: return null
    val next = runCatching { uri.resolve(URLDecoder.decode(encoded, "UTF-8")) }.getOrNull()
    return requestedPost.takeIf { next != null && browserPost(next.toString()) == it }
}

internal class BrowserViewFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        BrowserView(context, MethodChannel(messenger, "com.luverse.fetchy/browser/$viewId"))
}

private class BrowserView(context: Context, private val channel: MethodChannel) : PlatformView {
    private val web = WebView(context)
    private var loading = false
    private var failed = false
    private var requestedPost: String? = null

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
        android.webkit.CookieManager.getInstance().setAcceptThirdPartyCookies(web, false)
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                if (!request.isForMainFrame) return false
                val target = request.url.toString()
                if (browserPage(target) != null) return false
                if (request.hasGesture() && request.url.scheme in setOf("https", "http")) {
                    channel.invokeMethod("external", target)
                }
                return true
            }

            @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
            override fun shouldOverrideUrlLoading(view: WebView, url: String): Boolean =
                browserPage(url) == null

            override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
                loading = true
                failed = false
                requestedPost = browserPost(url) ?: browserLoginReturn(url, requestedPost)
                if (browserPage(url) == null) {
                    view.stopLoading()
                    failed = true
                }
                report(url)
            }

            override fun doUpdateVisitedHistory(view: WebView, url: String, isReload: Boolean) {
                requestedPost = browserPost(url) ?: browserLoginReturn(url, requestedPost)
                report(url)
            }

            override fun onPageCommitVisible(view: WebView, url: String) {
                if (url != view.url) return
                loading = false
                report(url)
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (url != view.url) return
                loading = false
                report(url)
            }

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) fail(request.url.toString())
            }

            override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
                if (request.isForMainFrame) fail(request.url.toString())
            }

            override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
                handler.cancel()
                fail(view.url.orEmpty())
            }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "load" -> {
                    val target = call.arguments as? String
                    if (target != null && browserPage(target) != null) {
                        loading = true
                        failed = false
                        requestedPost = browserPost(target)
                        report(target)
                        web.loadUrl(target)
                        result.success(true)
                    } else result.success(false)
                }
                "back" -> {
                    val canGoBack = web.canGoBack()
                    if (canGoBack) web.goBack()
                    result.success(canGoBack)
                }
                "reload" -> {
                    web.reload()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun fail(url: String) {
        loading = false
        failed = true
        report(url)
    }

    private fun report(url: String) = channel.invokeMethod("page", mapOf(
        "url" to browserPage(url)?.toString(),
        "post" to if (loading) null else browserPost(url) ?: browserLoginReturn(url, requestedPost),
        "loading" to loading,
        "failed" to failed,
    ))

    override fun getView(): View = web

    override fun dispose() {
        channel.setMethodCallHandler(null)
        web.stopLoading()
        web.webViewClient = WebViewClient()
        web.destroy()
    }
}
