package app.slowth.detect

/** Services Slowth watches. Package names must also be listed in res/xml/slowth_accessibility.xml. */
enum class Service(val key: String, val displayName: String, val packages: Set<String>, val families: Set<Family>) {
    YOUTUBE("youtube", "YouTube", setOf("com.google.android.youtube"), setOf(Family.SHORT_VIDEO)),
    INSTAGRAM("instagram", "Instagram", setOf("com.instagram.android"), setOf(Family.SHORT_VIDEO, Family.STORIES)),
    FACEBOOK("facebook", "Facebook", setOf("com.facebook.katana"), setOf(Family.SHORT_VIDEO, Family.STORIES)),
    X("x", "X", setOf("com.twitter.android"), setOf(Family.SHORT_VIDEO)),
    SNAPCHAT("snapchat", "Snapchat", setOf("com.snapchat.android"), setOf(Family.SHORT_VIDEO, Family.STORIES)),
    TIKTOK("tiktok", "TikTok", setOf("com.zhiliaoapp.musically", "com.ss.android.ugc.trill"), setOf(Family.SHORT_VIDEO, Family.STORIES));

    companion object {
        fun forPackage(pkg: CharSequence?): Service? =
            pkg?.toString()?.let { p -> entries.firstOrNull { p in it.packages } }

        fun forKey(key: String): Service? = entries.firstOrNull { it.key == key }
    }
}

/** Content families, named after the iOS model heads (short videos, Stories) plus whole-app blocking. */
enum class Family(val key: String) {
    SHORT_VIDEO("short_video"),
    STORIES("stories"),
    WHOLE_APP("whole_app");

    companion object {
        fun forKey(key: String): Family? = entries.firstOrNull { it.key == key }
    }
}

enum class Action(val key: String) {
    BACK("back"),
    HOME("home"),

    /** Not a global action: puts an invisible overlay over the matched element that swallows its taps. */
    COVER("cover");

    companion object {
        fun forKey(key: String): Action? = entries.firstOrNull { it.key == key }
    }
}
