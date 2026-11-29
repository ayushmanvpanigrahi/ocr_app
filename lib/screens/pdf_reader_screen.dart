import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../controllers/pdf_ocr_controller.dart';
import '../models/ocr_models.dart';
import '../widgets/ai_explanation_sheet.dart';
import '../widgets/ai_settings_dialog.dart';
import '../widgets/lens_page_overlay.dart';
import '../widgets/ocr_bottom_sheet.dart';

/// Main PDF reader view integrating `pdfrx`, Lens-style OCR block selection,
/// the "Scanned Page OCR" bottom sheet, and AI passage understanding.
class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({super.key});

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> {
  late final PdfOcrController _controller;
  late final PdfViewerController _viewerController;

  @override
  void initState() {
    super.initState();
    _controller = PdfOcrController();
    _viewerController = PdfViewerController();
    _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickPdfFile() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (picked.isEmpty) return;
    final file = picked.first;
    final path = file.path;
    final name = file.name;
    if (path == null || path.isEmpty) return;

    _controller.openSource(
      PdfSource.file(
        filePath: path,
        displayName: name.isNotEmpty ? name : 'Selected Document.pdf',
      ),
    );
  }

  Future<void> _openOcrSheet({bool forceOcr = false}) async {
    final page = _controller.currentPageNumber;
    if (_controller.resultForPage(page) == null || forceOcr) {
      // Launch recognition concurrently so the sheet shows live progress.
      _controller.recognizePage(page, forceOcr: forceOcr);
    }

    await ScannedPageOcrSheet.show(
      context,
      controller: _controller,
      onExplainWithAi: () => _openAiSheet(AiActionKind.explain),
    );
  }

  Future<void> _openAiSheet(AiActionKind action) async {
    if (!mounted) return;
    await AiExplanationSheet.show(
      context,
      controller: _controller,
      initialAction: action,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final source = _controller.currentSource;
        final pageText = _controller.totalPages > 0
            ? 'Page ${_controller.currentPageNumber} of ${_controller.totalPages}'
            : 'Loading PDF...';

        return Scaffold(
          backgroundColor: const Color(0xFF0E1016),
          appBar: AppBar(
            backgroundColor: const Color(0xFF15171F),
            foregroundColor: Colors.white,
            elevation: 0,
            titleSpacing: 16,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  source.displayName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  pageText,
                  style: const TextStyle(
                    color: Color(0xFF9EA3B4),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Open local PDF',
                icon: const Icon(Icons.folder_open_rounded),
                onPressed: _pickPdfFile,
              ),
              IconButton(
                tooltip: 'AI Settings',
                icon: const Icon(Icons.auto_awesome_outlined),
                onPressed: () => AiSettingsDialog.show(
                  context,
                  controller: _controller,
                ),
              ),
              PopupMenuButton<String>(
                color: const Color(0xFF1D1F29),
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (value) async {
                  switch (value) {
                    case 'sample':
                      _controller.openSource(
                        PdfOcrController.defaultSampleSource,
                      );
                      break;
                    case 'force_ocr':
                      await _openOcrSheet(forceOcr: true);
                      break;
                    case 'contrast':
                      _controller.toggleEnhanceContrast();
                      break;
                    case 'rotate':
                      _controller.rotateClockwise();
                      break;
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'sample',
                    child: Text(
                      'Load Sample Bhagavad Gita PDF',
                      style: TextStyle(color: Colors.white, fontSize: 13.5),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'force_ocr',
                    child: Text(
                      'Force ML Kit OCR on Page',
                      style: TextStyle(color: Colors.white, fontSize: 13.5),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'contrast',
                    child: Text(
                      _controller.enhanceContrast
                          ? 'Disable Scan Contrast Boost'
                          : 'Enable Scan Contrast Boost',
                      style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'rotate',
                    child: Text(
                      'Rotate OCR 90° (${_controller.quarterTurns * 90}°)',
                      style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: Stack(
            children: [
              _buildPdfViewer(source),
              // Floating bottom controls bar
              Positioned(
                left: 16,
                right: 16,
                bottom: 18,
                child: SafeArea(
                  top: false,
                  child: _ReaderControlPill(
                    controller: _controller,
                    onPreviousPage: _controller.currentPageNumber > 1
                        ? () => _viewerController.goToPage(
                              pageNumber: _controller.currentPageNumber - 1,
                            )
                        : null,
                    onNextPage:
                        _controller.currentPageNumber < _controller.totalPages
                            ? () => _viewerController.goToPage(
                                  pageNumber: _controller.currentPageNumber + 1,
                                )
                            : null,
                    onToggleLens: _controller.toggleLensMode,
                    onOpenOcrSheet: () => _openOcrSheet(),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPdfViewer(PdfSource source) {
    final params = PdfViewerParams(
      textSelectionParams: PdfTextSelectionParams(
        enabled: !_controller.isLensModeActive,
      ),
      backgroundColor: const Color(0xFF1A1C23),
      pageDropShadow: const BoxShadow(
        color: Colors.black54,
        blurRadius: 10,
        offset: Offset(0, 4),
      ),
      onDocumentChanged: _controller.onDocumentChanged,
      onPageChanged: _controller.onPageChanged,
      pageOverlaysBuilder: (context, pageRect, page) {
        return [
          LensPageOverlay(
            controller: _controller,
            pageRect: pageRect,
            pageNumber: page.pageNumber,
            onOpenOcrSheet: () => _openOcrSheet(),
            onExplainWithAi: () => _openAiSheet(AiActionKind.explain),
            onTranslateWithAi: () => _openAiSheet(AiActionKind.translate),
          ),
        ];
      },
    );

    if (source.isAsset) {
      return PdfViewer.asset(
        source.assetPath!,
        key: ValueKey(source.uniqueKey),
        controller: _viewerController,
        params: params,
      );
    }

    return PdfViewer.file(
      source.filePath!,
      key: ValueKey(source.uniqueKey),
      controller: _viewerController,
      params: params,
    );
  }
}

class _ReaderControlPill extends StatelessWidget {
  const _ReaderControlPill({
    required this.controller,
    required this.onPreviousPage,
    required this.onNextPage,
    required this.onToggleLens,
    required this.onOpenOcrSheet,
  });

  final PdfOcrController controller;
  final VoidCallback? onPreviousPage;
  final VoidCallback? onNextPage;
  final VoidCallback onToggleLens;
  final VoidCallback onOpenOcrSheet;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xEE181A22),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: const Color(0xFF2D3140)),
          boxShadow: const [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Previous page',
              visualDensity: VisualDensity.compact,
              onPressed: onPreviousPage,
              icon: Icon(
                Icons.chevron_left_rounded,
                color: onPreviousPage != null ? Colors.white : Colors.white30,
              ),
            ),
            IconButton(
              tooltip: 'Next page',
              visualDensity: VisualDensity.compact,
              onPressed: onNextPage,
              icon: Icon(
                Icons.chevron_right_rounded,
                color: onNextPage != null ? Colors.white : Colors.white30,
              ),
            ),
            const SizedBox(width: 4),
            OutlinedButton.icon(
              onPressed: onToggleLens,
              style: OutlinedButton.styleFrom(
                backgroundColor: controller.isLensModeActive
                    ? const Color(0xFF26335A)
                    : Colors.transparent,
                foregroundColor: controller.isLensModeActive
                    ? const Color(0xFF91B4FF)
                    : Colors.white,
                side: BorderSide(
                  color: controller.isLensModeActive
                      ? const Color(0xFF4C8BF5)
                      : const Color(0xFF383C4E),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
              icon: const Icon(Icons.center_focus_strong_outlined, size: 18),
              label: Text(
                controller.isLensModeActive ? 'Lens On' : 'Select Text',
                style: const TextStyle(fontSize: 13),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: onOpenOcrSheet,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF635BFF),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
              ),
              icon: const Icon(Icons.document_scanner_outlined, size: 18),
              label: const Text(
                'OCR Page',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
