package org.pal4.port;

import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Iterator;
import java.util.Map;

/** 外部配置持久化：将画面/双屏/调试设置和虚拟按键布局同步到 <游戏根目录>/config/ 下，
 * 便于备份管理且卸载重装 APK 不丢失配置。 */
final class ExternalConfigStore {
    private static final String TAG = "PAL4";
    private static final String CONFIG_DIR = "config";
    private static final String DISPLAY_FILE = "settings.json";
    private static final String VIRTUAL_PAD_FILE = "virtual_pad.json";
    private static final String VIRTUAL_PAD_PREFS = "pal4_virtual_pad";

    private ExternalConfigStore() {}

    private static File configFile(Context context, String storage, String name) {
        try {
            File root = GameDataDirectory.root(context, storage);
            if (!root.isDirectory()) return null;
            return new File(new File(root, CONFIG_DIR), name);
        } catch (RuntimeException unavailable) {
            return null;
        }
    }

    static void syncOnStartup(Context context, String storage) {
        syncPrefs(context, storage, AndroidGameSettings.displaySettings(context), DISPLAY_FILE);
        syncPrefs(context, storage, context.getSharedPreferences(VIRTUAL_PAD_PREFS, Context.MODE_PRIVATE), VIRTUAL_PAD_FILE);
    }

    static void saveDisplaySettings(Context context, String storage) {
        exportPrefs(context, storage, AndroidGameSettings.displaySettings(context), DISPLAY_FILE);
    }

    static void saveVirtualPad(Context context, String storage) {
        exportPrefs(context, storage, context.getSharedPreferences(VIRTUAL_PAD_PREFS, Context.MODE_PRIVATE), VIRTUAL_PAD_FILE);
    }

    private static void syncPrefs(Context context, String storage, SharedPreferences prefs, String fileName) {
        File file = configFile(context, storage, fileName);
        if (file == null) return;
        if (file.isFile()) {
            importPrefs(file, prefs);
        } else if (!prefs.getAll().isEmpty()) {
            writeJson(file, prefsToJson(prefs));
        }
    }

    private static void exportPrefs(Context context, String storage, SharedPreferences prefs, String fileName) {
        File file = configFile(context, storage, fileName);
        if (file == null) return;
        writeJson(file, prefsToJson(prefs));
    }

    private static JSONObject prefsToJson(SharedPreferences prefs) {
        JSONObject root = new JSONObject();
        for (Map.Entry<String, ?> entry : prefs.getAll().entrySet()) {
            Object v = entry.getValue();
            if (v == null) continue;
            try {
                if (v instanceof Boolean || v instanceof Integer || v instanceof Long
                        || v instanceof Float || v instanceof String) {
                    JSONObject item = new JSONObject();
                    if (v instanceof Boolean) item.put("t", "b").put("v", v);
                    else if (v instanceof Integer) item.put("t", "i").put("v", v);
                    else if (v instanceof Long) item.put("t", "l").put("v", v);
                    else if (v instanceof Float) item.put("t", "f").put("v", ((Float) v).doubleValue());
                    else item.put("t", "s").put("v", v);
                    root.put(entry.getKey(), item);
                }
            } catch (JSONException ignored) {
            }
        }
        return root;
    }

    private static void importPrefs(File file, SharedPreferences prefs) {
        try {
            String raw = new String(Files.readAllBytes(file.toPath()), StandardCharsets.UTF_8);
            JSONObject root = new JSONObject(raw);
            SharedPreferences.Editor editor = prefs.edit();
            Iterator<String> keys = root.keys();
            boolean changed = false;
            while (keys.hasNext()) {
                String key = keys.next();
                JSONObject item = root.optJSONObject(key);
                if (item == null) continue;
                String type = item.optString("t");
                if ("b".equals(type)) { editor.putBoolean(key, item.optBoolean("v")); changed = true; }
                else if ("i".equals(type)) { editor.putInt(key, item.optInt("v")); changed = true; }
                else if ("l".equals(type)) { editor.putLong(key, item.optLong("v")); changed = true; }
                else if ("f".equals(type)) { editor.putFloat(key, (float) item.optDouble("v")); changed = true; }
                else if ("s".equals(type)) { editor.putString(key, item.optString("v")); changed = true; }
            }
            if (changed) editor.commit();
        } catch (IOException | JSONException error) {
            Log.w(TAG, "Failed to load external config " + file, error);
        }
    }

    private static void writeJson(File file, JSONObject json) {
        try {
            File dir = file.getParentFile();
            if (dir != null && !dir.isDirectory() && !dir.mkdirs()) return;
            File tmp = new File(dir, file.getName() + ".tmp");
            Files.write(tmp.toPath(), json.toString(2).getBytes(StandardCharsets.UTF_8));
            if (!tmp.renameTo(file)) {
                Files.write(file.toPath(), json.toString(2).getBytes(StandardCharsets.UTF_8));
                tmp.delete();
            }
        } catch (IOException | JSONException error) {
            Log.w(TAG, "Failed to save external config " + file, error);
        }
    }
}
