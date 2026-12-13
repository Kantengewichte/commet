import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:commet/client/client.dart';
import 'package:commet/client/components/voip/voip_session.dart';
import 'package:commet/client/components/voip/voip_stream.dart';
import 'package:commet/client/components/voip/webrtc_screencapture_source.dart';
import 'package:commet/client/components/voip/android_screencapture_source.dart';
import 'package:commet/client/matrix/components/voip_room/matrix_livekit_encryption_key_provider.dart';
import 'package:commet/client/matrix/components/voip_room/matrix_livekit_voip_stream.dart';
import 'package:commet/client/matrix/components/voip_room/matrix_voip_room_component.dart';
import 'package:commet/client/matrix/matrix_room.dart';
import 'package:commet/config/platform_utils.dart';
import 'package:commet/debug/log.dart';
import 'package:commet/main.dart';
import 'package:flutter/src/widgets/framework.dart';
import 'package:flutter/services.dart';
import 'package:flutter_background/flutter_background.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:matrix/matrix_api_lite.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

class MatrixLivekitVoipSession implements VoipSession {
  MatrixRoom room;
  lk.Room livekitRoom;
  Timer? heartbeatTimer;
  String? heartbeatDelayId;
  bool _isEnding = false;
  Future<void>? _hangUpFuture;
  bool _holdsAndroidBackgroundExecution = false;

  static int _activeAndroidBackgroundSessions = 0;
  static bool _androidCallServiceRunning = false;
  static Future<void> _androidCallServiceQueue = Future<void>.value();
  static const MethodChannel _androidCallServiceChannel = MethodChannel(
    "chat.commet.commetapp/utils",
  );

  MatrixLivekitEncryptionKeyProvider? keyProvider;

  bool _isDeafened = false;
  bool? _microphoneMutedBeforeDeafen;

  @override
  bool get isDeafened => _isDeafened;

  final StreamController<void> _onVolumeChanged = StreamController.broadcast();

  MatrixLivekitVoipSession(this.room, this.livekitRoom, {this.keyProvider}) {
    clientManager?.callManager.onClientSessionStarted(this);
    addInitialStreams();

    final listener = livekitRoom.createListener();
    listener.on(onTrackPublished);
    listener.on(onTrackUnpublished);
    listener.on(onLocalTrackPublished);
    listener.on(onLocalTrackUnpublished);
    listener.on(onTrackStreamEvent);
    listener.on(onTrackMutedEvent);
    listener.on(onTrackUnmutedEvent);
    listener.on(onParticipantConnected);
    listener.on(onParticipantDisconnected);
    listener.on(onLocalAudioSenderStats);
    listener.on(onActiveSpeakersChanged);

    listener.emitter.listen((e) => Log.i("Stream event: $e"));
    keyProvider?.init(livekitRoom.localParticipant!.identity, livekitRoom);

    unawaited(startHeartbeat());
    if (PlatformUtils.isAndroid) {
      unawaited(_enableAndroidBackgroundExecution());
    }
  }

  StreamController _stateChanged = StreamController.broadcast();
  final StreamController<VoipState> _onConnectionChanged =
      StreamController.broadcast();

  @override
  Stream<VoipState> get onConnectionStateChanged => _onConnectionChanged.stream;

  void addInitialStreams() {
    if (livekitRoom.localParticipant != null) {
      for (var entry
          in livekitRoom.localParticipant!.trackPublications.entries) {
        if (entry.value.muted && entry.value.kind == lk.TrackType.VIDEO) {
          continue;
        }

        _addStream(entry.value, client.self!.identifier);
      }
    }

    for (var entry in livekitRoom.remoteParticipants.entries) {
      for (var stream in entry.value.trackPublications.entries) {
        if (stream.value.kind == lk.TrackType.VIDEO && stream.value.muted) {
          continue;
        }

        String userId = entry.key;
        userId = userId.split(":").getRange(0, 2).join(":");

        _addStream(stream.value, userId);
      }
    }
  }

  void _addStream(lk.TrackPublication track, String userId) {
    // LiveKit can report the same publication through initial state and
    // subsequent track events. A publication SID identifies one stream.
    if (streams.any((stream) => stream.streamId == track.sid)) {
      return;
    }

    var stream = MatrixLivekitVoipStream(track, userId);
    if (_isDeafened && stream.direction == VoipStreamDirection.incoming) {
      stream.setDeafened(true);
    }

    stream.onStreamChanged.listen((_) {
      print("Stream changed!!!");
      _stateChanged.add(());
    });

    streams.add(stream);

    _stateChanged.add(());
  }

