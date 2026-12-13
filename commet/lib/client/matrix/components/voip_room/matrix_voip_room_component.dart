import 'dart:async';

import 'package:commet/client/components/voip/voip_session.dart';
import 'package:commet/client/components/voip_room/voip_room_component.dart';
import 'package:commet/client/matrix/components/matrix_sync_listener.dart';
import 'package:commet/client/matrix/components/voip_room/matrix_livekit_backend.dart';
import 'package:commet/client/matrix/matrix_client.dart';
import 'package:commet/client/matrix/matrix_room.dart';
import 'package:commet/main.dart';
import 'package:matrix/matrix.dart';

class MatrixVoipRoomComponent
    implements
        VoipRoomComponent<MatrixClient, MatrixRoom>,
        MatrixRoomSyncListener {
  static const callMemberStateEvent = "org.matrix.msc3401.call.member";

  @override
  MatrixClient client;

  @override
  MatrixRoom room;

  late MatrixLivekitBackend backend;

  VoipSession? currentSession;

  MatrixVoipRoomComponent(this.client, this.room) {
    backend = MatrixLivekitBackend(room);
  }

  static bool isVoipRoom(MatrixRoom room) {
    return room.matrixRoom.getState(EventTypes.RoomCreate)?.content['type'] ==
        "org.matrix.msc3417.call";
  }

  StreamController _onParticipantsChanged = StreamController.broadcast();

  @override
  onSync(JoinedRoomUpdate update) {
    for (var event in update.timeline?.events ?? <Event>[]) {
      if (event.type == callMemberStateEvent) {
        _onParticipantsChanged.add(());
      }
    }

    _enforceSingleAccountMembership(requireOwnMembership: true);
  }

  void _enforceSingleAccountMembership({bool requireOwnMembership = false}) {
    final session = currentSession;
    if (session == null || session.state == VoipState.ended) return;

    final userId = client.self?.identifier;
    final deviceId = room.matrixRoom.client.deviceID;
    if (userId == null || deviceId == null) return;

    final state = room.matrixRoom.states[callMemberStateEvent];
    if (state == null) return;

    final ownStateKey = "_${userId}_${deviceId}_m.call";
    final ownMembership = state[ownStateKey];
    // Another device may intentionally replace this device's membership.
    // Once that removal arrives over sync, leave the local LiveKit room.
    if (ownMembership == null ||
        ownMembership.senderId != userId ||
        ownMembership.content.isEmpty) {
      if (requireOwnMembership) {
        unawaited(session.hangUpCall());
      }
      return;
    }

    final memberships =
        state.entries
            .where(
              (entry) =>
                  entry.value.senderId == userId &&
                  entry.value.content.isNotEmpty,
            )
            .toList()
          ..sort((a, b) {
            final timestamp = a.value.originServerTs.compareTo(
              b.value.originServerTs,
            );
            return timestamp != 0 ? timestamp : a.key.compareTo(b.key);
          });

    // Concurrent joins from two devices can both pass the preflight check.
    // Keep the oldest membership deterministically and leave the later one.
    if (memberships.length > 1 && memberships.first.key != ownStateKey) {
      unawaited(session.hangUpCall());
    }
  }

  @override
  List<String> getCurrentParticipants() {
    final state = room.matrixRoom.states[callMemberStateEvent];
    if (state == null) {
      return [];
    }

    List<String> participants = List.empty(growable: true);
    for (var pair in state.entries) {
      if (pair.value.content.isEmpty) {
        continue;
      }

      final sender = pair.value.senderId;
      if (participants.contains(sender)) {
        continue;
      }

      participants.add(sender);
    }

    return participants;
  }

  @override
  Stream<void> get onParticipantsChanged => _onParticipantsChanged.stream;

  @override
  Future<VoipSession?> joinCall() async {
    if (currentSession != null && currentSession!.state != VoipState.ended) {
      throw StateError("This device is already in this voice call.");
    }

    final callManager = clientManager?.callManager;
    final reservation = Object();
    if (callManager != null &&
        !await callManager.reserveCallJoinReplacing(reservation)) {
      throw StateError("Another call switch is already in progress.");
    }

    try {
      currentSession = await backend.join();
      currentSession?.onStateChanged.listen(onStateChanged);
      _enforceSingleAccountMembership();
      return currentSession;
    } finally {
      callManager?.releaseCallJoin(reservation);
    }
  }

  @override
  Future<String?> getCallServerUrl() async {
    final url = await backend.getFociUrl();
    return url.firstOrNull?.authority.toString();
  }

  void onStateChanged(void event) {
    final state = currentSession?.state;
    print("Got call state: ${state}");

    if (state == VoipState.ended) {
      currentSession = null;
    }
  }

  @override
  bool get canJoinCall => room.matrixRoom.canChangeStateEvent(
    MatrixVoipRoomComponent.callMemberStateEvent,
  );

  @override
  Future<void> clearAllCallMembershipStatus() async {
    final state = room.matrixRoom.states[callMemberStateEvent];
    if (state == null) {
      return;
    }

    var futures = [
      for (var entry in state.entries)
        if (entry.value.senderId == client.matrixClient.userID)
          client.matrixClient.setRoomStateWithKey(
            room.identifier,
            MatrixVoipRoomComponent.callMemberStateEvent,
            entry.key,
            {},
          ),
    ];

    await Future.wait(futures);
  }
}
