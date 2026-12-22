package com.yash.xpenc

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * The home-screen "Budget ring" widget (GitHub #256, the sketch in the
 * thread): every budget as one arc of a ring, filled as far as it's spent,
 * with spent and the total budget in the middle. The ring is a picture the
 * app draws (`WidgetCharts.paintBudgetRing`) — RemoteViews can't draw an
 * arc — and the figures are real text, so they stay sharp and follow the
 * phone's light/dark theme. Data: `budget_ring_*`, from
 * `lib/core/home_widget/home_widget_service.dart`.
 */
class BudgetRingWidgetProvider : HomeWidgetProvider() {

  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    val spent = widgetData.getString("budget_ring_spent", null)
    val limit = widgetData.getString("budget_ring_limit", null)
    val over = widgetData.getBoolean("budget_ring_over", false)
    val image = widgetData.getString("budget_ring_image", null)

    appWidgetIds.forEach { widgetId ->
      val views =
          RemoteViews(context.packageName, R.layout.budget_ring_widget).apply {
            setOnClickPendingIntent(
                R.id.widget_root,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
            )
            WidgetRows.setChart(this, R.id.widget_ring_image, image)
            val empty = spent == null
            setViewVisibility(R.id.widget_ring_empty, if (empty) View.VISIBLE else View.GONE)
            setViewVisibility(R.id.widget_ring_spent, if (empty) View.GONE else View.VISIBLE)
            setViewVisibility(R.id.widget_ring_limit, if (empty) View.GONE else View.VISIBLE)
            if (!empty) {
              setTextViewText(R.id.widget_ring_spent, spent)
              setTextViewText(R.id.widget_ring_limit, limit ?: "")
              // Within budget, spent reads in the ordinary text colour; past
              // it, red — the limit stays green either way.
              setTextColor(
                  R.id.widget_ring_spent,
                  context.getColor(if (over) R.color.widget_expense else R.color.widget_text_primary),
              )
            }
          }
      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }
}
