import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:merchant_app/core/notifications/push_target.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

/// Requests notification permission and returns the resulting iOS/Firebase
/// [AuthorizationStatus] name.
///
/// On Android 13+ (API 33+), POST_NOTIFICATIONS is a runtime permission that
/// `FirebaseMessaging.requestPermission()` alone does not reliably prompt for;
/// permission_handler's `request()` is the version that actually shows the
/// system dialog when the permission has never been decided.
Future<String> requestNotificationPermission() async {
  if (defaultTargetPlatform == TargetPlatform.android) {
    final status = await ph.Permission.notification.status;
    if (!status.isGranted) {
      await ph.Permission.notification.request();
    }
  }
  final settings = await FirebaseMessaging.instance.requestPermission(
    alert: true,
    badge: true,
    sound: true,
  );
  return settings.authorizationStatus.name;
}

/// Default channel for ordinary notifications (system-drawn while backgrounded).
/// The id MUST match `default_notification_channel_id` in AndroidManifest.xml.
const AndroidNotificationChannel _defaultChannel = AndroidNotificationChannel(
  'high_importance_channel',
  'การแจ้งเตือน',
  description: 'ใช้สำหรับการแจ้งเตือนทั่วไป',
  importance: Importance.high,
);

/// Loud channel for new orders — custom sound (res/raw/order_alert), max
/// importance, vibration, alarm audio, so the merchant notices like Grab/LINEMAN.
/// The id is versioned because a channel's sound is immutable once created:
/// bump `_vN` to roll out a new sound. MUST match the backend (SCRUM-72).
const AndroidNotificationChannel _orderChannel = AndroidNotificationChannel(
  'order_offer_channel_v1',
  'ออเดอร์ใหม่',
  description: 'แจ้งเตือนเมื่อมีออเดอร์เข้าใหม่ (เสียงดังพิเศษ)',
  importance: Importance.max,
  sound: RawResourceAndroidNotificationSound('order_alert'),
  playSound: true,
  enableVibration: true,
  audioAttributesUsage: AudioAttributesUsage.alarm,
);

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

/// A new-order push. `data.type` is the contract key agreed with the backend
/// (SCRUM-72): `new_food_order`.
bool _isNewOrder(RemoteMessage message) =>
    message.data['type'] == 'new_food_order';

/// Handles messages delivered while the app is backgrounded or terminated.
///
/// MUST be a top-level/static function so the AOT tree-shaker keeps it; runs in
/// its own isolate. The backend sends a `notification` block + sets the Android
/// channel_id / APNs sound on the FCM message, so the OS draws the (loud) push
/// itself — this handler only runs for side effects, never draws a
/// notification (or the merchant would see it twice).
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint('FCM(bg): id=${message.messageId} data=${message.data}');
}

