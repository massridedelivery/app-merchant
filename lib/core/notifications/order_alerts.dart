import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:merchant_app/core/notifications/push_notification_service.dart';

/// The loud new-order alert, as the order list drives it. Behind a provider so
/// tests can see what sounds without a platform channel.
class OrderAlerts {
  const OrderAlerts();

  /// Sounds the alert for an order still waiting for its answer.
  void ring(String orderId) =>
      unawaited(PushNotificationService.instance.ringOrderAlert(orderId));

  /// Silences one order's alert, leaving any other order's ringing.
  void stopFor(String orderId) =>
      unawaited(PushNotificationService.instance.cancelOrderAlert(orderId));

  void stopAll() =>
      unawaited(PushNotificationService.instance.cancelOrderAlerts());
}

final orderAlertsProvider = Provider<OrderAlerts>((_) => const OrderAlerts());
