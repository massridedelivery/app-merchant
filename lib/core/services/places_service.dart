import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:merchant_app/core/network/api_client.dart';

/// A single Google Places Autocomplete prediction. Coordinates are resolved
/// lazily via [PlacesService.placeDetails] only when the user selects it.
class PlacePrediction {
  const PlacePrediction({
    required this.placeId,
    this.description = '',
    this.mainText = '',
    this.secondaryText = '',
  });

  final String placeId;
  final String description;
  final String mainText;
  final String secondaryText;
}

/// A resolved place with coordinates.
class PlaceResult {
  const PlaceResult({
    required this.lat,
    required this.lng,
    this.name = '',
    this.address = '',
    this.placeId,
  });

  final double lat;
  final double lng;
  final String name;
  final String address;
  final String? placeId;
}

/// Place search, through our backend: it holds the Google key, so none ships in
/// the app.
class PlacesService {
  PlacesService(this._api);

  final ApiClient _api;

  /// Predictions for [input] (two characters or more), nearest [lat]/[lng]
  /// first when given. [sessionToken] ties a search and the [placeDetails] that
  /// follows it into one billed session.
  Future<List<PlacePrediction>> autocomplete(
    String input, {
    double? lat,
    double? lng,
    String? sessionToken,
  }) async {
    final response = await _api.dio.get(
      '/api/places/autocomplete',
      queryParameters: {
        'input': input,
        'lat': ?lat,
        'lng': ?lng,
        'session_token': ?sessionToken,
      },
    );
    final data = response.data as Map<String, dynamic>;
    return [
      for (final p in data['predictions'] as List? ?? [])
        PlacePrediction(
          placeId: p['place_id']?.toString() ?? '',
          description: p['description']?.toString() ?? '',
          mainText: p['main_text']?.toString() ?? '',
          secondaryText: p['secondary_text']?.toString() ?? '',
        ),
    ];
  }

  Future<PlaceResult> placeDetails(String placeId,
      {String? sessionToken}) async {
    final response = await _api.dio.get(
      '/api/places/details',
      queryParameters: {'place_id': placeId, 'session_token': ?sessionToken},
    );
    final data = response.data as Map<String, dynamic>;
    return PlaceResult(
      placeId: data['place_id']?.toString(),
      name: data['name']?.toString() ?? '',
      address: data['address']?.toString() ?? '',
      lat: (data['lat'] as num).toDouble(),
      lng: (data['lng'] as num).toDouble(),
    );
  }
}

final placesServiceProvider =
    Provider<PlacesService>((ref) => PlacesService(ref.watch(apiClientProvider)));
