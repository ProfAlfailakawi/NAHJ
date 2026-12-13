package kw.edu.nahj.app;

import android.content.Context;
import android.content.SharedPreferences;
import com.google.firebase.messaging.FirebaseMessagingService;
import com.google.firebase.messaging.RemoteMessage;

/** FCM is data-only; validate and render locally without a network call. */
public final class NahjLiveFcmService extends FirebaseMessagingService {
    @Override public void onMessageReceived(RemoteMessage message) {
        NahjLiveNotice.applyFcm(getApplicationContext(), message.getData());
    }

    @Override public void onNewToken(String token) {
        SharedPreferences p = getSharedPreferences("nahj.live", Context.MODE_PRIVATE);
        p.edit().remove("registeredToken").remove("registeredAt").apply();
    }
}
