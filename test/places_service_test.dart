import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/core/services/places_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_harness.dart';

/// Place search goes through our backend, which holds the Google key.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a search is biased to the map and carries the billing token', () async {
    final api = RecordingApi();
    final found = await PlacesService(api)
        .autocomplete('siam', lat: 13.7, lng: 100.5, sessionToken: 's1');

    expect(api.sent.single.path, '/api/places/autocomplete');
    expect(api.sent.single.queryParameters,
        {'input': 'siam', 'lat': 13.7, 'lng': 100.5, 'session_token': 's1'});
    expect(found.first.placeId, isNotEmpty);
    expect(found.first.mainText, 'สยามพารากอน');
    expect(found.first.secondaryText, isNotEmpty);
  });

  test('a chosen place has its position and address', () async {
    final api = RecordingApi();
    final place =
        await PlacesService(api).placeDetails('p1', sessionToken: 's1');

    expect(api.sent.single.path, '/api/places/details');
    expect(api.sent.single.queryParameters,
        {'place_id': 'p1', 'session_token': 's1'});
    expect(place.lat, closeTo(13.746, 0.001));
    expect(place.lng, closeTo(100.534, 0.001));
    expect(place.address, isNotEmpty);
  });
}
