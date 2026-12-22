package com.yash.xpenc

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * The home-screen "Quick Add" widget: the "+ Money out" / "+ Money in"
 * shortcuts, for anyone who wants a dedicated one-tap-to-log tile without
 * the Balance widget's balance line taking up space, plus Type it and
 * Voice (GitHub #256) — the Type it screen, with the mic already on for
 * Voice. No widget data of its own: every tap deep-links into the app.
 */
class QuickAddWidgetProvider : HomeWidgetProvider() {

  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    appWidgetIds.forEach { widgetId ->
      val views =
          RemoteViews(context.packageName, R.layout.quick_add_widget).apply {
            val addExpense =
                HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    Uri.parse("homewidget://add?type=expense"),
                )
            setOnClickPendingIntent(R.id.widget_add_expense, addExpense)

            val addIncome =
                HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    Uri.parse("homewidget://add?type=income"),
                )
            setOnClickPendingIntent(R.id.widget_add_income, addIncome)

            // Type it / Voice (GitHub #256): the whole entry in one line.
            setOnClickPendingIntent(
                R.id.widget_type_it,
                HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    Uri.parse("homewidget://type"),
                ),
            )
            setOnClickPendingIntent(
                R.id.widget_voice,
                HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    Uri.parse("homewidget://type?listen=1"),
                ),
            )
          }

      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }
}
