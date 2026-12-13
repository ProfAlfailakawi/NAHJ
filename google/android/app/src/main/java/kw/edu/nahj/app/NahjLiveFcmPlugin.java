package kw.edu.nahj.app;

import android.Manifest;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;
import androidx.core.content.ContextCompat;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.google.firebase.messaging.FirebaseMessaging;

/** Stores FCM binding metadata only in app-private preferences. */
@CapacitorPlugin(name = "NahjLiveFcm")
public final class NahjLiveFcmPlugin extends Plugin {
    private SharedPreferences prefs() { return getContext().getSharedPreferences("nahj.live", Context.MODE_PRIVATE); }

    @PluginMethod public void registration(PluginCall call) {
        SharedPreferences p = prefs();
        String device = p.getString("deviceId", ""), generation = p.getString("registrationId", "");
        if (device.isEmpty()) device = java.util.UUID.randomUUID().toString().replace("-", "");
        if (generation.isEmpty()) generation = java.util.UUID.randomUUID().toString().replace("-", "");
        final String deviceId = device, registrationId = generation;
        p.edit().putString("deviceId", deviceId).putString("registrationId", registrationId).apply();
        if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(getContext(), Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            JSObject out = new JSObject(); out.put("deviceId", deviceId); out.put("registrationId", registrationId);
            out.put("registeredToken", p.getString("registeredToken", "")); out.put("registeredUserId", p.getString("registeredUserId", ""));
            call.resolve(out); return;
        }
        FirebaseMessaging.getInstance().getToken().addOnSuccessListener(token -> {
            p.edit().putString("pendingToken", token).apply();
            JSObject out = new JSObject(); out.put("token", token); out.put("deviceId", deviceId); out.put("registrationId", registrationId);
            out.put("deviceKey", p.getString("deviceKey", "")); out.put("registeredToken", p.getString("registeredToken", ""));
            out.put("registeredUserId", p.getString("registeredUserId", "")); out.put("targetUser", p.getString("targetUser", ""));
            call.resolve(out);
        }).addOnFailureListener(error -> call.resolve(new JSObject()));
    }

    @PluginMethod public void markRegistered(PluginCall call) {
        String token = call.getString("token", ""), key = call.getString("deviceKey", ""), user = call.getString("userId", "");
        SharedPreferences p = prefs();
        boolean valid = token.length() >= 80 && token.length() <= 4096 && token.equals(p.getString("pendingToken", ""))
            && key.matches("[a-f0-9]{48,128}") && !user.isEmpty() && user.equals(p.getString("targetUser", ""));
        if (valid) p.edit().putString("deviceKey", key).putString("registeredToken", token).putString("registeredUserId", user)
            .putString("targetUser", user).putLong("registeredAt", System.currentTimeMillis()).apply();
        JSObject out = new JSObject(); out.put("stored", valid); call.resolve(out);
    }

    @PluginMethod public void setActiveUser(PluginCall call) {
        SharedPreferences p = prefs(); String user = call.getString("userId", ""), old = p.getString("targetUser", "");
        p.edit().putString("targetUser", user).apply();
        if (!old.equals(user)) { NahjLiveNotice.clear(getContext()); p.edit().remove("currentKey").remove("revision").apply(); }
        call.resolve();
    }

    @PluginMethod public void clear(PluginCall call) {
        SharedPreferences p = prefs(); boolean preserve = call.getBoolean("preserveUser", false); boolean preserveBinding = call.getBoolean("preserveBinding", false); String user = p.getString("targetUser", "");
        NahjLiveNotice.clear(getContext()); SharedPreferences.Editor edit = p.edit().clear();
        if (preserveBinding) {
            for (String key : new String[] { "deviceId", "registrationId", "pendingToken", "registeredToken", "deviceKey" }) {
                String value = p.getString(key, null); if (value != null) edit.putString(key, value);
            }
        }
        if (preserve) edit.putString("targetUser", user);
        edit.apply(); call.resolve();
    }

    @PluginMethod public void rotateRegistration(PluginCall call) {
        SharedPreferences p = prefs();
        p.edit().putString("registrationId", java.util.UUID.randomUUID().toString().replace("-", ""))
            .remove("deviceKey").remove("registeredToken").remove("registeredUserId").apply();
        call.resolve();
    }
}
