// @ai-generated
package expo.modules.bayaanwidgets

/**
 * The page the Continue Reading widget shows and opens. Mirrors
 * ContinueReadingLogic in WidgetLogic.swift.
 *
 * A snapshot's `page` is a Madani page. A page of another edition comes with
 * its own number and its edition's page count, and is shown and opened as
 * such.
 */
object ContinueReadingLogic {
  /** The Madani page count: the fallback for a snapshot without pageCount. */
  const val MUSHAF_PAGES = 604

  fun shownPage(lastRead: WidgetLastRead?): Int = lastRead?.editionPage ?: lastRead?.page ?: 1

  fun pageCount(lastRead: WidgetLastRead?): Int = lastRead?.pageCount ?: MUSHAF_PAGES

  /** The app path the widget opens: the Madani `page` with the edition would open another page. */
  fun link(lastRead: WidgetLastRead?): String {
    val edition = lastRead?.edition
    val editionPage = lastRead?.editionPage
    return if (edition != null && editionPage != null) {
      "mushaf/$editionPage?edition=$edition"
    } else {
      "mushaf/${lastRead?.page ?: 1}"
    }
  }
}
