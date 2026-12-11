// ignore_for_file: non_constant_identifier_names

import 'dart:async';

import 'package:commet/client/components/push_notification/android/android_notifier.dart';
import 'package:commet/client/components/push_notification/notification_content.dart';
import 'package:commet/client/components/push_notification/notification_manager.dart';
import 'package:commet/client/components/push_notification/notifier.dart';
import 'package:commet/client/room.dart';
import 'package:commet/debug/log.dart';
import 'package:commet/utils/event_bus.dart';
import 'package:commet/main.dart';
import 'package:commet/service/background_notification_worker.dart';
import 'package:workmanager/workmanager.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:commet/generated/intl/messages_all.dart';

// Manage these to enable / disable firebase
// import 'package:firebase_core/firebase_core.dart';
// import 'package:firebase_messaging/firebase_messaging.dart';
// import 'package:commet/firebase_options.dart';
dynamic Firebase;
dynamic FirebaseMessaging;
dynamic DefaultFirebaseOptions;
// --------

Future<void> onForegroundMessage(dynamic message) async {
  EventBus.onReceivedPushNotificationData.add("${message.data}");

  return AndroidNotifier.onForegroundMessage(message.data);
}

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(dynamic message) async {
  WidgetsFlutterBinding.ensureInitialized();
  final locale = WidgetsBinding.instance.platformDispatcher.locale;
  Intl.defaultLocale = locale.languageCode;
  await initializeMessages(locale.languageCode);
  Log.prefix = "fcm-background";
  Log.i("Got background message: ${message.data}");
  isHeadless = true;

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    if (e.runtimeType.toString() == 'FirebaseException' &&
        (e as dynamic).code != 'duplicate-app') {
      rethrow;
    }
  }

  EventBus.onReceivedPushNotificationData.add("${message.data}");

  // The FCM callback must stay offline-capable and short-lived. Do not
  // initialize Matrix, open a database, or fetch event details here.
  await preferences.init();

  final data = Map<String, dynamic>.from(message.data);
  final roomId = data["room_id"] as String?;
  final eventId = data["event_id"] as String?;

  if (roomId == null || eventId == null) {
    Log.w("Ignoring FCM message without room_id/event_id: $data");
    return;
  }

  // Persist before asking Android to start the service. If the process is
  // stopped between these steps, the next worker startup can still recover it.
  await preferences.enqueuePendingNotificationEvent(data);

  // Queue work before showing progress so a scheduling failure cannot
  // leave a permanent syncing notification behind.
  await Workmanager().initialize(notificationSyncCallbackDispatcher);
  await Workmanager().registerOneOffTask(
    notificationSyncUniqueName,
    notificationSyncTaskName,
    constraints: Constraints(networkType: NetworkType.connected),
    // The queue is durable in SharedPreferences. Replace any previous unique
    // work chain so a failed predecessor cannot cancel this sync request.
    // The new worker drains every event in the persistent queue.
    existingWorkPolicy: ExistingWorkPolicy.replace,
    backoffPolicy: BackoffPolicy.exponential,
    backoffPolicyDelay: const Duration(seconds: 10),
    tag: notificationSyncUniqueName,
  );

  // This is a local notification, not a foreground-service start. It uses
  // the same fixed ID for every FCM event, so bursts update one notice.
  await NotificationManager.init(isBackgroundService: true);
  await NotificationManager.notifierLoading;
  await NotificationManager.showSyncingNotification();
}

class FirebasePushNotifier implements Notifier {
  late AndroidNotifier notifier;

  @override
  bool get hasPermission => notifier.hasPermission;

  @override
  bool get needsToken => true;

  FirebasePushNotifier() {
    notifier = AndroidNotifier();
  }

  @override
  bool get enabled => true;

  String? token;

  @override
  Future<void> init() async {
    Log.i("Initializing firebase push notifier");
    await notifier.init();

    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    Log.i("Initialized App");

    await FirebaseMessaging.instance.setAutoInitEnabled(true);

    FirebaseMessaging.instance.onTokenRefresh.listen((event) {
      token = event;
      Log.i("Got new token: $token");
      preferences.fcmKey.set(event);
      preferences.setPushGateway("push.kantengewichte.de");
    });

    token = await FirebaseMessaging.instance.getToken();
    if (token != null) {
      Log.i("Got FCM token: $token");
      await preferences.fcmKey.set(token);
      await preferences.setPushGateway("push.kantengewichte.de");
    } else {
      Log.w("Firebase messaging did not return an FCM token");
    }

    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    FirebaseMessaging.onMessage.listen(onForegroundMessage);
  }

  @override
  Future<void> notify(NotificationContent notification) async {
    notifier.notify(notification);
  }

  @override
  Future<bool> requestPermission() {
    return notifier.requestPermission();
  }

  @override
  Future<String?> getToken() async {
    return preferences.fcmKey.value;
  }

  @override
  Map<String, dynamic>? extraRegistrationData() {
    return {"type": "fcm"};
  }

  @override
  Future<void> clearNotifications(Room room) {
    return notifier.clearNotifications(room);
  }

  @override
  Future<void> disableBadges() {
    // TODO: implement disableBadges
    throw UnimplementedError();
  }

  @override
  Future<void> enableBadges() {
    // TODO: implement enableBadges
    throw UnimplementedError();
  }
}
