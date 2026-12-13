import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// GitHub #254: holding XPENC's icon offers Money out / Money in. They send
/// the Quick Add widget's own intent, so they only work while it matches
/// what the manifest and `HomeWidgetService` accept.
void main() {
  const res = 'android/app/src/main/res';
  final shortcuts = File('$res/xml/shortcuts.xml').readAsStringSync();
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();
  final strings = File('$res/values/strings.xml').readAsStringSync();

  test('the manifest declares them on the launcher activity', () {
    expect(manifest, contains('android:name="android.app.shortcuts"'));
    expect(manifest, contains('android:resource="@xml/shortcuts"'));
  });

  test('each opens Add, the way a widget tap does', () {
    const launch = 'es.antonborri.home_widget.action.LAUNCH';
    // MainActivity must still accept the widget's launch action.
    expect(manifest, contains(launch));

    final data = RegExp(r'android:data="([^"]+)"')
        .allMatches(shortcuts)
        .map((m) => Uri.parse(m.group(1)!))
        .toList();
    expect(data, hasLength(2));
    for (final uri in data) {
      expect(uri.scheme, 'homewidget');
      expect(uri.host, 'add'); // What HomeWidgetService opens.
      expect(['expense', 'income'], contains(uri.queryParameters['type']));
    }
    expect(
      RegExp('android:action="$launch"').allMatches(shortcuts),
      hasLength(2),
    );
    expect(
      RegExp('android:targetClass="com.yash.xpenc.MainActivity"')
          .allMatches(shortcuts),
      hasLength(2),
    );
  });

  test('every label and icon they name exists', () {
    for (final m in RegExp(r'@string/(\w+)').allMatches(shortcuts)) {
      expect(strings, contains('name="${m.group(1)}"'));
    }
    for (final m in RegExp(r'@drawable/(\w+)').allMatches(shortcuts)) {
      expect(File('$res/drawable/${m.group(1)}.xml').existsSync(), isTrue);
    }
  });
}
