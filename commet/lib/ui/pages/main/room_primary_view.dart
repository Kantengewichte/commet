import 'dart:async';

import 'package:commet/client/components/calendar_room/calendar_room_component.dart';
import 'package:commet/client/components/direct_messages/direct_message_component.dart';
import 'package:commet/client/components/photo_album_room/photo_album_room_component.dart';
import 'package:commet/client/components/voip_room/voip_room_component.dart';
import 'package:commet/client/room.dart';
import 'package:commet/main.dart';
import 'package:commet/ui/atoms/scaled_safe_area.dart';
import 'package:commet/ui/organisms/calendar_view/calendar_room_view.dart';
import 'package:commet/ui/organisms/call_view/call.dart';
import 'package:commet/ui/organisms/chat/chat.dart';
import 'package:commet/ui/organisms/photo_albums/photo_album_view.dart';
import 'package:commet/ui/organisms/voip_room_view/voip_room_view.dart';
import 'package:flutter/material.dart';

class RoomPrimaryView extends StatefulWidget {
  const RoomPrimaryView(
    this.room, {
    super.key,
    this.bypassSpecialRoomTypes = false,
  });
  final Room room;
  final bool bypassSpecialRoomTypes;

  @override
  State<RoomPrimaryView> createState() => _RoomPrimaryViewState();
}

class _RoomPrimaryViewState extends State<RoomPrimaryView> {
  StreamSubscription<void>? _voipSubscription;

  @override
  void initState() {
    super.initState();
    _subscribeToVoipChanges();
  }

  @override
  void didUpdateWidget(covariant RoomPrimaryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room != widget.room) {
      _voipSubscription?.cancel();
      _subscribeToVoipChanges();
    }
  }

  void _subscribeToVoipChanges() {
    final voip = widget.room.getComponent<VoipRoomComponent>();
    _voipSubscription = voip?.onParticipantsChanged.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _voipSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final key = ValueKey("room-primary-view-${room.localId}");
    final directMessages = room.client.getComponent<DirectMessagesComponent>();
    final isDirectMessage =
        directMessages?.isRoomDirectMessage(room) == true;
    final voip = room.getComponent<VoipRoomComponent>();

    if (!widget.bypassSpecialRoomTypes) {
      final photos = room.getComponent<PhotoAlbumRoom>();
      final calendar = room.getComponent<CalendarRoom>();

      // Dedicated voice rooms replace the chat. A DM keeps its timeline visible
      // and only shows the Element Call view while a session is active.
      if (voip != null && !isDirectMessage) {
        return ScaledSafeArea(
          bottom: true,
          top: false,
          child: VoipRoomView(voip, key: key),
        );
      }

      if (photos != null) {
        return PhotoAlbumView(photos, key: key);
      }

      if (calendar?.isCalendarRoom == true) {
        return CalendarRoomView(calendar!, key: key);
      }
    }

    final call = clientManager?.callManager.getCallInRoom(
      room.client,
      room.identifier,
    );

    if (isDirectMessage) {
      final elementCallActive = voip?.currentSession != null;
      return Column(
        children: [
          if (elementCallActive)
            Expanded(
              flex: 3,
              child: ScaledSafeArea(
                bottom: false,
                top: false,
                child: VoipRoomView(voip!, key: key),
              ),
            ),
          Expanded(
            flex: elementCallActive ? 2 : 1,
            child: Column(
              children: [
                if (call != null) Flexible(child: CallWidget(call)),
                Flexible(child: Chat(room, key: key)),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        if (call != null) Flexible(child: CallWidget(call)),
        Flexible(child: Chat(room, key: key)),
      ],
    );
  }
}