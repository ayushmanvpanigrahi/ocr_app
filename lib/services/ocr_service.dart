import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/ocr_models.dart';

/// Modular OCR engine abstraction so additional OCR backends can be plugged in.
abstract class OcrService {
  Future<PageOcrResult> recognizePageImage({
    required Uint8List pngBytes,
    required int imageWidth,
    required int imageHeight,
    required int pageNumber,
    required double pageWidth,
    required double pageHeight,
    required OcrScript script,
    bool wasPreprocessed = false,
    String? sourceIdentifier,
  });

  Future<void> dispose();
}

/// Google ML Kit Text Recognition implementation with Android/iOS native support
/// and a graceful desktop preview fallback for non-mobile platforms.
class MlKitOcrService implements OcrService {
  final Map<TextRecognitionScript, TextRecognizer> _recognizers = {};

  bool get isMlKitSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  TextRecognizer _getRecognizer(TextRecognitionScript script) {
    return _recognizers.putIfAbsent(
      script,
      () => TextRecognizer(script: script),
    );
  }

  TextRecognitionScript _mapScript(OcrScript script) {
    switch (script) {
      case OcrScript.auto:
      case OcrScript.devanagari:
        return TextRecognitionScript.devanagiri;
      case OcrScript.latin:
        return TextRecognitionScript.latin;
      case OcrScript.chinese:
        return TextRecognitionScript.chinese;
      case OcrScript.japanese:
        return TextRecognitionScript.japanese;
      case OcrScript.korean:
        return TextRecognitionScript.korean;
    }
  }

  @override
  Future<PageOcrResult> recognizePageImage({
    required Uint8List pngBytes,
    required int imageWidth,
    required int imageHeight,
    required int pageNumber,
    required double pageWidth,
    required double pageHeight,
    required OcrScript script,
    bool wasPreprocessed = false,
    String? sourceIdentifier,
  }) async {
    if (!isMlKitSupportedPlatform) {
      return _desktopFallbackResult(
        pageNumber: pageNumber,
        pageWidth: pageWidth,
        pageHeight: pageHeight,
        wasPreprocessed: wasPreprocessed,
        sourceIdentifier: sourceIdentifier,
      );
    }

    final tempDir = await getTemporaryDirectory();
    final tempFile = File(
      p.join(
        tempDir.path,
        'ocr_p${pageNumber}_${DateTime.now().microsecondsSinceEpoch}.png',
      ),
    );

    try {
      await tempFile.writeAsBytes(pngBytes, flush: true);
      final inputImage = InputImage.fromFilePath(tempFile.path);
      final imageSize = Size(imageWidth.toDouble(), imageHeight.toDouble());

      final primaryScript = _mapScript(script);
      var recognized = await _getRecognizer(primaryScript).processImage(
        inputImage,
      );

      // In auto mode, if Devanagari model yields little text, also try Latin.
      if (script == OcrScript.auto &&
          recognized.text.trim().length < 12) {
        final latinRecognized = await _getRecognizer(
          TextRecognitionScript.latin,
        ).processImage(inputImage);
        if (latinRecognized.text.trim().length >
            recognized.text.trim().length) {
          recognized = latinRecognized;
        }
      }

      final blocks = _convertBlocks(
        recognized: recognized,
        pageNumber: pageNumber,
        imageSize: imageSize,
      );

      return PageOcrResult(
        pageNumber: pageNumber,
        sourceType: OcrSourceType.mlKitOcr,
        blocks: blocks,
        fullText: blocks.map((b) => b.text).join('\n\n'),
        pageWidth: pageWidth,
        pageHeight: pageHeight,
        processedAt: DateTime.now(),
        wasPreprocessed: wasPreprocessed,
      );
    } on MissingPluginException {
      return _desktopFallbackResult(
        pageNumber: pageNumber,
        pageWidth: pageWidth,
        pageHeight: pageHeight,
        wasPreprocessed: wasPreprocessed,
        sourceIdentifier: sourceIdentifier,
      );
    } on PlatformException catch (e) {
      throw OcrProcessingException(
        'ML Kit OCR failed (${e.code}): ${e.message ?? 'Unable to process page image.'}',
      );
    } finally {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
    }
  }

  List<OcrBlock> _convertBlocks({
    required RecognizedText recognized,
    required int pageNumber,
    required Size imageSize,
  }) {
    final sortedBlocks = List<TextBlock>.from(recognized.blocks)
      ..sort((a, b) {
        final dy = a.boundingBox.top - b.boundingBox.top;
        // Treat blocks within ~1.5% page height as same horizontal row.
        if (dy.abs() > imageSize.height * 0.015) {
          return dy.compareTo(0);
        }
        return a.boundingBox.left.compareTo(b.boundingBox.left);
      });

    final result = <OcrBlock>[];
    for (var i = 0; i < sortedBlocks.length; i++) {
      final block = sortedBlocks[i];
      final cleanText = block.text.trim();
      if (cleanText.isEmpty) continue;

      final lines = block.lines.map((line) {
        final words = line.elements.map((el) {
          return OcrWord(
            text: el.text,
            boundingBox: OcrBoundingBox.fromRect(el.boundingBox, imageSize),
            confidence: el.confidence,
          );
        }).toList(growable: false);

        return OcrLine(
          text: line.text.trim(),
          boundingBox: OcrBoundingBox.fromRect(line.boundingBox, imageSize),
          words: words,
          confidence: line.confidence,
          angle: line.angle,
        );
      }).toList(growable: false);

      result.add(
        OcrBlock(
          id: 'mlkit_p${pageNumber}_b$i',
          text: cleanText,
          boundingBox: OcrBoundingBox.fromRect(block.boundingBox, imageSize),
          lines: lines,
          recognizedLanguages: block.recognizedLanguages,
        ),
      );
    }

    return result;
  }

