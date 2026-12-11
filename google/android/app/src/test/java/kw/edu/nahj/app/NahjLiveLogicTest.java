package kw.edu.nahj.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class NahjLiveLogicTest {

    @Test
    public void wordsCarryACountARiskAndAGeneralKindOnly() {
        assertEquals("بانتظارك أنت: 3", NahjLiveLogic.title(3, true));
        assertEquals("خطورة حرجة · استرداد مالي", NahjLiveLogic.line(3, "refund", true));
        assertEquals("High risk", NahjLiveLogic.line(2, "issuePaymentInvoice for someone", false));
        assertEquals("Low risk", NahjLiveLogic.line(-1, null, false));
    }

    @Test
    public void hiddenUntilMoreOrRiskierIsWaiting() {
        assertFalse(NahjLiveLogic.staysHidden(2, 1, 0, 0));
        assertTrue(NahjLiveLogic.staysHidden(2, 1, 2, 1));
        assertTrue(NahjLiveLogic.staysHidden(1, 1, 2, 1));
        assertFalse(NahjLiveLogic.staysHidden(3, 1, 2, 1));
        assertFalse(NahjLiveLogic.staysHidden(2, 3, 2, 1));
    }
}
