import 'package:commet/client/matrix/timeline_events/matrix_timeline_event.dart';
import 'package:commet/client/timeline_events/timeline_event_generic.dart';
import 'package:commet/client/timeline_events/timeline_event_unknown.dart';
import 'package:flutter/material.dart';

class MatrixTimelineEventUnknown extends MatrixTimelineEvent
    implements TimelineEventUnknown, TimelineEventGeneric {
  MatrixTimelineEventUnknown(super.event, {required super.client});

  String _value(String key, [String fallback = '']) {
    final value = event.content[key];
    return value is String && value.isNotEmpty ? value : fallback;
  }

  @override
  String getBody({dynamic timeline}) => switch (event.type) {
    'm.room.join_rules' => switch (_value('join_rule')) {
      'public' => 'Room access changed to public',
      'invite' => 'Room access restricted to invited members',
      'knock' => 'Room access allows users to request an invite',
      'restricted' => 'Room access restricted to eligible users',
      'private' => 'Room access changed to private',
      _ => 'Room access rules changed',
    },
    'm.room.history_visibility' =>
      'Room history visibility changed to ${_value('history_visibility', 'unknown')}',
    'm.room.guest_access' =>
      _value('guest_access') == 'can_join'
          ? 'Guests are now allowed to join'
          : 'Guest access is now restricted',
    'm.room.encryption' => 'Room encryption enabled',
    'm.room.name' => _value('name').isNotEmpty
        ? 'Room name changed to ${_value('name')}'
        : 'Room name changed',
    'm.room.topic' => _value('topic').isNotEmpty
        ? 'Room topic changed to ${_value('topic')}'
        : 'Room topic changed',
    'm.room.avatar' => 'Room avatar changed',
    'm.space.parent' => 'Space hierarchy updated',
    'org.matrix.msc3381.poll.response' => 'Poll response received',
    'm.call.candidates' => 'Call connection information',
    _ => 'Unsupported event (${event.type})',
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
    'm.call.candidates' => Icons.call,
    _ => Icons.info_outline,
  };

  @override
  bool get showSenderAvatar => false;
}
