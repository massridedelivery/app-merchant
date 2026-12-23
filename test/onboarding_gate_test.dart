import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/core/network/api_client.dart';
import 'package:merchant_app/features/restaurant/data/restaurant_repository.dart';
import 'package:merchant_app/features/restaurant/models/restaurant_profile.dart';
import 'package:merchant_app/features/restaurant/presentation/screens/store_onboarding_screen.dart';
import 'package:merchant_app/features/restaurant/providers/restaurant_provider.dart';

class _FakeRestaurantRepository extends RestaurantRepository {
  _FakeRestaurantRepository(this._profile) : super(ApiClient());

  final Map<String, dynamic> _profile;
  Map<String, Object?>? lastUpdate;

  @override
  Future<RestaurantProfile> fetchProfile() async =>
      RestaurantProfile.fromJson(_profile);

  @override
  Future<void> updateProfile({
    required String name,
    String? nameTh,
    String? description,
    String? cuisineType,
    String? address,
    double? lat,
    double? lng,
    double? minOrderAmount,
    String? openingTime,
    String? closingTime,
    String? timezone,
    String? logoFileKey,
    String? coverFileKey,
    String? phone,
    String? email,
    String? managerName,
    String? managerPhone,
    String? managerEmail,
    String? taxId,
  }) async {
    lastUpdate = {'name': name, 'address': address, 'lat': lat, 'lng': lng};
  }
}

/// The row registration leaves behind (SCRUM-53 §2).
const placeholderProfile = {
  'restaurant_name': 'New Restaurant',
  'address': 'Pending Address',
  'lat': 0,
  'lng': 0,
};

void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester,
    _FakeRestaurantRepository repo,
  ) async {
    final container = ProviderContainer(
      overrides: [restaurantRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    container.read(restaurantProfileProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              final profile = ref.watch(restaurantProfileProvider).valueOrNull;
              if (profile == null) return const SizedBox();
              return profile.isPlaceholder
                  ? StoreOnboardingScreen(profile: profile)
                  : const Scaffold(body: Text('the app'));
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('a placeholder profile is held at onboarding', (tester) async {
    await pump(tester, _FakeRestaurantRepository(placeholderProfile));

    expect(find.text('ตั้งค่าร้านให้เสร็จก่อนเริ่มขาย'), findsOneWidget);
    expect(find.text('the app'), findsNothing);
  });

  testWidgets('a real profile goes straight through', (tester) async {
    await pump(
      tester,
      _FakeRestaurantRepository(const {
        'restaurant_name': 'Somchai Kitchen',
        'address': '123 Sukhumvit Rd',
        'lat': 13.7245,
        'lng': 100.5692,
      }),
    );

    expect(find.text('the app'), findsOneWidget);
  });

  testWidgets('a named restaurant with no coordinates is still held',
      (tester) async {
    // The dangerous case: looks configured, but distance filtering hides it.
    await pump(
      tester,
      _FakeRestaurantRepository(const {
        'restaurant_name': 'Somchai Kitchen',
        'address': '123 Sukhumvit Rd',
      }),
    );

    expect(find.text('ตั้งค่าร้านให้เสร็จก่อนเริ่มขาย'), findsOneWidget);
  });

  testWidgets('the placeholder text is cleared rather than presented as real',
      (tester) async {
    await pump(tester, _FakeRestaurantRepository(placeholderProfile));

    expect(find.text('New Restaurant'), findsNothing);
    expect(find.text('Pending Address'), findsNothing);
  });

  testWidgets('the map picker is offered instead of manual coordinates',
      (tester) async {
    await pump(tester, _FakeRestaurantRepository(placeholderProfile));

    // The map-picker entry replaces the old ละติจูด/ลองจิจูด text fields.
    expect(find.text('เลือกตำแหน่งร้านบนแผนที่'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'ละติจูด'), findsNothing);
    expect(find.widgetWithText(TextFormField, 'ลองจิจูด'), findsNothing);
  });

  testWidgets('saving without a picked location is refused', (tester) async {
    final repo = _FakeRestaurantRepository(placeholderProfile);
    await pump(tester, repo);

    await tester.enterText(
        find.widgetWithText(TextFormField, 'ชื่อร้าน'), 'Somchai Kitchen');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'ที่อยู่ร้าน'), '123 Sukhumvit');
    // The form is taller than the test viewport; the button must be on
    // screen for the tap to land.
    await tester.ensureVisible(find.text('บันทึกและเริ่มใช้งาน'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('บันทึกและเริ่มใช้งาน'));
    await tester.pumpAndSettle();

    // No location was picked → the gate refuses and nothing is saved.
    expect(find.text('กรุณาเลือกตำแหน่งร้านบนแผนที่'), findsWidgets);
    expect(repo.lastUpdate, isNull);
  });

  testWidgets('the terms must be accepted before the shop is saved',
      (tester) async {
    final repo = _FakeRestaurantRepository(const {
      'restaurant_name': 'New Restaurant',
      'address': '123 Sukhumvit Rd',
      'lat': 13.7245,
      'lng': 100.5692,
    });
    await pump(tester, repo);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'ชื่อร้าน'), 'Somchai Kitchen');

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('บันทึกและเริ่มใช้งาน'));
    expect(find.text('กรุณายอมรับเงื่อนไขก่อนเริ่มใช้งาน'), findsOneWidget);
    expect(repo.lastUpdate, isNull);

    await tap(find.byType(Checkbox));
    await tap(find.text('บันทึกและเริ่มใช้งาน'));
    expect(repo.lastUpdate, containsPair('name', 'Somchai Kitchen'));
  });
}
