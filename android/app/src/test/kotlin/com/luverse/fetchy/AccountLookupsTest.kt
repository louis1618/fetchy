package com.luverse.fetchy

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.net.URI

class AccountLookupsTest {
    @Test fun secondXLookupReadsLikeTheFirst() {
        val answer = JSONObject("""{"tweetID":"21","text":"hi","date_epoch":1798016371,"media_extended":[
            {"id_str":"7","type":"video","url":"https://video.twimg.com/amplify_video/7/vid/avc1/720x1280/a.mp4","duration_millis":59210,"size":{"height":1280,"width":720},"thumbnail_url":"https://pbs.twimg.com/t.jpg"},
            {"id_str":"8","type":"image","url":"https://pbs.twimg.com/media/b.jpg","size":{"height":10,"width":20}}]}""")
        val tweet = vxTweet(answer).getJSONObject("tweet")
        assertEquals("21", tweet.getString("id"))
        val media = xPostMedia(tweet)
        assertEquals(listOf("video", "photo"), media.map { it.getString("type") })
        assertEquals(720, media[0].getInt("width")); assertEquals(59.21, media[0].getDouble("duration"), 0.001)
        assertThrows(IllegalArgumentException::class.java) { vxTweet(JSONObject("""{"error":"x"}""")) }
    }
    @Test fun quotedMediaIsUsedOnlyWhenThePostHasNone() {
        fun media(id: String) = JSONObject().put("all", JSONArray().put(JSONObject().put("id", id)))
        val quote = JSONObject().put("media", media("quoted"))
        assertEquals("quoted", xPostMedia(JSONObject().put("quote", quote)).single().getString("id"))
        assertEquals("own", xPostMedia(JSONObject().put("media", media("own")).put("quote", quote)).single().getString("id"))
        assertTrue(xPostMedia(JSONObject().put("media", JSONObject.NULL)).isEmpty())
    }
    @Test fun sharedHighlightLinksOpenTheHighlight() {
        assertEquals("17911117200000000", sharedHighlight("/s/aGlnaGxpZ2h0OjE3OTExMTE3MjAwMDAwMDAw"))
        val link = "https://www.instagram.com/s/aGlnaGxpZ2h0OjE3OTExMTE3MjAwMDAwMDAw?story_media_id=315_12&igsh=abc"
        assertEquals("https://www.instagram.com/stories/highlights/17911117200000000/?story_media_id=315", canonicalMediaUrl(link))
        assertEquals("Instagram", mediaPlatform(URI(link)))
        assertTrue(isInstagramStory(URI(canonicalMediaUrl(link))))
        assertNull(sharedHighlight("/s/cHJvZmlsZToxMjM0NTY3ODkw"))
    }
    @Test fun storyVideosKeepTheirVideoAndPhotosTheWholePicture() {
        val rows = JSONArray("""[
            {"pk":"11","media_type":2,"video_duration":4.5,"taken_at":1798016371,"image_versions2":{"candidates":[{"url":"https://a.cdninstagram.com/p.jpg","width":720,"height":1280}]},
             "video_versions":[{"url":"https://a.cdninstagram.com/s.mp4","width":480,"height":854},{"url":"https://a.cdninstagram.com/l.mp4","width":720,"height":1280}]},
            {"pk":"12","media_type":1,"image_versions2":{"candidates":[{"url":"https://a.cdninstagram.com/c.jpg?stp=c0.1.2.3a_dst-jpg","width":2000,"height":2000},{"url":"https://a.cdninstagram.com/w.jpg?stp=dst-jpg_e35","width":1080,"height":1920}]}},
            {"pk":"13","media_type":2,"image_versions2":{"candidates":[{"url":"https://a.cdninstagram.com/still.jpg","width":720,"height":1280}]}}]""")
        val items = storyItems(rows.objects())
        assertEquals(listOf("11", "12"), items.map { it.id })
        assertTrue(items[0].video); assertTrue(items[0].url.endsWith("l.mp4")); assertTrue(items[0].thumbnail.endsWith("p.jpg"))
        assertFalse(items[1].video); assertTrue(items[1].url.contains("w.jpg"))
    }
}
