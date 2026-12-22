package com.yash.xpenc

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * The home-screen "Loans" widget (GitHub #256): up to three loans still
 * being paid, each with what's left and a bar for how much is paid off, in
 * the loan's colour. Data (`loans_lines`) comes from
 * `lib/core/home_widget/home_widget_service.dart`.
 */
class LoansWidgetProvider : HomeWidgetProvider() {

  companion object {
    private val ROWS =
        listOf(
            WidgetRows.Row(R.id.widget_loan_row_1, R.id.widget_loan_name_1, R.id.widget_loan_value_1, R.id.widget_loan_bar_1),
            WidgetRows.Row(R.id.widget_loan_row_2, R.id.widget_loan_name_2, R.id.widget_loan_value_2, R.id.widget_loan_bar_2),
            WidgetRows.Row(R.id.widget_loan_row_3, R.id.widget_loan_name_3, R.id.widget_loan_value_3, R.id.widget_loan_bar_3),
        )
  }

  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    val lines = WidgetRows.parse(widgetData.getString("loans_lines", null))
    appWidgetIds.forEach { widgetId ->
      val views =
          RemoteViews(context.packageName, R.layout.loans_widget).apply {
            setOnClickPendingIntent(
                R.id.widget_root,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
            )
            WidgetRows.bind(this, ROWS, lines, R.id.widget_loan_empty)
          }
      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }
}
