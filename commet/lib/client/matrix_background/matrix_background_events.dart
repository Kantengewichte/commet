import 'package:commet/client/attachment.dart';
import 'package:commet/client/client.dart';
import 'package:commet/client/timeline.dart';
import 'package:commet/client/timeline_events/timeline_event_message.dart';
import 'package:flutter/src/widgets/framework.dart';
import 'package:matrix/matrix.dart' as matrix;

class MatrixBackgroundTimelineEventMessage implements TimelineEventMessage {
  matrix.MatrixEvent event;

  MatrixBackgroundTimelineEventMessage(this.event);

  @override
  List<Attachment>? get attachments => null;

  @override
  String? get body => event.content.toString();

  @override
  String? get bodyFormat => null;

  @override
  Widget? buildFormattedContent({Timeline? timeline}) {
    return null;
  }

  @override
  bool get editable => false;

  @override
  String get eventId => event.eventId;

  @override
  String? get formattedBody => null;

  @override
  List<Uri>? getLinks({Timeline? timeline}) {
    throw UnimplementedError();
  }

  @override
  bool isEdited(Timeline timeline) {
    throw UnimplementedError();
  }

  @override
  DateTime get originServerTs => event.originServerTs;

  String _stripReplyFallback(String body) {
    final relatesTo = event.content["m.relates_to"];
    if (relatesTo is! Map || relatesTo["m.in_reply_to"] is! Map) {
      return body;
    }

    final match = RegExp(r'^(?:>[^\\r\\n]*(?:\\r?\\n|$))+\\r?\\n+')
        .firstMatch(body);
    return match == null ? body : body.substring(match.end);
  }

  @override
  String get plainTextBody {
    if (event.type == matrix.EventTypes.Encrypted) {
      return "Sent a message";
    }

    if (event.type == matrix.EventTypes.Message) {
      if (event.content["body"] is String) {
        return _stripReplyFallback(event.content["body"] as String);
      }
    }

    // MSC1767 fallback text used by extensible events such as MSC3381 polls.
    if (event.content["org.matrix.msc1767.text"] is String) {
      return event.content["org.matrix.msc1767.text"] as String;
    }

    return "Unknown event type";
  }

  @override
  String get senderId => event.senderId;

  @override
  String get source => throw UnimplementedError();

  @override
  bool get mentionsRoom => throw UnimplementedError();

  @override
  List<String> get mentions => throw UnimplementedError();

  @override
  TimelineEventStatus get status => throw UnimplementedError();

  @override
  String getPlaintextBody(Timeline timeline) {
    return plainTextBody;
  }
}
