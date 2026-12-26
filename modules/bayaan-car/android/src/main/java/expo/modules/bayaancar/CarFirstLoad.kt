package expo.modules.bayaancar

/**
 * Holds work until the first read of the persisted snapshot ends, then runs it in order.
 * After that, work runs at once. Not thread safe: CarBridge uses it on the main looper only.
 */
internal class CarFirstLoad {
  private var done = false
  private val waiting = mutableListOf<() -> Unit>()

  fun whenDone(block: () -> Unit) {
    if (done) block() else waiting.add(block)
  }

  fun finish() {
    if (done) return
    done = true
    val queued = waiting.toList()
    waiting.clear()
    queued.forEach { it() }
  }
}
