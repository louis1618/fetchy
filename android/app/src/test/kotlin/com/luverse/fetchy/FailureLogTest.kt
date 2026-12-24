package com.luverse.fetchy

import org.junit.Assert.*
import org.junit.Test
import java.io.IOException
import java.net.InetAddress

class FailureLogTest {
    @Test fun keepsTheReasonAndRemovesPersonalDetails() {
        val text = sanitizedText("""
            Traceback (most recent call last):
              File "/data/user/0/com.luverse.fetchy/no_backup/x.py", line 3
            ERROR: [Instagram] C1a2B3c4D5e: Can't read "My Private Title" for me@example.com at https://www.instagram.com/p/C1a2B3c4D5e/?igsh=SECRET; sessionid=12345%3ASECRET HTTP Error 403: Forbidden
        """)
        for (value in listOf("C1a2B3c4D5e", "Private Title", "example.com", "instagram.com", "SECRET", "12345", "/data/")) assertFalse("$value in $text", text.contains(value))
        for (value in listOf("[Instagram] [id]:", "Can't read", "HTTP Error 403: Forbidden")) assertTrue("$value in $text", text.contains(value))
    }
    @Test fun dropsHeadersTokensAndPaths() {
        val text = sanitizedText("open failed: /storage/emulated/0/Download/Trip Cookie: a=b; c=d")
        assertEquals("open failed: [path] [header]", text)
        assertEquals("bad [token] and [token]", sanitizedText("bad abcdefghijklmnopqrstuvwxyz0123 and 1065692031626829824"))
        assertEquals("No module named 'yt_dlp'", sanitizedText("No module named 'yt_dlp'"))
    }
    @Test fun wrappedFailuresKeepTheOriginalCauseOnlyForDiagnostics() {
        val failure = DownloadFailure(FailureKind.ENGINE, IOException("TypeError: not a function"))
        assertEquals(FailureKind.ENGINE.message, failure.message)
        assertEquals(FailureKind.ENGINE, FailureKind.from(failure))
        assertTrue(sanitizedFailure(failure).endsWith("IOException: TypeError: not a function"))
    }
    @Test fun localAddressesAreReportedSeparatelyFromAWeakConnection() {
        assertEquals(FailureKind.PRIVATE, FailureKind.from(IllegalArgumentException("Local and private network URLs are not supported")))
        assertEquals(FailureKind.SLOW, FailureKind.from(IOException("Media analysis timed out")))
        assertEquals(FailureKind.NETWORK, FailureKind.from(IOException("connection reset")))
        for (ip in listOf("0.0.0.0", "127.0.0.1", "10.1.2.3", "172.16.0.1", "192.168.0.1", "100.64.0.1", "::1", "fd00::1", "fe80::1")) assertTrue(ip, isLocalAddress(InetAddress.getByName(ip)))
        for (ip in listOf("1.1.1.1", "157.240.1.174", "64:ff9b::9df0:1ae", "2606:4700::1")) assertFalse(ip, isLocalAddress(InetAddress.getByName(ip)))
    }
}
