package org.pal4.port;

// Only the dual-screen APK is published here. Shared HD assets stay upstream.
final class ApkUpdateSources {
    private static final String ROOT = "https://cnb.cool/PalmMuse/OpenPAL4DS/-/";

    private ApkUpdateSources() {}

    static String[] manifests() {
        return new String[] { ROOT + "git/raw/updates/" + BuildConfig.UPDATE_CHANNEL + ".json" };
    }

    static String[] notes() {
        return new String[] { ROOT + "git/raw/main/launcher/versions/android-ds-notes.txt" };
    }

    static String[] assets(String tag, String file) {
        return new String[] { ROOT + "releases/download/" + tag + "/" + file };
    }
}
