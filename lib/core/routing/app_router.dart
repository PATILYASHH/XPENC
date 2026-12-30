import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/tables.dart';
import '../money.dart';
import '../../features/about/about_screen.dart';
import '../../features/search/global_search_screen.dart';
import '../../features/quick_entry/type_it_screen.dart';
import '../../features/guide/guide_screen.dart';
import '../../features/more/whats_new_screen.dart';
import '../../features/accounts/account_detail_screen.dart';
import '../../features/accounts/accounts_screen.dart';
import '../../features/accounts/archived_accounts_screen.dart';
import '../../features/add_transaction/add_transaction_screen.dart';
import '../../features/auto/archived_auto_rules_screen.dart';
import '../../features/auto/auto_rule_detail_screen.dart';
import '../../features/auto/auto_screen.dart';
import '../../features/budgets/budget_detail_screen.dart';
import '../../features/budgets/budgets_screen.dart';
import '../../features/budgets/multi_budget_detail_screen.dart';
import '../../features/budgets/multi_budget_editor_screen.dart';
import '../../features/budgets/ready_to_assign_screen.dart';
import '../../features/calendar/calendar_screen.dart';
import '../../features/calculators/calculator_kind.dart';
import '../../features/calculators/calculator_screen.dart';
import '../../features/calculators/calculations_screen.dart';
import '../../features/categories/archived_categories_screen.dart';
import '../../features/tags/tag_detail_screen.dart';
import '../../features/settings/advanced_features_screen.dart';
import '../../features/settings/live_prices_screen.dart';
import '../../features/settings/top_bar_settings_screen.dart';
import '../../features/transactions/swipe_actions_screen.dart';
import '../../features/settings/country_settings_screen.dart';
import '../../features/categories/categories_screen.dart';
import '../../features/categories/category_detail_screen.dart';
import '../../features/modes/mode_detail_screen.dart';
import '../../features/modes/mode_editor_screen.dart';
import '../../features/modes/mode_people_screen.dart';
import '../../features/modes/mode_summary_screen.dart';
import '../../features/modes/modes_screen.dart';
import '../../features/categories/category_templates_screen.dart';
import '../../features/connector/conectr_settings_screen.dart';
import '../../features/connector/connector_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/dashboard/total_money_screen.dart';
import '../../features/data_export/backup_screen.dart';
import '../../features/data_export/csv_import_screen.dart';
import '../../features/data_export/download_data_screen.dart';
import '../../features/transactions/recently_deleted_screen.dart';
import '../../features/message_capture/sms_tracking_screen.dart';
import '../../features/message_capture/ocr_feedback/ocr_correction_capture_screen.dart';
import '../../features/message_capture/ocr_feedback/ocr_correction_screen.dart';
import '../../features/message_capture/review_inbox_screen.dart';
import '../../features/more/more_screen.dart';
import '../../features/onboarding/welcome/welcome_flow.dart';
import '../../features/payees/payee_detail_screen.dart';
import '../../features/payees/payees_screen.dart';
import '../../features/payments/ussd_pay_screen.dart';
import '../../features/persons/add_group_expense_screen.dart';
import '../../features/persons/archived_persons_screen.dart';
import '../../features/persons/group_balances_screen.dart';
import '../../features/persons/group_detail_screen.dart';
import '../../features/persons/person_detail_screen.dart';
import '../../features/persons/person_entry_detail_screen.dart';
import '../../features/persons/persons_screen.dart';
import '../../features/reports/account_report_modules.dart';
import '../../features/reports/account_reports_screen.dart';
import '../../features/reports/stats_modules.dart';
import '../../features/reports/stats_screen.dart';
import '../../features/reports/xpenc_score_screen.dart';
import '../../features/savings/archived_goals_loans_screen.dart';
import '../../features/savings/loan_detail_screen.dart';
import '../../features/savings/savings_goal_detail_screen.dart';
import '../../features/savings/savings_goals_screen.dart';
import '../../features/investments/holding_detail_screen.dart';
import '../../features/investments/investments_screen.dart';
import '../../features/security/master_phrase_setup_screen.dart';
import '../../features/security/master_phrase_verify_screen.dart';
import '../../features/security/set_passcode_screen.dart';
import '../../features/security/totp_setup_screen.dart';
import '../../features/security/totp_verify_screen.dart';
import '../../features/settings/bottom_nav_settings_screen.dart';
import '../../features/settings/currency_settings_screen.dart';
import '../../features/settings/language_settings_screen.dart';
import '../../features/settings/logo_packs_screen.dart';
import '../../features/settings/dashboard_settings_screen.dart';
import '../../features/settings/data_settings_screen.dart';
import '../../features/settings/colors_settings_screen.dart';
import '../../features/settings/font_settings_screen.dart';
import '../../features/settings/general_settings_screen.dart';
import '../../features/settings/mode_budgeting_settings_screen.dart';
import '../../features/settings/notifications_settings_screen.dart';
import '../../features/settings/permissions_settings_screen.dart';
import '../../features/settings/persons_settings_screen.dart';
import '../../features/settings/quick_actions_settings_screen.dart';
import '../../features/security/key_file_setup_screen.dart';
import '../../features/settings/duress_settings_screen.dart';
import '../../features/settings/security_privacy_settings_screen.dart';
import '../../features/settings/unlock_method_settings_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/settings/widgets_screen.dart';
import '../../features/shopping/shopping_list_screen.dart';
import '../../features/shopping/shopping_lists_screen.dart';
import '../../features/tags/tag_groups_screen.dart';
import '../../features/transactions/transaction_detail_screen.dart';
import '../../features/transactions/transactions_screen.dart';
import '../widgets/app_surfaces.dart';
import 'app_shell.dart';

