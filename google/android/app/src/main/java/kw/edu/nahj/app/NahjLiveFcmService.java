package kw.edu.nahj.app;

import android.content.Context;
import android.content.SharedPreferences;
import com.google.firebase.messaging.FirebaseMessagingService;
import com.google.firebase.messaging.RemoteMessage;
import kw.edu.glancekit.GlanceKit;

/** FCM is data-only; validate and render locally without a network call. */
public final class NahjLiveFcmService extends FirebaseMessagingService {
    @Override public void onMessageReceived(RemoteMessage message) {
        if (GlanceKit.onMessage(this, message.getData())) return;
        NahjLiveNotice.applyFcm(getApplicationContext(), message.getData());
    }

    @Override public void onNewToken(String token) {
        SharedPreferences p = getSharedPreferences("nahj.live", Context.MODE_PRIVATE);
        p.edit().remove("registeredToken").remove("registeredAt").apply();
        GlanceKit.onNewToken(this);
    }
}
