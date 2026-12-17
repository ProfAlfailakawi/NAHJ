package kw.edu.nahj.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.TimeZone;
import org.json.JSONObject;
import org.junit.Test;

public class NahjGlanceTest {
    private static NahjGlance read(String json) throws Exception {
        return NahjGlance.parse(new JSONObject(json));
    }

    /** The fixture the server test also reads: both sides agree on the fields. */
    @Test public void readsTheServersReading() throws Exception {
        NahjGlance g = read(new String(Files.readAllBytes(Paths.get("../../../server/fixtures/nahj-glance-reading.json")), "UTF-8"));
        assertTrue(g.decides);
        assertEquals("3 أختام تنتظرك", g.waitingWords());
        assertEquals(3, g.items.size());
        assertEquals("مُصعَّد إليك", g.nextWords());
        assertEquals("الإيقاف الطارئ فعّال", g.healthWords());
    }

    @Test public void anAccountThatDecidesNothingIsNotShownAZero() throws Exception {
        NahjGlance g = read("{\"english\":true,\"work\":{\"open\":0,\"escalated\":0},\"health\":{\"running\":0,\"stopped\":0,\"paused\":false}}");
        assertTrue(!g.decides);
        assertEquals("No open cases", g.nextWords());
        assertEquals("No running skills yet", g.healthWords());
    }

    @Test public void arabicCountsAgreeWithTheirNouns() throws Exception {
        NahjGlance g = read("{\"english\":false}");
        String[] words = {"لا ختم ينتظرك", "ختم واحد ينتظرك", "ختمان ينتظرانك", "3 أختام تنتظرك"};
        for (int i = 0; i < words.length; i++) {
            g.waiting = i;
            assertEquals(words[i], g.waitingWords());
        }
    }

    @Test public void aStampIsAFixedMoment() {
        TimeZone utc = TimeZone.getTimeZone("UTC");
        long now = 1_797_508_800_000L; // 2026-12-17 12:00 UTC
        assertEquals("11:00", NahjGlance.stamp(now - 3_600_000, now, false, utc));
        assertEquals("أمس 12:00", NahjGlance.stamp(now - 86_400_000, now, false, utc));
        assertEquals("15/12", NahjGlance.stamp(now - 2 * 86_400_000, now, true, utc));
    }

    @Test public void nothingToReadIsNoFace() throws Exception {
        assertNull(NahjGlance.parse(null));
        assertNull(read("{}"));
    }
}
