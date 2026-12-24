package com.luverse.fetchy

import org.junit.Assert.*
import org.junit.Test

class PhoneSideTest {
    @Test fun onlySupportedCopiedLinksAreOffered() {
        assertEquals("https://x.com/a/status/12", copiedMediaLink("이거 봐 https://x.com/a/status/12 ㅋㅋ"))
        assertEquals("https://youtu.be/jNQXAC9IVRw", copiedMediaLink("https://youtu.be/jNQXAC9IVRw"))
        assertNull(copiedMediaLink("https://example.com/news"))
        assertNull(copiedMediaLink("내일 3시에 만나"))
        assertNull(copiedMediaLink(""))
    }

    @Test fun signedInOnlyWithEverySessionCookie() {
        assertNull(sessionMarker("mixcloud", listOf("a=1")))
        assertEquals("", sessionMarker("instagram", listOf("csrftoken=abc; mid=1")))
        assertEquals("1%3Ax", sessionMarker("instagram", listOf("csrftoken=abc; sessionid=1%3Ax")))
        assertEquals("", sessionMarker("instagram", listOf("sessionid=\"\"")))
        assertEquals("", sessionMarker("facebook", listOf("c_user=5")))
        assertEquals("5|t", sessionMarker("facebook", listOf("c_user=5", "xs=t")))
        assertEquals("", sessionMarker("x", listOf("not_auth_token=1; guest_id=2")))
        assertEquals("ok", sessionMarker("pinterest", listOf("_auth=0", "_auth=ok")))
    }

    @Test fun everySignInPageStaysOnItsSite() {
        for (platform in CookieVault.supportedPlatforms()) {
            val page = java.net.URI(CookieVault.signInUrl(platform))
            assertEquals(platform, "https", page.scheme)
            assertTrue("$platform ${page.host}", CookieVault.allowed(platform, page.host))
        }
    }
}
