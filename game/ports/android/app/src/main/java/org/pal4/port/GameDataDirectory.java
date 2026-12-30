package org.pal4.port;

import android.Manifest;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.Settings;
import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

/** 每次游戏会话固定一个资源根目录；原生运行时和媒体后端共用。
 * 优先使用统一外部目录 /sdcard/Games/<匹配目录>/（与 FoolishPort / NX2A 系列保持一致），
 * 便于直接管理游戏数据、存档与配置且卸载 APK 不丢数据；未授权或未找到时回退到应用外置私有目录。 */
final class GameDataDirectory {
    private GameDataDirectory() {}

    static final String INTERNAL = "internal";
    static final String SD = "sd";
    static final String EXTERNAL_GAMES_DIR = "/sdcard/Games";
    static final String DEFAULT_EXTERNAL_SUBDIR = "PAL4";

    static String label(String location) {
        return SD.equals(location) ? "SD 卡" : "内部存储";
    }

    static boolean hasAllFilesAccess(Context context) {
        if (Build.VERSION.SDK_INT >= 30) return Environment.isExternalStorageManager();
        return context.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE)
                == PackageManager.PERMISSION_GRANTED;
    }

    static void openAllFilesAccessSettings(Context context) {
        Uri uri = Uri.parse("package:" + context.getPackageName());
        String[] actions = Build.VERSION.SDK_INT >= 30
                ? new String[] {
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                }
                : new String[] { Settings.ACTION_APPLICATION_DETAILS_SETTINGS };
        for (String action : actions) {
            try {
                Intent intent = new Intent(action, uri);
                if (!(context instanceof android.app.Activity))
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                context.startActivity(intent);
                return;
            } catch (ActivityNotFoundException ignored) {
            }
        }
    }

    private static boolean matchesTitleId(File dir, String packageName) {
        File titleId = new File(dir, "titleid.txt");
        if (!titleId.isFile()) return false;
        try {
            String raw = new String(Files.readAllBytes(titleId.toPath()), StandardCharsets.UTF_8).trim();
            if (raw.isEmpty()) return false;
            String firstToken = raw.split("\\s+")[0];
            return firstToken.equalsIgnoreCase(packageName)
                || firstToken.equalsIgnoreCase("org.pal4.port")
                || firstToken.equalsIgnoreCase("org.pal4.port.dual");
        } catch (IOException ignored) {
            return false;
        }
    }

    private static boolean hasPal4GameData(File dir) {
        File gamedata = new File(dir, "gamedata");
        if (!gamedata.isDirectory()) return false;
        if (new File(gamedata, "2d.cpk").isFile()) return true;
        File[] children = gamedata.listFiles();
        if (children == null) return false;
        for (File child : children) {
            if (child.isFile() && child.getName().toLowerCase(java.util.Locale.ROOT).endsWith(".cpk"))
                return true;
        }
        return false;
    }

    static File findExternalGameRoot(Context context) {
        if (!hasAllFilesAccess(context)) return null;
        File gamesDir = new File(EXTERNAL_GAMES_DIR);
        if (!gamesDir.isDirectory()) return null;
        String pkg = context.getPackageName();
        File[] entries = gamesDir.listFiles();
        File dataMatch = null;
        if (entries != null) {
            for (File cand : entries) {
                if (!cand.isDirectory() || cand.getName().startsWith(".")) continue;
                if (matchesTitleId(cand, pkg)) return cand;
                if (dataMatch == null && hasPal4GameData(cand)) dataMatch = cand;
            }
        }
        if (dataMatch != null) return dataMatch;
        File defaultDir = new File(gamesDir, DEFAULT_EXTERNAL_SUBDIR);
        if (defaultDir.isDirectory()) return defaultDir;
        return null;
    }

    static String selectedLocation(Context context,String requested) {
        return requested==null
            ?context.getSharedPreferences("game_storage",Context.MODE_PRIVATE).getString("location",INTERNAL)
            :requested;
    }

    // Resolve the PAL4 root without creating any gamedata or changing storage preferences.
    static File root(Context context,String requested) {
        String location=selectedLocation(context,requested);
        if(!INTERNAL.equals(location) && !SD.equals(location))
            throw new IllegalArgumentException("未知游戏资源位置");
        if (INTERNAL.equals(location)) {
            File external = findExternalGameRoot(context);
            if (external != null) return external;
        }
        File base=null;
        if(INTERNAL.equals(location))base=context.getExternalFilesDir(null);
        else for(File candidate:context.getExternalFilesDirs(null)) {
            if(candidate!=null && Environment.MEDIA_MOUNTED.equals(Environment.getExternalStorageState(candidate))
                && Environment.isExternalStorageRemovable(candidate)) { base=candidate;break; }
        }
        if(base==null || !Environment.MEDIA_MOUNTED.equals(Environment.getExternalStorageState(base)))
            throw new IllegalStateException(SD.equals(location)?"SD 卡未插入或不可写，请插入 SD 卡或选择内部存储。":"内部存储不可用。");
        return new File(base,"PAL4");
    }

    // Measure the app's volume, not PAL4 itself: the first import has no PAL4 directory yet.
    static long availableBytes(Context context, String location) {
        try {
            File base = root(context, location).getParentFile();
            return base != null && base.isDirectory() && base.canWrite() ? base.getUsableSpace() : -1L;
        } catch (RuntimeException unavailable) {
            return -1L;
        }
    }

    // Only an explicit player choice or a successful import/launch may change the default.
    static void remember(Context context,String location) {
        if(location==null || location.equals(selectedLocation(context,null)))return;
        if(!context.getSharedPreferences("game_storage",Context.MODE_PRIVATE).edit().putString("location",location).commit())
            throw new IllegalStateException("无法保存资源位置设置");
    }

    static File open(Context context,String requested) {
        File base=root(context,requested);
        File data=new File(base,"gamedata");
        for(File directory:new File[]{data,new File(base,"save"),new File(data,"Music"),new File(data,"PALWorld"),new File(data,"PALSound")})
            if(!directory.isDirectory() && !directory.mkdirs())throw new IllegalStateException("无法创建资源目录："+directory);
        if(!data.canRead() || !data.canWrite())throw new IllegalStateException("资源目录不可读写："+data);
        return data;
    }
}
