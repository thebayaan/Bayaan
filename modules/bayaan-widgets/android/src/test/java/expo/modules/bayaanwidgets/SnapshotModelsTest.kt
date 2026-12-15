package expo.modules.bayaanwidgets

import org.junit.Assert.*
import org.junit.Test
import java.io.File

class SnapshotModelsTest {
  private fun fixture(name: String) =
    File("../src/__fixtures__/$name").readText()

  @Test fun decodesFullFixture() {
    val s = SnapshotModels.decode(fixture("snapshot.full.json"))
    assertNotNull(s)
    assertEquals(18, s!!.nowPlaying!!.track.surahId)
    assertEquals(1.0, s.nowPlaying!!.rate, 0.0)
    assertEquals(15, s.lastRead!!.juz)
    // @ai-start
    // A Madani page: no edition fields, and never optInt's 0 or optString's "".
    assertNull(s.lastRead!!.edition)
    assertNull(s.lastRead!!.editionPage)
    assertNull(s.lastRead!!.pageCount)
    // @ai-end
    assertEquals(12, s.tasbeeh["tasbeeh-subhanallah"]!!.count)
  }

  // @ai-start
  @Test fun decodesIndoPakFixture() {
    // A page of IndoPak's own pages: `page` stays the Madani page that holds most of it.
    val r = SnapshotModels.decode(fixture("snapshot.indopak.json"))!!.lastRead!!
    assertEquals(603, r.page)
    assertEquals(112, r.surahId)
    assertEquals(30, r.juz)
    assertEquals("indopak", r.edition)
    assertEquals(609, r.editionPage)
    assertEquals(610, r.pageCount)
  }
  // @ai-end

  @Test fun decodesEmptyFixture() {
    val s = SnapshotModels.decode(fixture("snapshot.empty.json"))
    assertNotNull(s)
    assertNull(s!!.nowPlaying)
  }

  @Test fun rejectsFutureVersionAndGarbage() {
    assertNull(SnapshotModels.decode(fixture("snapshot.full.json").replace("\"version\": 1", "\"version\": 2")))
    assertNull(SnapshotModels.decode("nope"))
  }
}
