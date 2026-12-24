package com.luverse.fetchy

import android.content.Context
import android.util.Log
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLException
import com.yausername.youtubedl_android.YoutubeDLResponse
import org.json.JSONArray
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * Starting Python and importing yt-dlp takes seconds on a phone, before any request is sent.
 * Keep one process that has done this and waits for its arguments. It serves one request and exits,
 * so no state is shared between links, and the ordinary start remains when no process is waiting.
 */
internal class WarmEngine(private val context: Context) {
    class Spare(val token: String, val process: Process)

    private val clock = Executors.newSingleThreadScheduledExecutor { Thread(it, "fetchy-warm").apply { isDaemon = true } }
    private var spare: Spare? = null
    private var expiry: ScheduledFuture<*>? = null

    /** Call only after the engine has been installed. */
    fun prepare() { clock.execute { runCatching { start() } } }

    @Synchronized private fun start() {
        expiry?.cancel(false)
        expiry = clock.schedule({ stop() }, IDLE_MINUTES, TimeUnit.MINUTES)
        if (spare?.process?.let(::running) == true) return
        val root = File(context.noBackupFilesDir, "youtubedl-android")
        val modules = File(root, "yt-dlp/fetchy-modules")
        val script = File(root, "yt-dlp/fetchy-warm.py")
        if (!script.isFile || script.readText() != SCRIPT) script.writeText(SCRIPT)
        val native = File(context.applicationInfo.nativeLibraryDir)
        val packages = File(root, "packages")
        val python = File(packages, "python/usr")
        val token = "warm-${UUID.randomUUID()}"
        // The token in argv lets cancellation find this process like any other engine process.
        val builder = ProcessBuilder(File(native, "libpython.so").absolutePath, script.absolutePath,
            modules.absolutePath, "postprocess:FETCHY_PROCESS:$token")
        builder.environment().apply {
            put("LD_LIBRARY_PATH", listOf("python", "ffmpeg", "aria2c").joinToString(":") { File(packages, "$it/usr/lib").absolutePath })
            put("SSL_CERT_FILE", File(python, "etc/tls/cert.pem").absolutePath)
            put("PATH", "${System.getenv("PATH")}:${native.absolutePath}")
            put("PYTHONHOME", python.absolutePath)
            put("HOME", python.absolutePath)
            put("TMPDIR", context.cacheDir.absolutePath)
        }
        spare = Spare(token, builder.start())
    }

    @Synchronized fun take(): Spare? = spare.also { spare = null }?.takeIf { running(it.process) }

    @Synchronized private fun stop() { spare?.process?.destroy(); spare = null }

    /** Null means the process ended before accepting the request, so the caller can start one normally. */
    fun run(spare: Spare, args: List<String>, onLine: ((String) -> Unit)?): YoutubeDLResponse? {
        val native = context.applicationInfo.nativeLibraryDir
        val command = args + listOf("--ffmpeg-location", File(native, "libffmpeg.so").absolutePath)
        val process = spare.process
        try {
            process.outputStream.use { it.write((JSONArray(command).toString() + "\n").toByteArray()) }
        } catch (_: java.io.IOException) { process.destroy(); return null }
        val started = System.currentTimeMillis()
        val out = StringBuffer(); val err = StringBuffer()
        fun reader(stream: java.io.InputStream, target: StringBuffer) = Thread {
            runCatching { stream.bufferedReader().useLines { lines -> for (line in lines) {
                if (line.startsWith(STEPS)) { Log.i("FetchyEngine", "steps ${line.removePrefix(STEPS)}"); continue }
                target.append(line).append('\n'); onLine?.invoke(line)
            } } }
        }.apply { isDaemon = true; start() }
        val readers = listOf(reader(process.inputStream, out), reader(process.errorStream, err))
        val code = try { process.waitFor().also { readers.forEach { it.join() } } }
            catch (error: InterruptedException) { process.destroy(); throw error }
        // Without this mark it failed while loading, before looking at the link.
        if (code != 0 && ACCEPTED !in err) return null
        err.indexOf(ACCEPTED).takeIf { it >= 0 }?.let { err.delete(it, it + ACCEPTED.length + 1) }
        if (code != 0) throw YoutubeDLException(err.toString().ifBlank { "engine ended with code $code" })
        return YoutubeDLResponse(command, code, System.currentTimeMillis() - started, out.toString(), err.toString())
    }

    private fun running(process: Process) = try { process.exitValue(); false } catch (_: IllegalThreadStateException) { true }

    private companion object {
        const val IDLE_MINUTES = 3L
        const val ACCEPTED = "FETCHY_ACCEPTED"
        /** When each connection or helper process began, by host name only, to find what a slow check waited for. */
        const val STEPS = "FETCHY_STEPS "
        val SCRIPT = """
            import sys
            sys.dont_write_bytecode = False
            sys.path.insert(0, sys.argv[1])
            import json
            import yt_dlp
            for name in ('youtube', 'instagram', 'twitter', 'tiktok', 'facebook'):
                try:
                    __import__('yt_dlp.extractor.' + name)
                except Exception:
                    pass
            import time
            # Work every request repeats. yt-dlp asks two helper programs about the platform each time.
            try:
                import functools, platform
                platform.architecture = functools.lru_cache(platform.architecture)
                platform.architecture()
                platform.processor()
                yt_dlp.parse_options(['--ignore-config'])
                # Seven copies of 157 translated caption links made up most of a YouTube answer; one kind is used.
                from yt_dlp.extractor.youtube import YoutubeIE
                YoutubeIE._SUBTITLE_FORMATS = ('vtt',)
            except Exception:
                pass
            steps = []
            def step(event, args):
                if event == 'socket.getaddrinfo':
                    name = str(args[0])
                elif event == 'socket.connect':
                    name = 'v6' if ':' in str(args[1][0]) else 'v4'
                elif event == 'subprocess.Popen':
                    name = 'run'
                else:
                    return
                if len(steps) < 40:
                    steps.append('%s@%d' % (name, (time.monotonic() - began) * 1000))
            line = sys.stdin.buffer.readline()
            if line:
                print('$ACCEPTED', file=sys.stderr, flush=True)
                began = time.monotonic()
                sys.addaudithook(step)
                sys.argv = ['yt-dlp'] + json.loads(line)
                try:
                    yt_dlp.main()
                finally:
                    print('$STEPS' + ' '.join(steps), file=sys.stderr, flush=True)
        """.trimIndent() + "\n"
    }
}
