import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

/// Global handle to the app's [GoRouter], set once in `main.dart` after the
/// router is built. Lets non-widget code (notification taps) navigate.
GoRouter? appRouter;

/// A tab index the main screen should switch to after routing to `/` — set by a
/// notification tap so tapping an order push lands on the Orders tab. The main
/// screen consumes and clears it. `null` means no pending switch.
int? pendingTabIndex;

/// The order a tapped push was about, for the Orders screen to select. It
/// consumes and clears it.
PendingOrder? pendingOrder;

class PendingOrder {
  const PendingOrder(this.id, {required this.inHistory});

  final String? id;

  /// The order is over: it is in the history tab, not the kitchen's.
  final bool inHistory;
}

/// Tells the screens that something is pending. Going to `/` while already on
/// it rebuilds nothing, so without this a push tapped with the app open would
/// wait for the next unrelated rebuild.
final PendingOpenSignal pendingOpen = PendingOpenSignal();

class PendingOpenSignal extends ChangeNotifier {
  void notify() => notifyListeners();
}
