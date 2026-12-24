import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/connector/ai/ai_memory.dart';
import 'package:xpenc/core/connector/shared/shared_bridge.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/platform/platform_features.dart';
import 'package:xpenc/core/routing/app_router.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/connector/conectr_settings_screen.dart';
import 'package:xpenc/features/message_capture/review_inbox_screen.dart';

/// AI apps' suggestions in the Review Inbox, and Settings → CONECTR.
void main() {
  const channel = MethodChannel('xpenc/connector');
  const changes = EventChannel('xpenc/connector/changes');
  late AppDatabase db;
  late int bank;
  final calls = <MethodCall>[];
  var requests = '';
  MockStreamHandlerEventSink? connector;

  TestDefaultBinaryMessenger messenger() =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  String asRequests(List<String> ids) => jsonEncode({
    'signedIn': true,
    'requests': [
      for (final id in ids)
        {
          'id': id,
          'action': 'add_transaction',
          'summary': 'Add expense $id',
          'payload': {
            'type': 'expense',
            'amount': 45000,
            'accountId': bank,
            'date': '2026-12-20',
          },
        },
    ],
  });

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    PlatformFeatures.debugIsIOS = false;
    AiMemory.debugDir = Directory.systemTemp.createTempSync('xpenc_ai_');
    AiMemory.debugForget();
    SharedBridge.debugForget();
    db = AppDatabase(NativeDatabase.memory());
    bank = await db.addAccount(
      name: 'HDFC',
      type: AccountType.bank,
      colorValue: 0xFF000000,
      iconKey: 'bank',
      openingBalance: const Money(1000000),
    );
    calls.clear();
    requests = asRequests([]);
    messenger()
      ..setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return switch (c.method) {
          'aiRequests' => requests,
          'load' || 'shared' => {'installed': true},
          _ => true,
        };
      })
      ..setMockStreamHandler(
        changes,
        MockStreamHandler.inline(
          onListen: (_, sink) {
            connector = sink;
          },
          onCancel: (_) {
            connector = null;
          },
        ),
      );
  });
  tearDown(() async {
    messenger()
      ..setMockMethodCallHandler(channel, null)
      ..setMockStreamHandler(changes, null);
    PlatformFeatures.debugIsIOS = null;
    await db.close();
    AiMemory.debugDir!.deleteSync(recursive: true);
    AiMemory.debugDir = null;
    AiMemory.debugForget();
  });

  /// Lets real file writes and the fake clock take turns until [done].
  Future<void> settle(WidgetTester tester, [bool Function()? done]) async {
    for (var i = 0; i < (done == null ? 12 : 150); i++) {
      if (done != null && done()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  bool shows(String text) => find.text(text).evaluate().isNotEmpty;

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light, home: screen),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('a suggestion shows in the Review Inbox and is added on Accept', (
    tester,
  ) async {
    requests = asRequests(['one']);
    await pump(tester, const ReviewInboxScreen());
    expect(find.text('Add expense one'), findsOneWidget);
    expect(calls.map((c) => c.method), contains('aiSync'));

    await tester.tap(find.text('Accept'));
    await settle(tester, () => !shows('Add expense one'));
    expect(find.text('Add expense one'), findsNothing);
    final all = await tester.runAsync(
      () => db.watchTransactionsBetween(DateTime(2000), DateTime(2100)).first,
    );
    expect(all!.single.amount.paise, 45000);
    await unmount(tester);
  });

  testWidgets("one accepted on Connector's notification goes in by itself, "
      'the others wait', (tester) async {
    requests = asRequests(['one', 'two']);
    await pump(tester, const ReviewInboxScreen(autoAccept: 'two'));
    await settle(tester, () => !shows('Add expense two'));
    expect(find.text('Add expense two'), findsNothing);
    expect(find.text('Add expense one'), findsOneWidget);
    final all = await tester.runAsync(
      () => db.watchTransactionsBetween(DateTime(2000), DateTime(2100)).first,
    );
    expect(all, hasLength(1));
    await unmount(tester);
  });

  testWidgets('one that arrives while the inbox is open appears, and Reject '
      'adds nothing', (tester) async {
    await pump(tester, const ReviewInboxScreen());
    expect(find.text('Nothing to review.'), findsOneWidget);

    requests = asRequests(['late']);
    connector!.success(null);
    await settle(tester, () => shows('Add expense late'));
    expect(find.text('Add expense late'), findsOneWidget);

    await tester.tap(find.text('Reject'));
    await settle(tester, () => !shows('Add expense late'));
    expect(find.text('Add expense late'), findsNothing);
    final all = await tester.runAsync(
      () => db.watchTransactionsBetween(DateTime(2000), DateTime(2100)).first,
    );
    expect(all, isEmpty);
    await unmount(tester);
  });

  Future<void> pumpDashboard(WidgetTester tester, {bool decoy = false}) async {
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          if (decoy) decoyActiveProvider.overrideWith((ref) => true),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: appRouter,
        ),
      ),
    );
    appRouter.go('/dashboard');
    await settle(tester);
  }

  Finder inboxCount(String count) => find.descendant(
    of: find.byKey(const ValueKey('top-bar-inbox')),
    matching: find.text(count),
  );

  testWidgets('the Dashboard shows up to three, the inbox button counts all', (
    tester,
  ) async {
    requests = asRequests(['one', 'two', 'three', 'four']);
    await pumpDashboard(tester);
    expect(find.text('Suggested by AI'), findsOneWidget);
    expect(find.text('Accept'), findsNWidgets(3));
    expect(find.text('Add expense four'), findsNothing);
    expect(inboxCount('4'), findsOneWidget);

    await tester.tap(find.text('Accept').first);
    await settle(tester, () => !shows('Add expense one'));
    expect(find.text('Add expense four'), findsOneWidget);
    expect(inboxCount('3'), findsOneWidget);
    final all = await tester.runAsync(
      () => db.watchTransactionsBetween(DateTime(2000), DateTime(2100)).first,
    );
    expect(all, hasLength(1));
    await unmount(tester);
  });

  testWidgets('one that arrives pops up on the Dashboard, and Reject clears '
      'the card and the count', (tester) async {
    await pumpDashboard(tester);
    expect(find.text('Suggested by AI'), findsNothing);
    expect(inboxCount('0'), findsNothing);

    requests = asRequests(['late']);
    connector!.success(null);
    await settle(tester, () => shows('Add expense late'));
    expect(inboxCount('1'), findsOneWidget);

    await tester.tap(find.text('Reject'));
    await settle(tester, () => !shows('Add expense late'));
    expect(find.text('Suggested by AI'), findsNothing);
    expect(inboxCount('1'), findsNothing);
    await unmount(tester);
  });

  testWidgets('the Dashboard shows none while suggestions are off', (
    tester,
  ) async {
    await tester.runAsync(() => AiMemory.setSuggest(false));
    requests = asRequests(['one']);
    await pumpDashboard(tester);
    expect(find.text('Suggested by AI'), findsNothing);
    expect(inboxCount('1'), findsNothing);
    await unmount(tester);
  });

  testWidgets('the Dashboard shows none in the decoy', (tester) async {
    requests = asRequests(['one']);
    await pumpDashboard(tester, decoy: true);
    expect(find.text('Suggested by AI'), findsNothing);
    expect(inboxCount('1'), findsNothing);
    await unmount(tester);
  });

  testWidgets('Settings: modules appear with the switch, and each one sends '
      'a new copy', (tester) async {
    await pump(tester, const ConectrSettingsScreen());
    expect(find.text('Transactions'), findsNothing);

    int copies() => calls.where((c) => c.method == 'publishAiSnapshot').length;
    await tester.tap(find.text('Share with AI through CONECTR'));
    await settle(tester, () => shows('Transactions') && copies() == 1);
    await tester.tap(find.text('Transactions'));
    await settle(tester, () => copies() == 2);
    final access = (await tester.runAsync(AiMemory.access))!;
    expect(access.read, isTrue);
    expect(access.modules, isNot(contains(AiModule.transactions)));
    expect(calls.where((c) => c.method == 'publishAiSnapshot'), hasLength(2));

    await tester.tap(find.text('Suggest entries'));
    await settle(tester, () => !shows('Review Inbox') && copies() == 3);
    final copy = calls.lastWhere((c) => c.method == 'publishAiSnapshot');
    expect(jsonDecode(copy.arguments as String)['canSuggest'], isFalse);
    expect((await tester.runAsync(AiMemory.access))!.suggest, isFalse);
    expect(find.text('Review Inbox'), findsNothing);
    await unmount(tester);
  });

  test('two listeners both hear Connector, also once one has left', () async {
    var a = 0, b = 0;
    final first = const SharedBridge().changes.listen((_) => a++);
    final second = const SharedBridge().changes.listen((_) => b++);
    await pumpEventQueue();
    connector!.success(null);
    await pumpEventQueue();
    expect((a, b), (1, 1));
    await second.cancel();
    connector!.success(null);
    await pumpEventQueue();
    expect((a, b), (2, 1));
    await first.cancel();
  });
}
