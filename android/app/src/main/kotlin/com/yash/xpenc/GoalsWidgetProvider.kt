package com.yash.xpenc

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * The home-screen "Goals" widget (GitHub #256): up to three goals, most
 * funded first, each with what's saved of its target and a bar in the
 * goal's colour. Data (`goals_lines`) comes from
 * `lib/core/home_widget/home_widget_service.dart`.
 */
class GoalsWidgetProvider : HomeWidgetProvider() {

  companion object {
    private val ROWS =
        listOf(
            WidgetRows.Row(R.id.widget_goal_row_1, R.id.widget_goal_name_1, R.id.widget_goal_value_1, R.id.widget_goal_bar_1),
            WidgetRows.Row(R.id.widget_goal_row_2, R.id.widget_goal_name_2, R.id.widget_goal_value_2, R.id.widget_goal_bar_2),
            WidgetRows.Row(R.id.widget_goal_row_3, R.id.widget_goal_name_3, R.id.widget_goal_value_3, R.id.widget_goal_bar_3),
        )
  }

  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    val lines = WidgetRows.parse(widgetData.getString("goals_lines", null))
    appWidgetIds.forEach { widgetId ->
      val views =
          RemoteViews(context.packageName, R.layout.goals_widget).apply {
            setOnClickPendingIntent(
                R.id.widget_root,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
            )
            WidgetRows.bind(this, ROWS, lines, R.id.widget_goal_empty)
          }
      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }
}
