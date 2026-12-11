package kw.edu.nahj.app;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** «إخفاء» or a swipe: the notification goes. Nothing about any request changes. */
public class NahjLiveHideReceiver extends BroadcastReceiver {

    @Override
    public void onReceive(Context context, Intent intent) {
        if (NahjLiveNotice.HIDE.equals(intent.getAction())) NahjLiveNotice.hide(context);
    }
}
