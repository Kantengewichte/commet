import 'dart:async';

import 'package:collection/collection.dart';
import 'package:commet/cache/file_cache.dart';
import 'package:commet/client/components/direct_messages/direct_message_component.dart';
import 'package:commet/client/components/push_notification/notification_content.dart';
import 'package:commet/client/components/push_notification/notification_manager.dart';
import 'package:commet/client/matrix_background/matrix_background_client.dart';
import 'package:commet/client/matrix_background/matrix_background_room.dart';
import 'package:commet/client/timeline_events/timeline_event.dart';
import 'package:commet/debug/log.dart';
import 'package:commet/main.dart';
import 'package:commet/utils/database/database_server.dart';
import 'package:flutter_background_service/flutter_background_service.dart';

class BackgroundNotificationsManager2 {
  ServiceInstance? instance;

  BackgroundNotificationsManager2(this.instance);

  Timer? shutdownTimer;

  List<Map<String, dynamic>> queue = List.empty(growable: true);
  bool _isFlushing = false;

  Future<void> init() async {
    if (fileCache == null || clientManager == null) {
      await initDatabaseServer();
    }

    if (fileCache == null) {
      fileCache = FileCache.getFileCacheInstance();
      if (fileCache != null) {
        await fileCache?.init();
      }
    }

    await NotificationManager.init(isBackgroundService: true);

    // Restore work left behind if Android stopped the service mid-sync.
    queue = preferences.getPendingNotificationEvents();
  }

  String _eventKey(Map<String, dynamic> data) =>
      "${data["room_id"]}|${data["event_id"]}";

  Future<void> onReceived(Map<String, dynamic>? data) async {
    if (data == null) return;

    final roomId = data["room_id"] as String?;
    final eventId = data["event_id"] as String?;
    if (roomId == null || eventId == null) {
      Log.w("Ignoring notification without room_id/event_id: $data");
      return;
    }

    await preferences.enqueuePendingNotificationEvent(data);
    if (!queue.any((item) => _eventKey(item) == _eventKey(data))) {
      queue.add(Map<String, dynamic>.from(data));
      Log.i("Queued notification event; pending count: ${queue.length}");
    }

    if (!_isFlushing) {
      unawaited(flushQueueLoop());
    }
  }

  Future<void> flushQueueLoop() async {
    if (_isFlushing) return;
    _isFlushing = true;

    try {
      while (true) {
        if (queue.isEmpty) {
          // A short quiet period coalesces bursts and closes the race between
          // an empty queue and a newly arriving FCM message.
          await Future.delayed(const Duration(seconds: 3));
          if (queue.isEmpty) break;
        }

        final entry = queue.first;
        final key = _eventKey(entry);

        try {
          await handleMessage(entry);
          queue.removeAt(0);
          await preferences.removePendingNotificationEvent(
            entry["room_id"] as String,
            entry["event_id"] as String,
          );
        } catch (e, s) {
          Log.w(
            "Notification sync failed; retaining event for WorkManager retry: $key",
          );
          Log.onError(e, s);
          rethrow;
        }
      }
    } finally {
      _isFlushing = false;

      // Never discard pending work. WorkManager owns retries and starts a
      // fresh isolate when the network is available again.
      if (queue.isEmpty && preferences.getPendingNotificationEvents().isEmpty) {
        Log.i("Notification queue drained");
        await NotificationManager.cancelSyncingNotification();
      }
    }
  }

  Future<void> handleMessage(Map<String, dynamic> data) => _handleMessage(data);

  Future<void> _handleMessage(Map<String, dynamic> data) async {
    final roomId = data["room_id"] as String?;
    final eventId = data["event_id"] as String?;
    if (roomId == null || eventId == null) return;

    var localClientId = data["local_client_id"] as String?;
    if (localClientId == null) {
      final cache = preferences.getRoomsListCache();
      localClientId = cache.entries
          .firstWhereOrNull((item) => item.value.contains(roomId))
          ?.key;
      Log.i("Found client id from rooms list cache: $localClientId");
    }

    if (localClientId == null) {
      throw StateError("Could not identify Matrix client for room $roomId");
    }

    final clients = preferences.getRegisteredMatrixClients();
    if (clients?.contains(localClientId) != true) {
      throw StateError("Matrix client is not registered: $localClientId");
    }

    MatrixBackgroundClient? client;
    dynamic room;

    const retryDelays = [
      Duration(milliseconds: 500),
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 3),
      Duration(seconds: 5),
      Duration(seconds: 5),
    ];

