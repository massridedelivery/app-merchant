import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/core/network/api_client.dart';
import 'package:merchant_app/core/network/mock_interceptor.dart';
import 'package:merchant_app/features/auth/providers/auth_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What happens to the session when the access token no longer works.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ApiClient api;
  late int refreshes;

  /// Answers every refresh with [status], or as a dead network when null.
  void refreshAnswers(int? status) {
    api.refreshDio.interceptors.insert(0, InterceptorsWrapper(
      onRequest: (options, handler) async {
        refreshes++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        if (status == 200) return handler.next(options); // the mock backend
        handler.reject(DioException(
          requestOptions: options,
          type: status == null
              ? DioExceptionType.connectionTimeout
              : DioExceptionType.badResponse,
          response: status == null
              ? null
              : Response(requestOptions: options, statusCode: status),
        ));
      },
    ));
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    refreshes = 0;
    api = ApiClient();
    await api.saveSession(accessToken: mockAccessToken, refreshToken: 'old');
  });

  test('a refused refresh ends the session', () async {
    refreshAnswers(401);
    expect(await api.refreshSession(), isFalse);
    expect(await api.readToken(), isNull);
  });

  for (final status in [null, 500, 429]) {
    test('a refresh that fails with ${status ?? 'no network'} keeps it',
        () async {
      refreshAnswers(status);
      expect(await api.refreshSession(), isFalse);
      expect(await api.readRefreshToken(), 'old');
    });
  }

  test('requests that expire together refresh once', () async {
    refreshAnswers(200);
    final results = await Future.wait(
        [api.refreshSession(), api.refreshSession(), api.refreshSession()]);
    expect(results, everyElement(isTrue));
    expect(refreshes, 1);
  });

  test('a session that ends while the app is open signs the merchant out',
      () async {
    final container = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(api)]);
    addTearDown(container.dispose);
    container.read(authProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(authProvider).isAuthenticated, isTrue);

    refreshAnswers(401);
    await api.refreshSession();
    expect(container.read(authProvider).isAuthenticated, isFalse);
    expect(container.read(restaurantIdProvider), isNull);
  });
}
