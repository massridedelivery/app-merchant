import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/core/widgets/mass_loading_m.dart';
import 'package:merchant_app/features/auth/presentation/screens/splash_screen.dart';
import 'package:merchant_app/features/auth/presentation/screens/welcome_screen.dart';

final _logo = find.image(const AssetImage('assets/icon/icon_m_mark.png'));

void main() {
  testWidgets('the welcome screen shows the Mass Merchant logo',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: WelcomeScreen()));
    expect(_logo, findsOneWidget);
  });

  testWidgets('the splash shows the same logo', (tester) async {
    await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: SplashScreen())));
    expect(_logo, findsOneWidget);
    await tester.pump(const Duration(seconds: 3)); // its minimum hold
  });

  testWidgets('loading fills the logo, in the size it was given',
      (tester) async {
    await tester.pumpWidget(const Center(child: MassLoadingM(size: 72)));
    // The faint one and the one filling over it.
    expect(_logo, findsNWidgets(2));
    expect(tester.getSize(find.byType(MassLoadingM)), const Size(72, 72));
  });

  // Android draws a notification's small icon from its transparency alone, so
  // the full-colour launcher icon comes out as a solid blob.
  test('no Android notification uses the launcher icon', () {
    final service =
        File('lib/core/notifications/push_notification_service.dart')
            .readAsStringSync();
    expect(service, isNot(contains('@mipmap/ic_launcher')));

    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest,
        contains('com.google.firebase.messaging.default_notification_icon'));
    for (final density in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      expect(
          File('android/app/src/main/res/drawable-$density/ic_notification.png')
              .existsSync(),
          isTrue,
          reason: density);
    }
  });
}
