// @ai-generated
package com.bayaan.nativeapp.media

import androidx.media3.common.Player
import org.junit.Assert.assertEquals
import org.junit.Test

class DelegatingPlayerListenerTest {

    /** A callback added by a Media3 upgrade would otherwise be dropped without any error. */
    @Test
    fun forwardsEveryPlayerListenerCallback() {
        val declared = DelegatingPlayerListener::class.java.declaredMethods.map(::signature).toSet()
        val missing = Player.Listener::class.java.declaredMethods
            .filterNot { it.isSynthetic }
            .map(::signature)
            .filterNot { it in declared }

        assertEquals(emptyList<String>(), missing)
    }

    private fun signature(method: java.lang.reflect.Method): String =
        method.name + method.parameterTypes.joinToString(prefix = "(", postfix = ")") { it.name }
}
