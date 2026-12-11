import 'package:commet/client/components/push_notification/notification_content.dart';
import 'package:commet/client/components/push_notification/notifier.dart';
import 'package:commet/client/room.dart';

class LinuxNotifier implements Notifier {
  final service = _NoopLauncherEntryService();

  @override
  bool get hasPermission => false;
  @override
  bool get needsToken => false;
  @override
  bool get enabled => false;
  @override
  Future<void> init() async {}
  @override
  Future<void> notify(NotificationContent notification) async {}
  @override
  Future<void> clearNotifications(Room room) async {}
  @override
  Future<void> enableBadges() async {}
  @override
  Future<void> disableBadges() async {}
  @override
  Future<String?> getToken() async => null;
  @override
  Future<bool> requestPermission() async => false;
  @override
  Map<String, dynamic>? extraRegistrationData() => null;
}

class _NoopLauncherEntryService {
  void update({bool? countVisible, int? count}) {}
}
