import 'dart:async';

import 'package:commet/client/client.dart';
import 'package:commet/client/client_manager.dart';
import 'package:commet/client/components/direct_messages/direct_message_component.dart';
import 'package:commet/client/components/push_notification/notification_content.dart';
import 'package:commet/client/components/push_notification/notification_manager.dart';
import 'package:commet/client/components/voip/voip_component.dart';
import 'package:commet/client/components/voip/voip_session.dart';
import 'package:commet/client/components/voip/voip_stream.dart';
import 'package:commet/client/components/widgets/widget_component.dart';
import 'package:commet/client/stale_info.dart';
import 'package:commet/config/platform_utils.dart';
import 'package:commet/debug/log.dart';
import 'package:commet/main.dart';
import 'package:commet/utils/notifying_list.dart';
import 'package:commet/utils/overlay.dart';
import 'package:intl/intl.dart';
import 'package:media_kit/media_kit.dart';

class CallManager {
  ClientManager clientManager;
  final StreamController<VoipSession> _onSessionStarted =
      StreamController.broadcast();

  String notificationContentUserIsCalling(String user) => Intl.message(
    "$user is calling!",
    desc: "Notification body content for when receiving an incoming call from another user",
    args: [user],
    name: "notificationContentUserIsCalling",
  );

  String notificationTitleIncomingCall(String roomName) => Intl.message(
    "Incoming Call! ($roomName)",
    desc: "Notification title for when a call is being received",
    args: [roomName],
    name: "notificationTitleIncomingCall",
  );

  Stream<VoipSession> get onSessionStarted => _onSessionStarted.stream;

  NotifyingList<VoipSession> currentSessions = NotifyingList.empty(
    growable: true,
  );

  // A device may only establish one call at a time. Reserve the slot before
  // performing network work so two rooms cannot race through joinCall().
  Object? _pendingCallJoin;

  bool get hasActiveOrPendingCall =>
      _pendingCallJoin != null ||
      currentSessions.any((session) => session.state != VoipState.ended);

  bool reserveCallJoin(Object owner) {
    if (_pendingCallJoin != null ||
        currentSessions.any((session) => session.state != VoipState.ended)) {
      return false;
    }
    _pendingCallJoin = owner;
    return true;
  }

  // Explicitly switching calls is different from a simultaneous join race:
  // terminate every local session first, then hold the reservation while the
  // requested call is being established.
  Future<bool> reserveCallJoinReplacing(
    Object owner, {
    VoipSession? keep,
  }) async {
    if (_pendingCallJoin != null) return false;
    _pendingCallJoin = owner;
    try {
      final previousSessions = currentSessions
          .where(
            (session) =>
                !identical(session, keep) && session.state != VoipState.ended,
          )
          .toList();
      await Future.wait(
        previousSessions.map((session) async {
          try {
            await session.hangUpCall();
          } catch (error, stackTrace) {
            Log.onError(
              error,
              stackTrace,
              content: "Failed to leave previous call",
            );
            rethrow;
          }
        }),
      );
      return true;
    } catch (_) {
      releaseCallJoin(owner);
      rethrow;
    }
  }

  void releaseCallJoin(Object owner) {
    if (identical(_pendingCallJoin, owner)) {
      _pendingCallJoin = null;
    }
  }

  CallManager(this.clientManager) {
    clientManager.onClientAdded.stream.listen(_onClientAdded);
    clientManager.onClientRemoved.stream.listen(_onClientRemoved);
  }

  Player? player;
  Player? muteSoundPlayer;
  Player? unmuteSoundPlayer;

  void _onClientAdded(int index) {
    var client = clientManager.clients[index];

    var voip = client.getComponent<VoipComponent>();
    if (voip == null) {
      return;
    }

    voip.onSessionStarted.listen(onClientSessionStarted);
    voip.onSessionEnded.listen(onSessionEnded);
  }

  void _onClientRemoved(StalePeerInfo event) {}

