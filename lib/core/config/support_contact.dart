import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:merchant_app/core/network/api_client.dart';

/// The office's phone number, set by an admin. Public: works before signing in.
final supportPhoneProvider = FutureProvider.autoDispose<String?>((ref) async {
  final response =
      await ref.watch(apiClientProvider).dio.get('/api/config/support');
  final phone = (response.data as Map)['support_phone']?.toString() ?? '';
  return phone.isEmpty ? null : phone;
});
