import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:pdfrx/pdfrx.dart';

import '../models/ocr_models.dart';
import 'image_preprocessing_service.dart';

/// Handles native PDF text-layer detection, page bitmap rendering, and
/// reading-order surrounding context extraction via `pdfrx`.
class PdfTextService {
  const PdfTextService({
    ImagePreprocessingService? preprocessor,
  }) : _preprocessor = preprocessor ?? const ImagePreprocessingService();

  final ImagePreprocessingService _preprocessor;

  /// Minimum non-whitespace characters required to consider a PDF page
  /// as having a usable native selectable text layer.
  static const int minUsableCharCount = 12;

  /// Attempts native text extraction on [page]. Returns null when the page
  /// appears to be scanned (no usable text layer).
  Future<PageOcrResult?> tryExtractNativeText(PdfPage page) async {
    final pageText = await page.loadStructuredText(ensureLoaded: true);
    final raw = pageText.fullText.trim();
    if (!_hasUsableText(raw)) {
      return null;
    }

    final pageSize = Size(page.width, page.height);
    final blocks = _buildBlocksFromFragments(
      pageText: pageText,
      page: page,
      pageSize: pageSize,
    );

    if (blocks.isEmpty) {
      return null;
    }

    return PageOcrResult(
      pageNumber: page.pageNumber,
      sourceType: OcrSourceType.nativePdfText,
      blocks: blocks,
      fullText: blocks.map((b) => b.text).join('\n\n'),
      pageWidth: page.width,
      pageHeight: page.height,
      processedAt: DateTime.now(),
    );
  }

  /// Renders [page] at OCR-friendly resolution (default ~220 DPI, capped to
  /// prevent excessive memory usage) and encodes it to PNG bytes.
  Future<({Uint8List pngBytes, int width, int height})> renderPageToPng(
    PdfPage page, {
    double targetDpi = 220,
    ImagePreprocessingOptions options = const ImagePreprocessingOptions(),
  }) async {
    final scale = targetDpi / 72.0;
    const maxDimension = 2200.0;
    final desiredW = page.width * scale;
    final desiredH = page.height * scale;
    final clampFactor = math.min(
      1.0,
      maxDimension / math.max(desiredW, desiredH),
    );

    final renderW = math.max(1, (desiredW * clampFactor).round());
    final renderH = math.max(1, (desiredH * clampFactor).round());

    final pdfImage = await page.render(
      fullWidth: renderW.toDouble(),
      fullHeight: renderH.toDouble(),
      x: 0,
      y: 0,
      width: renderW,
      height: renderH,
    );

    if (pdfImage == null) {
      throw StateError('Failed to render page ${page.pageNumber} to bitmap.');
    }

    try {
      final pngBytes = await _preprocessor.encodeBgraToPng(
        bgraPixels: pdfImage.pixels,
        width: pdfImage.width,
        height: pdfImage.height,
        options: options,
      );
      return (
        pngBytes: pngBytes,
        width: pdfImage.width,
        height: pdfImage.height,
      );
    } finally {
      pdfImage.dispose();
    }
  }

  /// Extracts surrounding paragraphs before and after the selected blocks
  /// without repeating the selected passage. Uses adjacent pages when needed.
  SurroundingContext extractSurroundingContext({
    required PageOcrResult currentPage,
    required Set<String> selectedBlockIds,
    PageOcrResult? previousPage,
    PageOcrResult? nextPage,
    int maxBeforeParagraphs = 2,
    int maxAfterParagraphs = 2,
  }) {
    final blocks = currentPage.blocks;
    if (blocks.isEmpty) {
      return const SurroundingContext(
        beforeParagraphs: [],
        afterParagraphs: [],
        includesAdjacentPages: false,
      );
    }

    final selectedIndices = <int>[];
    for (var i = 0; i < blocks.length; i++) {
      if (selectedBlockIds.contains(blocks[i].id)) {
        selectedIndices.add(i);
      }
    }

    if (selectedIndices.isEmpty) {
      return const SurroundingContext(
        beforeParagraphs: [],
        afterParagraphs: [],
        includesAdjacentPages: false,
      );
    }

    final firstIdx = selectedIndices.first;
    final lastIdx = selectedIndices.last;

    final before = <String>[];
    for (var i = firstIdx - 1; i >= 0 && before.length < maxBeforeParagraphs; i--) {
      final candidate = blocks[i].text.trim();
      if (candidate.isNotEmpty && !_isPureSectionHeader(candidate)) {
        before.insert(0, candidate);
      }
    }

    final after = <String>[];
    for (var i = lastIdx + 1;
        i < blocks.length && after.length < maxAfterParagraphs;
        i++) {
      final candidate = blocks[i].text.trim();
      if (candidate.isNotEmpty && !_isPureSectionHeader(candidate)) {
        after.add(candidate);
      }
    }

    var usedAdjacent = false;
    if (before.isEmpty && previousPage != null && previousPage.blocks.isNotEmpty) {
      final prevText = previousPage.blocks.last.text.trim();
      if (prevText.isNotEmpty) {
        before.add(prevText);
        usedAdjacent = true;
      }
    }
    if (after.isEmpty && nextPage != null && nextPage.blocks.isNotEmpty) {
      final nextText = nextPage.blocks.first.text.trim();
      if (nextText.isNotEmpty) {
        after.add(nextText);
        usedAdjacent = true;
      }
    }

    return SurroundingContext(
      beforeParagraphs: before,
      afterParagraphs: after,
      includesAdjacentPages: usedAdjacent,
      sourceNote: usedAdjacent
          ? 'Includes context from adjacent page(s)'
          : 'Extracted from surrounding blocks on page ${currentPage.pageNumber}',
    );
  }