/// Foreground / tap / launch message handling + the local notification used to
/// display foreground order alerts on Android. Token registration is handled
/// separately by [PushTokenRegistrar].
class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    final messaging = FirebaseMessaging.instance;
    await _initLocalNotifications();

    // iOS: present alert/badge/sound even while foregrounded (no-op on Android).
    await messaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    FirebaseMessaging.onMessage.listen(_onForegroundMessage);
    FirebaseMessaging.onMessageOpenedApp.listen(_handleTap);

    final initial = await messaging.getInitialMessage();
    if (initial != null) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _handleTap(initial));
      return;
    }
    // Started by a tap on a notification the app itself drew earlier.
    final launch = await _localNotifications.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      final data = decodePushPayload(launch!.notificationResponse?.payload);
      WidgetsBinding.instance.addPostFrameCallback((_) => openPush(data));
    }
  }

  Future<void> _initLocalNotifications() async {
    const androidInit = AndroidInitializationSettings('@drawable/ic_notification');
    // firebase_messaging handles iOS permission prompts, so don't re-request.
    const darwinInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _localNotifications.initialize(
      const InitializationSettings(android: androidInit, iOS: darwinInit),
      onDidReceiveNotificationResponse: (response) {
        openPush(decodePushPayload(response.payload));
      },
    );

    final android =
        _localNotifications.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(_defaultChannel);
    await android?.createNotificationChannel(_orderChannel);
  }

  void _onForegroundMessage(RemoteMessage message) {
    debugPrint('FCM(fg): id=${message.messageId} data=${message.data}');
    // iOS presents foreground notifications itself (incl. the loud sound set in
    // apns.aps.sound); drawing one too would double the alert. Android does not
    // display notification messages while foregrounded, so draw one here.
    if (defaultTargetPlatform != TargetPlatform.android) return;

    final notification = message.notification;
    final isOrder = _isNewOrder(message);
    // Orders always use our own wording (override the push payload) so the
    // merchant always hears the same call to action; other pushes keep theirs.
    final title = isOrder
        ? 'ออเดอร์มาแล้ว'
        : (notification?.title ?? 'การแจ้งเตือน');
    final body = isOrder
        ? 'ฝากพี่ๆช่วยด้วยนะครับ'
        : (notification?.body ?? '');

    final channel = isOrder ? _orderChannel : _defaultChannel;
    _localNotifications.show(
      // Keyed by order, so one order's alert can be stopped on its own.
      isOrder
          ? message.data['order_id'].hashCode
          : (message.messageId?.hashCode ?? notification.hashCode),
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          icon: '@drawable/ic_notification',
          importance: isOrder ? Importance.max : Importance.high,
          priority: isOrder ? Priority.max : Priority.high,
          category: isOrder ? AndroidNotificationCategory.call : null,
          fullScreenIntent: isOrder,
          sound: isOrder
              ? const RawResourceAndroidNotificationSound('order_alert')
              : null,
          playSound: true,
          audioAttributesUsage: isOrder
              ? AudioAttributesUsage.alarm
              : AudioAttributesUsage.notification,
        ),
      ),
      payload: encodePushPayload(message.data),
    );
  }

  void _handleTap(RemoteMessage message) {
    debugPrint('FCM(tap): id=${message.messageId} data=${message.data}');
    openPush(message.data);
  }

  /// Created on first use: the constructor already talks to the platform.
  AudioPlayer? _alertPlayer;
  String? _ringingFor;

  /// Lets the merchant *preview* the new-order alert sound.
  ///
  /// Plays the bundled audio directly rather than firing a notification. On
  /// iOS a notification's sound is silenced by the ring/silent switch unless
  /// the app has the Critical Alerts entitlement (Apple approval), so a
  /// notification alone is unreliable — direct playback through the `playback`
  /// session sounds even on silent. On Android we route to the alarm stream so
  /// it's audible over silent/DND too. This is the dependable "this is the
  /// sound" test on both platforms.
  Future<void> playTestOrderAlert() async {
    try {
      final player = _alertPlayer ??= AudioPlayer();
      await player.setAudioContext(
        AudioContext(
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: const {AVAudioSessionOptions.mixWithOthers},
          ),
          android: const AudioContextAndroid(
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.alarm,
            audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          ),
        ),
      );
      await player.stop();
      await player.play(AssetSource('audio/order_alert.wav'));
    } catch (_) {
      // Best-effort preview — never throw from a test button.
    }
  }

  /// Sounds the order alert in the open app, for an order about to run out of
  /// time (the backend sends no warning of its own).
  Future<void> ringOrderAlert(String orderId) {
    _ringingFor = orderId;
    return playTestOrderAlert();
  }

  /// Clears delivered notifications — also stops the order-alert sound if it is
  /// still ringing. Call when the merchant acts on the order.
  Future<void> cancelOrderAlerts() async {
    try {
      _ringingFor = null;
      await _alertPlayer?.stop();
      await _localNotifications.cancelAll();
    } catch (_) {}
  }

  /// Same for one order, while another is still waiting for its answer. Only
  /// reaches alerts this app drew or played: a notification the OS drew has an
  /// id of its own.
  Future<void> cancelOrderAlert(String orderId) async {
    try {
      if (_ringingFor == orderId) {
        _ringingFor = null;
        await _alertPlayer?.stop();
      }
      await _localNotifications.cancel(orderId.hashCode);
    } catch (_) {}
  }
}
