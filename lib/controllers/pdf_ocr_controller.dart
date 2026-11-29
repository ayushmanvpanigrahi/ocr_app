import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../models/ocr_models.dart';
import '../services/ai_service.dart';
import '../services/image_preprocessing_service.dart';
import '../services/ocr_service.dart';
import '../services/pdf_text_service.dart';

/// Coordinates PDF text detection, page rendering, ML Kit OCR, block selection,
/// surrounding context extraction, and OpenAI-compatible AI explanations.
class PdfOcrController extends ChangeNotifier {
  PdfOcrController({
    PdfTextService? pdfTextService,
    OcrService? ocrService,
    AiService? aiService,
  })  : _pdfTextService = pdfTextService ?? const PdfTextService(),
        _ocrService = ocrService ?? MlKitOcrService(),
        _aiService = aiService ?? AiService();

  static const PdfSource defaultSampleSource = PdfSource.asset(
    assetPath: 'assets/sample_gita_scanned.pdf',
    displayName: 'Bhagavad Gita 7.4 (Sample).pdf',
  );

  final PdfTextService _pdfTextService;
  final OcrService _ocrService;
  final AiService _aiService;

  PdfSource _currentSource = defaultSampleSource;
  PdfDocument? _document;
  int _currentPageNumber = 1;
  int _totalPages = 0;

  final Map<int, PageOcrResult> _pageCache = {};
  int _ocrRequestToken = 0;

  OcrStatus _status = OcrStatus.idle;
  String? _errorMessage;
  OcrScript _selectedScript = OcrScript.auto;
  bool _enhanceContrast = false;
  int _quarterTurns = 0;

  // Selection & Passage editing state
  final Set<String> _selectedBlockIds = {};
  String _originalPassage = '';
  String? _editedPassage;
  bool _isEditingPassage = false;
  TextAlign _passageAlignment = TextAlign.left;
  bool _isContextExpanded = true;
  SurroundingContext? _surroundingContext;

  // Google Lens-style interactive overlay state
  bool _isLensModeActive = false;

  // AI understanding state
  AiProviderConfig _aiConfig = const AiProviderConfig();
  final List<AiMessage> _aiMessages = [];
  bool _isAiLoading = false;
  String? _lastAiInstruction;
  bool _disposed = false;

  // Getters
  PdfSource get currentSource => _currentSource;
  PdfDocument? get document => _document;
  int get currentPageNumber => _currentPageNumber;
  int get totalPages => _totalPages;
  OcrStatus get status => _status;
  String? get errorMessage => _errorMessage;
  OcrScript get selectedScript => _selectedScript;
  bool get enhanceContrast => _enhanceContrast;
  int get quarterTurns => _quarterTurns;
  bool get isLensModeActive => _isLensModeActive;

  PageOcrResult? get currentPageResult => _pageCache[_currentPageNumber];
  PageOcrResult? resultForPage(int pageNumber) => _pageCache[pageNumber];

  Set<String> get selectedBlockIds => Set<String>.unmodifiable(_selectedBlockIds);
  String get originalPassage => _originalPassage;
  String? get editedPassage => _editedPassage;
  String get effectivePassage => _editedPassage ?? _originalPassage;
  bool get hasEditedPassage =>
      _editedPassage != null && _editedPassage != _originalPassage;
  bool get isEditingPassage => _isEditingPassage;
  TextAlign get passageAlignment => _passageAlignment;
  bool get isContextExpanded => _isContextExpanded;
  SurroundingContext? get surroundingContext => _surroundingContext;

  AiProviderConfig get aiConfig => _aiConfig;
  List<AiMessage> get aiMessages => List<AiMessage>.unmodifiable(_aiMessages);
  bool get isAiLoading => _isAiLoading;

  bool get isBusy =>
      _status == OcrStatus.detectingPdfText ||
      _status == OcrStatus.renderingPage ||
      _status == OcrStatus.processingOcr;

  Future<void> initialize() async {
    _aiConfig = await _aiService.loadConfig();
    _safeNotify();
  }

  void openSource(PdfSource source) {
    if (_currentSource.uniqueKey == source.uniqueKey) return;
    cancelOngoingOcr();
    _currentSource = source;
    _document = null;
    _currentPageNumber = 1;
    _totalPages = 0;
    _pageCache.clear();
    _clearPassageState();
    _status = OcrStatus.idle;
    _isLensModeActive = false;
    _safeNotify();
  }

  void onDocumentChanged(PdfDocument? document) {
    _document = document;
    _totalPages = document?.pages.length ?? 0;
    _pageCache.clear();
    _clearPassageState();
    _status = OcrStatus.idle;
    _safeNotify();
  }