  bool _hasUsableText(String text) {
    final compact = text.replaceAll(RegExp(r'\s+'), '');
    if (compact.length < minUsableCharCount) return false;
    final printable = RegExp(r'[\p{L}\p{N}]', unicode: true)
        .allMatches(compact)
        .length;
    return printable >= minUsableCharCount ~/ 2;
  }

  bool _isPureSectionHeader(String text) {
    final trimmed = text.trim();
    return trimmed.length <= 16 &&
        RegExp(r'^(TEXT|VERSE|CHAPTER)\s*\d*$', caseSensitive: false)
            .hasMatch(trimmed);
  }

  List<OcrBlock> _buildBlocksFromFragments({
    required PdfPageText pageText,
    required PdfPage page,
    required Size pageSize,
  }) {
    final fragments = pageText.fragments;
    if (fragments.isEmpty) {
      return [
        OcrBlock(
          id: 'native_p${page.pageNumber}_b0',
          text: pageText.fullText.trim(),
          boundingBox: const OcrBoundingBox(
            left: 0.05,
            top: 0.05,
            right: 0.95,
            bottom: 0.95,
          ),
        ),
      ];
    }

    // Group fragments into lines by vertical Y overlap, then lines into blocks.
    final lineGroups = <List<({String text, Rect rect})>>[];
    for (final frag in fragments) {
      final cleaned = frag.text.replaceAll('\r', '').trimRight();
      if (cleaned.trim().isEmpty) continue;
      final rect = frag.bounds.toRect(page: page);

      if (lineGroups.isEmpty) {
        lineGroups.add([(text: cleaned, rect: rect)]);
        continue;
      }

      final lastLine = lineGroups.last;
      final refRect = lastLine.last.rect;
      final sameLine = (rect.center.dy - refRect.center.dy).abs() <=
          math.max(refRect.height, rect.height) * 0.6;
      if (sameLine) {
        lastLine.add((text: cleaned, rect: rect));
      } else {
        lineGroups.add([(text: cleaned, rect: rect)]);
      }
    }

    final ocrLines = <OcrLine>[];
    for (final group in lineGroups) {
      group.sort((a, b) => a.rect.left.compareTo(b.rect.left));
      var unionRect = group.first.rect;
      final buffer = StringBuffer();
      final words = <OcrWord>[];
      for (final item in group) {
        unionRect = unionRect.expandToInclude(item.rect);
        if (buffer.isNotEmpty && !item.text.startsWith(' ')) {
          buffer.write(' ');
        }
        buffer.write(item.text.trim());
        words.add(
          OcrWord(
            text: item.text.trim(),
            boundingBox: OcrBoundingBox.fromRect(item.rect, pageSize),
          ),
        );
      }
      final lineText = buffer.toString().trim();
      if (lineText.isEmpty) continue;
      ocrLines.add(
        OcrLine(
          text: lineText,
          boundingBox: OcrBoundingBox.fromRect(unionRect, pageSize),
          words: words,
        ),
      );
    }

    if (ocrLines.isEmpty) return [];

    // Group adjacent lines into paragraph blocks based on vertical gap.
    final blocks = <OcrBlock>[];
    var currentLines = <OcrLine>[ocrLines.first];

    void flushBlock() {
      if (currentLines.isEmpty) return;
      var box = currentLines.first.boundingBox;
      for (final line in currentLines.skip(1)) {
        box = box.union(line.boundingBox);
      }
      blocks.add(
        OcrBlock(
          id: 'native_p${page.pageNumber}_b${blocks.length}',
          text: currentLines.map((l) => l.text).join('\n'),
          boundingBox: box,
          lines: List<OcrLine>.unmodifiable(currentLines),
        ),
      );
      currentLines = [];
    }

    for (var i = 1; i < ocrLines.length; i++) {
      final prev = ocrLines[i - 1];
      final curr = ocrLines[i];
      final lineH = math.max(prev.boundingBox.height, curr.boundingBox.height);
      final verticalGap = curr.boundingBox.top - prev.boundingBox.bottom;
      if (verticalGap > math.max(lineH * 1.15, 0.018)) {
        flushBlock();
      }
      currentLines.add(curr);
    }
    flushBlock();

    return blocks;
  }
}
