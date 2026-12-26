package com.bayaan.nativeapp.widget

/**
 * Exact Kotlin port of `develop-ref/services/widgets/dhikrText.ts` and
 * `develop-ref/utils/adhkarText.ts` dhikr sanitization for Tasbeeh & Adhkar widgets and config
 * pickers (`A9-V01`).
 *
 * Strips Hisnul Muslim `(( ))` markers, narration/instruction framing, `[ ]` additions, and
 * parenthetical repeat counts such as `(مائة مرَّةٍ).` or `(one hundred times)`.
 */
object WidgetDhikrText {
    private val INNERMOST_PARENS = Regex("\\([^()]*\\)")
    private val INNERMOST_BRACKETS = Regex("\\[[^\\[\\]]*\\]")
    private val PARENTHESIS_MARKS = Regex("[()]")
    private val MULTISPACE = Regex("\\s+")
    private val SPACE_BEFORE_PUNCT = Regex("\\s+([,.;:!?،؛])")
    private val LEADING_PUNCT = Regex("^[\\s،,.:;؛\\-–]+")
    private val TRAILING_ARABIC_PUNCT = Regex("[\\s.،,:]+$")
    private val SURROUNDING_QUOTES = Regex("^[‘’'\"]+|[‘’'\"]+$")
    private val LETTER_OR_DIGIT = Regex("[\\p{L}\\p{N}]")
    private val DOUBLE_PAREN_TRANSLATION = Regex("\\(\\(([^()]*)\\)\\)")
    private val COUNT_NOTE = Regex("\\b(times?|once|twice|thrice)\\b", RegexOption.IGNORE_CASE)
    private val HONORIFIC = Regex(
        "^(ﷺ|PBUH|sal-Allaahu\\b.*|radhi-yAllaahu\\b.*|or prayers of peace)$",
        RegexOption.IGNORE_CASE,
    )
    private val DEFINITION = Regex("^[^\\s,.:;()]+(?:[ -][^\\s,.:;()]+){0,5}\\s*:")
    private val SPEECH_HEAD = Regex(
        "^[^:]*\\b(said|says|say|narrated|reported|related|replied)\\s*:",
        RegexOption.IGNORE_CASE,
    )
    private val NARRATION_START = Regex("^(This supplication|e\\.g\\.|i\\.e\\.|…)", RegexOption.IGNORE_CASE)
    private val DHIKR_START = Regex(
        "^['‘’\"]?(O Allah|O our Lord|I take refuge|I seek refuge|None has the right|How perfect|All praise|In the name of Allah)\\b",
        RegexOption.IGNORE_CASE,
    )
    private val INTRODUCES_SPEECH = Regex(":\\s*['‘’\"]*\\s*$")
    private val ENDS_SENTENCE = Regex("[.!?…]['‘’\"]*\\s*$")
    private val STARTS_WORD = Regex("^\\s*[A-Za-z]")
    private val AFTER_WORD = Regex("[\\p{L}\\p{N},]\\s*$")
    private val TRANSLATION_TOKEN = Regex("\\[Soorah[^\\]]*\\]|[()]|[^()\\[]+|\\[", RegexOption.IGNORE_CASE)
    private val SOORAH_PREFIX = Regex("^\\[Soorah", RegexOption.IGNORE_CASE)
    private val DIGITS_ONLY = Regex("^\\d+$")
    private val COLON_END = Regex(":\\s*$")

    /** Drops `( )` and `[ ]` groups innermost-first (`dhikrText.ts:withoutParentheticals`). */
    fun withoutParentheticals(text: String): String {
        var current = text
        var previous = ""
        while (current != previous) {
            previous = current
            current = current
                .replace(INNERMOST_PARENS, " ")
                .replace(INNERMOST_BRACKETS, " ")
        }
        return current
            .replace(MULTISPACE, " ")
            .replace(SPACE_BEFORE_PUNCT, "$1")
            .trim()
    }

