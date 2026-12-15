// @ai-generated
package expo.modules.bayaanwidgets

import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

// Same cases as the Continue Reading preconditions in check-widget-fixtures.sh.
class ContinueReadingLogicTest {
  private fun lastRead(name: String): WidgetLastRead =
    SnapshotModels.decode(File("../src/__fixtures__/$name").readText())!!.lastRead!!

  @Test fun showsAndOpensAMadaniPageAsItIs() {
    val r = lastRead("snapshot.full.json")
    assertEquals(293, ContinueReadingLogic.shownPage(r))
    assertEquals(604, ContinueReadingLogic.pageCount(r))
    assertEquals("mushaf/293", ContinueReadingLogic.link(r))
  }

  @Test fun showsAndOpensAnIndoPakPageByItsOwnNumber() {
    // IndoPak 609, whose Madani `page` is 603.
    val r = lastRead("snapshot.indopak.json")
    assertEquals(609, ContinueReadingLogic.shownPage(r))
    assertEquals(610, ContinueReadingLogic.pageCount(r))
    assertEquals("mushaf/609?edition=indopak", ContinueReadingLogic.link(r))
  }

  @Test fun opensTheMadaniPageWithoutBothEditionFields() {
    // The Madani `page` with the edition would open another page.
    val r = lastRead("snapshot.indopak.json")
    assertEquals("mushaf/603", ContinueReadingLogic.link(r.copy(editionPage = null)))
    assertEquals("mushaf/603", ContinueReadingLogic.link(r.copy(edition = null)))
  }

  @Test fun startsAtPageOneWithNothingRead() {
    assertEquals(1, ContinueReadingLogic.shownPage(null))
    assertEquals(604, ContinueReadingLogic.pageCount(null))
    assertEquals("mushaf/1", ContinueReadingLogic.link(null))
  }
}
