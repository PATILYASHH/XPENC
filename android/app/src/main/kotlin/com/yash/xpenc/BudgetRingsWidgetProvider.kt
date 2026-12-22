package com.yash.xpenc

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * The home-screen "Budget rings" widget (GitHub #256): the three most
 * pressing budgets as rings inside each other, each closing as its budget
 * is spent, beside a legend. The rings are a picture the app draws
 * (`WidgetCharts.paintRings`); the legend is real text, each dot in its
 * ring's colour. Data: `budget_rings_*`, from
 * `lib/core/home_widget/home_widget_service.dart`.
 */
class BudgetRingsWidgetProvider : HomeWidgetProvider() {

  companion object {
    private val ROWS =
        listOf(
            WidgetRows.Row(R.id.widget_rings_row_1, R.id.widget_rings_name_1, R.id.widget_rings_value_1, dot = R.id.widget_rings_dot_1),
            WidgetRows.Row(R.id.widget_rings_row_2, R.id.widget_rings_name_2, R.id.widget_rings_value_2, dot = R.id.widget_rings_dot_2),
            WidgetRows.Row(R.id.widget_rings_row_3, R.id.widget_rings_name_3, R.id.widget_rings_value_3, dot = R.id.widget_rings_dot_3),
        )
  }

  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    val lines = WidgetRows.parse(widgetData.getString("budget_rings_lines", null))
    val image = widgetData.getString("budget_rings_image", null)
    appWidgetIds.forEach { widgetId ->
      val views =
          RemoteViews(context.packageName, R.layout.budget_rings_widget).apply {
            setOnClickPendingIntent(
                R.id.widget_root,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
            )
            WidgetRows.setChart(this, R.id.widget_rings_image, image)
            WidgetRows.bind(this, ROWS, lines, R.id.widget_rings_empty)
          }
      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }
}