  PageOcrResult _desktopFallbackResult({
    required int pageNumber,
    required double pageWidth,
    required double pageHeight,
    required bool wasPreprocessed,
    String? sourceIdentifier,
  }) {
    final isBundledGita =
        sourceIdentifier != null && sourceIdentifier.contains('sample_gita');
    if (isBundledGita && pageNumber == 1) {
      const demoBlocks = [
        OcrBlock(
          id: 'fallback_p1_b0',
          text:
              "atah śrī-kṛṣṇa-nāmādi na bhaved grāhyam indriyaiḥ\nsevonmukhe hi jihvādau svayam eva sphuraty adaḥ",
          boundingBox: OcrBoundingBox(
            left: 0.14,
            top: 0.075,
            right: 0.86,
            bottom: 0.135,
          ),
          recognizedLanguages: ['en'],
        ),
        OcrBlock(
          id: 'fallback_p1_b1',
          text:
              '"No one can understand Krsna as He is by the blunt material senses. But He reveals Himself to the devotees, being pleased with them for their transcendental loving service unto Him." (Padma Purāṇa)',
          boundingBox: OcrBoundingBox(
            left: 0.10,
            top: 0.16,
            right: 0.90,
            bottom: 0.255,
          ),
          recognizedLanguages: ['en'],
        ),
        OcrBlock(
          id: 'fallback_p1_b2',
          text: 'TEXT 4',
          boundingBox: OcrBoundingBox(
            left: 0.43,
            top: 0.265,
            right: 0.57,
            bottom: 0.29,
          ),
          recognizedLanguages: ['en'],
        ),
        OcrBlock(
          id: 'fallback_p1_b3',
          text:
              'भूमिरापोऽनलो वायुः खं मनो बुद्धिरेव च ।\nअहंकार इतीयं मे भिन्ना प्रकृतिरष्टधा ॥ ४ ॥',
          boundingBox: OcrBoundingBox(
            left: 0.22,
            top: 0.295,
            right: 0.78,
            bottom: 0.37,
          ),
          recognizedLanguages: ['sa', 'hi'],
        ),
        OcrBlock(
          id: 'fallback_p1_b4',
          text:
              "bhūmir āpo 'nalo vāyuḥ\nkhaṁ mano buddhir eva ca\nahaṅkāra itīyaṁ me\nbhinnā prakṛtir aṣṭadhā",
          boundingBox: OcrBoundingBox(
            left: 0.30,
            top: 0.39,
            right: 0.70,
            bottom: 0.485,
          ),
          recognizedLanguages: ['en'],
        ),
        OcrBlock(
          id: 'fallback_p1_b5',
          text:
              'bhūmiḥ—earth; āpaḥ—water; analaḥ—fire; vāyuḥ—air; kham—ether; manaḥ—mind; buddhiḥ—intelligence; eva—certainly; ca—and; ahaṅkāraḥ—false ego; iti—thus; iyam—all these; me—My; bhinnā—separated; prakṛtiḥ—energies; aṣṭadhā—total eight.',
          boundingBox: OcrBoundingBox(
            left: 0.10,
            top: 0.505,
            right: 0.90,
            bottom: 0.59,
          ),
          recognizedLanguages: ['en'],
        ),
        OcrBlock(
          id: 'fallback_p1_b6',
          text:
              'Earth, water, fire, air, ether, mind, intelligence and false ego—altogether these eight comprise My separated material energies.',
          boundingBox: OcrBoundingBox(
            left: 0.10,
            top: 0.645,
            right: 0.90,
            bottom: 0.71,
          ),
          recognizedLanguages: ['en'],
        ),
        OcrBlock(
          id: 'fallback_p1_b7',
          text:
              'The science of God analyzes the constitutional position of God and His diverse energies. Material nature is called prakṛti, or the energy of the Lord in His different puruṣa incarnations (expansions) as described in the Sātvata Tantra.',
          boundingBox: OcrBoundingBox(
            left: 0.10,
            top: 0.76,
            right: 0.90,
            bottom: 0.85,
          ),
          recognizedLanguages: ['en'],
        ),
      ];
      return PageOcrResult(
        pageNumber: pageNumber,
        sourceType: OcrSourceType.desktopFallback,
        pageWidth: pageWidth,
        pageHeight: pageHeight,
        processedAt: DateTime.now(),
        wasPreprocessed: wasPreprocessed,
        warnings: const [
          'ML Kit OCR requires Android or iOS. Showing aligned preview blocks for the bundled sample page on desktop.',
        ],
        blocks: demoBlocks,
        fullText: demoBlocks.map((b) => b.text).join('\n\n'),
      );
    }

    return PageOcrResult(
      pageNumber: pageNumber,
      sourceType: OcrSourceType.desktopFallback,
      blocks: const [],
      fullText: '',
      pageWidth: pageWidth,
      pageHeight: pageHeight,
      processedAt: DateTime.now(),
      wasPreprocessed: wasPreprocessed,
      warnings: const [
        'On-device Google ML Kit OCR is only supported on Android and iOS. Run on an Android device/emulator to recognize scanned images from custom PDFs.',
      ],
    );
  }

  @override
  Future<void> dispose() async {
    for (final recognizer in _recognizers.values) {
      await recognizer.close();
    }
    _recognizers.clear();
  }
}

class OcrProcessingException implements Exception {
  const OcrProcessingException(this.message);
  final String message;

  @override
  String toString() => message;
}
