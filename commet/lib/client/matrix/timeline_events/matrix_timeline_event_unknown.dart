import 'package:commet/client/matrix/timeline_events/matrix_timeline_event.dart';
import 'package:commet/client/timeline_events/timeline_event_unknown.dart';

class MatrixTimelineEventUnknown extends MatrixTimelineEvent
    implements TimelineEventUnknown {
  MatrixTimelineEventUnknown(super.event, {required super.client});

  @override
  String get plainTextBody => switch (event.type) {
    // Room state changes, rather than user-authored chat messages.
    'm.room.join_rules' => 'Room access rules changed',
    'm.room.history_visibility' => 'Room history visibility changed',
    'm.room.guest_access' => 'Guest access settings changed',
    'm.room.encryption' => 'Room encryption settings changed',
    'm.room.name' => 'Room name changed',
    'm.room.topic' => 'Room topic changed',
    'm.room.avatar' => 'Room avatar changed',
    'm.space.parent' => 'Space hierarchy updated',

    // Protocol events that support other features.
    'org.matrix.msc3381.poll.response' => 'Poll response received',
    'm.call.candidates' => 'Call connection information',

    // Keep an informative fallback for event types not supported yet.
    _ => 'Unsupported event (${event.type})',
  };
}
