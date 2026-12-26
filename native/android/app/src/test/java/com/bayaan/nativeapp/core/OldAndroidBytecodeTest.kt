// @ai-generated
package com.bayaan.nativeapp.core

import android.app.Application
import android.os.Build
import com.sun.jna.Native
import java.io.File
import java.net.JarURLConnection
import java.util.Properties
import java.util.jar.JarFile
import javax.xml.parsers.SAXParserFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.objectweb.asm.ClassReader
import org.objectweb.asm.Opcodes
import org.objectweb.asm.tree.AbstractInsnNode
import org.objectweb.asm.tree.AnnotationNode
import org.objectweb.asm.tree.ClassNode
import org.objectweb.asm.tree.FieldInsnNode
import org.objectweb.asm.tree.InsnNode
import org.objectweb.asm.tree.IntInsnNode
import org.objectweb.asm.tree.JumpInsnNode
import org.objectweb.asm.tree.LookupSwitchInsnNode
import org.objectweb.asm.tree.MethodInsnNode
import org.objectweb.asm.tree.MethodNode
import org.objectweb.asm.tree.TableSwitchInsnNode
import org.objectweb.asm.tree.TypeInsnNode
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.xml.sax.Attributes
import org.xml.sax.helpers.DefaultHandler

/**
 * Follows the app's compiled code as each older Android runs it and finds what that Android does not have:
 * classes, methods and fields. No other test sees a cast to a missing class: the phone ends the app there even
 * when the value is null, the JVM lets null pass. `remember { font as? Font }` makes one outside any version check.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 26, 28, 29, 30, 31], application = Application::class)
class OldAndroidBytecodeTest {
    private val sdk = Build.VERSION.SDK_INT

    @Test
    fun theAppReachesNothingThatThisAndroidDoesNotHave() {
        val classes = appClasses()
        assertTrue("${classes.size} classes", classes.size > 1_000)
        assertFalse(isMissingClass("android/graphics/Paint"))
        assertEquals("Android 10 brought it", sdk < 29, isMissingClass("android/graphics/fonts/Font"))
        assertEquals("Android 12 brought it", sdk < 31, isMissingMethod("android/graphics/Canvas", "drawGlyphs"))
        assertEquals(
            "Android 9 brought it",
            sdk < 28,
            isNewerJava("java/lang/ref/Reference", "reachabilityFence(Ljava/lang/Object;)V"),
        )
        val found = classes.flatMap { bytes ->
            val node = ClassNode().also { ClassReader(bytes).accept(it, ClassReader.SKIP_FRAMES) }
            // The bindings look for Java's cleaner and use JNA's where there is none.
            if (node.isForNewerAndroid() || node.name.startsWith("com/bayaan/core/ffi/JavaLangRefClean")) {
                return@flatMap emptyList()
            }
            node.methods
                .filterNot { it.invisibleAnnotations.isForNewerAndroid() }
                .flatMap { method -> method.missingReached().map { "${node.name}.${method.name}: $it" } }
        }
        assertEquals(emptyList<String>(), found.distinct())
    }

    /** The app's own classes, the bindings to Rust and JNA, which carries every call to it. */
    private fun appClasses(): List<ByteArray> =
        classesBeside(BayaanApplication::class.java, "com/bayaan/") + classesBeside(Native::class.java, "com/sun/jna/")

    /** The classes under [root] in the folder or the jar that [one] of them was loaded from. */
    private fun classesBeside(one: Class<*>, root: String): List<ByteArray> {
        val path = one.name.replace('.', '/') + ".class"
        val url = checkNotNull(one.classLoader!!.getResource(path))
        val connection = url.openConnection()
        if (connection !is JarURLConnection) {
            return File(File(url.toURI()).path.removeSuffix(path) + root).walkTopDown()
                .filter { it.extension == "class" }.map { it.readBytes() }.toList()
        }
        return JarFile(File(connection.jarFileURL.toURI())).use { jar ->
            jar.entries().asSequence()
                .filter { it.name.startsWith(root) && it.name.endsWith(".class") }
                .map { entry -> jar.getInputStream(entry).use { it.readBytes() } }
                .toList()
        }
    }

    // ── The code ─────────────────────────────────────────────────────────────

    /** Follows the method as this Android runs it: a comparison of `SDK_INT` with a number takes one way only. */
    private fun MethodNode.missingReached(): List<String> {
        val start = instructions.first ?: return emptyList()
        val seen = HashSet<AbstractInsnNode>()
        val open = ArrayDeque(listOf(start))
        // A handler counts as reached: it may be, once its block is.
        tryCatchBlocks.forEach { open += it.handler }
        val missing = ArrayList<String>()
        while (open.isNotEmpty()) {
            val insn = open.removeLast()
            if (!seen.add(insn)) continue
            insn.missing()?.let(missing::add)
            when (insn) {
                is JumpInsnNode -> {
                    val taken = if (insn.opcode == Opcodes.GOTO) true else insn.takenHere()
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
        return missing
    }

    private fun AbstractInsnNode.missing(): String? = when (this) {
        is TypeInsnNode -> desc.substringAfterLast('[').removePrefix("L").removeSuffix(";").takeIf(::isMissingClass)
        is MethodInsnNode -> "$owner.$name$desc".takeIf {
            isMissingClass(owner) || isMissingMethod(owner, name, desc) || isNewerJava(owner, name + desc)
        }
        is FieldInsnNode -> "$owner.$name".takeIf { isMissingClass(owner) || isMissingField(owner, name) }
        else -> null
    }

    /** For `SDK_INT <op> number`: whether the jump is taken; null for any other jump. */
    private fun JumpInsnNode.takenHere(): Boolean? {
        val number = (previousReal() as? IntInsnNode) ?: return null
        val field = number.previousReal() as? FieldInsnNode ?: return null
        if (field.owner != "android/os/Build\$VERSION" || field.name != "SDK_INT") return null
        return when (opcode) {
            Opcodes.IF_ICMPLT -> sdk < number.operand
            Opcodes.IF_ICMPGE -> sdk >= number.operand
            Opcodes.IF_ICMPGT -> sdk > number.operand
            Opcodes.IF_ICMPLE -> sdk <= number.operand
            Opcodes.IF_ICMPEQ -> sdk == number.operand
            Opcodes.IF_ICMPNE -> sdk != number.operand
            else -> null
        }
    }

    private fun AbstractInsnNode.previousReal(): AbstractInsnNode? =
        generateSequence(previous) { it.previous }.firstOrNull { it.opcode >= 0 }

    /** Code that is only called behind a version check: `@RequiresApi(31)`, or a helper named `Api31...`. */
    private fun ClassNode.isForNewerAndroid(): Boolean = invisibleAnnotations.isForNewerAndroid() ||
        Regex("Api(\\d\\d)").find(name)?.let { it.groupValues[1].toInt() > sdk } == true

    private fun List<AnnotationNode>?.isForNewerAndroid(): Boolean = orEmpty().any { annotation ->
        annotation.desc == "Landroidx/annotation/RequiresApi;" &&
            annotation.values.orEmpty().filterIsInstance<Int>().any { it > sdk }
    }

    // ── This Android ─────────────────────────────────────────────────────────

    /** Its own library: the class path also holds the newest Android's, for whatever is missing here. */
    private val android = JarFile(RuntimeEnvironment.getAndroidFrameworkJarPath().toFile())
    private val known = HashMap<String, ClassNode?>()

    private fun androidClass(name: String): ClassNode? = known.getOrPut(name) {
        android.getEntry("$name.class")?.let { entry ->
            val bytes = android.getInputStream(entry).use { it.readBytes() }
            ClassNode().also { ClassReader(bytes).accept(it, ClassReader.SKIP_CODE or ClassReader.SKIP_DEBUG) }
        }
    }

    /** [name] and all it inherits from; a parent from Java itself, such as a stream, is not looked into. */
    private fun withParents(name: String): Sequence<ClassNode> {
        val node = androidClass(name) ?: return emptySequence()
        return sequenceOf(node) + (listOfNotNull(node.superName) + node.interfaces).asSequence().flatMap(::withParents)
    }

    private fun isMissingClass(name: String): Boolean = name.startsWith("android/") && androidClass(name) == null

    private fun isMissingMethod(owner: String, name: String, desc: String? = null): Boolean {
        if (!owner.startsWith("android/")) return false
        val parents = withParents(owner).toList()
        val inheritsFromJava = parents.any { it.superName?.startsWith("java/io/") == true }
        return !inheritsFromJava && parents.flatMap { it.methods }
            .none { it.name == name && (desc == null || it.desc == desc) }
    }

    private fun isMissingField(owner: String, name: String): Boolean =
        owner.startsWith("android/") && withParents(owner).flatMap { it.fields }.none { it.name == name }

    /** Java's own calls are not in that library, so the SDK's list says which Android brought each of them. */
    private fun isNewerJava(owner: String, method: String): Boolean {
        if (!owner.startsWith("java/") || isBroughtAlong(owner, method)) return false
        val from = sequenceOf(owner).plus(javaParents(owner)).mapNotNull { javaCalls[it]?.get(method) }.minOrNull()
        return from != null && from > sdk
    }

    /** The build puts these into the app for an older Android: core library desugaring, and D8's own. */
    private fun isBroughtAlong(owner: String, method: String): Boolean = owner.startsWith("java/time/") ||
        (owner == "java/lang/Integer" || owner == "java/lang/Long") && "nsigned" in method

    private fun javaParents(name: String): Sequence<String> =
        javaTypes[name].orEmpty().asSequence().flatMap { sequenceOf(it) + javaParents(it) }

    private companion object {
        /** Where the build found it. */
        fun androidSdk(): String {
            val setting = generateSequence(File("").absoluteFile) { it.parentFile }
                .map { File(it, "local.properties") }.firstOrNull { it.isFile }
            return setting?.let { file -> Properties().apply { file.inputStream().use(::load) }.getProperty("sdk.dir") }
                ?: checkNotNull(System.getenv("ANDROID_HOME")) { "no Android SDK" }
        }

        /** Class to call to the Android that brought it. */
        val javaCalls = HashMap<String, HashMap<String, Int>>()
        val javaTypes = HashMap<String, MutableList<String>>()

        init {
            val platforms = File(androidSdk(), "platforms").listFiles().orEmpty()
            val list = platforms.map { File(it, "data/api-versions.xml") }.filter { it.isFile }.maxBy { it.length() }
            var type = ""
            var since = 1
            SAXParserFactory.newInstance().newSAXParser().parse(
                list,
                object : DefaultHandler() {
                    override fun startElement(uri: String?, local: String?, tag: String, at: Attributes) {
                        val name = at.getValue("name") ?: return
                        val from = at.getValue("since")?.substringBefore('.')?.toInt()
                        when (tag) {
                            "class" -> {
                                type = name
                                since = from ?: 1
                            }
                            "extends", "implements" -> javaTypes.getOrPut(type, ::ArrayList) += name
                            "method" -> if (type.startsWith("java/")) {
                                javaCalls.getOrPut(type, ::HashMap)[name] = from ?: since
                            }
                        }
                    }
                },
            )
        }
    }
}
