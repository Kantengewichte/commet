import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:commet/client/matrix/matrix_mxc_image_provider.dart';
import 'package:commet/client/matrix/matrix_peer.dart';
import 'package:commet/client/member.dart';
import 'package:commet/debug/log.dart';
import 'package:commet/main.dart';
import 'package:matrix_dart_sdk_drift_db/database.dart';
import 'package:matrix/matrix.dart' as matrix;
import 'package:flutter/material.dart' as m;

class MatrixBackgroundMember implements Member {
  RoomMember? data;

  matrix.BasicEvent? event;

  @override
  String identifier;

  MatrixBackgroundMember(this.identifier, {this.data}) {
    if (data != null) {
      event = matrix.BasicEvent.fromJson(jsonDecode(data!.content));
    }
  }

  Future<void> init(matrix.MatrixApi api) async {
    var url = event?.content["avatar_url"];

    if (url is String) {
      var uri = Uri.parse(url);

      avatar = await uriToCachedMxcImageProvider(uri, api);

      Log.i("Got avatar: ${uri}");
    }
  }

  static Future<m.ImageProvider?> uriToCachedMxcImageProvider(
    Uri uri,
    matrix.MatrixApi api,
  ) async {
    var identifier = MatrixMxcImage.getThumbnailIdentifier(uri);

    Log.i("Looking for ${identifier} in file cache");
    var thumbnail = await fileCache?.getFile(identifier);

    if (thumbnail != null) {
      Log.i("Got file!");
      return m.Image.file(File(thumbnail.toString())).image;
    } else {
      Log.i("Missed thumbnail");
      var identifier = MatrixMxcImage.getIdentifier(uri);
      Log.i("Looking for ${identifier} in file cache");
      var file = await fileCache?.getFile(identifier);
      if (file != null) {
        Log.i("Got file!");
        return m.Image.file(File(file.toString())).image;
      } else {
        Log.i("Missed again");
      }
    }

    try {
      Log.i("Downloading missing avatar thumbnail: $uri");
      final response = await api.getContentThumbnail(
        uri.authority,
        uri.pathSegments.first,
        90,
        90,
      );
      final bytes = response.data;
      if (bytes.isNotEmpty) {
        await fileCache?.putFile(identifier, bytes);
        return m.Image.memory(bytes).image;
      }
    } catch (e, s) {
      Log.w("Failed to download avatar thumbnail; trying full image: $uri");
      Log.onError(e, s);
    }

    try {
      final fullIdentifier = MatrixMxcImage.getIdentifier(uri);
      Log.i("Downloading full avatar image: $uri");
      final response = await api.getContent(
        uri.authority,
        uri.pathSegments.first,
      );
      final bytes = response.data;
      if (bytes.isNotEmpty) {
        await fileCache?.putFile(fullIdentifier, bytes);
        return m.Image.memory(bytes).image;
      }
    } catch (e, s) {
      Log.w("Failed to download avatar image: $uri");
      Log.onError(e, s);
    }

    return null;
  }

  @override
  m.ImageProvider<Object>? avatar;

  @override
  Color get defaultColor => MatrixPeer.hashColor(identifier);

  @override
  String? get detail => "";

  @override
  String get displayName {
    if (event != null) {
      Log.i("Got user data: ${data!.content}");
      if (event!.content["displayname"] is String) {
        return event!.content["displayname"] as String;
      }
    }

    return identifier;
  }

  @override
  String get userName => identifier;

  String? get avatarId => event?.content.containsKey("avatar_url") == true
      ? event?.content["avatar_url"] as String?
      : null;

  @override
  bool get blocked => false;
}
