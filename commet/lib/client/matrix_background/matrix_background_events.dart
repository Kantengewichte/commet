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
  String? get body {
    final body = event.content.tryGet<String>("body") ?? event.content.toString();
    return _stripReplyFallback(body);
  }

  String _stripReplyFallback(String body) {
    // Only Matrix reply events contain a fallback quote. Do not alter ordinary
    // messages that happen to start with a greater-than sign.
    final relatesTo = event.content["m.relates_to"];
    if (relatesTo is! Map<String, dynamic> ||
        relatesTo["m.in_reply_to"] is! Map<String, dynamic>) {
      return body;
    }

    // The Matrix plain-text reply fallback is a block of quoted lines followed
    // by a blank line and the sender's actual reply.
    final match = RegExp(r'^(?:>[^\\r\\n]*(?:\\r?\\n|$))+\\r?\\n+')
        .firstMatch(body);
    if (match == null) return body;

    return body.substring(match.end);
  }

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

  @override
  String get plainTextBody {
    if (event.type == matrix.EventTypes.Encrypted) {
      return "Sent a message";
    }

    if (event.type == matrix.EventTypes.Message) {
      if (event.content["body"] is String) {
        return event.content["body"] as String;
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
