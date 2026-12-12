import 'dart:async';

import 'package:flutter/widgets.dart';

import 'dart:ui' as ui;

class ImageUtils {
  static Future<ui.Image> imageProviderToImage(ImageProvider provider) async {
    Completer<ui.Image> completer = Completer<ui.Image>();

    var listener = ImageStreamListener(
      (info, synchronousCall) {
        if (!completer.isCompleted) {
          completer.complete(info.image);
        }
      },
      onError: (exception, stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(exception, stackTrace);
        }
      },
    );

    var stream = provider.resolve(const ImageConfiguration());

    stream.addListener(listener);

    try {
      return await completer.future.timeout(const Duration(seconds: 5));
    } finally {
      stream.removeListener(listener);
    }
  }
}
