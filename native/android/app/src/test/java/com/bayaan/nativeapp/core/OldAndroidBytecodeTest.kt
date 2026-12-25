// @ai-generated
package com.bayaan.nativeapp.core

import android.app.Application
import java.io.File
import java.net.JarURLConnection
import java.util.jar.JarFile
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.objectweb.asm.ClassReader
import org.objectweb.asm.Opcodes
import org.objectweb.asm.tree.AbstractInsnNode
import org.objectweb.asm.tree.ClassNode
import org.objectweb.asm.tree.FieldInsnNode
import org.objectweb.asm.tree.InsnNode
import org.objectweb.asm.tree.IntInsnNode
import org.objectweb.asm.tree.JumpInsnNode
import org.objectweb.asm.tree.LookupSwitchInsnNode
import org.objectweb.asm.tree.MethodNode
import org.objectweb.asm.tree.TableSwitchInsnNode
import org.objectweb.asm.tree.TypeInsnNode
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * A cast to a class the phone's Android does not have ends the app, even when the value is null; the JVM lets
 * null pass, so no other test sees it. `remember { font as? Font }` makes such a cast outside any version check.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [OldAndroidBytecodeTest.MIN_SDK], application = Application::class)
class OldAndroidBytecodeTest {

    @Test
    fun noCastReachesAClassTheOldestAndroidDoesNotHave() {
        val classes = appClasses()
        assertTrue("${classes.size} classes", classes.size > 1_000)
        assertFalse(isMissing("android/graphics/Paint"))
        assertTrue("Android 10 brought it", isMissing("android/graphics/fonts/Font"))
        val found = classes.flatMap { bytes ->
            val node = ClassNode().also { ClassReader(bytes).accept(it, ClassReader.SKIP_FRAMES) }
            if (node.name.isForNewerAndroid() || node.invisibleAnnotations.orEmpty().any { it.desc == REQUIRES_API }) {
                return@flatMap emptyList()
            }
            node.methods
                .filterNot { method -> method.invisibleAnnotations.orEmpty().any { it.desc == REQUIRES_API } }
                .flatMap { method -> method.castsReached().map { "${node.name}.${method.name}: $it" } }
        }
        assertEquals(emptyList<String>(), found.distinct())
    }

    /** The app's own classes, from the folder or the jar the test runs with. */
    private fun appClasses(): List<ByteArray> {
        val own = BayaanApplication::class.java
        val url = checkNotNull(own.getResource("${own.simpleName}.class"))
        val connection = url.openConnection()
        if (connection !is JarURLConnection) {
            return File(url.toURI()).parentFile!!.parentFile!!.walkTopDown()
                .filter { it.extension == "class" }.map { it.readBytes() }.toList()
        }
        return JarFile(File(connection.jarFileURL.toURI())).use { jar ->
            jar.entries().asSequence()
                .filter { it.name.startsWith("com/bayaan/nativeapp/") && it.name.endsWith(".class") }
                .map { entry -> jar.getInputStream(entry).use { it.readBytes() } }
                .toList()
        }
    }

    /** Follows the method as Android [MIN_SDK] runs it: a comparison of `SDK_INT` with a number takes one way only. */
    private fun MethodNode.castsReached(): List<String> {
        val start = instructions.first ?: return emptyList()
        val seen = HashSet<AbstractInsnNode>()
        val open = ArrayDeque(listOf(start))
        // A handler counts as reached: it may be, once its block is.
        tryCatchBlocks.forEach { open += it.handler }
        val casts = ArrayList<String>()
        while (open.isNotEmpty()) {
            val insn = open.removeLast()
            if (!seen.add(insn)) continue
            if (insn is TypeInsnNode && insn.opcode in listOf(Opcodes.CHECKCAST, Opcodes.INSTANCEOF)) {
                insn.desc.removePrefix("[").removePrefix("L").removeSuffix(";").takeIf(::isMissing)?.let(casts::add)
            }
            when (insn) {
                is JumpInsnNode -> {
                    val taken = if (insn.opcode == Opcodes.GOTO) true else insn.takenOnOldAndroid()
                    if (taken != false) open += insn.label
                    if (taken != true) insn.next?.let(open::add)
                }
                is TableSwitchInsnNode -> open += insn.labels + insn.dflt
                is LookupSwitchInsnNode -> open += insn.labels + insn.dflt
                is InsnNode -> if (insn.opcode !in Opcodes.IRETURN..Opcodes.RETURN && insn.opcode != Opcodes.ATHROW) {
                    insn.next?.let(open::add)
                }
                else -> insn.next?.let(open::add)
            }
        }
        return casts
    }

    /** For `SDK_INT <op> number`: whether the jump is taken; null for any other jump. */
    private fun JumpInsnNode.takenOnOldAndroid(): Boolean? {
        val number = (previousReal() as? IntInsnNode) ?: return null
        val field = number.previousReal() as? FieldInsnNode ?: return null
        if (field.owner != "android/os/Build\$VERSION" || field.name != "SDK_INT") return null
        return when (opcode) {
            Opcodes.IF_ICMPLT -> MIN_SDK < number.operand
            Opcodes.IF_ICMPGE -> MIN_SDK >= number.operand
            Opcodes.IF_ICMPGT -> MIN_SDK > number.operand
            Opcodes.IF_ICMPLE -> MIN_SDK <= number.operand
            Opcodes.IF_ICMPEQ -> MIN_SDK == number.operand
            Opcodes.IF_ICMPNE -> MIN_SDK != number.operand
            else -> null
        }
    }

    private fun AbstractInsnNode.previousReal(): AbstractInsnNode? =
        generateSequence(previous) { it.previous }.firstOrNull { it.opcode >= 0 }

    /** The classes of Android [MIN_SDK] itself: the class path holds the newest one's too, for what is missing here. */
    private val androidClasses: Set<String> by lazy {
        JarFile(RuntimeEnvironment.getAndroidFrameworkJarPath().toFile()).use { jar ->
            jar.entries().asSequence().map { it.name.removeSuffix(".class") }.toSet()
        }
    }

    private fun isMissing(name: String): Boolean = name.startsWith("android/") && name !in androidClasses

    /** Helpers that are only called behind a version check, named so. */
    private fun String.isForNewerAndroid(): Boolean = Regex("Api\\d\\d").containsMatchIn(this)

    companion object {
        /** `minSdk` of the app. */
        const val MIN_SDK = 24
        private const val REQUIRES_API = "Landroidx/annotation/RequiresApi;"
    }
}
