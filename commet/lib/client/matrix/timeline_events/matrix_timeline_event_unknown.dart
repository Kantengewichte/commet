import 'package:commet/client/matrix/timeline_events/matrix_timeline_event.dart';
import 'package:commet/client/timeline.dart';
import 'package:commet/client/timeline_events/timeline_event_generic.dart';
import 'package:commet/client/timeline_events/timeline_event_unknown.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class MatrixTimelineEventUnknown extends MatrixTimelineEvent
    implements TimelineEventUnknown, TimelineEventGeneric {
  MatrixTimelineEventUnknown(super.event, {required super.client});

  String _value(String key, [String fallback = '']) {
    final value = event.content[key];
    return value is String && value.isNotEmpty ? value : fallback;
  }

  String _roomAccessPublic() => Intl.message(
    'Room access changed to public',
    name: 'messageRoomAccessPublic',
  );
  String _roomAccessInvite() => Intl.message(
    'Room access restricted to invited members',
    name: 'messageRoomAccessInvite',
  );
  String _roomAccessKnock() => Intl.message(
    'Room access allows users to request an invite',
    name: 'messageRoomAccessKnock',
  );
  String _roomAccessRestricted() => Intl.message(
    'Room access restricted to eligible users',
    name: 'messageRoomAccessRestricted',
  );
  String _roomAccessPrivate() => Intl.message(
    'Room access changed to private',
    name: 'messageRoomAccessPrivate',
  );
  String _roomAccessChanged() => Intl.message(
    'Room access rules changed',
    name: 'messageRoomAccessChanged',
  );
  String _historyVisibility(String visibility) => Intl.message(
    'Room history visibility changed to $visibility',
    args: [visibility],
    name: 'messageRoomHistoryVisibilityChanged',
  );
  String _guestAccessAllowed() => Intl.message(
    'Guests are now allowed to join',
    name: 'messageRoomGuestAccessAllowed',
  );
  String _guestAccessRestricted() => Intl.message(
    'Guest access is now restricted',
    name: 'messageRoomGuestAccessRestricted',
  );
  String _encryptionEnabled() => Intl.message(
    'Room encryption enabled',
    name: 'messageRoomEncryptionEnabled',
  );
  String _roomNameChanged(String name) => Intl.message(
    'Room name changed to $name',
    args: [name],
    name: 'messageRoomNameChangedTo',
  );
  String _roomNameChangedGeneric() =>
      Intl.message('Room name changed', name: 'messageRoomNameChanged');
  String _roomTopicChanged(String topic) => Intl.message(
    'Room topic changed to $topic',
    args: [topic],
    name: 'messageRoomTopicChangedTo',
  );
  String _roomTopicChangedGeneric() =>
      Intl.message('Room topic changed', name: 'messageRoomTopicChanged');
  String _roomAvatarChanged() =>
      Intl.message('Room avatar changed', name: 'messageRoomAvatarChanged');
  String _spaceHierarchyUpdated() => Intl.message(
    'Space hierarchy updated',
    name: 'messageSpaceHierarchyUpdated',
  );
  String _pollResponseReceived() => Intl.message(
    'Poll response received',
    name: 'messagePollResponseReceived',
  );
  String _callConnectionInformation() => Intl.message(
    'Call connection information',
    name: 'messageCallConnectionInformation',
  );
  String _callNegotiation() =>
      Intl.message('Call negotiation', name: 'messageCallNegotiation');
  String _callAnswerSelected() =>
      Intl.message('Call answer selected', name: 'messageCallAnswerSelected');
  String _callStreamMetadataUpdated() => Intl.message(
    'Call stream metadata updated',
    name: 'messageCallStreamMetadataUpdated',
  );
  String _callParticipantUpdated() => Intl.message(
    'Call participant information updated',
    name: 'messageCallParticipantUpdated',
  );
  String _callNotificationReceived() => Intl.message(
    'Call notification received',
    name: 'messageCallNotificationReceived',
  );
  String _callDeclined() =>
      Intl.message('Call declined', name: 'messageCallDeclined');
  String _unsupportedEvent(String type) => Intl.message(
    'Unsupported event ($type)',
    args: [type],
    name: 'messageUnsupportedEvent',
  );

  @override
  String getBody({Timeline? timeline}) => switch (event.type) {
    'm.room.join_rules' => switch (_value('join_rule')) {
      'public' => _roomAccessPublic(),
      'invite' => _roomAccessInvite(),
      'knock' => _roomAccessKnock(),
      'restricted' => _roomAccessRestricted(),
      'private' => _roomAccessPrivate(),
      _ => _roomAccessChanged(),
    },
    'm.room.history_visibility' => _historyVisibility(
      _value('history_visibility', 'unknown'),
    ),
    'm.room.guest_access' =>
      _value('guest_access') == 'can_join'
          ? _guestAccessAllowed()
          : _guestAccessRestricted(),
    'm.room.encryption' => _encryptionEnabled(),
    'm.room.name' =>
      _value('name').isNotEmpty
          ? _roomNameChanged(_value('name'))
          : _roomNameChangedGeneric(),
    'm.room.topic' =>
      _value('topic').isNotEmpty
          ? _roomTopicChanged(_value('topic'))
          : _roomTopicChangedGeneric(),
    'm.room.avatar' => _roomAvatarChanged(),
    'm.space.parent' => _spaceHierarchyUpdated(),
    'org.matrix.msc3381.poll.response' => _pollResponseReceived(),
    'm.call.candidates' => _callConnectionInformation(),
    'm.call.negotiate' => _callNegotiation(),
    'm.call.select_answer' => _callAnswerSelected(),
    'm.call.sdp_stream_metadata_changed' => _callStreamMetadataUpdated(),
    'org.matrix.msc3401.call.member' => _callParticipantUpdated(),
    'org.matrix.msc4075.rtc.notification' => _callNotificationReceived(),
    'org.matrix.msc4310.rtc.decline' => _callDeclined(),
    _ => _unsupportedEvent(event.type),
  };

  @override
  String get plainTextBody => getBody();

  @override
  IconData? get icon => switch (event.type) {
    'm.room.join_rules' || 'm.room.guest_access' => Icons.group,
    'm.room.history_visibility' => Icons.visibility,
    'm.room.encryption' => Icons.lock,
    'm.room.name' || 'm.room.topic' => Icons.edit,
    'm.room.avatar' => Icons.account_circle,
    'm.space.parent' => Icons.account_tree,
    'org.matrix.msc3381.poll.response' => Icons.poll,
    'm.call.candidates' ||
    'm.call.negotiate' ||
    'm.call.select_answer' ||
    'm.call.sdp_stream_metadata_changed' ||
    'org.matrix.msc3401.call.member' ||
    'org.matrix.msc4075.rtc.notification' ||
    'org.matrix.msc4310.rtc.decline' => Icons.call,
    _ => Icons.info_outline,
  };

  @override
  bool get showSenderAvatar => false;
}

class MatrixTimelineEventHidden extends MatrixTimelineEvent
    implements TimelineEventUnknown {
  MatrixTimelineEventHidden(super.event, {required super.client});

  @override
  String get plainTextBody => '';
}
