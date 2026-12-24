package com.luverse.fetchy

import org.junit.Assert.*
import org.junit.Test

class BrowserPostTest {
    @Test fun detectsOnlySupportedPostPages() {
        assertEquals("https://www.instagram.com/p/ABC_1/", browserPost("https://www.instagram.com/reel/ABC_1/?igsh=example"))
        assertEquals("https://www.pinterest.com/pin/12345/", browserPost("https://www.pinterest.co.kr/pin/12345/"))
        assertNull(browserPost("https://www.instagram.com/"))
        assertNull(browserPost("https://www.instagram.com/stories/person/123/"))
        assertNull(browserPost("https://www.pinterest.com/search/pins/?q=photo"))
    }

    @Test fun disallowsOutsideHostsAndUnexpectedSchemesAndCredentials() {
        assertNull(browserPage("https://www.instagram.com.example.com/p/id"))
        assertNull(browserPage("http://www.instagram.com/p/id"))
        assertNull(browserPage("https://www.instagram.com:444/p/id"))
        assertNull(browserPage("https://username@www.instagram.com/p/id"))
        assertNull(browserPage("file:///data/local/test"))
        assertNull(browserPage("javascript:alert(1)"))
    }

    @Test fun instagramLoginRedirectRetainsOnlyTheRequestedPost() {
        val post = "https://www.instagram.com/p/ABC_1/"
        val login = "https://www.instagram.com/accounts/login/"
        assertEquals(post, browserLoginReturn("$login?next=%2Freel%2FABC_1%2F", post))
        assertNull(browserLoginReturn("$login?next=%2Fp%2Fother%2F", post))
        assertNull(browserLoginReturn("$login?next=https%3A%2F%2Fexample.com%2Fp%2FABC_1%2F", post))
        assertNull(browserLoginReturn("$login?next=%2Freel%2FABC_1%2F", null))
    }
}
