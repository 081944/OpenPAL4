package org.pal4.port;

import java.net.URL;

public final class AndroidUpdateSourceContract {
    private static final String FILE = "OpenPAL4-Android-0.1.5-arm64-update.apk";

    private static void rejectIndex(String json) throws Exception {
        try {
            AndroidUpdateClient.parseIndex(json);
            throw new AssertionError("invalid Android update index accepted: " + json);
        } catch (java.io.IOException expected) { }
    }

    private static void index() throws Exception {
        String hash = "a".repeat(64);
        String legacy = "{\"versionCode\":6,\"versionName\":\"0.1.5\",\"file\":\"" + FILE +
            "\",\"size\":100,\"sha256\":\"" + hash + "\",\"tag\":\"android-v0.1.5-c6\"}";
        AndroidUpdateClient.UpdateInfo update = AndroidUpdateClient.parseIndex(legacy);
        int[] attempts = {0};
        AndroidUpdateClient.firstVerified(UpdateSources.manifests("android"), () -> false,
            ignored -> AndroidUpdateClient.parseIndex(++attempts[0] == 1 ? "{}" : legacy));
        if (attempts[0] != 2) throw new AssertionError("invalid native manifest not retried");
        if (update.versionCode != 6 || !update.versionName.equals("0.1.5") ||
                !update.releaseNotes.isEmpty() || !update.coreVersion.isEmpty())
            throw new AssertionError("legacy index");
        String prefix = legacy.substring(0, legacy.length() - 1);
        String explicitAndroid = prefix + ",\"platform\":\"android\",\"portVersion\":\"0.1.5\",\"coreVersion\":\"97.1.0\"}";
        update = AndroidUpdateClient.parseIndex(explicitAndroid);
        if (!update.coreVersion.equals("97.1.0") || !update.isNewerThan(5) ||
                update.isNewerThan(6) || update.isNewerThan(7))
            throw new AssertionError("Android updates must compare only versionCode");
        update = AndroidUpdateClient.parseIndex(explicitAndroid.replace("97.1.0", "0.1.0"));
        if (!update.isNewerThan(5) || update.isNewerThan(6))
            throw new AssertionError("a lower core version must not affect Android updates");
        rejectIndex(explicitAndroid.replace("\"android\"", "\"switch\""));
        rejectIndex(explicitAndroid.replace("\"android\"", "\"windows\""));
        rejectIndex(legacy.replace("android-v0.1.5-c6", "core-v0.1.5"));
        rejectIndex(legacy.replace("android-v0.1.5-c6", "switch-v0.1.5"));
        rejectIndex(explicitAndroid.replace("\"portVersion\":\"0.1.5\"", "\"portVersion\":\"0.1.6\""));
        String json = "{\"versionCode\":6,\"versionName\":\"0.1.5\",\"file\":\"" + FILE +
            "\",\"size\":100,\"sha256\":\"" + hash + "\",\"tag\":\"android-v0.1.5-c6\",\"releaseNotes\":\"更新\\n\\ud83d\\ude80\"}";
        if (!AndroidUpdateClient.parseIndex(json).releaseNotes.equals("更新\n🚀"))
            throw new AssertionError("native UTF-8 JSON round trip");
        String boundary = "更".repeat(1200);
        if (!AndroidUpdateClient.parseIndex(prefix + ",\"releaseNotes\":\"" + boundary + "\"}").releaseNotes.equals(boundary))
            throw new AssertionError("release notes limit");
        for (String invalid : new String[] {"null", "12", "true", "{}", "\"" + "x".repeat(1201) + "\"",
                "\"a\\u0000b\"", "\"a\\u007fb\""}) {
            rejectIndex(prefix + ",\"releaseNotes\":" + invalid + "}");
        }
    }

