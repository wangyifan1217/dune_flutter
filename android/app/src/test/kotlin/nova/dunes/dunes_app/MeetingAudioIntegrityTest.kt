package nova.dunes.dunes_app

import org.junit.Assert.*
import org.junit.Test

class MeetingAudioIntegrityTest {
    private fun select(paths: List<String>, merged: String? = "full", ms: Long = 3600000L) =
        MeetingAudioIntegrity.select(paths, ms, { it != "missing" },
            { name, expected -> (if (name == "full") 3600000L else 60000L) >= expected }) { merged }

    @Test fun rejectsOneMinutePrefix() = assertNull(select(listOf("part")))
    @Test fun rejectsFailedMerge() = assertNull(select(listOf("a", "b"), null))
    @Test fun rejectsShortMerge() = assertNull(select(listOf("a", "b"), "part"))
    @Test fun rejectsMissingSegment() = assertNull(select(listOf("a", "missing")))
    @Test fun rejectsUnknownDuration() = assertNull(select(listOf("part"), ms = 0))
    @Test fun rejectsDuplicateSegment() = assertNull(select(listOf("a", "a")))
    @Test fun acceptsCompleteMerge() = assertEquals("full", select(listOf("a", "b")))
    @Test fun acceptsRealOneMinuteMeeting() = assertEquals("part", select(listOf("part"), ms = 60000))
}
