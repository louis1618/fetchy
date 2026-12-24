package com.luverse.fetchy

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.SurfaceTexture
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.Surface
import android.view.TextureView
import android.view.View
import android.widget.FrameLayout
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

internal class PlayerViewFactory(private val messenger: BinaryMessenger) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val channel = MethodChannel(messenger, "com.luverse.fetchy/player/$viewId")
        val player = LocalPlayer(context, (args as? Map<*, *>)?.get("id")?.toString().orEmpty()) { channel.invokeMethod("state", it) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> player.play()
                "pause" -> player.pause()
                "seek" -> player.seek((call.arguments as? Number)?.toInt() ?: 0)
                else -> { result.notImplemented(); return@setMethodCallHandler }
            }
            result.success(null)
        }
        return object : PlatformView {
            override fun getView(): View = player.view
            override fun dispose() { channel.setMethodCallHandler(null); player.release() }
        }
    }
}

/** Plays one file from the library with Android's own decoders. No network, no background playback. */
internal class LocalPlayer(private val context: Context, id: String, private val report: (Map<String, Any>) -> Unit) {
    val view = FrameLayout(context)
    private val picture = TextureView(context)
    private val handler = Handler(Looper.getMainLooper())
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build()
    private var player: MediaPlayer? = null
    private var surface: Surface? = null
    private var ready = false
    private var failed = false
    private var focusRequest: AudioFocusRequest? = null
    var renderedVideo = false
        private set
    val playing get() = ready && player?.isPlaying == true
    val position get() = if (ready) player?.currentPosition ?: 0 else 0
    private val focus = AudioManager.OnAudioFocusChangeListener { change ->
        handler.post {
            when (change) {
                AudioManager.AUDIOFOCUS_LOSS, AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> pause()
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> player?.setVolume(.2f, .2f)
                AudioManager.AUDIOFOCUS_GAIN -> player?.setVolume(1f, 1f)
            }
        }
    }
    private val unplugged = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = pause()
    }
    private val tick = object : Runnable {
        override fun run() { send(); if (playing) handler.postDelayed(this, 250) }
    }

    init {
        view.addView(picture, FrameLayout.LayoutParams(-1, -1, Gravity.CENTER))
        view.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> fit() }
        picture.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) {
                surface = Surface(texture)
                player?.setSurface(surface)
            }
            override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) = Unit
            override fun onSurfaceTextureUpdated(texture: SurfaceTexture) = Unit
            override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
                player?.setSurface(null)
                surface?.release()
                surface = null
                return true
            }
        }
        @Suppress("UnspecifiedRegisterReceiverFlag")
        context.registerReceiver(unplugged, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
        try {
            val uri = Uri.parse(Store(context).get("files", id)?.getString("uri").orEmpty())
            require(uri.scheme == "content") { "Not a saved file" }
            player = MediaPlayer().apply {
                setAudioAttributes(attributes)
                setDataSource(context, uri)
                setOnInfoListener { _, what, _ -> if (what == MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START) renderedVideo = true; false }
                setOnVideoSizeChangedListener { _, _, _ -> fit() }
                setOnPreparedListener { ready = true; fit(); play() }
                setOnCompletionListener { pause() }
                setOnErrorListener { _, _, _ -> fail(); true }
                prepareAsync()
            }
        } catch (_: Exception) {
            // The channel is not listened to yet while the view is being created.
            handler.postDelayed({ fail() }, 100)
        }
    }

    private fun fail() { pause(); ready = false; failed = true; send() }

    private fun send() = report(mapOf("ready" to ready, "playing" to playing, "failed" to failed,
        "position" to position, "length" to if (ready) player?.duration?.coerceAtLeast(0) ?: 0 else 0))

    @Suppress("DEPRECATION")
    fun play() {
        val media = player ?: return
        if (!ready) return
        val granted = if (Build.VERSION.SDK_INT >= 26) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN).setAudioAttributes(attributes).setOnAudioFocusChangeListener(focus, handler).build()
            focusRequest = request
            audio.requestAudioFocus(request)
        } else audio.requestAudioFocus(focus, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        if (granted == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) { media.start(); view.keepScreenOn = true }
        handler.removeCallbacks(tick)
        handler.post(tick)
    }

    @Suppress("DEPRECATION")
    fun pause() {
        if (playing) player?.pause()
        if (Build.VERSION.SDK_INT >= 26) focusRequest?.let { audio.abandonAudioFocusRequest(it) } else audio.abandonAudioFocus(focus)
        focusRequest = null
        view.keepScreenOn = false
        handler.removeCallbacks(tick)
        send()
    }

    fun seek(to: Int) {
        if (!ready) return
        if (Build.VERSION.SDK_INT >= 26) player?.seekTo(to.toLong(), MediaPlayer.SEEK_CLOSEST) else player?.seekTo(to)
        handler.postDelayed(::send, 150)
    }

    fun release() {
        ready = false
        pause()
        handler.removeCallbacksAndMessages(null)
        context.unregisterReceiver(unplugged)
        player?.release()
        player = null
    }

    private fun fit() {
        val media = player ?: return
        if (!ready || media.videoWidth <= 0 || media.videoHeight <= 0 || view.width == 0 || view.height == 0) return
        val scale = minOf(view.width.toFloat() / media.videoWidth, view.height.toFloat() / media.videoHeight)
        val width = (media.videoWidth * scale).toInt()
        val height = (media.videoHeight * scale).toInt()
        if (picture.layoutParams.width == width && picture.layoutParams.height == height) return
        // A layout listener may not ask for another layout in the same pass.
        picture.post { picture.layoutParams = FrameLayout.LayoutParams(width, height, Gravity.CENTER) }
    }
}