final _rootKey = GlobalKey<NavigatorState>();

/// A location no route matches — a stray deep link, an old bookmark on XPENC
/// web — never strands the user on an error page: they stay where they
/// were, or land on the Dashboard when there is nowhere yet (a cold start).
/// go_router's own error page was a dead end here — its Home button goes to
/// `/`, which XPENC doesn't have either.
void ignoreUnknownLocation(
  BuildContext context,
  GoRouterState state,
  GoRouter router,
) {
  debugPrint('No route for ${state.uri} — ignored');
  if (router.routerDelegate.currentConfiguration.isEmpty) {
    router.go('/dashboard');
  }
}

/// The root navigator's context, for a dialog raised from outside any screen
/// (a file opened with XPENC — see `app.dart`). Null until the router is up.
BuildContext? get appRootContext => _rootKey.currentContext;

/// Shows a SnackBar from outside any screen's own `BuildContext` — e.g. a
/// share-intake result arriving in `app.dart`, which runs before any route's
/// `build` has necessarily settled. `_rootKey`'s context always has the
/// `ScaffoldMessenger` `MaterialApp.router` installs, same as any in-screen
/// `ScaffoldMessenger.of(context)` call. A no-op if the router isn't mounted
/// yet (there is nothing to show a SnackBar over).
void showAppSnackBar(String message, {SnackBarAction? action}) {
  final context = _rootKey.currentContext;
  if (context == null) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: action,
        persist: action != null && snackBarWithActionPersists,
      ),
    );
}

