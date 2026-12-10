import 'package:commet/client/components/push_notification/notification_manager.dart';
import 'package:commet/debug/log.dart';
import 'package:commet/main.dart';
import 'package:commet/service/background_service_notifications/background_service_task_notification2.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:commet/generated/intl/messages_all.dart';
import 'package:workmanager/workmanager.dart';

const String notificationSyncTaskName = 'commet.syncPendingNotifications';
const String notificationSyncUniqueName = 'commet-pending-notification-sync';

/// WorkManager entry point. It is intentionally top-level so Android can
/// recreate the Dart isolate after the app process has been stopped.
@pragma('vm:entry-point')
void notificationSyncCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task != notificationSyncTaskName) return true;

    WidgetsFlutterBinding.ensureInitialized();
    final locale = WidgetsBinding.instance.platformDispatcher.locale;
    Intl.defaultLocale = locale.languageCode;
    await initializeMessages(locale.languageCode);
    isHeadless = true;
    Log.prefix = 'notification-worker';

    try {
      await preferences.init();

      final manager = BackgroundNotificationsManager2(null);
      await manager.init();
      await NotificationManager.notifierLoading;

      if (preferences.getPendingNotificationEvents().isEmpty) {
        await NotificationManager.cancelSyncingNotification();
        return true;
      }

      await NotificationManager.showSyncingNotification();
      await manager.flushQueueLoop();

      return preferences.getPendingNotificationEvents().isEmpty;
    } catch (error, stackTrace) {
      Log.w('Background notification sync failed; WorkManager will retry');
      Log.onError(error, stackTrace);
      // The event remains in SharedPreferences. Returning false asks
      // WorkManager to retry with its persistent backoff policy.
      return false;
    }
  });
}