  void onPageChanged(int? pageNumber) {
    if (pageNumber == null || pageNumber == _currentPageNumber) return;
    _currentPageNumber = pageNumber;
    if (_isLensModeActive) {
      unawaited(recognizePage(pageNumber));
    } else if (_pageCache.containsKey(pageNumber)) {
      _applyCachedPageResult(_pageCache[pageNumber]!);
    } else {
      _clearPassageState();
      _status = OcrStatus.idle;
    }
    _safeNotify();
  }

  void setScript(OcrScript script) {
    if (_selectedScript == script) return;
    _selectedScript = script;
    _pageCache.clear();
    _safeNotify();
    if (_isLensModeActive || _status == OcrStatus.success) {
      unawaited(recognizePage(_currentPageNumber, forceOcr: true));
    }
  }

  void toggleEnhanceContrast() {
    _enhanceContrast = !_enhanceContrast;
    _pageCache.remove(_currentPageNumber);
    _safeNotify();
    unawaited(recognizePage(_currentPageNumber, forceOcr: true));
  }

  void rotateClockwise() {
    _quarterTurns = (_quarterTurns + 1) % 4;
    _pageCache.remove(_currentPageNumber);
    _safeNotify();
    unawaited(recognizePage(_currentPageNumber, forceOcr: true));
  }

  Future<void> toggleLensMode() async {
    _isLensModeActive = !_isLensModeActive;
    _safeNotify();
    if (_isLensModeActive) {
      await recognizePage(_currentPageNumber);
    }
  }

  /// Runs smart text detection (native PDF text first, then ML Kit OCR if
  /// scanned or [forceOcr] is requested) for [pageNumber].
  Future<void> recognizePage(
    int pageNumber, {
    bool forceOcr = false,
    Rect? normalizedCropRect,
  }) async {
    final doc = _document;
    if (doc == null || pageNumber < 1 || pageNumber > doc.pages.length) {
      _status = OcrStatus.error;
      _errorMessage = 'No PDF page is currently loaded.';
      _safeNotify();
      return;
    }

    if (!forceOcr &&
        normalizedCropRect == null &&
        _pageCache.containsKey(pageNumber)) {
      _applyCachedPageResult(_pageCache[pageNumber]!);
      _safeNotify();
      return;
    }

    final token = ++_ocrRequestToken;
    _errorMessage = null;
    _status = OcrStatus.detectingPdfText;
    _safeNotify();

    try {
      final page = doc.pages[pageNumber - 1];

      // 1. Prefer native selectable text layer unless OCR was explicitly forced.
      if (!forceOcr && normalizedCropRect == null) {
        final nativeResult = await _pdfTextService.tryExtractNativeText(page);
        if (token != _ocrRequestToken) return;
        if (nativeResult != null && !nativeResult.isEmpty) {
          _pageCache[pageNumber] = nativeResult;
          await _warmNeighborNativeText(doc, pageNumber);
          if (token != _ocrRequestToken) return;
          _applyCachedPageResult(nativeResult);
          _safeNotify();
          return;
        }
      }

      // 2. Render page bitmap for OCR.
      _status = OcrStatus.renderingPage;
      _safeNotify();

      final rendered = await _pdfTextService.renderPageToPng(
        page,
        options: ImagePreprocessingOptions(
          enhanceContrast: _enhanceContrast,
          quarterTurns: _quarterTurns,
          normalizedCropRect: normalizedCropRect,
        ),
      );
      if (token != _ocrRequestToken) return;

      // 3. Execute ML Kit OCR (with automatic contrast retry if empty).
      _status = OcrStatus.processingOcr;
      _safeNotify();

      var ocrResult = await _ocrService.recognizePageImage(
        pngBytes: rendered.pngBytes,
        imageWidth: rendered.width,
        imageHeight: rendered.height,
        pageNumber: pageNumber,
        pageWidth: page.width,
        pageHeight: page.height,
        script: _selectedScript,
        wasPreprocessed: _enhanceContrast || _quarterTurns != 0,
        sourceIdentifier: _currentSource.uniqueKey,
      );
      if (token != _ocrRequestToken) return;

      if (ocrResult.isEmpty && !_enhanceContrast) {
        final enhancedRender = await _pdfTextService.renderPageToPng(
          page,
          options: ImagePreprocessingOptions(
            enhanceContrast: true,
            quarterTurns: _quarterTurns,
            normalizedCropRect: normalizedCropRect,
          ),
        );
        if (token != _ocrRequestToken) return;

        final retryResult = await _ocrService.recognizePageImage(
          pngBytes: enhancedRender.pngBytes,
          imageWidth: enhancedRender.width,
          imageHeight: enhancedRender.height,
          pageNumber: pageNumber,
          pageWidth: page.width,
          pageHeight: page.height,
          script: _selectedScript,
          wasPreprocessed: true,
          sourceIdentifier: _currentSource.uniqueKey,
        );
        if (token != _ocrRequestToken) return;
        if (!retryResult.isEmpty) {
          ocrResult = retryResult;
        }
      }

      if (normalizedCropRect == null) {
        _pageCache[pageNumber] = ocrResult;
      }

      await _warmNeighborNativeText(doc, pageNumber);
      if (token != _ocrRequestToken) return;

      if (ocrResult.isEmpty) {
        _clearPassageState();
        _status = OcrStatus.empty;
        _errorMessage = ocrResult.warnings.isNotEmpty
            ? ocrResult.warnings.first
            : 'No recognizable text was found on page $pageNumber.';
      } else {
        _applyCachedPageResult(ocrResult);
      }
      _safeNotify();
    } on OcrProcessingException catch (e) {
      if (token != _ocrRequestToken) return;
      _status = OcrStatus.error;
      _errorMessage = e.message;
      _safeNotify();
    } catch (e) {
      if (token != _ocrRequestToken) return;
      _status = OcrStatus.error;
      _errorMessage =
          'Could not extract text from page $pageNumber. Try enhancing scan contrast or switching OCR script.';
      _safeNotify();
    }
  }

