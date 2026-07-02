import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'firebase_options.dart';

final FlutterLocalNotificationsPlugin localNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

const AndroidNotificationChannel androidNotificationChannel =
    AndroidNotificationChannel(
      'push_channel_id',
      'Push Notifications',
      description: 'Channel used to display push notifications',
      importance: Importance.high,
      playSound: true,
      enableVibration: true,
    );

/// This function must be outside every class.
///
/// It is executed when Firebase receives a data message while the application
/// is running in the background.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  debugPrint('========================================');
  debugPrint('BACKGROUND MESSAGE RECEIVED');
  debugPrint('Message ID: ${message.messageId}');
  debugPrint('Title: ${message.notification?.title}');
  debugPrint('Body: ${message.notification?.body}');
  debugPrint('Data: ${message.data}');
  debugPrint('========================================');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  FirebaseMessaging.onBackgroundMessage(
    firebaseMessagingBackgroundHandler,
  );

  await PushNotificationService.instance.initialize();

  runApp(const MyApp());
}

class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance =
      PushNotificationService._();

  final FirebaseMessaging _firebaseMessaging =
      FirebaseMessaging.instance;

  String? _fcmToken;

  String? get fcmToken => _fcmToken;

  Future<void> initialize() async {
    await _initializeLocalNotifications();
    await _requestNotificationPermission();
    await _getFcmToken();

    _listenForTokenChanges();
    _listenForForegroundMessages();
    _listenForNotificationTaps();

    await _checkInitialMessage();
  }

  Future<void> _initializeLocalNotifications() async {
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings(
          '@mipmap/ic_launcher',
        );

    const InitializationSettings initializationSettings =
        InitializationSettings(
          android: androidSettings,
        );

    // New API: settings is a named parameter.
    await localNotificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: _onLocalNotificationTapped,
    );

    final AndroidFlutterLocalNotificationsPlugin? androidPlugin =
        localNotificationsPlugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();

    // Android 8+ requires a notification channel.
    await androidPlugin?.createNotificationChannel(
      androidNotificationChannel,
    );
  }

  Future<void> _requestNotificationPermission() async {
    final NotificationSettings settings =
        await _firebaseMessaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );

    debugPrint(
      'Notification permission: ${settings.authorizationStatus}',
    );

    switch (settings.authorizationStatus) {
      case AuthorizationStatus.authorized:
        debugPrint('Notification permission granted');
        break;

      case AuthorizationStatus.provisional:
        debugPrint('Provisional notification permission granted');
        break;

      case AuthorizationStatus.denied:
        debugPrint('Notification permission denied');
        break;

      case AuthorizationStatus.notDetermined:
        debugPrint('Notification permission not determined');
        break;
    }
  }

  Future<void> _getFcmToken() async {
    try {
      _fcmToken = await _firebaseMessaging.getToken();

      debugPrint('========================================');
      debugPrint('FCM TOKEN');
      debugPrint(_fcmToken);
      debugPrint('========================================');

      // In a real application, send this token to your backend:
      //
      // await apiService.saveFcmToken(
      //   userId: currentUser.id,
      //   token: _fcmToken!,
      // );
    } catch (error, stackTrace) {
      debugPrint('Could not obtain FCM token: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  void _listenForTokenChanges() {
    _firebaseMessaging.onTokenRefresh.listen(
      (String newToken) {
        _fcmToken = newToken;

        debugPrint('FCM token refreshed: $newToken');

        // Send the new token to your backend.
      },
      onError: (Object error) {
        debugPrint('FCM token refresh error: $error');
      },
    );
  }

  void _listenForForegroundMessages() {
    FirebaseMessaging.onMessage.listen(
      (RemoteMessage message) async {
        debugPrint('========================================');
        debugPrint('FOREGROUND MESSAGE RECEIVED');
        debugPrint('Message ID: ${message.messageId}');
        debugPrint('Title: ${message.notification?.title}');
        debugPrint('Body: ${message.notification?.body}');
        debugPrint('Data: ${message.data}');
        debugPrint('========================================');

        final RemoteNotification? notification =
            message.notification;

        if (notification == null) {
          debugPrint(
            'The message does not contain a notification payload.',
          );
          return;
        }

        await showLocalNotification(
          title: notification.title ?? 'New notification',
          body: notification.body ?? '',
          payload: jsonEncode(message.data),
        );
      },
      onError: (Object error) {
        debugPrint('Foreground message error: $error');
      },
    );
  }

  void _listenForNotificationTaps() {
    FirebaseMessaging.onMessageOpenedApp.listen(
      (RemoteMessage message) {
        debugPrint('========================================');
        debugPrint('FCM NOTIFICATION TAPPED');
        debugPrint('The app was in the background');
        debugPrint('Data: ${message.data}');
        debugPrint('========================================');

        _handleNotificationData(message.data);
      },
    );
  }

  Future<void> _checkInitialMessage() async {
    final RemoteMessage? initialMessage =
        await _firebaseMessaging.getInitialMessage();

    if (initialMessage == null) {
      return;
    }

    debugPrint('========================================');
    debugPrint('APP OPENED FROM TERMINATED STATE');
    debugPrint('Data: ${initialMessage.data}');
    debugPrint('========================================');

    _handleNotificationData(initialMessage.data);
  }

  void _onLocalNotificationTapped(
    NotificationResponse response,
  ) {
    debugPrint('========================================');
    debugPrint('LOCAL NOTIFICATION TAPPED');
    debugPrint('Payload: ${response.payload}');
    debugPrint('========================================');

    final String? payload = response.payload;

    if (payload == null || payload.isEmpty) {
      return;
    }

    try {
      final Map<String, dynamic> data =
          Map<String, dynamic>.from(
            jsonDecode(payload) as Map,
          );

      _handleNotificationData(data);
    } catch (error) {
      debugPrint(
        'Could not parse notification payload: $error',
      );
    }
  }

  void _handleNotificationData(
    Map<String, dynamic> data,
  ) {
    final String? screen = data['screen']?.toString();
    final String? orderId = data['orderId']?.toString();

    debugPrint('Destination screen: $screen');
    debugPrint('Order ID: $orderId');

    // Later, you can navigate according to the data:
    //
    // if (screen == 'order_detail' && orderId != null) {
    //   navigatorKey.currentState?.pushNamed(
    //     '/order-detail',
    //     arguments: orderId,
    //   );
    // }
  }

  Future<void> showLocalNotification({
    required String title,
    required String body,
    String? payload,
  }) async {
    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
          'push_channel_id',
          'Push Notifications',
          channelDescription:
              'Channel used to display push notifications',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          icon: '@mipmap/ic_launcher',
        );

    const NotificationDetails notificationDetails =
        NotificationDetails(
          android: androidDetails,
        );

    final int notificationId =
        DateTime.now().millisecondsSinceEpoch.remainder(
          100000,
        );

    // New API: all arguments are named.
    await localNotificationsPlugin.show(
      id: notificationId,
      title: title,
      body: body,
      notificationDetails: notificationDetails,
      payload: payload,
    );
  }

  Future<void> showTestNotification() async {
    await showLocalNotification(
      title: 'Test notification',
      body: 'Local notifications are working correctly.',
      payload: jsonEncode({
        'screen': 'home',
        'type': 'test',
      }),
    );
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Push Notifications Sample',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String? get token =>
      PushNotificationService.instance.fcmToken;

  Future<void> _showTestNotification() async {
    try {
      await PushNotificationService.instance
          .showTestNotification();

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Test notification created successfully.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not show notification: $error',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final String displayedToken =
        token ?? 'FCM token not available';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Push Notifications'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.notifications_active,
                size: 80,
              ),
              const SizedBox(height: 24),
              const Text(
                'Firebase Cloud Messaging',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'FCM device token:',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: SingleChildScrollView(
                  child: SelectableText(
                    displayedToken,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _showTestNotification,
                icon: const Icon(Icons.notification_add),
                label: const Text(
                  'Show test notification',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}