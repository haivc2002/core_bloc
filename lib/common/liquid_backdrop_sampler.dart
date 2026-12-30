import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;

/// Configures hardware bilinear sampling for shader image-filter inputs.
///
/// Impeller replaces sampler zero's image with the live backdrop, retaining its
/// sampling quality. One transparent texel supplies that sampler configuration;
/// it never contains a scene capture and is shared for the program-cache lifetime.
abstract final class LiquidBackdropSampler {
  static ui.Image? _texel;
  static Future<void>? _loading;

  static bool get isReady =>
      !ui.ImageFilter.isShaderFilterSupported || _texel != null;

  static Future<void> ensureLoaded() {
    if (isReady) return SynchronousFuture<void>(null);
    return _loading ??= _load().onError(
      (Object error, StackTrace stack) {
        _loading = null;
        Error.throwWithStackTrace(error, stack);
      },
    );
  }

  static Future<void> _load() async {
    final ready = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      Uint8List(4), 1, 1, ui.PixelFormat.rgba8888, ready.complete,
    );
    _texel = await ready.future;
  }

  static ui.FragmentShader createShader(ui.FragmentProgram program) {
    assert(isReady);
    // Skia binds the cropped scene when compositing each frame.
    if (!ui.ImageFilter.isShaderFilterSupported) {
      return program.fragmentShader();
    }
    return program.fragmentShader()
      ..setImageSampler(0, _texel!, filterQuality: ui.FilterQuality.low);
  }
}