    /**
     * Clean Arabic dhikr text matching `develop-ref/services/widgets/dhikrText.ts:tasbeehDisplayText`.
     * Extracts `(( ))` dhikr segments without narration, `[ ]` additions, or parenthetical counts.
     */
    fun tasbeehDisplayText(arabic: String): String {
        val cleaned = cleanDhikrArabic(arabic)
        return cleaned.ifEmpty { withoutParentheticals(arabic).replace(TRAILING_ARABIC_PUNCT, "").trim() }
    }

    /** Extracts clean spoken Arabic dhikr from Hisnul Muslim markup (`parseAdhkarArabic` + `withoutParentheticals`). */
    fun cleanDhikrArabic(arabic: String): String {
        val trimmed = arabic.trim()
        if (trimmed.isEmpty()) return ""
        val segments = parseArabicDhikrSegments(trimmed)
        val dhikrOnly = segments
            .filter { it.first == "dhikr" }
            .map { withoutParentheticals(it.second) }
            .filter { it.isNotEmpty() }
            .joinToString(" ")
            .replace("«", "")
            .replace("»", "")
            .replace(TRAILING_ARABIC_PUNCT, "")
            .trim()
        if (dhikrOnly.isNotEmpty()) return dhikrOnly
        return withoutParentheticals(trimmed)
            .replace("((", "")
            .replace("))", "")
            .replace("«", "")
            .replace("»", "")
            .replace(TRAILING_ARABIC_PUNCT, "")
            .trim()
            .ifEmpty { withoutParenthesisMarks(trimmed) }
    }

    /**
     * Text of an Adhkar card, like `sessionDhikrText` in `services/widgets/widgetStaticData.ts`: the
     * `(( ))` dhikr of a row that opens with one, else the whole text without its bare parentheses.
     */
    fun sessionDhikrText(arabic: String): String {
        val trimmed = arabic.trim()
        return if (trimmed.startsWith("((")) cleanDhikrArabic(trimmed) else withoutParenthesisMarks(trimmed)
    }

    private fun withoutParenthesisMarks(text: String): String = text
        .replace(PARENTHESIS_MARKS, " ")
        .replace(MULTISPACE, " ")
        .replace(TRAILING_ARABIC_PUNCT, "")
        .trim()

    /**
     * Clean English translation matching `develop-ref/services/widgets/dhikrText.ts:tasbeehTranslation`.
     * Unwraps dhikr `( ... )` groups while dropping count notes `(one hundred times)` and narration.
     */
    fun tasbeehTranslation(translation: String?): String? {
        if (translation.isNullOrBlank()) return null
        val collapsed = translation.replace(DOUBLE_PAREN_TRANSLATION, "($1)")
        val tree = parseTranslationTree(collapsed)
        val raw = ArrayList<Pair<String, String>>()
        segmentTranslationNodes(
            nodes = tree,
            kind = if (hasDhikrNode(tree)) "narration" else "dhikr",
            topLevel = true,
            out = raw,
        )
        val dhikrParts = raw
            .filter { it.first == "dhikr" }
            .map { seg ->
                seg.second
                    .replace(MULTISPACE, " ")
                    .trim()
                    .replace(Regex("^[\\s,.;:]+"), "")
                    .replace(SPACE_BEFORE_PUNCT, "$1")
                    .replace(Regex("\\(\\s+"), "(")
                    .replace(Regex("\\s+\\)"), ")")
            }
            .filter { LETTER_OR_DIGIT.containsMatchIn(it) }
            .joinToString(" ")

        val cleaned = withoutParentheticals(dhikrParts)
            .replace(SURROUNDING_QUOTES, "")
            .trim()
        if (cleaned.isNotEmpty()) return cleaned

        val fallback = withoutParentheticals(collapsed)
            .replace(SURROUNDING_QUOTES, "")
            .trim()
        return fallback.takeIf { it.isNotEmpty() }
    }

