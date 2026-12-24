package com.luverse.fetchy

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MediaSelectionTest {
    @Test fun automaticVideoFollowsTheQualitySetting() {
        val formats = listOf(720 to 900L, 1080 to 2000L, 1080 to 3000L, 2160 to 9000L)
        assertEquals(2, automaticVideo(formats, 1080))
        assertEquals(3, automaticVideo(formats, 0))
        assertEquals("the smallest is closest when all exceed the setting", 0, automaticVideo(formats, 360))
        assertNull(automaticVideo(emptyList(), 1080))
    }
}