  final Map<
    String,
    Map<
      String,
      ({VoipStreamType type, VoipStreamDirection direction, bool isMuted})
    >
  >
  _knownStreams = {};

  void onClientSessionStarted(VoipSession event) {
    _knownStreams[event.sessionId] = {
      for (final stream in event.streams)
        stream.streamId: (
          type: stream.type,
          direction: stream.direction,
          isMuted: stream.isMuted,
        ),
    };
    var room = event.client.getRoom(event.roomId);
    currentSessions.add(event);

    if (event.state == VoipState.incoming) {
      startRingtone();

      var member = room?.getMemberOrFallback(event.remoteUserId!);

      NotificationManager.notify(
        CallNotificationContent(
          title: notificationTitleIncomingCall(event.roomName),
          content: notificationContentUserIsCalling(
            event.remoteUserName ?? event.remoteUserId!,
          ),
          roomId: event.roomId,
          roomName: event.roomName,
          senderName: member?.displayName ?? event.remoteUserId!,
          roomImage: room?.avatar,
          callId: event.sessionId,
          senderId: event.remoteUserId!,
          senderImage: member?.avatar,
          senderImageId: member?.avatarId,
          roomImageId: room?.avatarId,
          clientId: event.client.identifier,
          isDirectMessage:
              event.client
                  .getComponent<DirectMessagesComponent>()
                  ?.isRoomDirectMessage(room!) ==
              true,
        ),
      );
    }

    if (event.state == VoipState.outgoing) {
      startOutgoingTone();
    }

    if (event.state == VoipState.connected) {
      joinCallSound();
    }

    event.onConnectionStateChanged.listen((_) => onCallStateChanged(event));
    event.onStateChanged.listen((_) => onSessionMediaChanged(event));

    if (preferences.useVoipOverlay.value) {
      showOverlay(event, room);
    }
  }

  void showOverlay(VoipSession event, Room? room) {
    removeOverlay();

    VoipOverlay.spawn(event.client, room!, navigator.currentContext!);
  }

  void enableOverlayForExistingSessions() {
    var session = currentSessions.firstOrNull;

    if (session != null) {
      showOverlay(session, session.client.getRoom(session.roomId));
    }
  }

  void removeOverlay() {
    for (var existing in WidgetComponent.currentSessions.where(
      (i) => i.info.type == VoipOverlay.widgetId,
    )) {
      existing.dispose();
    }
  }

  void onSessionEnded(VoipSession event) {
    _knownStreams.remove(event.sessionId);
    currentSessions.removeWhere(
      (element) => element.sessionId == event.sessionId,
    );

    if (currentSessions.where((e) => e.state == VoipState.incoming).isEmpty) {
      stopRingtone();
    }

    for (var existing in WidgetComponent.currentSessions.where(
      (i) => i.info.type == VoipOverlay.widgetId,
    )) {
      existing.dispose();
    }

    endCallSound();
  }

  VoipSession? getCallInRoom(Client client, String roomId) {
    return currentSessions
        .where(
          (element) => element.client == client && element.roomId == roomId,
        )
        .firstOrNull;
  }

  void startRingtone() {
    // Let push notifications do the ringtone
    if (PlatformUtils.isAndroid) {
      return;
    }

    if (player?.state.playing == true) {
      return;
    }

    player = getSoundPlayer();
    player?.open(Media("asset:///assets/sound/ringtone_in.ogg"));
  }

  void startOutgoingTone() {
    if (player?.state.playing == true) {
      return;
    }

    player = getSoundPlayer();
    player?.open(Media("asset:///assets/sound/ringtone_out.ogg"));
    player?.setPlaylistMode(PlaylistMode.loop);
  }

  void joinCallSound() {
    player = getSoundPlayer();
    player?.open(Media("asset:///assets/sound/joined_call.ogg"));
    player?.setPlaylistMode(PlaylistMode.none);
  }

