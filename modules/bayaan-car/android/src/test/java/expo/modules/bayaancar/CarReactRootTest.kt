package expo.modules.bayaancar

import com.facebook.react.ReactInstanceEventListener
import com.facebook.react.bridge.ReactContext
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Test

// A stop of the library service with no car must not read the React host: the first read
// builds the whole host on the main thread ("Executing service" ANRs from onDestroy on Play).
class CarReactRootTest {
  private val waiting = object : ReactInstanceEventListener {
    override fun onReactContextInitialized(context: ReactContext) = Unit
  }

  @After fun clear() {
    CarReactRoot.pendingListener = null
  }

  @Test fun noWaitingListenerReadsNoHost() {
    CarReactRoot.dropPendingListener { fail("the host was read with no waiting listener") }
  }

  @Test fun aWaitingListenerIsRemovedOnce() {
    CarReactRoot.pendingListener = waiting
    val removed = mutableListOf<ReactInstanceEventListener>()
    CarReactRoot.dropPendingListener { removed += it }
    CarReactRoot.dropPendingListener { removed += it }
    assertEquals(listOf(waiting), removed)
    assertNull(CarReactRoot.pendingListener)
  }
}