  @override
  Future<void> acceptCall({
    bool withMicrophone = false,
    bool withCamera = false,
  }) {
    throw UnimplementedError();
  }

  void onTrackStreamEvent(lk.TrackStreamStateUpdatedEvent event) {
    for (var track in streams) {
      final t = track as MatrixLivekitVoipStream;
      if (t.publication.sid == event.publication.sid) {
        t.onStreamUpdatedEvent();
      }
    }
  }

  void onTrackMutedEvent(lk.TrackMutedEvent event) {
    if (event.publication.track?.mediaType ==
        RTCRtpMediaType.RTCRtpMediaTypeVideo) {
      streams.removeWhere(
        (e) =>
            (e as MatrixLivekitVoipStream).publication.sid ==
            event.publication.sid,
      );
    }

    for (var track in streams) {
      final t = track as MatrixLivekitVoipStream;
      if (t.publication.sid == event.publication.sid) {
        t.onStreamUpdatedEvent();
      }
    }

    print("Track muted");

    _stateChanged.add(());
  }

  void onTrackUnmutedEvent(lk.TrackUnmutedEvent event) {
    final participant = event.participant.identity
        .split(":")
        .getRange(0, 2)
        .join(":");

    for (var track in streams) {
      final t = track as MatrixLivekitVoipStream;
      if (t.publication.sid == event.publication.sid) {
        t.onStreamUpdatedEvent();
      }
    }

    if (streams.any((e) => e.streamId == event.publication.sid)) {
      return;
    }

    _addStream(event.publication, participant);
    _stateChanged.add(());
  }

  void onTrackPublished(lk.TrackPublishedEvent event) {
    final participant = event.participant.identity
        .split(":")
        .getRange(0, 2)
        .join(":");

    _addStream(event.publication, participant);

    _stateChanged.add(());
  }

  void onParticipantConnected(lk.ParticipantConnectedEvent event) {
    clientManager?.callManager.joinCallSound();
  }

  void onParticipantDisconnected(lk.ParticipantDisconnectedEvent event) {
    clientManager?.callManager.endCallSound();
  }

  void onActiveSpeakersChanged(lk.ActiveSpeakersChangedEvent event) {
    for (var track in streams) {
      if (track.type == VoipStreamType.audio) {
        final t = track as MatrixLivekitVoipStream;
        t.markAsSpeaker(
          event.speakers.any(
            (i) => i.identity == track.publication.participant.identity,
          ),
        );
      }
    }

    _onVolumeChanged.add(());
  }

  void onLocalTrackPublished(lk.LocalTrackPublishedEvent event) {
    final participant = event.participant.identity
        .split(":")
        .getRange(0, 2)
        .join(":");

    _addStream(event.publication, participant);
  }

  void onLocalTrackUnpublished(lk.LocalTrackUnpublishedEvent event) {
    streams.removeWhere(
      (e) =>
          (e as MatrixLivekitVoipStream).publication.sid ==
          event.publication.sid,
    );

    _stateChanged.add(());
  }

  void onTrackUnpublished(lk.TrackUnpublishedEvent event) {
    streams.removeWhere(
      (e) =>
          (e as MatrixLivekitVoipStream).publication.sid ==
          event.publication.sid,
    );

    _stateChanged.add(());
  }

  @override
  Client get client => room.client;

  @override
  VoipState state = VoipState.connected;

  @override
  Future<void> declineCall() {
    throw UnimplementedError();
  }

  @override
  Future<void> hangUpCall() {
    // Several UI and connection callbacks can request hang-up at once. Share
    // one cleanup operation so Matrix/LiveKit teardown only runs once.
    return _hangUpFuture ??= _hangUpCall();
  }

  Future<void> _hangUpCall() async {
    Log.i("Hanging up call");
    _isEnding = true;

    keyProvider?.dispose();

    // A failed remote cleanup must never leave the local session stuck in an
    // active state. Run each operation independently and always finish locally.
    await Future.wait([
      _runCleanup("clear call membership", clearRoomCallState),
      _runCleanup("disconnect LiveKit", disconnectCall),
      _runCleanup("stop call heartbeat", stopHeartbeat),
    ]);

    state = VoipState.ended;
    _stateChanged.add(());
    _onConnectionChanged.add(state);
    clientManager?.callManager.onSessionEnded(this);
    await _releaseAndroidBackgroundExecution();
  }