    for (var i = 0; i < retryDelays.length; i++) {
      Log.i(
        "Looking for room $roomId "
        "(attempt ${i + 1}/${retryDelays.length})",
      );

      client = MatrixBackgroundClient(databaseId: localClientId);
      try {
        await client.init(true, isBackgroundService: true);
        Log.i("Opening background matrix client: $localClientId");

        room = client.getRoom(roomId);
        if (room is MatrixBackgroundRoom) {
          await room.init();
        }

        if (room != null) {
          Log.i("Found room $roomId");
          break;
        }
      } catch (e, s) {
        Log.onError(e, s);
      }

      await Future.delayed(retryDelays[i]);
    }

    if (room == null || client == null) {
      throw StateError("Failed to load Matrix room $roomId");
    }

    final directMessages = client.getComponent<DirectMessagesComponent>();
    final isDirectMessage = directMessages?.isRoomDirectMessage(room) == true;

    // Call invites are not timeline messages and MatrixBackgroundRoom filters
    // them out. Read the raw event so background push delivery can handle them.
    dynamic rawEvent;
    try {
      rawEvent = await client.api.getOneRoomEvent(roomId, eventId);
    } catch (error, stackTrace) {
      // Continue through the normal message-event retry path if this lookup
      // fails; a transient raw-event failure must not break chat notifications.
      Log.w("Could not inspect pushed event for a call invite: $error");
      Log.onError(error, stackTrace);
    }

    if (rawEvent?.type == "m.call.invite") {
      final senderId = rawEvent.senderId;
      final callId = rawEvent.content["call_id"] as String?;

      // Matrix delivers the caller's invite to every session of that account.
      // Do not alert the caller's other devices.
      if (senderId == client.userId) {
        Log.i("Suppressing self-call push notification for $eventId");
        return;
      }

      if (callId == null || callId.isEmpty) {
        Log.w("Ignoring call invite without call_id: $eventId");
        return;
      }

      final member = await room.fetchMember(senderId);
      await NotificationManager.notify(
        CallNotificationContent(
          title: "Incoming call",
          content: "${member.displayName} is calling",
          roomId: roomId,
          roomName: room.displayName,
          senderName: member.displayName,
          senderId: senderId,
          senderImage: member.avatar,
          senderImageId: member.avatarId,
          roomImage: room.avatar,
          roomImageId: room.avatarId,
          callId: callId,
          clientId: client.identifier,
          isDirectMessage: isDirectMessage,
          room: room,
        ),
      );
      return;
    }

    TimelineEvent? event;
    Object? exception;
    for (int i = 0; i < 5; i++) {
      try {
        event = await room.getEvent(eventId);
        break;
      } catch (e, s) {
        Log.onError(e, s);
        exception = e;
        await Future.delayed(Duration(seconds: i * 2));
      }
    }

    if (event == null) {
      // A null event with no fetch exception means the event type is
      // intentionally unsupported. Drop it instead of retrying forever.
      if (exception != null) {
        throw Exception(
          "Unable to fetch room event for notification\\n$exception",
        );
      }

      Log.i("Skipping unsupported event for notification: $eventId");
      return;
    }

    final member = await room.fetchMember(event.senderId);
    final content = MessageNotificationContent(
      senderName: member.displayName,
      senderId: event.senderId,
      roomName: room.displayName,
      content: event.plainTextBody,
      eventId: eventId,
      roomId: roomId,
      clientId: client.identifier,
      senderImage: member.avatar,
      roomImageId: room.avatarId,
      senderImageId: member.avatarId,
      roomImage: room.avatar,
      room: room,
      isDirectMessage: isDirectMessage,
    );

    await NotificationManager.notify(content);
  }
}
