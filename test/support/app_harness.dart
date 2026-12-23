import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/core/network/api_client.dart';
import 'package:merchant_app/core/network/mock_interceptor.dart';
import 'package:merchant_app/core/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Loads the app's own fonts. Without them every glyph is a wide square, Thai
/// included, and rows that fit on a phone overflow in a test.
Future<void> loadAppFonts() async {
  const fonts = {
    'Ibm': ['ibm_regular', 'ibm_medium', 'ibm_bold'],
    'Poppins': ['poppins_regular', 'poppins_medium', 'poppins_bold'],
    'NotoSansThai': [
      'NotoSansThai-Light',
      'NotoSansThai-Regular',
      'NotoSansThai-Medium',
      'NotoSansThai-SemiBold',
      'NotoSansThai-Bold',
    ],
  };
  for (final MapEntry(key: family, value: files) in fonts.entries) {
    final loader = FontLoader(family);
    for (final file in files) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

/// A 360×800 phone (the Samsung A07) with [textScale], a signed-in session when
/// [signedIn], and network images that load.
Future<void> usePhone(
  WidgetTester tester, {
  bool signedIn = true,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(720, 1600);
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  debugNetworkImageHttpClientProvider = _ImageClient.new;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAllTestValues();
    imageCache.clear();
  });
  SharedPreferences.setMockInitialValues({});
  if (signedIn) {
    await ApiClient()
        .saveSession(accessToken: mockAccessToken, refreshToken: 'refresh');
  }
}

/// The app's real client on its mock backend, noting every request it sends.
class RecordingApi extends ApiClient {
  RecordingApi() {
    dio.interceptors.insert(
      0,
      InterceptorsWrapper(onRequest: (options, handler) {
        sent.add(options);
        handler.next(options);
      }),
    );
  }

  final List<RequestOptions> sent = [];

  /// The bodies sent with [method] to paths ending in [path].
  List<dynamic> bodies(String method, String path) => [
        for (final r in sent)
          if (r.method == method && r.path.endsWith(path)) r.data,
      ];
}

/// Must run before the test body ends: the binding checks debug variables
/// before tear-downs do.
void releasePhone() => debugNetworkImageHttpClientProvider = null;

/// [child] as a page of the app, on the app's mock backend.
Widget appPage(Widget child, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(theme: AppTheme.lightTheme, home: child),
    );

/// Lets requests, animations and short timers run for [seconds]. The loading
/// indicator never stops, so `pumpAndSettle` would not return.
Future<void> settle(WidgetTester tester, [double seconds = 2]) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Every text on screen, rich text included.
Set<String> textsOn(WidgetTester tester) => {
      for (final w in tester.widgetList<RichText>(find.byType(RichText)))
        w.text.toPlainText(),
    };

final _pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class _ImageClient implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _ImageRequest();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ImageRequest implements HttpClientRequest {
  @override
  HttpHeaders get headers => _Headers();
  @override
  Future<HttpClientResponse> close() async => _ImageResponse();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Headers implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ImageResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  int get statusCode => HttpStatus.ok;
  @override
  int get contentLength => _pixel.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(_pixel).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
