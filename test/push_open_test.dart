import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:merchant_app/core/notifications/push_target.dart';
import 'package:merchant_app/core/router/app_router_holder.dart';

GoRouter router(String initial) => GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(path: '/splash', builder: (_, _) => const Text('splash')),
        GoRoute(path: '/', builder: (_, _) => const Text('home')),
        GoRoute(path: '/known', builder: (_, _) => const Text('known')),
      ],
    );

void main() {
  setUp(() {
    pendingTabIndex = null;
    pendingOrder = null;
    appRouter = null;
  });

  // From a cold start (still on the splash) and with the app already open.
  for (final from in ['/splash', '/']) {
    group('tapped from $from', () {
      Future<void> tap(WidgetTester tester, Map<String, dynamic> data) async {
        final r = appRouter = router(from);
        addTearDown(r.dispose);
        await tester.pumpWidget(MaterialApp.router(routerConfig: r));
        openPush(data);
        await tester.pumpAndSettle();
      }

      const cases = {
        'new_food_order': false,
        'order_cancelled': true,
        'order_delivered': true,
      };
      cases.forEach((type, inHistory) {
        testWidgets('$type opens the Orders tab on that order',
            (tester) async {
          await tap(tester,
              {'type': type, 'order_id': 'o1', 'route': '/orders/o1'});
          expect(find.text('home'), findsOneWidget);
          expect(pendingTabIndex, 1);
          expect(pendingOrder?.id, 'o1');
          expect(pendingOrder?.inHistory, inHistory);
        });
      });

      testWidgets('a withdrawal opens Finance', (tester) async {
        await tap(tester, {'type': 'withdrawal_paid', 'route': '/finance'});
        expect(find.text('home'), findsOneWidget);
        expect(pendingTabIndex, 3);
        expect(pendingOrder, isNull);
      });

      testWidgets('a route the app does not have goes home', (tester) async {
        await tap(tester, {'type': 'something', 'route': '/orders/o1'});
        expect(find.text('home'), findsOneWidget);
        expect(pendingTabIndex, isNull);
      });

      testWidgets('a route it has is followed', (tester) async {
        await tap(tester, {'type': 'something', 'route': '/known'});
        expect(find.text('known'), findsOneWidget);
      });

      testWidgets('nothing usable goes home', (tester) async {
        await tap(tester, {});
        expect(find.text('home'), findsOneWidget);
      });
    });
  }

  test('a notification drawn by the app carries the whole push', () {
    final data = {'type': 'order_cancelled', 'order_id': 'o1'};
    expect(decodePushPayload(encodePushPayload(data)), data);
    // One drawn before the update carried a bare route.
    expect(decodePushPayload('/orders/o1'), {'route': '/orders/o1'});
    expect(decodePushPayload(null), isEmpty);
    expect(decodePushPayload('not json'), isEmpty);
  });
}