/// The raw text ML Kit recognised off a shared screenshot XPENC couldn't
/// turn into a transaction. A rejected screenshot parse never reaches
/// `PendingTxns`, so without this there is no way to see what OCR actually
/// read — see `ShareIntakeRejected.recognizedText` and GitHub #25.
void showRecognizedTextDialog(String text) {
  final context = _rootKey.currentContext;
  if (context == null) return;
  showAppDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Recognised text'),
      content: SingleChildScrollView(
        child: SelectableText(
          text.trim().isEmpty ? '(nothing recognised)' : text,
          style: const TextStyle(fontFamily: 'monospace'),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// Detail screens push above the shell (`parentNavigatorKey: _rootKey`) so they
/// get a back button and hide the bottom bar, One UI style.
final appRouter = GoRouter(
  navigatorKey: _rootKey,
  initialLocation: '/dashboard',
  onException: ignoreUnknownLocation,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) =>
          AppShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/dashboard',
              builder: (_, _) => const DashboardScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/transactions',
              builder: (_, _) => const TransactionsScreen(embedded: true),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/persons',
              builder: (_, _) => const PersonsScreen(embedded: true),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/more',
              builder: (_, _) => const MoreScreen(),
              routes: [
                GoRoute(
                  path: 'budgets',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const BudgetsScreen(),
                  routes: [
                    GoRoute(
                      path: 'multi/new',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const MultiBudgetEditorScreen(),
                    ),
                    GoRoute(
                      path: 'multi/:id',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => MultiBudgetDetailScreen(
                        budgetId: int.parse(state.pathParameters['id']!),
                      ),
                    ),
                    GoRoute(
                      path: 'multi/:id/edit',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => MultiBudgetEditorScreen(
                        budgetId: int.parse(state.pathParameters['id']!),
                      ),
                    ),
                    GoRoute(
                      path: ':categoryId',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => BudgetDetailScreen(
                        categoryId: int.parse(
                          state.pathParameters['categoryId']!,
                        ),
                      ),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'calendar',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const CalendarScreen(),
                ),
                GoRoute(
                  path: 'ready-to-assign',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const ReadyToAssignScreen(),
                ),
                GoRoute(
                  path: 'settings',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const SettingsScreen(),
                  routes: [
                    GoRoute(
                      path: 'general',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const GeneralSettingsScreen(),
                    ),
                    // XPENC web's built-in Connector.
                    GoRoute(
                      path: 'connector',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const ConnectorScreen(),
                    ),
                    GoRoute(
                      path: 'mode-budgeting',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const ModeBudgetingSettingsScreen(),
                    ),
                    GoRoute(
                      path: 'persons',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const PersonsSettingsScreen(),
                    ),
                    GoRoute(
                      path: 'security',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const SecurityPrivacySettingsScreen(),
                    ),
                    GoRoute(
                      path: 'permissions',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const PermissionsSettingsScreen(),
                    ),
                    GoRoute(
                      path: 'notifications',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const NotificationsSettingsScreen(),
                    ),
                    // What goes through the Connector app: AI apps, PLANR.
                    GoRoute(
                      path: 'conectr',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const ConectrSettingsScreen(),
                    ),
                    GoRoute(
                      path: 'quick-actions',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const QuickActionsSettingsScreen(),
                    ),
                    GoRoute(
                      path: 'data',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const DataSettingsScreen(),
                    ),
                    GoRoute(
                      path: 'passcode',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => SetPasscodeScreen(
                        isRemoving:
                            state.uri.queryParameters['remove'] == 'true',
                        flow: state.uri.queryParameters['duress'] == 'true'
                            ? PasscodeFlow.duress
                            : PasscodeFlow.pin,
                        thenEnableBiometric:
                            state.uri.queryParameters['biometric'] == 'true',
                      ),
                    ),
                    GoRoute(
                      path: 'unlock/:method',
                      parentNavigatorKey: _rootKey,
                      redirect: (_, state) =>
                          UnlockMethodSettingsScreen.fromPath(
                                state.pathParameters['method'],
                              ) ==
                              null
                          ? '/more/settings/security'
                          : null,
                      builder: (_, state) => UnlockMethodSettingsScreen(
                        method: UnlockMethodSettingsScreen.fromPath(
                          state.pathParameters['method'],
                        )!,
                      ),
                    ),
                    GoRoute(
                      path: 'key-file/setup',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const KeyFileSetupScreen(),
                    ),
                    GoRoute(
                      path: 'duress',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const DuressSettingsScreen(),
                    ),
                    GoRoute(
                      path: 'master-phrase/setup',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const MasterPhraseSetupScreen(),
                    ),
                    GoRoute(
                      path: 'master-phrase/disable',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const MasterPhraseVerifyScreen(),
                    ),
                    GoRoute(
                      path: 'totp/setup',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const TotpSetupScreen(),
                    ),
                    GoRoute(
                      path: 'totp/disable',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const TotpVerifyScreen(),
                    ),
                    GoRoute(
                      path: 'widgets',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const WidgetsScreen(),
                    ),
                    GoRoute(
                      path: 'font',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const FontSettingsScreen(),
                    ),
                    // Logo packs from xpenc.in/icons (GitHub #244).
                    GoRoute(
                      path: 'logos',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const LogoPacksScreen(),
                    ),
                    GoRoute(
                      path: 'language',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const LanguageSettingsScreen(),
                    ),
                    GoRoute(
                      path: 'country',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const CountrySettingsScreen(),
                    ),
                    GoRoute(
                      path: 'advanced',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const AdvancedFeaturesScreen(),
                      routes: [
                        GoRoute(
                          path: 'sms',
                          parentNavigatorKey: _rootKey,
                          builder: (_, _) => const SmsTrackingScreen(),
                        ),
                        GoRoute(
                          path: 'top-bar',
                          parentNavigatorKey: _rootKey,
                          builder: (_, _) => const TopBarSettingsScreen(),
                        ),
                        GoRoute(
                          path: 'swipe',
                          parentNavigatorKey: _rootKey,
                          builder: (_, _) => const SwipeActionsScreen(),
                        ),
                        GoRoute(
                          path: 'live-prices',
                          parentNavigatorKey: _rootKey,
                          builder: (_, _) => const LivePricesScreen(),
                        ),
                      ],
                    ),
                    GoRoute(
                      path: 'colours',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const ColorsSettingsScreen(),
                    ),
                    GoRoute(
                      path: 'dashboard',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const DashboardSettingsScreen(),
                    ),
                    GoRoute(
                      path: 'currency',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const CurrencySettingsScreen(),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'bottom-nav',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const BottomNavSettingsScreen(),
                ),
                GoRoute(
                  path: 'about',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const AboutScreen(),
                ),
                GoRoute(
                  path: 'whats-new',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const WhatsNewScreen(),
                ),
                GoRoute(
                  path: 'guide',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const GuideScreen(),
                ),
                GoRoute(
                  // The old Bank-SMS capture page's address; OCR corrections
                  // still live under it.
                  path: 'capture',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const SmsTrackingScreen(),
                  routes: [
                    GoRoute(
                      path: 'ocr-feedback',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const OcrCorrectionScreen(),
                      routes: [
                        GoRoute(
                          path: 'new',
                          parentNavigatorKey: _rootKey,
                          builder: (_, _) => const OcrCorrectionCaptureScreen(),
                        ),
                      ],
                    ),
                  ],
                ),
                GoRoute(
                  path: 'categories',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const CategoriesScreen(),
                  routes: [
                    GoRoute(
                      path: 'templates',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const CategoryTemplatesScreen(),
                    ),
                    GoRoute(
                      path: 'archived',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const ArchivedCategoriesScreen(),
                    ),
                    // One category's totals and transactions (GitHub #169).
                    GoRoute(
                      path: ':categoryId',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => CategoryDetailScreen(
                        categoryId: int.parse(
                          state.pathParameters['categoryId']!,
                        ),
                        // `?month=2026-10` — the Dashboard's Spending list
                        // drilling in at the month it's showing.
                        month: parseMonthParam(
                          state.uri.queryParameters['month'],
                        ),
                        allTime: state.uri.queryParameters['range'] == 'all',
                      ),
                    ),
                  ],
                ),
                // Trips and events (see `Modes`).
                GoRoute(
                  path: 'modes',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const ModesScreen(),
                  routes: [
                    GoRoute(
                      path: 'new',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => ModeEditorScreen(
                        presetKey: state.uri.queryParameters['preset'],
                      ),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'tags',
                  parentNavigatorKey: _rootKey,
                  // Tags are a tab of Categories & Tags.
                  builder: (_, _) =>
                      const CategoriesScreen(initialTab: CategoriesTab.tags),
                  routes: [
                    GoRoute(
                      path: 'groups',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const TagGroupsScreen(),
                    ),
                    // One tag's transactions; hold to select and move.
                    GoRoute(
                      path: ':tagId',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => TagDetailScreen(
                        tagId: int.parse(state.pathParameters['tagId']!),
                      ),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'stats',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const StatsScreen(),
                  routes: [
                    GoRoute(
                      path: 'score',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const XpencScoreScreen(),
                    ),
                    for (final module in StatsModule.values)
                      GoRoute(
                        path: module.name,
                        parentNavigatorKey: _rootKey,
                        builder: (_, _) => StatsModuleScreen(module: module),
                      ),
                  ],
                ),
                GoRoute(
                  path: 'account-reports',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const AccountReportsScreen(),
                  routes: [
                    for (final module in AccountReportModule.values)
                      GoRoute(
                        path: module.name,
                        parentNavigatorKey: _rootKey,
                        builder: (_, _) =>
                            AccountReportModuleScreen(module: module),
                      ),
                  ],
                ),
                // The Calculations hub; each calculator keeps its own
                // route (goal shortcuts and saved quick actions open them).
                GoRoute(
                  path: 'calculations',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const CalculationsScreen(),
                ),
                for (final kind in CalculatorKind.values)
                  GoRoute(
                    path: 'calculators/${kind.name}',
                    parentNavigatorKey: _rootKey,
                    builder: (_, _) => CalculatorScreen(kind: kind),
                  ),
                GoRoute(
                  path: 'export',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const DownloadDataScreen(),
                ),
                GoRoute(
                  path: 'recently-deleted',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const RecentlyDeletedScreen(),
                ),
                GoRoute(
                  path: 'backup',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const BackupScreen(),
                ),
                GoRoute(
                  path: 'auto',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const AutoScreen(),
                  routes: [
                    GoRoute(
                      path: 'archived',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const ArchivedAutoRulesScreen(),
                    ),
                    GoRoute(
                      path: 'rule/:id',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => AutoRuleDetailScreen(
                        ruleId: int.parse(state.pathParameters['id']!),
                      ),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'shopping',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const ShoppingListsScreen(),
                  routes: [
                    GoRoute(
                      path: ':id',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => ShoppingListScreen(
                        listId: int.parse(state.pathParameters['id']!),
                      ),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'investments',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const InvestmentsScreen(),
                  routes: [
                    GoRoute(
                      path: 'holding/:id',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => HoldingDetailScreen(
                        holdingId: int.parse(state.pathParameters['id']!),
                      ),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'goals',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const SavingsGoalsScreen(),
                  routes: [
                    GoRoute(
                      path: 'archived',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const ArchivedGoalsLoansScreen(),
                    ),
                    GoRoute(
                      path: 'goal/:id',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => SavingsGoalDetailScreen(
                        goalId: int.parse(state.pathParameters['id']!),
                      ),
                    ),
                    GoRoute(
                      path: 'loan/:id',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => LoanDetailScreen(
                        accountId: int.parse(state.pathParameters['id']!),
                      ),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'accounts',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const AccountsScreen(),
                  routes: [
                    GoRoute(
                      path: 'archived',
                      parentNavigatorKey: _rootKey,
                      builder: (_, _) => const ArchivedAccountsScreen(),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'payees',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const PayeesScreen(),
                  routes: [
                    GoRoute(
                      path: ':name',
                      parentNavigatorKey: _rootKey,
                      builder: (_, state) => PayeeDetailScreen(
                        payee: Uri.decodeComponent(
                          state.pathParameters['name']!,
                        ),
                        personId: int.tryParse(
                          state.uri.queryParameters['person'] ?? '',
                        ),
                      ),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'transactions',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const TransactionsScreen(),
                ),
                GoRoute(
                  path: 'persons',
                  parentNavigatorKey: _rootKey,
                  builder: (_, _) => const PersonsScreen(),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/calendar',
              builder: (_, _) => const CalendarScreen(embedded: true),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/budgets',
              builder: (_, _) => const BudgetsScreen(embedded: true),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/accounts',
              builder: (_, _) => const AccountsScreen(embedded: true),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/stats',
              builder: (_, _) => const StatsScreen(embedded: true),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/payees',
              builder: (_, _) => const PayeesScreen(embedded: true),
            ),
          ],
        ),
      ],
    ),

    // First run.
    GoRoute(
      path: '/onboarding',
      parentNavigatorKey: _rootKey,
      builder: (_, _) => const WelcomeFlow(),
    ),

    // The ➕ button — a route pushed above the shell, not a tab.
    // With an `id` it edits that transaction instead of creating one. With a
    // `duplicate` id instead, it prefills from that transaction but still
    // creates a new one on save — see GitHub #92 — dated today, or with
    // `keepDate=1` on the source's own date (GitHub #230). With a `template` id, it
    // prefills the same way from a saved TransactionTemplateRow instead of a
    // live transaction — see GitHub #125. With `editTemplate`, it edits that
    // template itself — GitHub #205.
    GoRoute(
      path: '/add',
      parentNavigatorKey: _rootKey,
      builder: (_, state) {
        final id = state.uri.queryParameters['id'];
        final duplicateId = state.uri.queryParameters['duplicate'];
        final templateId = state.uri.queryParameters['template'];
        final editTemplateId = state.uri.queryParameters['editTemplate'];
        final type = switch (state.uri.queryParameters['type']) {
          'expense' => TxType.expense,
          'income' => TxType.income,
          'transfer' => TxType.transfer,
          _ => null,
        };
        // Only the "Pay without internet" (*99#) flow sends these — it hands
        // off what it already collected instead of making the user retype
        // it. `amount` is a plain rupee decimal string, same shape as
        // UpiLauncher's `am` param.
        final payee = state.uri.queryParameters['payee'];
        final note = state.uri.queryParameters['note'];
        final amountText = state.uri.queryParameters['amount'];
        final amount = amountText == null
            ? null
            : Money.fromRupees(double.tryParse(amountText) ?? 0);
        return AddTransactionScreen(
          transactionId: id == null ? null : int.tryParse(id),
          duplicateFromId: duplicateId == null
              ? null
              : int.tryParse(duplicateId),
          duplicateKeepsDate: state.uri.queryParameters['keepDate'] == '1',
          templateId: templateId == null ? null : int.tryParse(templateId),
          editTemplateId: editTemplateId == null
              ? null
              : int.tryParse(editTemplateId),
          initialType: type,
          initialPayee: payee,
          initialNote: note,
          initialAmount: amount,
          // An account page's Transfer out / Transfer in (GitHub #171).
          initialAccountId: int.tryParse(
            state.uri.queryParameters['from'] ?? '',
          ),
          initialToAccountId: int.tryParse(
            state.uri.queryParameters['to'] ?? '',
          ),
          plannedCostId: int.tryParse(
            state.uri.queryParameters['plannedCost'] ?? '',
          ),
          // The calendar's ➕ for a picked day, as yyyy-MM-dd.
          initialDate: DateTime.tryParse(
            state.uri.queryParameters['date'] ?? '',
          ),
          // Voice add's guess.
          initialCategoryId: int.tryParse(
            state.uri.queryParameters['category'] ?? '',
          ),
        );
      },
    ),

    // Detected bank transactions awaiting review.
    GoRoute(
      path: '/inbox',
      parentNavigatorKey: _rootKey,
      builder: (_, state) => ReviewInboxScreen(
        autoAccept: state.uri.queryParameters['accept'],
      ),
    ),

    // Search everything — held ➕ or a quick action (GitHub #209).
    GoRoute(
      path: '/search',
      parentNavigatorKey: _rootKey,
      builder: (_, _) => const GlobalSearchScreen(),
    ),

    // "34 supermarket" and it's saved — a double-tap on the ➕, a quick
    // action or a PC's ➕ sheet (GitHub #213). `listen=1` (the double-tap)
    // starts the mic too, where voice add works (GitHub #219).
    GoRoute(
      path: '/type',
      parentNavigatorKey: _rootKey,
      builder: (_, state) =>
          TypeItScreen(listen: state.uri.queryParameters['listen'] == '1'),
    ),

    GoRoute(
      path: '/import-csv',
      parentNavigatorKey: _rootKey,
      builder: (_, _) => const CsvImportScreen(),
    ),

    GoRoute(
      path: '/transaction/:id',
      parentNavigatorKey: _rootKey,
      builder: (_, state) => TransactionDetailScreen(
        transactionId: int.parse(state.pathParameters['id']!),
      ),
    ),

    // Where Total money is — the dashboard card zooms into it.
    GoRoute(
      path: '/total-money',
      parentNavigatorKey: _rootKey,
      builder: (_, _) => const TotalMoneyScreen(),
    ),

    GoRoute(
      path: '/account/:id',
      parentNavigatorKey: _rootKey,
      builder: (_, state) => AccountDetailScreen(
        accountId: int.parse(state.pathParameters['id']!),
      ),
    ),

    GoRoute(
      path: '/person/:id',
      parentNavigatorKey: _rootKey,
      builder: (_, state) =>
          PersonDetailScreen(personId: int.parse(state.pathParameters['id']!)),
    ),

    // One entry in a person's history, opened from their page.
    GoRoute(
      path: '/person/:id/entry/:entryId',
      parentNavigatorKey: _rootKey,
      builder: (_, state) => PersonEntryDetailScreen(
        personId: int.parse(state.pathParameters['id']!),
        entryId: int.parse(state.pathParameters['entryId']!),
      ),
    ),

    GoRoute(
      path: '/persons/archived',
      parentNavigatorKey: _rootKey,
      builder: (_, _) => const ArchivedPersonsScreen(),
    ),

    GoRoute(
      path: '/persons/settled',
      parentNavigatorKey: _rootKey,
      builder: (_, _) => const SettledScreen(),
    ),

    GoRoute(
      path: '/persons/ussd-pay',
      parentNavigatorKey: _rootKey,
      builder: (_, _) => const UssdPayScreen(),
    ),

    GoRoute(
      path: '/mode/:id',
      parentNavigatorKey: _rootKey,
      builder: (_, state) =>
          ModeDetailScreen(modeId: int.parse(state.pathParameters['id']!)),
    ),

    GoRoute(
      path: '/mode/:id/summary',
      parentNavigatorKey: _rootKey,
      builder: (_, state) =>
          ModeSummaryScreen(modeId: int.parse(state.pathParameters['id']!)),
    ),

    GoRoute(
      path: '/mode/:id/people',
      parentNavigatorKey: _rootKey,
      builder: (_, state) =>
          ModePeopleScreen(modeId: int.parse(state.pathParameters['id']!)),
    ),

    GoRoute(
      path: '/mode/:id/edit',
      parentNavigatorKey: _rootKey,
      builder: (_, state) =>
          ModeEditorScreen(modeId: int.parse(state.pathParameters['id']!)),
    ),

    GoRoute(
      path: '/group/:id',
      parentNavigatorKey: _rootKey,
      builder: (_, state) =>
          GroupDetailScreen(groupId: int.parse(state.pathParameters['id']!)),
    ),

    GoRoute(
      path: '/group/:id/add-expense',
      parentNavigatorKey: _rootKey,
      builder: (_, state) => AddGroupExpenseScreen(
        groupId: int.parse(state.pathParameters['id']!),
      ),
    ),

    GoRoute(
      path: '/group/:id/balances',
      parentNavigatorKey: _rootKey,
      builder: (_, state) =>
          GroupBalancesScreen(groupId: int.parse(state.pathParameters['id']!)),
    ),
  ],
);
