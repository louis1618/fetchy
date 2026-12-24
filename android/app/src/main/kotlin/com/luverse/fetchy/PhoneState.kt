package com.luverse.fetchy

import android.app.ActivityManager
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.PowerManager
import org.json.JSONObject
import java.net.InetAddress
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** Conditions on this phone that can stop every service at once. Never includes addresses or network names. */
internal class PhoneState(private val context: Context, private val store: Store) {
    fun report(): JSONObject = JSONObject().put("network", part { network() }).put("sites", part { sites() })
        .put("storage", part { storage() }).put("background", part { background() }).put("savedLogins", part { logins() })

    private fun part(block: () -> JSONObject): JSONObject =
        try { block() } catch (error: Exception) { JSONObject().put("error", sanitizedFailure(error)) }

    private fun network(): JSONObject {
        val manager = context.getSystemService(ConnectivityManager::class.java)
        val active = manager.activeNetwork ?: return JSONObject().put("connected", false)
        val caps = manager.getNetworkCapabilities(active)
        fun transport(type: Int) = caps?.hasTransport(type) == true
        val json = JSONObject().put("connected", caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true)
            .put("validated", caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true)
            .put("wifi", transport(NetworkCapabilities.TRANSPORT_WIFI)).put("cellular", transport(NetworkCapabilities.TRANSPORT_CELLULAR))
            .put("vpn", transport(NetworkCapabilities.TRANSPORT_VPN))
        if (Build.VERSION.SDK_INT >= 28) json.put("privateDns", manager.getLinkProperties(active)?.isPrivateDnsActive == true)
        json.put("proxy", manager.defaultProxy != null)
        return json
    }

    private fun sites(): JSONObject {
        val pool = Executors.newFixedThreadPool(SITES.size)
        try {
            val lookups = SITES.map { host -> host to pool.submit<String> {
                val addresses = InetAddress.getAllByName(host)
                if (addresses.any(::isLocalAddress)) "private" else "public"
            } }
            val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
            return JSONObject().apply { lookups.forEach { (host, lookup) ->
                put(host, runCatching { lookup.get((deadline - System.nanoTime()).coerceAtLeast(0), TimeUnit.NANOSECONDS) }.getOrDefault("failed"))
            } }
        } finally { pool.shutdownNow() }
    }

    private fun storage(): JSONObject {
        val root = store.settings().optString("rootUri")
        return JSONObject().put("location", when {
            root.isEmpty() -> "none"
            root == FetchyDocumentsProvider.treeUri().toString() -> "app"
            else -> "chosen"
        }).put("writable", root.isNotEmpty() && (root == FetchyDocumentsProvider.treeUri().toString() ||
            context.contentResolver.persistedUriPermissions.any { it.uri.toString() == root && it.isReadPermission && it.isWritePermission }))
            .put("freeMegabytes", context.filesDir.usableSpace / 1048576)
            .put("movePending", store.get("folderOps", "storage-migration") != null)
    }

    private fun background(): JSONObject {
        val json = JSONObject().put("batteryUnrestricted", context.getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(context.packageName))
            .put("batterySaver", context.getSystemService(PowerManager::class.java).isPowerSaveMode)
        if (Build.VERSION.SDK_INT >= 28) json.put("restricted", context.getSystemService(ActivityManager::class.java).isBackgroundRestricted)
        val states = store.list("jobs").groupingBy { it.optString("state") }.eachCount()
        return json.put("jobs", JSONObject(states))
    }

    /** Service names and counts only. Cookie names and values never leave the vault. */
    private fun logins(): JSONObject = JSONObject().apply {
        CookieVault(context).list().forEach { row ->
            put(row.getString("platform"), JSONObject().put("active", row.optInt("activeCount")).put("saved", row.optInt("count"))
                .put("lastCheck", store.get("loginChecks", row.getString("platform"))?.optString("state") ?: "none"))
        }
    }
    companion object { private val SITES = listOf("x.com", "www.instagram.com", "www.youtube.com", "www.tiktok.com") }
}
