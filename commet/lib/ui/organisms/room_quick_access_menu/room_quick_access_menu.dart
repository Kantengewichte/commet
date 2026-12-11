import 'package:commet/client/client.dart';
import 'package:commet/client/components/calendar_room/calendar_room_component.dart';
import 'package:commet/client/components/direct_messages/direct_message_component.dart';
import 'package:commet/client/components/event_search/event_search_component.dart';
import 'package:commet/client/components/invitation/invitation_component.dart';
import 'package:commet/client/components/pinned_messages/pinned_messages_component.dart';
import 'package:commet/client/components/voip/voip_component.dart';
import 'package:commet/client/components/voip_room/voip_room_component.dart';
import 'package:commet/client/components/widgets/widget_component.dart';
import 'package:commet/config/layout_config.dart';
import 'package:commet/config/platform_utils.dart';
import 'package:commet/main.dart';
import 'package:commet/ui/navigation/adaptive_dialog.dart';
import 'package:commet/ui/organisms/invitation_view/send_invitation.dart';
import 'package:commet/utils/common_strings.dart';
import 'package:commet/utils/event_bus.dart';
import 'package:flutter/material.dart';

class RoomQuickAccessMenu {
  final Room room;
  late final List<RoomQuickAccessMenuEntry> actions;

  RoomQuickAccessMenu({required this.room, required BuildContext context}) {
    final bool canSearch =
        room.client.getComponent<EventSearchComponent>() != null;

    final invitation = room.client.getComponent<InvitationComponent>();
    final bool supportsPinnedMessages =
        room.getComponent<PinnedMessagesComponent>() != null;
    final calls = room.client.getComponent<VoipComponent>();
    final direct = room.client.getComponent<DirectMessagesComponent>();
    final voipRoom = room.getComponent<VoipRoomComponent>();
    final calendar = room.getComponent<CalendarRoom>();
    final bool isDirectMessage = direct?.isRoomDirectMessage(room) == true;
    final bool canCall = calls != null && isDirectMessage;
    final bool canElementCall = voipRoom != null && isDirectMessage;

    // Dont show widgets in Voip room. If the widget uses MatrixRTC,
    // it seems to interfere with the ongoing call...
    final bool hasWidgets =
        voipRoom == null &&
        room.client.getComponent<WidgetComponent>() != null;

    actions = [
      if (invitation != null)
        RoomQuickAccessMenuEntry(
          name: CommonStrings.promptInvite,
          action: (context) => AdaptiveDialog.show(
            context,
            builder: (context) => SendInvitationWidget(
              room.client,
              invitation,
              roomId: room.identifier,
              displayName: room.displayName,
              existingMembers: room.memberIds,
            ),
            title: CommonStrings.promptInvite,
          ),
          icon: Icons.person_add,
        ),
      // Element Call is the primary/default call action in direct messages.
      if (canElementCall)
        RoomQuickAccessMenuEntry(
          name: "Element Call",
          action: (context) async {
            if (!voipRoom!.canJoinCall) {
              AdaptiveDialog.show(
                context,
                builder: (context) => const Text(
                  "You do not have permission to join this call",
                ),
                title: "Element Call",
              );
              return;
            }

            try {
              await voipRoom!.joinCall();
            } catch (error, trace) {
              AdaptiveDialog.showError(context, error, trace);
            }
          },
          icon: Icons.video_call,
        ),
      if (canCall)
        RoomQuickAccessMenuEntry(
          name: "Legacy Call",
          action: (context) => calls.startCall(
            room.identifier,
            CallType.voice,
            userId: direct!.getDirectMessagePartnerId(room),
          ),
          icon: Icons.call,
        ),
      if (preferences.hideRoomSidePanel.value == false ||
          MediaQuery.of(context).mobile) ...[
        if (calendar?.hasCalendar == true && calendar?.isCalendarRoom == false)
          RoomQuickAccessMenuEntry(
            name: "Calendar",
            action: (context) => EventBus.openCalendar.add(null),
            icon: Icons.calendar_month,
          ),
        if (supportsPinnedMessages)
          RoomQuickAccessMenuEntry(
            name: "Pinned Messages",
            action: (context) => EventBus.openPinnedMessages.add(null),
            icon: Icons.push_pin,
          ),
        if (canSearch)
          RoomQuickAccessMenuEntry(
            name: CommonStrings.promptSearch,
            action: (context) => EventBus.startSearch.add(null),
            icon: Icons.search,
          ),
        if (hasWidgets && !PlatformUtils.isWeb)
          RoomQuickAccessMenuEntry(
            name: "Widgets",
            action: (context) => EventBus.openWidgets.add(null),
            icon: Icons.widgets,
          ),
      ],
      if (MediaQuery.of(context).desktop)
        RoomQuickAccessMenuEntry(
          name: "Toggle Panel",
          action: (context) => EventBus.toggleRoomSidePanel.add(null),
          icon: preferences.hideRoomSidePanel.value
              ? Icons.chevron_left
              : Icons.chevron_right,
        ),
    ];
  }
}

class RoomQuickAccessMenuEntry {
  final String name;
  final Function(BuildContext context)? action;
  final IconData icon;

  RoomQuickAccessMenuEntry({
    required this.name,
    required this.action,
    required this.icon,
  });
}