    // ── Arabic segment parser (`utils/adhkarText.ts:parseAdhkarArabic`) ──────

    private fun parseArabicDhikrSegments(arabic: String): List<Pair<String, String>> {
        val hasDhikrMarks = arabic.contains("((")
        val skipped = if (hasDhikrMarks) emptySet() else outerParenPair(arabic)
        val segments = ArrayList<Pair<String, String>>()
        val buffer = StringBuilder()
        var inDhikr = false
        var inAddition = false

        fun currentKind(): String = when {
            inAddition -> "addition"
            inDhikr || !hasDhikrMarks -> "dhikr"
            else -> "narration"
        }

        fun flush(kind: String = currentKind()) {
            val cleaned = cleanArabicSegment(buffer.toString(), kind)
            if (cleaned.isNotEmpty()) {
                segments.add(kind to cleaned)
            }
            buffer.setLength(0)
        }

        var i = 0
        while (i < arabic.length) {
            if (i in skipped) {
                i++
                continue
            }
            val ch = arabic[i]
            if (ch == '(' && i + 1 < arabic.length && arabic[i + 1] == '(') {
                val run = runLength(arabic, i, '(')
                if (inDhikr) {
                    flush(if (COLON_END.containsMatchIn(buffer)) "narration" else "dhikr")
                } else {
                    flush()
                }
                inDhikr = true
                repeat(run - 2) { buffer.append('(') }
                i += run
                continue
            }
            if (ch == ')' && i + 1 < arabic.length && arabic[i + 1] == ')') {
                val run = runLength(arabic, i, ')')
                repeat(run - 2) { buffer.append(')') }
                if (inDhikr) {
                    flush()
                    inDhikr = false
                }
                i += run
                continue
            }
            if (ch == '[') {
                flush()
                inAddition = true
                i++
                continue
            }
            if (ch == ']') {
                if (inAddition) {
                    flush()
                    inAddition = false
                }
                i++
                continue
            }
            buffer.append(ch)
            i++
        }
        flush()
        return segments
    }

    private fun runLength(text: String, from: Int, ch: Char): Int {
        var end = from
        while (end < text.length && text[end] == ch) end++
        return end - from
    }

    private fun withoutUnpaired(text: String, openChar: Char, closeChar: Char): String {
        val open = ArrayDeque<Int>()
        val drop = HashSet<Int>()
        for (i in text.indices) {
            if (text[i] == openChar) open.addLast(i)
            else if (text[i] == closeChar) {
                if (open.isEmpty()) drop.add(i) else open.removeLast()
            }
        }
        drop.addAll(open)
        if (drop.isEmpty()) return text
        return buildString(text.length) {
            for (i in text.indices) {
                if (i !in drop) append(text[i])
            }
        }
    }

    private fun cleanArabicSegment(raw: String, kind: String): String {
        val paired = withoutUnpaired(withoutUnpaired(raw, '(', ')'), '﴿', '﴾')
        val base = if (kind == "narration") paired.replace('(', ' ').replace(')', ' ') else paired
        val text = base
            .replace(MULTISPACE, " ")
            .replace(Regex("\\(\\s*\\.?\\s*"), "(")
            .replace(Regex("\\s+\\)"), ")")
            .replace(LEADING_PUNCT, "")
            .replace(SPACE_BEFORE_PUNCT, "$1")
            .trim()
        return if (LETTER_OR_DIGIT.containsMatchIn(text)) text else ""
    }

    private fun outerParenPair(text: String): Set<Int> {
        val start = text.indexOfFirst { !it.isWhitespace() }
        if (start < 0 || text[start] != '(') return emptySet()
        var depth = 0
        for (i in start until text.length) {
            if (text[i] == '(') depth++
            else if (text[i] == ')') {
                depth--
                if (depth == 0) {
                    val rest = text.substring(i + 1)
                    return if (Regex("^(?:\\s*\\[[^\\[\\]]*\\])*\\s*\\.?\\s*$").matches(rest)) {
                        setOf(start, i)
                    } else {
                        emptySet()
                    }
                }
            }
        }
        return emptySet()
    }

