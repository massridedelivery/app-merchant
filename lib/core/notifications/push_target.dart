import 'dart:convert';

import 'package:go_router/go_router.dart';
import 'package:merchant_app/core/router/app_router_holder.dart';

/// Pushes about one order, by `data.type`, and whether that order is over.
const Map<String, bool> _orderPushes = {
  'new_food_order': false,
  // Cancelled, no rider, or not answered in time.
  'order_cancelled': true,
  'order_delivered': true,
};

/// Opens what a tapped push is about.
///
/// Decided by `data.type`, not `data.route`: order pushes carry
/// `/orders/<id>`, which this app has no page for.
void openPush(Map<String, dynamic> data) {
  final type = data['type'];
  final inHistory = _orderPushes[type];
  if (inHistory != null) {
    final id = data['order_id'];
    pendingOrder = PendingOrder(id is String ? id : null, inHistory: inHistory);
    _openTab(1); // Orders
    return;
  }
  // A payout (SCRUM-60): `withdrawal_completed` / `_paid` / `_rejected` / …
  if (type is String && type.startsWith('withdrawal')) {
    _openTab(3); // Finance, for the updated balance and history
    return;
  }

  final router = appRouter;
  final route = data['route'];
  router?.go(route is String && _hasPage(router, route) ? route : '/');
}

void _openTab(int index) {
  pendingTabIndex = index;
  appRouter?.go('/');
  pendingOpen.notify();
}

bool _hasPage(GoRouter router, String route) {
  final uri = Uri.tryParse(route);
  return uri != null &&
      route.startsWith('/') &&
      !router.configuration.findMatch(uri).isError;
}

/// The payload of a notification the app draws itself: the whole push, so a tap
/// on it is handled like a tap on one the system drew.
String encodePushPayload(Map<String, dynamic> data) => jsonEncode(data);

Map<String, dynamic> decodePushPayload(String? payload) {
  if (payload == null) return {};
  // Drawn by a version that stored only the route.
  if (payload.startsWith('/')) return {'route': payload};
  try {
    final data = jsonDecode(payload);
    return data is Map<String, dynamic> ? data : {};
  } on FormatException {
    return {};
  }
}
