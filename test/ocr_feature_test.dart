import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:ocr_app/controllers/pdf_ocr_controller.dart';
import 'package:ocr_app/models/ocr_models.dart';
import 'package:ocr_app/services/image_preprocessing_service.dart';
import 'package:ocr_app/services/pdf_text_service.dart';
import 'package:ocr_app/widgets/ocr_bottom_sheet.dart';

void main() {
  group('OcrBoundingBox', () {
    test('normalizes and denormalizes accurately across page scales', () {
      const sourceSize = Size(1000, 2000);
      const rect = Rect.fromLTRB(200, 400, 800, 1000);

      final box = OcrBoundingBox.fromRect(rect, sourceSize);
      expect(box.left, closeTo(0.2, 1e-6));
      expect(box.top, closeTo(0.2, 1e-6));
      expect(box.right, closeTo(0.8, 1e-6));
      expect(box.bottom, closeTo(0.5, 1e-6));

      final zoomed = box.toRect(const Size(500, 1000));
      expect(zoomed.left, closeTo(100, 1e-6));
      expect(zoomed.top, closeTo(200, 1e-6));
      expect(zoomed.right, closeTo(400, 1e-6));
      expect(zoomed.bottom, closeTo(500, 1e-6));
    });

    test('union expands to cover multiple blocks', () {
      const a = OcrBoundingBox(left: 0.2, top: 0.1, right: 0.7, bottom: 0.3);
      const b = OcrBoundingBox(left: 0.1, top: 0.4, right: 0.9, bottom: 0.6);
      final u = a.union(b);
      expect(u.left, 0.1);
      expect(u.top, 0.1);
      expect(u.right, 0.9);
      expect(u.bottom, 0.6);
    });
  });

  group('PdfTextService.extractSurroundingContext', () {
    const service = PdfTextService();

    const gitaVerse =
        'भूमिरापोऽनलो वायुः खं मनो बुद्धिरेव च ।\nअहंकार इतीयं मे भिन्ना प्रकृतिरष्टधा ॥ ४ ॥';

    final page1 = PageOcrResult(
      pageNumber: 1,
      sourceType: OcrSourceType.mlKitOcr,
      pageWidth: 595,
      pageHeight: 842,
      processedAt: DateTime(2026),
      blocks: const [
        OcrBlock(
          id: 'p1_b0',
          text:
              'atah śrī-kṛṣṇa-nāmādi na bhaved grāhyam indriyaiḥ\nsevonmukhe hi jihvādau svayam eva sphuraty adaḥ',
          boundingBox: OcrBoundingBox(left: 0.1, top: 0.08, right: 0.9, bottom: 0.14),
        ),
        OcrBlock(
          id: 'p1_b1',
          text:
              '"No one can understand Krsna as He is by the blunt material senses." (Padma Purāṇa)',
          boundingBox: OcrBoundingBox(left: 0.1, top: 0.16, right: 0.9, bottom: 0.24),
        ),
        OcrBlock(
          id: 'p1_b2',
          text: 'TEXT 4',
          boundingBox: OcrBoundingBox(left: 0.4, top: 0.26, right: 0.6, bottom: 0.29),
        ),
        OcrBlock(
          id: 'p1_b3',
          text: gitaVerse,
          boundingBox: OcrBoundingBox(left: 0.2, top: 0.30, right: 0.8, bottom: 0.38),
        ),
        OcrBlock(
          id: 'p1_b4',
          text: "bhūmir āpo 'nalo vāyuḥ khaṁ mano buddhir eva ca",
          boundingBox: OcrBoundingBox(left: 0.2, top: 0.40, right: 0.8, bottom: 0.46),
        ),
      ],
      fullText: gitaVerse,
    );

    test('extracts before and after paragraphs without duplicating selected passage or section header', () {
      final ctx = service.extractSurroundingContext(
        currentPage: page1,
        selectedBlockIds: {'p1_b3'},
      );

      expect(ctx.beforeParagraphs.length, 2);
      expect(ctx.beforeParagraphs.first, contains('atah śrī-kṛṣṇa-nāmādi'));
      expect(ctx.beforeParagraphs.last, contains('Padma Purāṇa'));
      expect(ctx.afterParagraphs, ["bhūmir āpo 'nalo vāyuḥ khaṁ mano buddhir eva ca"]);
      expect(ctx.formattedText, isNot(contains(gitaVerse)));
      expect(ctx.formattedText, isNot(contains('TEXT 4')));
      expect(ctx.includesAdjacentPages, isFalse);
    });

    test('pulls context from adjacent pages when selected block is at edge', () {
      final page2 = PageOcrResult(
        pageNumber: 2,
        sourceType: OcrSourceType.nativePdfText,
        pageWidth: 595,
        pageHeight: 842,
        processedAt: DateTime(2026),
        blocks: const [
          OcrBlock(
            id: 'p2_b0',
            text: 'Besides these, O mighty-armed Arjuna, there is another energy.',
            boundingBox: OcrBoundingBox(left: 0.1, top: 0.1, right: 0.9, bottom: 0.2),
          ),
        ],
        fullText: 'Besides these, O mighty-armed Arjuna, there is another energy.',
      );

      final ctx = service.extractSurroundingContext(
        currentPage: page1,
        selectedBlockIds: {'p1_b4'},
        nextPage: page2,
      );

      expect(ctx.includesAdjacentPages, isTrue);
      expect(ctx.afterParagraphs, [
        'Besides these, O mighty-armed Arjuna, there is another energy.',
      ]);
    });
  });

  group('ImagePreprocessingService', () {
    test('encodes BGRA bitmap with rotation and contrast enhancement to valid PNG', () async {
      const preprocessor = ImagePreprocessingService();
      const width = 40;
      const height = 20;
      final pixels = Uint8List(width * height * 4);
      for (var i = 0; i < pixels.length; i += 4) {
        pixels[i] = 180; // B
        pixels[i + 1] = 190; // G
        pixels[i + 2] = 200; // R
        pixels[i + 3] = 255; // A
      }

      final pngBytes = await preprocessor.encodeBgraToPng(
        bgraPixels: pixels,
        width: width,
        height: height,
        options: const ImagePreprocessingOptions(
          enhanceContrast: true,
          quarterTurns: 1,
        ),
      );

      final decoded = img.decodePng(pngBytes);
      expect(decoded, isNotNull);
      // 90-degree rotation swaps width & height.
      expect(decoded!.width, height);
      expect(decoded.height, width);
    });
  });

  group('ScannedPageOcrSheet Widget', () {
    testWidgets('renders Passage, Surrounding Context, Edit and AI controls',
        (tester) async {
      final controller = PdfOcrController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: Scaffold(
            body: ScannedPageOcrSheet(
              controller: controller,
              onExplainWithAi: () {},
            ),
          ),
        ),
      );

      expect(find.text('Scanned Page OCR'), findsOneWidget);
      expect(find.text('ML Kit OCR'), findsOneWidget);
      expect(find.text('Passage'), findsOneWidget);
      expect(find.text('Surrounding Context'), findsOneWidget);
      expect(find.text('Explain with AI'), findsOneWidget);

      // Toggle Surrounding Context collapse/expand.
      await tester.tap(find.text('Surrounding Context'));
      await tester.pumpAndSettle();
      expect(controller.isContextExpanded, isFalse);

      // Cycle text alignment.
      await tester.tap(find.byTooltip('Toggle text alignment'));
      await tester.pumpAndSettle();
      expect(controller.passageAlignment, TextAlign.center);
    });
  });
}
