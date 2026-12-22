package com.yash.xpenc

import android.content.res.ColorStateList
import android.graphics.BitmapFactory
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray

/**
 * What the list widgets (Budgets, Budget rings, Goals, Loans) share: one
 * row is a name, a figure, a bar and a colour dot, read from the JSON the
 * app saves — `[{"name", "value", "percent", "color"}]`, every figure
 * already formatted in the app's language and currency (see
 * `lib/core/home_widget/home_widget_service.dart`).
 */
internal object WidgetRows {

  data class Line(val name: String, val value: String, val percent: Int, val color: Int?)

  /** The ids of one row's views — any of them may be absent (0). */
  data class Row(
      val row: Int,
      val name: Int,
      val value: Int,
      val bar: Int = 0,
      val dot: Int = 0,
  )

  /** Anything malformed yields no lines. */
  fun parse(raw: String?): List<Line> {
    if (raw.isNullOrEmpty()) return emptyList()
    return try {
      val array = JSONArray(raw)
      (0 until array.length()).mapNotNull { i ->
        val obj = array.optJSONObject(i) ?: return@mapNotNull null
        val name = obj.optString("name", null) ?: return@mapNotNull null
        val value = obj.optString("value", null) ?: return@mapNotNull null
        Line(
            name = name,
            value = value,
            percent = obj.optInt("percent", 0),
            color = if (obj.has("color")) obj.optLong("color").toInt() else null,
        )
      }
    } catch (e: Exception) {
      emptyList()
    }
  }

  /**
   * Fills [rows] from [lines], hiding the rows past the last line and
   * showing [emptyId] instead when there are none. A bar over 100% reads
   * full and turns red; on Android 12+ every bar takes its own colour.
   */
  fun bind(views: RemoteViews, rows: List<Row>, lines: List<Line>, emptyId: Int) {
    views.setViewVisibility(emptyId, if (lines.isEmpty()) View.VISIBLE else View.GONE)
    rows.forEachIndexed { index, ids ->
      val line = lines.getOrNull(index)
      if (line == null) {
        views.setViewVisibility(ids.row, View.GONE)
        return@forEachIndexed
      }
      views.setViewVisibility(ids.row, View.VISIBLE)
      views.setTextViewText(ids.name, line.name)
      views.setTextViewText(ids.value, line.value)
      val color = if (line.percent > 100) OVER else line.color
      if (ids.bar != 0) {
        views.setProgressBar(ids.bar, 100, line.percent.coerceIn(0, 100), false)
        if (color != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
          views.setColorStateList(ids.bar, "setProgressTintList", ColorStateList.valueOf(color))
        }
      }
      if (ids.dot != 0 && line.color != null) {
        views.setInt(ids.dot, "setColorFilter", line.color)
      }
    }
  }

  /**
   * The ring picture the app drew. Until there is one, nothing — never the
   * layout's own sample picture, which is only for the widget picker.
   */
  fun setChart(views: RemoteViews, imageId: Int, path: String?) {
    val bitmap =
        if (path.isNullOrEmpty()) null
        else try {
          BitmapFactory.decodeFile(path)
        } catch (e: Exception) {
          null
        }
    if (bitmap == null) {
      views.setImageViewResource(imageId, android.R.color.transparent)
    } else {
      views.setImageViewBitmap(imageId, bitmap)
    }
  }

  /** Red, for a budget past its limit — `widget_expense`. */
  private const val OVER = 0xFFDC2626.toInt()
}
