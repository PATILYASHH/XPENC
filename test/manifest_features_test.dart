import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Play reads some permissions as "this app needs that hardware" and hides
/// the app from (and stops updating it on) every device without it, unless
/// the manifest says the hardware is optional. 1.6.7's first upload added
/// RECORD_AUDIO for voice add and dropped 19 devices with no microphone.
/// Each of these is an optional extra in XPENC, so each must say so.
void main() {
  // Android's "permissions that imply feature requirements" table.
  const implied = {
    'android.permission.CAMERA': 'android.hardware.camera',
    'android.permission.RECORD_AUDIO': 'android.hardware.microphone',
    'android.permission.ACCESS_FINE_LOCATION': 'android.hardware.location',
    'android.permission.ACCESS_COARSE_LOCATION': 'android.hardware.location',
    'android.permission.BLUETOOTH': 'android.hardware.bluetooth',
    'android.permission.BLUETOOTH_ADMIN': 'android.hardware.bluetooth',
    'android.permission.CALL_PHONE': 'android.hardware.telephony',
    'android.permission.SEND_SMS': 'android.hardware.telephony',
    'android.permission.CHANGE_WIFI_STATE': 'android.hardware.wifi',
  };

  test('every hardware a permission implies is declared not required', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final permissions = RegExp(
      r'<uses-permission[^>]*android:name="([^"]+)"',
    ).allMatches(manifest).map((m) => m[1]!).toSet();
    final optional = RegExp(
      r'<uses-feature\s+android:name="([^"]+)"\s+android:required="false"',
    ).allMatches(manifest).map((m) => m[1]!).toSet();
    for (final p in permissions.where(implied.containsKey)) {
      expect(
        optional,
        contains(implied[p]),
        reason:
            '$p makes Play require ${implied[p]}: add '
            '<uses-feature android:name="${implied[p]}" '
            'android:required="false"/> to the main manifest.',
      );
    }
  });
}