  void mute() {
    for (var session in currentSessions) {
      session.setMicrophoneMute(true);
    }

    playMuteSound();
  }

  bool fakeToggle = false;
  void toggleMute() {
    var session = currentSessions.firstOrNull;

    if (session != null) {
      if (session.isMicrophoneMuted) {
        unmute();
      } else {
        mute();
      }
    } else {
      fakeToggle = !fakeToggle;

      // just to give user feedback when not in a call
      if (fakeToggle) {
        playMuteSound();
      } else {
        playUnmuteSound();
      }
    }
  }

  void playMuteSound() {
    if (muteSoundPlayer == null) {
      muteSoundPlayer ??= Player(configuration: PlayerConfiguration());
      muteSoundPlayer?.open(Media("asset:///assets/sound/muted.ogg"));
      muteSoundPlayer?.setPlaylistMode(PlaylistMode.none);
    }

    muteSoundPlayer!.setVolume(preferences.notificationsVolume.value);
    muteSoundPlayer?.seek(Duration.zero);
    muteSoundPlayer?.play();
  }

  void unmute() {
    for (var session in currentSessions) {
      session.setMicrophoneMute(false);
    }

    playUnmuteSound();
  }

  void playUnmuteSound() {
    if (unmuteSoundPlayer == null) {
      unmuteSoundPlayer ??= Player(configuration: PlayerConfiguration());
      unmuteSoundPlayer?.open(Media("asset:///assets/sound/unmuted.ogg"));
      unmuteSoundPlayer?.setPlaylistMode(PlaylistMode.none);
    }

    unmuteSoundPlayer!.setVolume(preferences.notificationsVolume.value);
    unmuteSoundPlayer?.seek(Duration.zero);
    unmuteSoundPlayer?.play();
  }

  void endCallSound() {
    player = getSoundPlayer();
    player?.open(Media("asset:///assets/sound/left_call.ogg"));
    player?.setPlaylistMode(PlaylistMode.none);
  }

  void stopRingtone() {
    player?.stop();
    player?.dispose();
    player = null;
  }

  void onSessionMediaChanged(VoipSession session) {
    final previous = _knownStreams[session.sessionId] ?? {};
    final current = {
      for (final stream in session.streams)
        stream.streamId: (
          type: stream.type,
          direction: stream.direction,
          isMuted: stream.isMuted,
        ),
    };

    for (final entry in current.entries) {
      final stream = entry.value;
      if (stream.direction != VoipStreamDirection.incoming) continue;
      final oldStream = previous[entry.key];
      if (oldStream == null) {
        if (stream.type == VoipStreamType.audio) {
          joinCallSound();
        } else if (stream.type == VoipStreamType.video ||
            stream.type == VoipStreamType.screenshare) {
          streamStartedSound();
        }
      } else if (stream.type == VoipStreamType.audio &&
          oldStream.isMuted != stream.isMuted) {
        if (stream.isMuted) {
          playMuteSound();
        } else {
          playUnmuteSound();
        }
      }
    }

    for (final entry in previous.entries) {
      final stream = entry.value;
      if (stream.direction != VoipStreamDirection.incoming ||
          current.containsKey(entry.key))
        continue;
      if (stream.type == VoipStreamType.audio) {
        endCallSound();
      } else if (stream.type == VoipStreamType.video ||
          stream.type == VoipStreamType.screenshare) {
        streamEndedSound();
      }
    }
    _knownStreams[session.sessionId] = current;
  }

  void streamStartedSound() => joinCallSound();
  void streamEndedSound() => endCallSound();
  void onCallStateChanged(VoipSession event) {
    if (event.state == VoipState.connected ||
        event.state == VoipState.connecting) {
      stopRingtone();
    }

    if (event.state == VoipState.connected) {
      joinCallSound();
    }
  }

  Player getSoundPlayer() {
    player ??= Player(configuration: PlayerConfiguration());
    player!.setVolume(preferences.notificationsVolume.value);

    return player!;
  }
}
