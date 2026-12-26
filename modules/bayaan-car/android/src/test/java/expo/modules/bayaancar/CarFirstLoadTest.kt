package expo.modules.bayaancar

import org.junit.Assert.assertEquals
import org.junit.Test

class CarFirstLoadTest {
  private val ran = mutableListOf<String>()

  @Test fun workWaitsForTheFirstLoadAndRunsInOrder() {
    val load = CarFirstLoad()
    load.whenDone { ran.add("children") }
    load.whenDone { ran.add("search") }
    assertEquals(emptyList<String>(), ran)
    load.finish()
    assertEquals(listOf("children", "search"), ran)
  }

  @Test fun workAfterTheLoadRunsAtOnce() {
    val load = CarFirstLoad()
    load.finish()
    load.whenDone { ran.add("children") }
    assertEquals(listOf("children"), ran)
  }

  @Test fun aSecondFinishRunsNothingAgain() {
    val load = CarFirstLoad()
    load.whenDone { ran.add("children") }
    load.finish()
    load.finish()
    assertEquals(listOf("children"), ran)
  }

  @Test fun workAddedByWaitingWorkRuns() {
    val load = CarFirstLoad()
    load.whenDone { load.whenDone { ran.add("nested") } }
    load.finish()
    assertEquals(listOf("nested"), ran)
  }
}
