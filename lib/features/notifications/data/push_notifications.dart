import 'dart:async';
import 'dart:convert';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../authentication/domain/entities/user_entity.dart';
import 'notifications_api.dart';

@pragma('vm:entry-point')
Future<void> firebaseBackgroundMessage(RemoteMessage message) async {
  await Firebase.initializeApp();
  // Notification payloads are displayed by Android; inbox records come from WebAPI.
}

class PushNotifications extends ChangeNotifier {
  static final instance = PushNotifications();
  static const _tokenKey = 'raceday_fcm_token';
  static const _channel = AndroidNotificationChannel(
    'raceday_default',
    'Thông báo RaceDay',
    description: 'Vé, nhận kit, lịch thi đấu và kết quả giải chạy.',
    importance: Importance.high,
  );
  final pendingOpen = ValueNotifier<Map<String, dynamic>?>(null);
  final _local = FlutterLocalNotificationsPlugin();
  Future<void> _operations = Future.value();
  UserEntity? _user;
  int _generation = 0;
  bool initialized = false;
  bool enabled = false;
  String? error;

  Future<void> initialize() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseBackgroundMessage);
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
        ),
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload != null) {
            pendingOpen.value = Map<String, dynamic>.from(jsonDecode(payload));
          }
        },
      );
      await _local
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()!
          .createNotificationChannel(_channel);
      FirebaseMessaging.onMessage.listen((message) async {
        if (_user == null) return;
        notifyListeners();
        try {
          await _local.show(
            id:
                (message.messageId ?? DateTime.now().toIso8601String())
                    .hashCode &
                0x7fffffff,
            title:
                message.notification?.title ??
                message.data['title'] ??
                'RaceDay',
            body: message.notification?.body ?? message.data['body'],
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails(
                'raceday_default',
                'Thông báo RaceDay',
                importance: Importance.high,
                priority: Priority.high,
                icon: 'ic_notification',
              ),
            ),
            payload: jsonEncode(message.data),
          );
        } catch (_) {
          error = 'Không thể hiển thị thông báo trên thiết bị.';
          notifyListeners();
        }
      });
      FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => pendingOpen.value = message.data,
      );
      FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        if (_user != null) unawaited(enable(refreshedToken: token));
      });
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) pendingOpen.value = initial.data;
      final localLaunch = await _local.getNotificationAppLaunchDetails();
      final payload = localLaunch?.notificationResponse?.payload;
      if (localLaunch?.didNotificationLaunchApp == true && payload != null) {
        pendingOpen.value = Map<String, dynamic>.from(jsonDecode(payload));
      }
      initialized = true;
    } catch (_) {
      error = 'Chưa thể khởi tạo thông báo trên thiết bị.';
    }
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final operation = _operations.then((_) => action());
    _operations = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> activate(UserEntity user) {
    _user = user;
    _generation++;
    return enable();
  }

  Future<void> enable({String? refreshedToken}) {
    final user = _user;
    final generation = _generation;
    if (!initialized || user == null) return Future.value();
    return _enqueue(() async {
      if (generation != _generation) return;
      try {
        final settings = await FirebaseMessaging.instance.requestPermission();
        if (generation != _generation) return;
        enabled =
            settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
        if (!enabled) {
          error = 'Thông báo đang tắt. Bạn có thể bật trong cài đặt ứng dụng.';
          notifyListeners();
          return;
        }
        final token =
            refreshedToken ?? await FirebaseMessaging.instance.getToken();
        if (generation != _generation) return;
        if (token == null) throw StateError('No device token');
        final prefs = await SharedPreferences.getInstance();
        final previous = prefs.getString(_tokenKey);
        // Save before POST so logout can remove it even if the HTTP response is lost.
        await prefs.setString(_tokenKey, token);
        final device = await DeviceInfoPlugin().androidInfo;
        if (generation != _generation) return;
        final api = NotificationsApi(token: user.token);
        await api.registerToken(
          token,
          '${device.manufacturer} ${device.model}',
        );
        if (previous != null && previous != token) {
          await api.removeToken(previous);
        }
        error = null;
      } catch (_) {
        enabled = false;
        error = 'Chưa bật được thông báo. Kiểm tra kết nối rồi thử lại.';
      }
      notifyListeners();
    });
  }

  Future<void> deactivate({bool removeOnServer = true}) {
    final user = _user;
    _user = null;
    _generation++;
    enabled = false;
    pendingOpen.value = null;
    return _enqueue(() async {
      if (!initialized) return;
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_tokenKey);
      try {
        if (removeOnServer && user != null && token != null) {
          await NotificationsApi(token: user.token).removeToken(token);
        }
      } catch (_) {
        // Invalidate FCM locally as well when logout cannot reach WebAPI.
      }
      try {
        await FirebaseMessaging.instance.deleteToken();
        await _local.cancelAll();
      } catch (_) {
        // Signing out must still clear the application session.
      }
      await prefs.remove(_tokenKey);
      notifyListeners();
    });
  }
}
