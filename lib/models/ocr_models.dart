import 'dart:ui';

/// Supported OCR recognition scripts.
enum OcrScript {
  auto('Auto (Devanagari + Latin)'),
  devanagari('Devanagari / Sanskrit'),
  latin('Latin / English'),
  chinese('Chinese'),
  japanese('Japanese'),
  korean('Korean');

  const OcrScript(this.label);
  final String label;
}

/// Lifecycle states for the OCR workflow.
enum OcrStatus {
  idle,
  detectingPdfText,
  renderingPage,
  processingOcr,
  success,
  partialSuccess,
  empty,
  error,
}

/// Origin of extracted text on a PDF page.
enum OcrSourceType {
  nativePdfText('PDF Text Layer'),
  mlKitOcr('ML Kit OCR'),
  desktopFallback('Preview Fallback');

  const OcrSourceType(this.badgeLabel);
  final String badgeLabel;
}

/// AI explanation task options.
enum AiActionKind {
  explain('Explain Passage', 'Provide a clear, insightful explanation of this passage.'),
  translate('Translate', 'Translate this passage accurately into clear English, preserving key terms.'),
  wordByWord('Word-by-Word', 'Break down key words, grammar, and literal meanings.'),
  simplify('Simplify', 'Explain the core meaning in simple, everyday language.'),
  summarize('Summarize Context', 'Summarize this passage together with its surrounding context.');

  const AiActionKind(this.label, this.defaultInstruction);
  final String label;
  final String defaultInstruction;
}

/// PDF source descriptor (bundled asset or local file).
class PdfSource {
  const PdfSource.asset({
    required this.assetPath,
    required this.displayName,
  }) : filePath = null;

  const PdfSource.file({
    required this.filePath,
    required this.displayName,
  }) : assetPath = null;

  final String? assetPath;
  final String? filePath;
  final String displayName;

  bool get isAsset => assetPath != null;

  String get uniqueKey => assetPath ?? filePath ?? displayName;
}