  Future<void> _enableAndroidBackgroundExecution() async {
    if (_isEnding || _holdsAndroidBackgroundExecution) return;

    _holdsAndroidBackgroundExecution = true;
    _activeAndroidBackgroundSessions++;
    await _syncAndroidCallService();
  }

  Future<void> _releaseAndroidBackgroundExecution() async {
    if (!_holdsAndroidBackgroundExecution) return;

    _holdsAndroidBackgroundExecution = false;
    _activeAndroidBackgroundSessions = max(
      0,
      _activeAndroidBackgroundSessions - 1,
    );
    await _syncAndroidCallService();
  }

  static Future<void> _syncAndroidCallService() {
    // Serialize transitions so a quick hang-up/rejoin cannot stop a service
    // after a new call has already requested it.
    _androidCallServiceQueue = _androidCallServiceQueue
        .then((_) async {
          final shouldRun = _activeAndroidBackgroundSessions > 0;
          if (shouldRun == _androidCallServiceRunning) return;

          await _androidCallServiceChannel.invokeMethod<void>(
            shouldRun
                ? "startCallForegroundService"
                : "stopCallForegroundService",
          );
          _androidCallServiceRunning = shouldRun;
        })
        .catchError((error, stackTrace) {
          Log.onError(
            error,
            stackTrace,
            content: "Failed to update Android call foreground service",
          );
        });
    return _androidCallServiceQueue;
  }

  Future<void> _runCleanup(
    String operation,
    Future<void> Function() cleanup,
  ) async {
    try {
      await cleanup();
    } catch (error, stackTrace) {
      Log.onError(error, stackTrace, content: "Failed to $operation");
    }
  }

  @override
  bool get isCameraEnabled =>
      livekitRoom.localParticipant?.isCameraEnabled() ?? false;

  @override
  bool get isMicrophoneMuted => livekitRoom.localParticipant?.isMuted ?? false;

  @override
  bool get isSharingScreen =>
      livekitRoom.localParticipant?.isScreenShareEnabled() ?? false;

  @override
  Stream<void> get onStateChanged => _stateChanged.stream;

  @override
  String? get remoteUserId => null;

  @override
  VoipStream? get remoteUserMediaStream => null;

  @override
  String? get remoteUserName => null;

  @override
  String get roomId => room.identifier;

  @override
  String get roomName => room.displayName;

  @override
  String get sessionId => "";

  @override
  Future<void> setMicrophoneMute(bool state) async {
    // Deafen must remain a hard mute even if another UI or hotkey requests
    // unmute while the user is deafened.
    if (_isDeafened && !state) return;
    await livekitRoom.localParticipant?.setMicrophoneEnabled(!state);
    _stateChanged.add(());
  }

  @override
  Future<void> setDeafened(bool state) async {
    if (_isDeafened == state) return;

    if (state) {
      _microphoneMutedBeforeDeafen = isMicrophoneMuted;
      _isDeafened = true;
      for (final stream in streams.where(
        (stream) => stream.direction == VoipStreamDirection.incoming,
      )) {
        if (stream is MatrixLivekitVoipStream) stream.setDeafened(true);
      }
      if (!isMicrophoneMuted) {
        await setMicrophoneMute(true);
      } else {
        _stateChanged.add(());
      }
      return;
    }

    _isDeafened = false;
    for (final stream in streams.where(
      (stream) => stream.direction == VoipStreamDirection.incoming,
    )) {
      if (stream is MatrixLivekitVoipStream) stream.setDeafened(false);
    }

    final restoreMuted = _microphoneMutedBeforeDeafen ?? true;
    _microphoneMutedBeforeDeafen = null;
    if (!restoreMuted && isMicrophoneMuted) {
      await setMicrophoneMute(false);
    } else {
      _stateChanged.add(());
    }
  }

