package org.pal4.port;

final class ApkUpdateSources {
    private ApkUpdateSources() {}

    static String[] manifests() { return UpdateSources.manifests(BuildConfig.UPDATE_CHANNEL); }
    static String[] notes() { return UpdateSources.notes(); }
    static String[] assets(String tag, String file) { return UpdateSources.assets(tag, file); }
}
