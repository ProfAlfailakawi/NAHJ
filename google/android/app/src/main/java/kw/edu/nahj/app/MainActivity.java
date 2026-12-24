package kw.edu.nahj.app;

import android.Manifest;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.webkit.WebView;
import androidx.core.app.ActivityCompat;
import androidx.appcompat.app.AlertDialog;
import com.getcapacitor.BridgeActivity;
import kw.edu.glancekit.GlanceKit;
import kw.edu.glancekit.GlancePlugin;

public class MainActivity extends BridgeActivity {

    /** Android App Links: the host verified by https://nahj-os.web.app/.well-known/assetlinks.json */
    static final String APP_LINK_HOST = "nahj-os.web.app";

    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(NahjLiveFcmPlugin.class);
        registerPlugin(NavShortcutsPlugin.class);
        registerPlugin(GlancePlugin.class);
        super.onCreate(savedInstanceState);
        // The page appears over the ground of the opening frame (day and night), never over a flash of another colour.
        if (getBridge() != null) getBridge().getWebView().setBackgroundColor(getColor(R.color.splash_background));
        if (savedInstanceState == null) openAppLink(getIntent());
    }

    private static final int NOTIFICATIONS_REQUEST = 5100;
    private boolean resumed;

    /** The approvals notification (NahjLiveNotice) is re-read on the way in and on the way out. */
    @Override
    public void onResume() {
        super.onResume();
        resumed = true;
        GlanceKit.requestRefresh(this);
        refreshApprovalsNotice();
    }

    @Override
    public void onPause() {
        resumed = false;
        refreshApprovalsNotice();
        super.onPause();
    }

    private void refreshApprovalsNotice() {
        android.content.Context app = getApplicationContext();
        new Thread(() -> {
            if (!NahjLiveNotice.refresh(app)) return;
            // Android 13+: asked only once something is really waiting for this person, and only while on screen.
            runOnUiThread(() -> {
                if (Build.VERSION.SDK_INT < 33 || !resumed || getPreferences(MODE_PRIVATE).getBoolean("askedNotifications", false)) return;
                boolean arabic = java.util.Locale.getDefault().getLanguage().equals("ar");
                new AlertDialog.Builder(this)
                    .setTitle(arabic ? "تنبيه للطلبات التي تحتاج قرارك" : "Alerts for requests needing your decision")
                    .setMessage(arabic ? "عند وصول طلب اعتماد حقيقي، يعرض نهج بطاقة مختصرة لمتابعته. لا تعرض البطاقة أسماء أو مبالغ، ولا يمكن اتخاذ القرار منها." : "When a real approval request arrives, Nahj can show a compact status card. It contains no names or amounts, and decisions stay in the app.")
                    .setPositiveButton(arabic ? "متابعة" : "Continue", (dialog, which) -> {
                        getPreferences(MODE_PRIVATE).edit().putBoolean("askedNotifications", true).apply();
                        ActivityCompat.requestPermissions(this, new String[] { Manifest.permission.POST_NOTIFICATIONS }, NOTIFICATIONS_REQUEST);
                    })
                    .setNegativeButton(arabic ? "ليس الآن" : "Not now", (dialog, which) -> getPreferences(MODE_PRIVATE).edit().putBoolean("askedNotifications", true).apply())
                    .show();
            });
        }).start();
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == NOTIFICATIONS_REQUEST) {
            refreshApprovalsNotice();
            WebView webView = getBridge() == null ? null : getBridge().getWebView();
            if (webView != null) webView.post(() -> webView.evaluateJavascript("window.dispatchEvent(new Event('nahj:notification-permission'))", null));
        }
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        openAppLink(intent);
    }

    /**
     * Mirrors the exclusions in apple-app-site-association for Android versions before 15,
     * which ignore the manifest's uri-relative-filter-group: such links go back to the browser.
     */
    static boolean staysInBrowser(Uri uri) {
        return false;
    }

    /** Loads a verified link (https://nahj-os.web.app/...) inside the app, like a universal link on iOS. */
    private void openAppLink(Intent intent) {
        if (intent == null || !Intent.ACTION_VIEW.equals(intent.getAction())) return;
        Uri uri = intent.getData();
        if (uri == null || !"https".equals(uri.getScheme()) || !APP_LINK_HOST.equalsIgnoreCase(uri.getHost())) return;
        // MainActivity is exported, so another app can send an explicit ACTION_VIEW for any URL on this
        // host (explicit intents skip the intent filter). Only the paths the manifest's App Links filter
        // claims open in the signed-in WebView; anything else goes to the browser.
        if (!AppLinkPaths.allows(uri.getPath(), uri.getPort()) || staysInBrowser(uri)) {
            openInBrowser(uri);
            return;
        }
        WebView webView = getBridge() == null ? null : getBridge().getWebView();
        if (webView != null) webView.post(() -> webView.loadUrl(uri.toString()));
    }

    private void openInBrowser(Uri uri) {
        Intent browser = new Intent(Intent.ACTION_VIEW, uri);
        browser.addCategory(Intent.CATEGORY_BROWSABLE);
        browser.setSelector(Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_BROWSER));
        try {
            startActivity(browser);
        } catch (ActivityNotFoundException ignored) {
            // No browser installed: the app stays on its current page.
        }
    }
}
