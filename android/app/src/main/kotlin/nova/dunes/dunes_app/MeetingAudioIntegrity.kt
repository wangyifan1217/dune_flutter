package nova.dunes.dunes_app

internal object MeetingAudioIntegrity {
    // A stale or missing index must never authorize a single playable prefix.
    fun select(
        paths: List<String>,
        expectedMs: Long,
        playable: (String) -> Boolean,
        complete: (String, Long) -> Boolean,
        merge: () -> String?,
    ): String? {
        if (expectedMs <= 0 || paths.isEmpty() || paths.distinct().size != paths.size) return null
        if (paths.any { it.isBlank() || !playable(it) }) return null
        val candidate = paths.singleOrNull() ?: merge() ?: return null
        return candidate.takeIf { complete(it, expectedMs) }
    }
}
