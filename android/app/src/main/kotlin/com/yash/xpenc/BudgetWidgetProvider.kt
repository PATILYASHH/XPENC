package com.yash.xpenc

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * The home-screen "Budgets" widget: up to three budgets, closest to (or
 * past) their limit first — the same lines and order Stats/Budgets show,
 * just the top of the list — each with a bar in its category's colour.
 *
 * Data (`budget_summary`) is pushed from Dart via
 * `HomeWidget.saveWidgetData` — see
 * `lib/core/home_widget/home_widget_service.dart`. Money is formatted in
 * Dart, not here: RemoteViews has no access to the app's currency/locale
 * config, and duplicating that logic in Kotlin would drift from it.
 */
class BudgetWidgetProvider : HomeWidgetProvider() {

  companion object {
    private val ROWS =
        listOf(
            WidgetRows.Row(R.id.widget_budget_row_1, R.id.widget_budget_name_1, R.id.widget_budget_value_1, R.id.widget_budget_bar_1),
            WidgetRows.Row(R.id.widget_budget_row_2, R.id.widget_budget_name_2, R.id.widget_budget_value_2, R.id.widget_budget_bar_2),
            WidgetRows.Row(R.id.widget_budget_row_3, R.id.widget_budget_name_3, R.id.widget_budget_value_3, R.id.widget_budget_bar_3),
        )
  }

  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    val lines = WidgetRows.parse(widgetData.getString("budget_summary", null))
    appWidgetIds.forEach { widgetId ->
      val views =
          RemoteViews(context.packageName, R.layout.budget_widget).apply {
            setOnClickPendingIntent(
                R.id.widget_root,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
            )
            WidgetRows.bind(this, ROWS, lines, R.id.widget_budget_empty)
          }
      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }
}