    // ── English translation segment parser (`utils/adhkarText.ts`) ───────────

    private sealed interface TransNode {
        data class Text(val text: String) : TransNode
        data class Label(val text: String) : TransNode
        data class Group(val children: MutableList<TransNode> = ArrayList()) : TransNode
    }

    private fun parseTranslationTree(text: String): List<TransNode> {
        val root = ArrayList<TransNode>()
        val stack = ArrayDeque<MutableList<TransNode>>().apply { addLast(root) }
        for (match in TRANSLATION_TOKEN.findAll(text)) {
            val token = match.value
            val current = stack.last()
            when {
                token == "(" -> {
                    val group = TransNode.Group()
                    current.add(group)
                    stack.addLast(group.children)
                }
                token == ")" -> {
                    if (stack.size > 1) stack.removeLast()
                }
                SOORAH_PREFIX.containsMatchIn(token) -> current.add(TransNode.Label(token))
                else -> current.add(TransNode.Text(token))
            }
        }
        while (stack.size > 1) {
            val open = stack.removeLast()
            val parent = stack.last()
            if (parent.isNotEmpty() && parent.last() is TransNode.Group) {
                parent.removeAt(parent.lastIndex)
                parent.addAll(open)
            }
        }
        return root
    }

    private fun labelText(label: String): String =
        label.replace(Regex("[\\[\\]()]"), " ").replace(MULTISPACE, " ").trim()

    private fun flatText(nodes: List<TransNode>): String = buildString {
        for (node in nodes) {
            when (node) {
                is TransNode.Text -> append(node.text)
                is TransNode.Label -> append(labelText(node.text))
                is TransNode.Group -> {
                    append('(')
                    append(flatText(node.children))
                    append(')')
                }
            }
        }
    }

    private fun ownText(nodes: List<TransNode>): String =
        nodes.joinToString("") { if (it is TransNode.Text) it.text else " " }

    private fun tidy(text: String): String = text.replace(MULTISPACE, " ").trim()

    private fun isNarrationLike(inner: String): Boolean =
        (DEFINITION.containsMatchIn(inner) && !SPEECH_HEAD.containsMatchIn(inner)) ||
            NARRATION_START.containsMatchIn(inner) ||
            inner.endsWith(":")

    private data class TransNeighbours(
        val before: String,
        val previousRole: String?,
        val after: String,
        val atStart: Boolean,
    )

    private fun neighbours(
        nodes: List<TransNode>,
        index: Int,
        roles: Map<Int, String>,
    ): TransNeighbours {
        var before = ""
        var previousRole: String? = null
        var atStart = true
        for (i in index - 1 downTo 0) {
            when (val node = nodes[i]) {
                is TransNode.Group -> {
                    atStart = false
                    if (before.trim().isEmpty()) previousRole = roles[i]
                    break
                }
                is TransNode.Text -> before = node.text + before
                is TransNode.Label -> before = labelText(node.text) + before
            }
        }
        if (before.trim().isNotEmpty()) atStart = false
        val after = buildString {
            for (i in index + 1 until nodes.size) {
                when (val node = nodes[i]) {
                    is TransNode.Group -> break
                    is TransNode.Text -> append(node.text)
                    is TransNode.Label -> append(labelText(node.text))
                }
            }
        }
        return TransNeighbours(before, previousRole, after, atStart)
    }