  void cancelOngoingOcr() {
    _ocrRequestToken++;
    if (isBusy) {
      _status = _pageCache.containsKey(_currentPageNumber)
          ? OcrStatus.success
          : OcrStatus.idle;
      _safeNotify();
    }
  }

  Future<void> _warmNeighborNativeText(PdfDocument doc, int pageNumber) async {
    for (final neighbor in [pageNumber - 1, pageNumber + 1]) {
      if (neighbor < 1 || neighbor > doc.pages.length) continue;
      if (_pageCache.containsKey(neighbor)) continue;
      try {
        final nativeNeighbor = await _pdfTextService.tryExtractNativeText(
          doc.pages[neighbor - 1],
        );
        if (nativeNeighbor != null) {
          _pageCache[neighbor] = nativeNeighbor;
        }
      } catch (_) {
        // Non-fatal; neighbor context is opportunistic.
      }
    }
  }

  void _applyCachedPageResult(PageOcrResult result) {
    if (result.isEmpty) {
      _clearPassageState();
      _status = OcrStatus.empty;
      return;
    }

    _status = result.warnings.isNotEmpty
        ? OcrStatus.partialSuccess
        : OcrStatus.success;

    final primary = result.defaultPrimaryBlock ?? result.blocks.first;
    _selectedBlockIds
      ..clear()
      ..add(primary.id);
    _syncPassageAndContext(result);
  }

  void selectBlock(OcrBlock block, {bool multiSelect = false}) {
    final result = currentPageResult;
    if (result == null) return;

    if (!multiSelect) {
      _selectedBlockIds
        ..clear()
        ..add(block.id);
    } else if (_selectedBlockIds.contains(block.id)) {
      if (_selectedBlockIds.length > 1) {
        _selectedBlockIds.remove(block.id);
      }
    } else {
      _selectedBlockIds.add(block.id);
    }

    _syncPassageAndContext(result);
    _safeNotify();
  }

  /// Expands or shrinks the selected block range in reading order.
  void adjustSelectionByBlocks(int delta) {
    final result = currentPageResult;
    if (result == null || result.blocks.isEmpty || _selectedBlockIds.isEmpty) {
      return;
    }

    final indices = <int>[];
    for (var i = 0; i < result.blocks.length; i++) {
      if (_selectedBlockIds.contains(result.blocks[i].id)) {
        indices.add(i);
      }
    }
    if (indices.isEmpty) return;

    if (delta > 0) {
      final nextIdx = indices.last + 1;
      if (nextIdx < result.blocks.length) {
        _selectedBlockIds.add(result.blocks[nextIdx].id);
      }
    } else if (delta < 0) {
      if (indices.length > 1) {
        _selectedBlockIds.remove(result.blocks[indices.last].id);
      } else {
        final prevIdx = indices.first - 1;
        if (prevIdx >= 0) {
          _selectedBlockIds.add(result.blocks[prevIdx].id);
        }
      }
    }

    _syncPassageAndContext(result);
    _safeNotify();
  }

  void selectAllBlocksOnPage() {
    final result = currentPageResult;
    if (result == null || result.blocks.isEmpty) return;
    _selectedBlockIds
      ..clear()
      ..addAll(result.blocks.map((b) => b.id));
    _syncPassageAndContext(result);
    _safeNotify();
  }