/// Normalized [0..1] bounding box relative to page width and height.
///
/// Using normalized coordinates ensures accurate mapping across PDF page
/// coordinates, rendered bitmap pixels, and zoomed/panned Flutter overlays.
class OcrBoundingBox {
  const OcrBoundingBox({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  factory OcrBoundingBox.fromRect(Rect rect, Size containerSize) {
    if (containerSize.width <= 0 || containerSize.height <= 0) {
      return const OcrBoundingBox(left: 0, top: 0, right: 0, bottom: 0);
    }
    return OcrBoundingBox(
      left: (rect.left / containerSize.width).clamp(0.0, 1.0),
      top: (rect.top / containerSize.height).clamp(0.0, 1.0),
      right: (rect.right / containerSize.width).clamp(0.0, 1.0),
      bottom: (rect.bottom / containerSize.height).clamp(0.0, 1.0),
    );
  }

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => (right - left).clamp(0.0, 1.0);
  double get height => (bottom - top).clamp(0.0, 1.0);
  double get centerX => (left + right) / 2.0;
  double get centerY => (top + bottom) / 2.0;

  Rect toRect(Size targetSize) {
    return Rect.fromLTRB(
      left * targetSize.width,
      top * targetSize.height,
      right * targetSize.width,
      bottom * targetSize.height,
    );
  }

  OcrBoundingBox union(OcrBoundingBox other) {
    return OcrBoundingBox(
      left: left < other.left ? left : other.left,
      top: top < other.top ? top : other.top,
      right: right > other.right ? right : other.right,
      bottom: bottom > other.bottom ? bottom : other.bottom,
    );
  }
}

/// Word/token recognized inside a line.
class OcrWord {
  const OcrWord({
    required this.text,
    required this.boundingBox,
    this.confidence,
  });

  final String text;
  final OcrBoundingBox boundingBox;
  final double? confidence;
}

/// Single recognized line of text.
class OcrLine {
  const OcrLine({
    required this.text,
    required this.boundingBox,
    this.words = const [],
    this.confidence,
    this.angle,
  });

  final String text;
  final OcrBoundingBox boundingBox;
  final List<OcrWord> words;
  final double? confidence;
  final double? angle;
}

/// Logical paragraph/block of recognized text on a PDF page.
class OcrBlock {
  const OcrBlock({
    required this.id,
    required this.text,
    required this.boundingBox,
    this.lines = const [],
    this.recognizedLanguages = const [],
  });

  final String id;
  final String text;
  final OcrBoundingBox boundingBox;
  final List<OcrLine> lines;
  final List<String> recognizedLanguages;

  bool get containsDevanagari =>
      RegExp(r'[\u0900-\u097F]').hasMatch(text);
}

/// Cached extraction / OCR result for a single PDF page.
class PageOcrResult {
  const PageOcrResult({
    required this.pageNumber,
    required this.sourceType,
    required this.blocks,
    required this.fullText,
    required this.pageWidth,
    required this.pageHeight,
    required this.processedAt,
    this.warnings = const [],
    this.wasPreprocessed = false,
  });

  final int pageNumber;
  final OcrSourceType sourceType;
  final List<OcrBlock> blocks;
  final String fullText;
  final double pageWidth;
  final double pageHeight;
  final DateTime processedAt;
  final List<String> warnings;
  final bool wasPreprocessed;

  bool get isEmpty => fullText.trim().isEmpty || blocks.isEmpty;

  /// Picks the best primary passage block (preferring Devanagari/verse blocks
  /// or the most prominent central block when no block was manually tapped).
  OcrBlock? get defaultPrimaryBlock {
    if (blocks.isEmpty) return null;
    final devanagariBlocks =
        blocks.where((b) => b.containsDevanagari).toList();
    if (devanagariBlocks.isNotEmpty) {
      return devanagariBlocks.first;
    }
    // Otherwise pick the longest non-heading block.
    final sorted = List<OcrBlock>.from(blocks)
      ..sort((a, b) => b.text.length.compareTo(a.text.length));
    return sorted.first;
  }
}

/// Document text immediately before and after the selected passage.
class SurroundingContext {
  const SurroundingContext({
    required this.beforeParagraphs,
    required this.afterParagraphs,
    required this.includesAdjacentPages,
    this.sourceNote,
  });

  final List<String> beforeParagraphs;
  final List<String> afterParagraphs;
  final bool includesAdjacentPages;
  final String? sourceNote;

  bool get isEmpty => beforeParagraphs.isEmpty && afterParagraphs.isEmpty;

  String get formattedText {
    final sections = <String>[];
    if (beforeParagraphs.isNotEmpty) {
      sections.add(beforeParagraphs.join('\n\n'));
    }
    if (afterParagraphs.isNotEmpty) {
      sections.add(afterParagraphs.join('\n\n'));
    }
    return sections.join('\n\n');
  }
}

/// Configuration for the OpenAI-compatible AI provider.
class AiProviderConfig {
  const AiProviderConfig({
    this.baseUrl = 'https://api.openai.com/v1',
    this.apiKey = '',
    this.model = 'gpt-4o-mini',
    this.temperature = 0.3,
  });

  final String baseUrl;
  final String apiKey;
  final String model;
  final double temperature;

  bool get isConfigured =>
      baseUrl.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty &&
      model.trim().isNotEmpty;

  AiProviderConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? model,
    double? temperature,
  }) {
    return AiProviderConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      temperature: temperature ?? this.temperature,
    );
  }
}

/// Single AI conversation message shown in the Explain with AI panel.
class AiMessage {
  const AiMessage({
    required this.isUser,
    required this.content,
    required this.timestamp,
    this.isError = false,
  });

  final bool isUser;
  final String content;
  final DateTime timestamp;
  final bool isError;
}