  @override
  Future<void> setScreenShare(ScreenCaptureSource source) async {
    if (source is WebrtcAndroidScreencaptureSource) {
      livekitRoom.localParticipant?.setScreenShareEnabled(true);
      Log.i("Got android screen capture source!");
      _stateChanged.add(());
      return;
    }

    final srcid = source is WebrtcBrowserScreenCaptureSource
        ? ''
        : (source as WebrtcScreencaptureSource).source.id;

    var bitrate = (preferences.streamBitrate.value * 1_000_000).toInt();
    var framerate = preferences.streamFramerate.value;
    var codec = preferences.streamCodec.value;
    var res = lk.VideoDimensionsPresets.h720_169;

    try {
      var resolution = preferences.streamResolution;
      var parts = resolution.value.split("x");
      res = lk.VideoDimensions(int.parse(parts[0]), int.parse(parts[1]));
    } catch (e, s) {
      Log.onError(e, s, content: "Error calculating desired resolution");
    }

    Log.i(
      "Starting stream with settings: ${preferences.streamBitrate.value}Mbps, ${framerate}FPS, $codec ${res}",
    );

    if (WebrtcScreencaptureSource.supportsSystemAudio) {
      var tracks = await lk.LocalVideoTrack.createScreenShareTracksWithAudio(
        lk.ScreenShareCaptureOptions(
          sourceId: srcid,
          maxFrameRate: framerate,
          captureScreenAudio: true,
          params: lk.VideoParameters(
            dimensions: lk.VideoDimensionsPresets.h720_169,
            encoding: lk.VideoEncoding(
              maxFramerate: framerate.toInt(),
              maxBitrate: bitrate,
            ),
          ),
        ),
      );

      print(tracks);

      for (var track in tracks) {
        if (track is lk.LocalVideoTrack) {
          await livekitRoom.localParticipant?.publishVideoTrack(
            track,
            publishOptions: lk.VideoPublishOptions(
              simulcast: preferences.doSimulcast.value,
              screenShareEncoding: lk.VideoEncoding(
                maxFramerate: framerate.toInt(),
                maxBitrate: bitrate,
              ),
              videoEncoding: lk.VideoEncoding(
                maxFramerate: framerate.toInt(),
                maxBitrate: bitrate,
              ),
              videoCodec: preferences.streamCodec.value,
            ),
          );

          track.setDegradationPreference(
            lk.DegradationPreference.maintainFramerate,
          );
        }

        if (track is lk.LocalAudioTrack) {
          await livekitRoom.localParticipant?.publishAudioTrack(
            track,
            publishOptions: lk.AudioPublishOptions(
              name: "screenshare",
              dtx: false,
              red: false,
              encoding: lk.AudioEncoding.presetMusicHighQualityStereo,
            ),
          );
        }
      }
    } else {
      var track = await lk.LocalVideoTrack.createScreenShareTrack(
        lk.ScreenShareCaptureOptions(
          sourceId: srcid,
          maxFrameRate: framerate,
          params: lk.VideoParameters(
            dimensions: lk.VideoDimensionsPresets.h720_169,
            encoding: lk.VideoEncoding(
              maxFramerate: framerate.toInt(),
              maxBitrate: bitrate,
            ),
          ),
        ),
      );

      await livekitRoom.localParticipant?.publishVideoTrack(
        track,
        publishOptions: lk.VideoPublishOptions(
          simulcast: preferences.doSimulcast.value,
          screenShareEncoding: lk.VideoEncoding(
            maxFramerate: framerate.toInt(),
            maxBitrate: bitrate,
          ),
          videoEncoding: lk.VideoEncoding(
            maxFramerate: framerate.toInt(),
            maxBitrate: bitrate,
          ),
          videoCodec: preferences.streamCodec.value,
        ),
      );

      track.setDegradationPreference(
        lk.DegradationPreference.maintainFramerate,
      );
    }

    _stateChanged.add(());
  }

  @override
  Future<void> setCamera(MediaDeviceInfo? device) async {
    if (isCameraEnabled) {
      Log.e("Tried to enable camera when camera already enabled!");
      return;
    }

    await livekitRoom.localParticipant?.setCameraEnabled(true);
    _stateChanged.add(());
  }

  @override
  Future<void> stopCamera() async {
    await livekitRoom.localParticipant?.setCameraEnabled(false);

    _stateChanged.add(());
  }

  @override
  Future<void> stopScreenshare() async {
    await livekitRoom.localParticipant?.setScreenShareEnabled(false);

    if (PlatformUtils.isAndroid) {
      try {
        await FlutterBackground.disableBackgroundExecution();
      } catch (error) {
        Log.e('error disabling screen share: $error');
      }
    }

    _stateChanged.add(());
  }

  @override
  List<VoipStream> streams = List<VoipStream>.empty(growable: true);

  @override
  bool get supportsScreenshare => true;

  @override
  Future<void> updateStats() async {}

  @override
  Future<ScreenCaptureSource?> pickScreenCapture(BuildContext context) async {
    if (PlatformUtils.isAndroid) {
      return WebrtcAndroidScreencaptureSource.getCaptureSource(context);
    }
    if (PlatformUtils.isWeb) {
      return WebrtcBrowserScreenCaptureSource();
    }
    return WebrtcScreencaptureSource.showSelectSourcePrompt(context);
  }