  void clearBlockSelection() {
    _selectedBlockIds.clear();
    _safeNotify();
  }

  void _syncPassageAndContext(PageOcrResult result) {
    final selectedBlocks = result.blocks
        .where((b) => _selectedBlockIds.contains(b.id))
        .toList(growable: false);

    _originalPassage = selectedBlocks.map((b) => b.text).join('\n\n');
    _editedPassage = null;
    _isEditingPassage = false;

    _surroundingContext = _pdfTextService.extractSurroundingContext(
      currentPage: result,
      selectedBlockIds: _selectedBlockIds,
      previousPage: _pageCache[result.pageNumber - 1],
      nextPage: _pageCache[result.pageNumber + 1],
    );
  }

  void _clearPassageState() {
    _selectedBlockIds.clear();
    _originalPassage = '';
    _editedPassage = null;
    _isEditingPassage = false;
    _surroundingContext = null;
  }

  void toggleEditingPassage() {
    _isEditingPassage = !_isEditingPassage;
    _safeNotify();
  }

  void updateEditedPassage(String value) {
    _editedPassage = value;
    _safeNotify();
  }

  void resetEditedPassage() {
    _editedPassage = null;
    _safeNotify();
  }

  void cycleTextAlignment() {
    switch (_passageAlignment) {
      case TextAlign.left:
        _passageAlignment = TextAlign.center;
        break;
      case TextAlign.center:
        _passageAlignment = TextAlign.justify;
        break;
      default:
        _passageAlignment = TextAlign.left;
        break;
    }
    _safeNotify();
  }

  void toggleContextExpanded() {
    _isContextExpanded = !_isContextExpanded;
    _safeNotify();
  }

  Future<void> saveAiConfig(AiProviderConfig config) async {
    _aiConfig = config;
    await _aiService.saveConfig(config);
    _safeNotify();
  }

  Future<void> askAi({
    required AiActionKind action,
    String? customQuestion,
    bool resetConversation = false,
  }) async {
    final passage = effectivePassage.trim();
    if (passage.isEmpty) return;

    if (resetConversation) {
      _aiMessages.clear();
    }

    final instruction = customQuestion?.trim().isNotEmpty == true
        ? customQuestion!.trim()
        : action.defaultInstruction;
    _lastAiInstruction = instruction;

    _aiMessages.add(
      AiMessage(
        isUser: true,
        content: customQuestion?.trim().isNotEmpty == true
            ? customQuestion!.trim()
            : action.label,
        timestamp: DateTime.now(),
      ),
    );
    _isAiLoading = true;
    _safeNotify();

    try {
      final historyWithoutPending = _aiMessages.length > 1
          ? _aiMessages.sublist(0, _aiMessages.length - 1)
          : const <AiMessage>[];

      final reply = await _aiService.askAboutPassage(
        config: _aiConfig,
        documentName: _currentSource.displayName,
        pageNumber: _currentPageNumber,
        passage: passage,
        surroundingContext: _surroundingContext,
        userInstruction: instruction,
        conversationHistory: historyWithoutPending,
      );

      _aiMessages.add(
        AiMessage(
          isUser: false,
          content: reply,
          timestamp: DateTime.now(),
        ),
      );
    } on AiServiceException catch (e) {
      _aiMessages.add(
        AiMessage(
          isUser: false,
          content: e.message,
          timestamp: DateTime.now(),
          isError: true,
        ),
      );
    } catch (e) {
      _aiMessages.add(
        AiMessage(
          isUser: false,
          content: 'Unexpected AI error: $e',
          timestamp: DateTime.now(),
          isError: true,
        ),
      );
    } finally {
      _isAiLoading = false;
      _safeNotify();
    }
  }

  Future<void> retryLastAi() async {
    if (_lastAiInstruction == null) return;
    if (_aiMessages.isNotEmpty && _aiMessages.last.isError) {
      _aiMessages.removeLast();
    }
    if (_aiMessages.isNotEmpty && _aiMessages.last.isUser) {
      _aiMessages.removeLast();
    }
    await askAi(
      action: AiActionKind.explain,
      customQuestion: _lastAiInstruction,
    );
  }

  void cancelAiRequest() {
    _aiService.cancelActiveRequest();
    _isAiLoading = false;
    _safeNotify();
  }

  void clearAiConversation() {
    _aiMessages.clear();
    _lastAiInstruction = null;
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _ocrRequestToken++;
    _aiService.cancelActiveRequest();
    unawaited(_ocrService.dispose());
    super.dispose();
  }
}
