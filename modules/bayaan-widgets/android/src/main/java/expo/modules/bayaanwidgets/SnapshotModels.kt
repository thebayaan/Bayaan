package expo.modules.bayaanwidgets

import org.json.JSONObject

data class WidgetTrack(
  val surahId: Int, val surahName: String, val reciterId: String, val reciterName: String,
  val rewayatId: String?, val artworkFile: String?, val isUserUpload: Boolean,
)
data class WidgetNowPlaying(
  val track: WidgetTrack, val isPlaying: Boolean, val positionSec: Double, val durationSec: Double,
  val rate: Double,
)
data class WidgetReciter(val id: String, val name: String, val artworkFile: String?)
data class WidgetLastRead(
  val page: Int, val surahId: Int, val surahName: String, val juz: Int, val openingText: String,
  // @ai-start
  // Set only on a page of another page edition than the Madani one ("indopak", IndoPak's own
  // pages): `page` is then still a Madani page, for older builds (the page read when it was a
  // Madani page, else the Madani page that holds most of it). Null on Madani pages and in older
  // snapshots.
  val edition: String? = null, val editionPage: Int? = null, val pageCount: Int? = null,
  // @ai-end
)
data class WidgetTasbeehEntry(val count: Int, val target: Int, val day: String)
data class WidgetSnapshot(
  val version: Int, val generatedAt: Long, val theme: String,
  val nowPlaying: WidgetNowPlaying?, val upNext: List<WidgetTrack>, val recent: List<WidgetTrack>,
  val defaultReciter: WidgetReciter?, val reciterRecents: Map<String, List<WidgetTrack>>,
  val lastRead: WidgetLastRead?, val tasbeeh: Map<String, WidgetTasbeehEntry>,
  val adhkar: WidgetAdhkarPlayback? = null, // @ai
)

/** The adhkar player's state (its own player, not nowPlaying); written since #454. */ // @ai
data class WidgetAdhkarPlayback(val superId: String, val dhikrId: String, val isPlaying: Boolean) // @ai

object SnapshotModels {
  const val VERSION = 1

  private fun JSONObject.optStringOrNull(key: String): String? =
    if (isNull(key)) null else getString(key)

  // @ai-start
  // Null for a missing key (isNull is true then), never optInt's 0: a widget would show page 0.
  private fun JSONObject.optIntOrNull(key: String): Int? =
    if (isNull(key)) null else getInt(key)
  // @ai-end

  private fun track(o: JSONObject) = WidgetTrack(
    o.getInt("surahId"), o.getString("surahName"), o.getString("reciterId"),
    o.getString("reciterName"), o.optStringOrNull("rewayatId"),
    o.optStringOrNull("artworkFile"), o.getBoolean("isUserUpload"),
  )

  private fun tracks(o: JSONObject, key: String): List<WidgetTrack> {
    val arr = o.getJSONArray(key)
    return (0 until arr.length()).map { track(arr.getJSONObject(it)) }
  }

  /** Returns null for malformed JSON or a different schema version. */
  fun decode(json: String): WidgetSnapshot? = try {
    val o = JSONObject(json)
    if (o.getInt("version") != VERSION) null else {
      val np = if (o.isNull("nowPlaying")) null else o.getJSONObject("nowPlaying").let {
        WidgetNowPlaying(track(it.getJSONObject("track")), it.getBoolean("isPlaying"),
          it.getDouble("positionSec"), it.getDouble("durationSec"), it.getDouble("rate"))
      }
      val dr = if (o.isNull("defaultReciter")) null else o.getJSONObject("defaultReciter").let {
        WidgetReciter(it.getString("id"), it.getString("name"), it.optStringOrNull("artworkFile"))
      }
      val lr = if (o.isNull("lastRead")) null else o.getJSONObject("lastRead").let {
        // @ai-start
        // The edition fields are absent on Madani pages and in older snapshots.
        WidgetLastRead(it.getInt("page"), it.getInt("surahId"), it.getString("surahName"),
          it.getInt("juz"), it.getString("openingText"), it.optStringOrNull("edition"),
          it.optIntOrNull("editionPage"), it.optIntOrNull("pageCount"))
        // @ai-end
      }
      // @ai-start
      val ad = if (!o.has("adhkar") || o.isNull("adhkar")) null else o.getJSONObject("adhkar").let {
        WidgetAdhkarPlayback(it.getString("superId"), it.getString("dhikrId"), it.getBoolean("isPlaying"))
      }
      // @ai-end
      val rr = o.getJSONObject("reciterRecents")
      val tb = o.getJSONObject("tasbeeh")
      WidgetSnapshot(
        VERSION, o.getLong("generatedAt"), o.getString("theme"), np,
        tracks(o, "upNext"), tracks(o, "recent"), dr,
        rr.keys().asSequence().associateWith { tracks(rr, it) }, lr,
        tb.keys().asSequence().associateWith { k ->
          tb.getJSONObject(k).let { WidgetTasbeehEntry(it.getInt("count"), it.getInt("target"), it.getString("day")) }
        },
        ad, // @ai
      )
    }
  } catch (e: Exception) { null }
}