    private fun groupRole(
        group: List<TransNode>,
        around: TransNeighbours,
        parentKind: String,
        topLevel: Boolean,
    ): String {
        val inner = tidy(flatText(group))
        if (DIGITS_ONLY.matches(inner)) return "reference"
        val onlyLabels = group.any { it is TransNode.Label } &&
            group.all { it is TransNode.Label || (it is TransNode.Text && it.text.trim().isEmpty()) }
        if (onlyLabels) return "reference"
        if (HONORIFIC.matches(inner)) return "inline"
        if (COUNT_NOTE.containsMatchIn(ownText(group)) && inner.length <= 60) return "count"
        val firstNonBlank = group.firstOrNull { it !is TransNode.Text || it.text.trim().isNotEmpty() }
        if (firstNonBlank is TransNode.Label) return "dhikr"
        if (INTRODUCES_SPEECH.containsMatchIn(around.before)) {
            val gloss = inner.length <= 20 &&
                STARTS_WORD.containsMatchIn(around.after) &&
                !ENDS_SENTENCE.containsMatchIn(inner)
            return if (gloss) "gloss" else "quote"
        }
        if (around.atStart) {
            if (isNarrationLike(inner)) return "narration"
            if (topLevel) return "dhikr"
            return if (parentKind == "dhikr") "inline" else "gloss"
        }
        if (around.previousRole == null && AFTER_WORD.containsMatchIn(around.before)) return "gloss"
        if (isNarrationLike(inner)) return "narration"
        if (around.previousRole == "quote") return "quote"
        return if (DHIKR_START.containsMatchIn(inner)) "dhikr" else "narration"
    }

    private fun hasDhikrNode(
        nodes: List<TransNode>,
        parentKind: String = "dhikr",
        topLevel: Boolean = true,
    ): Boolean {
        val roles = HashMap<Int, String>()
        for (i in nodes.indices) {
            val node = nodes[i] as? TransNode.Group ?: continue
            val role = groupRole(node.children, neighbours(nodes, i, roles), parentKind, topLevel)
            roles[i] = role
            if (role == "dhikr" || role == "quote") return true
            if (role == "narration" && hasDhikrNode(node.children, "narration", false)) return true
        }
        return false
    }

    private fun segmentTranslationNodes(
        nodes: List<TransNode>,
        kind: String,
        topLevel: Boolean,
        out: MutableList<Pair<String, String>>,
    ) {
        val roles = HashMap<Int, String>()
        val run = ArrayList<Pair<Boolean, String>>()
        var afterQuote = false

        fun flush() {
            val text = run.filter { !it.first }.joinToString("") { it.second }
            val runKind = when {
                topLevel && run.any { it.first } -> "dhikr"
                afterQuote || INTRODUCES_SPEECH.containsMatchIn(text) -> "narration"
                else -> kind
            }
            val buf = StringBuilder()
            for ((isRef, piece) in run) {
                if (!isRef) {
                    buf.append(piece)
                } else {
                    out.add(runKind to buf.toString())
                    out.add("reference" to piece)
                    buf.setLength(0)
                }
            }
            out.add(runKind to buf.toString())
            run.clear()
        }

        nodes.forEachIndexed { index, node ->
            when (node) {
                is TransNode.Text -> run.add(false to node.text)
                is TransNode.Label -> run.add(true to labelText(node.text))
                is TransNode.Group -> {
                    val role = groupRole(node.children, neighbours(nodes, index, roles), kind, topLevel)
                    roles[index] = role
                    val inner = tidy(flatText(node.children))
                    when (role) {
                        "reference" -> run.add(true to inner)
                        "inline" -> run.add(false to inner)
                        "gloss" -> run.add(false to "($inner)")
                        "count" -> {
                            flush()
                            out.add("narration" to inner.replace(Regex("[\\[\\]()]"), " "))
                        }
                        "quote" -> {
                            flush()
                            segmentTranslationNodes(node.children, "dhikr", false, out)
                            afterQuote = true
                        }
                        "dhikr", "narration" -> {
                            flush()
                            segmentTranslationNodes(node.children, role, false, out)
                        }
                    }
                }
            }
        }
        flush()
    }
}