    private static void sources() throws Exception {
        String[] manifests = UpdateSources.manifests("android");
        String[] assets = UpdateSources.assets("android-v0.1.5-c6", FILE);
        for (String[] pair : new String[][] { manifests, assets, UpdateSources.notes() }) {
            if (pair.length != 2 || !pair[0].startsWith("https://cnb.cool/OpenPAL4/OpenPAL4/") ||
                !pair[1].contains("/betesla/OpenPAL4/") || !pair[1].startsWith("https://"))
                throw new AssertionError("unexpected source order");
        }
        for (String m : manifests) if (!m.endsWith("/android.json")) throw new AssertionError(m);
        for (String a : assets) if (!a.endsWith("/android-v0.1.5-c6/" + FILE)) throw new AssertionError(a);
        String[] cdns = {"asset.cnb.cool", "release-assets.githubusercontent.com"};
        for (int i = 0; i < 2; ++i) {
            URL origin = new URL(assets[i]);
            String cdn = cdns[i];
            URL signed = new URL("https://" + cdn + "/blob?signature=example");
            if (!AndroidUpdateClient.trustedRedirect(origin, signed) ||
                AndroidUpdateClient.trustedRedirect(signed, signed))
                throw new AssertionError("unexpected CDN transition");
            for (String invalid : new String[] {
                "https://" + cdns[1-i] + "/x", "https://" + cdn + ".example/x",
                "http://" + cdn + "/x", "https://user@" + cdn + "/x",
                "https://" + cdn + ":8443/x", signed + "#fragment", assets[i]
            }) if (AndroidUpdateClient.trustedRedirect(origin, new URL(invalid))) throw new AssertionError(invalid);
        }

        int[] count = {0};
        String checked = AndroidUpdateClient.firstVerified(manifests, () -> false, url -> {
            if (++count[0] == 1) throw new java.net.SocketTimeoutException();
            return url;
        });
        if (!checked.equals(manifests[1]) || count[0] != 2) throw new AssertionError("timeout fallback");
        count[0] = 0;
        String ok = AndroidUpdateClient.firstVerified(manifests, () -> false, url -> { ++count[0]; return url; });
        if (!ok.equals(manifests[0]) || count[0] != 1) throw new AssertionError("unnecessary fallback");
        for (String bad : new String[]{"ab", "xyz", "abcd"}) {
            count[0] = 0;
            String result = AndroidUpdateClient.firstVerified(assets, () -> false, url -> {
                byte[] body = (++count[0] == 1 ? bad : "abc").getBytes("US-ASCII");
                java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                AndroidUpdateClient.transfer(new java.io.ByteArrayInputStream(body), out, 3,
                    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", n -> {}, () -> false);
                return out.toString("US-ASCII");
            });
            if (count[0] != 2 || !"abc".equals(result)) throw new AssertionError("integrity fallback");
        }
        count[0] = 0;
        try {
            AndroidUpdateClient.firstVerified(assets, () -> count[0] != 0, url -> {
                ++count[0];
                throw new java.io.IOException("cancelled in flight");
            });
            throw new AssertionError("cancel ignored");
        } catch (java.io.InterruptedIOException expected) {
            if (count[0] != 1) throw new AssertionError("retried after cancellation");
        }
    }

    private static void history() {
        String current = "【0.1.32 · 34】\n新功能";
        String recent = current + "\n\n【0.1.31 · 32】\n显示";
        String full = "【0.1.33 · 35】\n未发布\n\n" + recent + "\n\n【0.1.30 · 31】\n修复\n\n【0.1.29 · 30】\n已安装";
        AndroidUpdateNotes.Archive never = () -> { throw new AssertionError("unnecessary history request"); };
        if (!AndroidUpdateNotes.forUpgrade(32, 34, "0.1.32", recent, never).equals("【0.1.32】\n新功能") ||
            !AndroidUpdateNotes.forUpgrade(33, 34, "0.1.32", current, never).equals("【0.1.32】\n新功能") ||
            !AndroidUpdateNotes.forUpgrade(30, 34, "0.1.32", recent, () -> full)
                .equals("【0.1.32】\n新功能\n\n【0.1.31】\n显示\n\n【0.1.30】\n修复") ||
            !AndroidUpdateNotes.forUpgrade(30, 34, "0.1.32", current, () -> { throw new java.io.IOException(); })
                .equals("【0.1.32】\n新功能") ||
            !AndroidUpdateNotes.forUpgrade(30, 34, "0.1.32", current, () -> "过期").equals("【0.1.32】\n新功能") ||
            !AndroidUpdateNotes.forUpgrade(30, 34, "0.1.32", "旧清单", never).equals("旧清单"))
            throw new AssertionError("Android update history range or fallback");
    }

    public static void main(String[] args) throws Exception {
        history();
        // Android SDK android.jar contains JNI/JSON stubs, not a native library.
        // Run with --native when pal4_launcher is available on java.library.path.
        if (args.length == 1 && args[0].equals("--native")) index();
        sources();
        if (!AndroidUpdateRestart.matches(100, 200, 6, 6) ||
            AndroidUpdateRestart.matches(100, 200, 6, 5) ||
            AndroidUpdateRestart.matches(100, 200, 6, 7) ||
            AndroidUpdateRestart.matches(100, 200, 0, 0) ||
            AndroidUpdateRestart.matches(0, 200, 6, 6) ||
            AndroidUpdateRestart.matches(200, 100, 6, 6) ||
            AndroidUpdateRestart.matches(100, 100 + 31 * 60_000, 6, 6))
            throw new AssertionError("restart must match the recent requested update");
        try {
            AndroidUpdateClient.check(() -> false);
            throw new AssertionError("Empty configuration unexpectedly made a request");
        } catch (java.io.IOException error) {
            if (!error.getMessage().contains("未配置")) throw error;
        }
        System.out.println("CNB/GitHub update contract: PASS" +
            (args.length == 1 && args[0].equals("--native") ? " (native index checked)" : " (native index not run)"));
    }
}