  Future<void> clearRoomCallState() async {
    Log.i("Clearing call state");
    final stateKey =
        "_${room.client.self!.identifier}_${room.matrixRoom.client.deviceID!}_m.call";

    await room.matrixRoom.client.setRoomStateWithKey(
      room.matrixRoom.id,
      MatrixVoipRoomComponent.callMemberStateEvent,
      stateKey,
      {},
    );

    Log.i("Cleared call state");
  }

  Future<void> stopHeartbeat() async {
    heartbeatTimer?.cancel();
    heartbeatTimer = null;

    final delayId = heartbeatDelayId;
    heartbeatDelayId = null;
    if (delayId == null) {
      return;
    }

    try {
      await room.matrixRoom.client.request(
        RequestType.POST,
        "/client/unstable/org.matrix.msc4140/delayed_events/${Uri.encodeComponent(delayId)}",
        contentType: "application/json",
        data: jsonEncode({"action": "cancel"}),
      );
      Log.i("Stopped heartbeat");
    } catch (error, stackTrace) {
      // A homeserver may already have expired/removed the delayed event. That
      // is an expected teardown race, not a reason to abort leaving the call.
      Log.onError(
        error,
        stackTrace,
        content: "Failed to cancel call heartbeat",
      );
    }
  }

  Future<void> startHeartbeat() async {
    if (_isEnding) return;

    final capabilities = await room.matrixRoom.client.getVersions();
    if (_isEnding) return;
    Log.d("${capabilities}");
    if (capabilities.unstableFeatures?["org.matrix.msc4140"] != true) {
      Log.e("Homeserver does not support delayed events");
      return;
    }

    final stateKey =
        "_${room.client.self!.identifier}_${room.matrixRoom.client.deviceID!}_m.call";

    final timerLength = Duration(seconds: 30);

    final result = await room.matrixRoom.client.request(
      RequestType.PUT,
      "/client/v3/rooms/${Uri.encodeComponent(room.matrixRoom.id)}/state/${Uri.encodeComponent(MatrixVoipRoomComponent.callMemberStateEvent)}/${Uri.encodeComponent(stateKey)}",
      contentType: "application/json",
      data: "{}",
      query: {
        "org.matrix.msc4140.delay": timerLength.inMilliseconds.toString(),
      },
    );

    final delayId = result["delay_id"] as String;

    // Hang-up may have started while the initial delayed event request was in
    // flight. Do not resurrect a heartbeat after the session is ending.
    if (_isEnding) {
      try {
        await room.matrixRoom.client.request(
          RequestType.POST,
          "/client/unstable/org.matrix.msc4140/delayed_events/${Uri.encodeComponent(delayId)}",
          contentType: "application/json",
          data: jsonEncode({"action": "cancel"}),
        );
      } catch (error, stackTrace) {
        Log.onError(
          error,
          stackTrace,
          content: "Failed to cancel late call heartbeat",
        );
      }
      return;
    }

    heartbeatDelayId = delayId;

    heartbeatTimer = Timer.periodic(timerLength - Duration(seconds: 5), (
      timer,
    ) async {
      if (_isEnding || heartbeatDelayId != delayId) {
        timer.cancel();
        return;
      }
      try {
        await room.matrixRoom.client.request(
          RequestType.POST,
          "/client/unstable/org.matrix.msc4140/delayed_events/${Uri.encodeComponent(delayId)}",
          contentType: "application/json",
          data: jsonEncode({"action": "restart"}),
        );
      } catch (error, stackTrace) {
        Log.onError(
          error,
          stackTrace,
          content: "Failed to refresh call heartbeat",
        );
      }
    });
  }

  @override
  double get generalAudioLevel {
    double result = streams.fold(
      0.0,
      (value, stream) => max(value, stream.audiolevel),
    );
    return result;
  }

  @override
  Stream<void> get onUpdateVolumeVisualizers => _onVolumeChanged.stream;

  Future<void> disconnectCall() async {
    Log.i("Disconnecting livekit room");
    await livekitRoom.disconnect();
    Log.i("Disconnected livekit room");
  }

  void onLocalAudioSenderStats(lk.AudioSenderStatsEvent stats) {
    print("Local audio level: ${stats.stats.audioSourceStats?.audioLevel}");
  }
}
