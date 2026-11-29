import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui';

import 'package:image/image.dart' as img;

/// Options controlling selective image preprocessing prior to OCR.
class ImagePreprocessingOptions {
  const ImagePreprocessingOptions({
    this.enhanceContrast = false,
    this.quarterTurns = 0,
    this.normalizedCropRect,
  });

  /// Applies grayscale + contrast stretch + mild sharpening for faded scans.
  final bool enhanceContrast;

  /// Clockwise 90-degree rotation turns (0, 1, 2, 3).
  final int quarterTurns;

  /// Optional normalized [0..1] sub-region to crop before OCR.
  final Rect? normalizedCropRect;
}

/// Converts rendered PDF page bitmaps into PNG bytes on a background isolate,
/// applying selective image enhancement only when requested.
class ImagePreprocessingService {
  const ImagePreprocessingService();

  Future<Uint8List> encodeBgraToPng({
    required Uint8List bgraPixels,
    required int width,
    required int height,
    ImagePreprocessingOptions options = const ImagePreprocessingOptions(),
  }) {
    // Copy into transferable buffer before spawning isolate.
    final copiedPixels = Uint8List.fromList(bgraPixels);
    final enhance = options.enhanceContrast;
    final turns = options.quarterTurns % 4;
    final crop = options.normalizedCropRect;

    return Isolate.run(() {
      img.Image image = img.Image.fromBytes(
        width: width,
        height: height,
        bytes: copiedPixels.buffer,
        numChannels: 4,
        order: img.ChannelOrder.bgra,
      );

      if (crop != null) {
        final cropX = (crop.left.clamp(0.0, 1.0) * image.width).round();
        final cropY = (crop.top.clamp(0.0, 1.0) * image.height).round();
        final cropW = (crop.width.clamp(0.0, 1.0) * image.width)
            .round()
            .clamp(1, image.width - cropX);
        final cropH = (crop.height.clamp(0.0, 1.0) * image.height)
            .round()
            .clamp(1, image.height - cropY);
        if (cropW > 8 && cropH > 8) {
          image = img.copyCrop(
            image,
            x: cropX,
            y: cropY,
            width: cropW,
            height: cropH,
          );
        }
      }

      if (turns != 0) {
        image = img.copyRotate(image, angle: turns * 90);
      }

      if (enhance) {
        image = img.grayscale(image);
        image = img.contrast(image, contrast: 135);
        image = img.normalize(image, min: 15, max: 245);
      }

      return Uint8List.fromList(img.encodePng(image, level: 3));
    });
  }
}
