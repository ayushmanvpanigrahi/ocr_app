import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../controllers/pdf_ocr_controller.dart';
import '../models/ocr_models.dart';

/// Draggable, expandable dark-themed modal bottom sheet matching the
/// "Scanned Page OCR" reference UI.
class ScannedPageOcrSheet extends StatelessWidget {
  const ScannedPageOcrSheet({
    super.key,
    required this.controller,
    required this.onExplainWithAi,
    this.scrollController,
  });

  final PdfOcrController controller;
  final VoidCallback onExplainWithAi;
  final ScrollController? scrollController;

  static Future<void> show(
    BuildContext context, {
    required PdfOcrController controller,
    required VoidCallback onExplainWithAi,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      useSafeArea: true,
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.42,
          maxChildSize: 0.96,
          expand: false,
          builder: (context, scrollController) {
            return ScannedPageOcrSheet(
              controller: controller,
              scrollController: scrollController,
              onExplainWithAi: onExplainWithAi,
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _ScannedPageOcrSheetBody(
      controller: controller,
      scrollController: scrollController,
      onExplainWithAi: onExplainWithAi,
    );
  }
}

class _ScannedPageOcrSheetBody extends StatefulWidget {
  const _ScannedPageOcrSheetBody({
    required this.controller,
    required this.scrollController,
    required this.onExplainWithAi,
  });

  final PdfOcrController controller;
  final ScrollController? scrollController;
  final VoidCallback onExplainWithAi;

  @override
  State<_ScannedPageOcrSheetBody> createState() =>
      _ScannedPageOcrSheetBodyState();
}

class _ScannedPageOcrSheetBodyState extends State<_ScannedPageOcrSheetBody> {
  late final TextEditingController _editController;
  ScrollController? _ownedScrollController;
  String _lastSyncedText = '';

  ScrollController get _effectiveScrollController =>
      widget.scrollController ?? (_ownedScrollController ??= ScrollController());

  @override
  void initState() {
    super.initState();
    _editController = TextEditingController(
      text: widget.controller.effectivePassage,
    );
    _lastSyncedText = widget.controller.effectivePassage;
    widget.controller.addListener(_syncControllerText);
  }

  void _syncControllerText() {
    final current = widget.controller.effectivePassage;
    if (!widget.controller.isEditingPassage && current != _lastSyncedText) {
      _lastSyncedText = current;
      _editController.text = current;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncControllerText);
    _editController.dispose();
    _ownedScrollController?.dispose();
    super.dispose();
  }

  Future<void> _copyPassage() async {
    final text = widget.controller.effectivePassage.trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Passage copied to clipboard'),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _openFullContextDialog(
    BuildContext context,
    SurroundingContext? ctx,
    PageOcrResult? pageResult,
  ) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: const Color(0xFF181A22),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFF2B2E3B)),
          ),
          insetPadding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 620, maxWidth: 540),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.menu_book_rounded,
                        color: Color(0xFF8EA2FF),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Surrounding Context & Page Blocks',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white70),
                        onPressed: () => Navigator.of(dialogContext).pop(),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0xFF2B2E3B)),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (ctx != null && ctx.beforeParagraphs.isNotEmpty) ...[
                          const _ContextGroupLabel('Before Selected Passage'),
                          const SizedBox(height: 8),
                          ...ctx.beforeParagraphs.map(
                            (p) => _ContextParagraphTile(text: p),
                          ),
                          const SizedBox(height: 14),
                        ],
                        const _ContextGroupLabel('Selected Passage'),
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF252839),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFF5E5CE6),
                              width: 1.2,
                            ),
                          ),
                          child: SelectableText(
                            widget.controller.effectivePassage,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              height: 1.5,
                            ),
                          ),
                        ),
                        if (ctx != null && ctx.afterParagraphs.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          const _ContextGroupLabel('After Selected Passage'),
                          const SizedBox(height: 8),
                          ...ctx.afterParagraphs.map(
                            (p) => _ContextParagraphTile(text: p),
                          ),
                        ],
                        if (pageResult != null && pageResult.blocks.length > 1) ...[
                          const SizedBox(height: 18),
                          const _ContextGroupLabel(
                            'Tap Any Recognized Block to Switch Passage',
                          ),
                          const SizedBox(height: 8),
                          ...pageResult.blocks.map((block) {
                            final isSelected = widget.controller.selectedBlockIds
                                .contains(block.id);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  widget.controller.selectBlock(block);
                                  Navigator.of(dialogContext).pop();
                                },
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? const Color(0xFF282D44)
                                        : const Color(0xFF1F212B),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isSelected
                                          ? const Color(0xFF6B7CFF)
                                          : const Color(0xFF2D3040),
                                    ),
                                  ),
                                  child: Text(
                                    block.text,
                                    style: TextStyle(
                                      color: isSelected
                                          ? Colors.white
                                          : Colors.white70,
                                      fontSize: 13.5,
                                      height: 1.45,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final result = ctrl.currentPageResult;
        final badgeText = result?.sourceType.badgeLabel ?? 'ML Kit OCR';

        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF15171F),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(color: Color(0xFF2B2E3B), width: 1),
            ),
          ),
          child: Column(
            children: [
              // Drag handle
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 6),
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF3E4252),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              // Header
              _SheetHeader(
                badgeText: badgeText,
                sourceType: result?.sourceType ?? OcrSourceType.mlKitOcr,
                onClose: () {
                  if (ctrl.isBusy) {
                    ctrl.cancelOngoingOcr();
                  }
                  Navigator.of(context).pop();
                },
              ),
              // Scrollable body
              Expanded(
                child: _buildBody(context, ctrl, result),
              ),
              // Persistent bottom action area
              _BottomActionBar(
                enabled: ctrl.effectivePassage.trim().isNotEmpty && !ctrl.isBusy,
                onCopy: _copyPassage,
                onExplainWithAi: () {
                  Navigator.of(context).pop();
                  widget.onExplainWithAi();
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    PdfOcrController ctrl,
    PageOcrResult? result,
  ) {
    if (ctrl.isBusy) {
      return ListView(
        controller: _effectiveScrollController,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        children: [
          _OcrProgressCard(
            status: ctrl.status,
            pageNumber: ctrl.currentPageNumber,
            onCancel: ctrl.cancelOngoingOcr,
          ),
        ],
      );
    }

    if (ctrl.status == OcrStatus.error || ctrl.status == OcrStatus.empty) {
      return ListView(
        controller: _effectiveScrollController,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        children: [
          _OcrErrorOrEmptyCard(
            isEmptyState: ctrl.status == OcrStatus.empty,
            message: ctrl.errorMessage ??
                'No recognizable text found on page ${ctrl.currentPageNumber}.',
            enhanceContrast: ctrl.enhanceContrast,
            selectedScript: ctrl.selectedScript,
            onRetry: () =>
                ctrl.recognizePage(ctrl.currentPageNumber, forceOcr: true),
            onToggleEnhance: ctrl.toggleEnhanceContrast,
            onScriptChanged: ctrl.setScript,
          ),
        ],
      );
    }

    final contextData = ctrl.surroundingContext;

    return ListView(
      controller: _effectiveScrollController,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
      children: [
        // Optional warnings / preprocessing chips bar
        if (result != null &&
            (result.warnings.isNotEmpty ||
                result.sourceType == OcrSourceType.nativePdfText))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _InfoBanner(
              text: result.warnings.isNotEmpty
                  ? result.warnings.first
                  : 'Extracted directly from PDF text layer. Tap "Re-run OCR" to force image recognition.',
              actionLabel: result.sourceType == OcrSourceType.nativePdfText
                  ? 'Force OCR'
                  : null,
              onAction: result.sourceType == OcrSourceType.nativePdfText
                  ? () => ctrl.recognizePage(
                        ctrl.currentPageNumber,
                        forceOcr: true,
                      )
                  : null,
            ),
          ),

        // Passage Section Header
        Row(
          children: [
            const Text(
              'Passage',
              style: TextStyle(
                color: Color(0xFFE6E8F0),
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (ctrl.hasEditedPassage) ...[
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  ctrl.resetEditedPassage();
                  _editController.text = ctrl.originalPassage;
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF282C3A),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Edited · Reset',
                    style: TextStyle(
                      color: Color(0xFF8EA2FF),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
            const Spacer(),
            IconButton(
              tooltip: 'Toggle text alignment',
              visualDensity: VisualDensity.compact,
              onPressed: ctrl.cycleTextAlignment,
              icon: Icon(
                ctrl.passageAlignment == TextAlign.center
                    ? Icons.format_align_center_rounded
                    : ctrl.passageAlignment == TextAlign.justify
                        ? Icons.format_align_justify_rounded
                        : Icons.notes_rounded,
                color: const Color(0xFFB5B9C8),
                size: 20,
              ),
            ),
            IconButton(
              tooltip: ctrl.isEditingPassage ? 'Done editing' : 'Edit passage',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                if (!ctrl.isEditingPassage) {
                  _editController.text = ctrl.effectivePassage;
                }
                ctrl.toggleEditingPassage();
              },
              icon: Icon(
                ctrl.isEditingPassage
                    ? Icons.check_rounded
                    : Icons.edit_outlined,
                color: ctrl.isEditingPassage
                    ? const Color(0xFF7B8BFF)
                    : const Color(0xFFB5B9C8),
                size: 20,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Passage Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: const Color(0xFF1D1F29),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: ctrl.isEditingPassage
                  ? const Color(0xFF6B7CFF)
                  : const Color(0xFF2B2E3B),
              width: 1,
            ),
          ),
          child: ctrl.isEditingPassage
              ? TextField(
                  controller: _editController,
                  autofocus: true,
                  maxLines: null,
                  textAlign: ctrl.passageAlignment,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15.5,
                    height: 1.55,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    hintText: 'Edit recognized passage...',
                    hintStyle: TextStyle(color: Colors.white38),
                  ),
                  onChanged: ctrl.updateEditedPassage,
                )
              : SelectableText(
                  ctrl.effectivePassage.isEmpty
                      ? 'Tap a recognized block on the PDF page to inspect it.'
                      : ctrl.effectivePassage,
                  textAlign: ctrl.passageAlignment,
                  style: const TextStyle(
                    color: Color(0xFFF2F4F8),
                    fontSize: 15.5,
                    height: 1.55,
                  ),
                ),
        ),

        // Block selector & OCR tuning controls
        if (result != null && result.blocks.length > 1) ...[
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _MiniChipButton(
                  icon: Icons.remove_rounded,
                  label: 'Shrink',
                  onTap: () => ctrl.adjustSelectionByBlocks(-1),
                ),
                const SizedBox(width: 6),
                _MiniChipButton(
                  icon: Icons.add_rounded,
                  label: 'Extend',
                  onTap: () => ctrl.adjustSelectionByBlocks(1),
                ),
                const SizedBox(width: 6),
                _MiniChipButton(
                  icon: Icons.tune_rounded,
                  label: ctrl.enhanceContrast ? 'Enhanced' : 'Enhance Scan',
                  active: ctrl.enhanceContrast,
                  onTap: ctrl.toggleEnhanceContrast,
                ),
                const SizedBox(width: 6),
                _ScriptPopupChip(
                  current: ctrl.selectedScript,
                  onSelected: ctrl.setScript,
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 18),

        // Surrounding Context Header
        Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: ctrl.toggleContextExpanded,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        ctrl.isContextExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: const Color(0xFFB5B9C8),
                        size: 22,
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'Surrounding Context',
                        style: TextStyle(
                          color: Color(0xFFE6E8F0),
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _openFullContextDialog(context, contextData, result),
              child: Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: Color(0xFF262934),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.open_in_full_rounded,
                  color: Color(0xFFD0D4E0),
                  size: 17,
                ),
              ),
            ),
          ],
        ),

        if (ctrl.isContextExpanded) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF1D1F29),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF2B2E3B)),
            ),
            child: contextData == null || contextData.isEmpty
                ? const Text(
                    'No additional surrounding paragraphs were found around this passage on the page.',
                    style: TextStyle(
                      color: Color(0xFF9EA3B4),
                      fontSize: 14,
                      fontStyle: FontStyle.italic,
                      height: 1.5,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ..._buildContextParagraphWidgets(contextData),
                      if (contextData.sourceNote != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          contextData.sourceNote!,
                          style: const TextStyle(
                            color: Color(0xFF7D8296),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildContextParagraphWidgets(SurroundingContext ctx) {
    final allParagraphs = <String>[
      ...ctx.beforeParagraphs,
      ...ctx.afterParagraphs,
    ];
    final widgets = <Widget>[];
    for (var i = 0; i < allParagraphs.length; i++) {
      if (i > 0) {
        widgets.add(const SizedBox(height: 14));
      }
      widgets.add(
        SelectableText(
          allParagraphs[i],
          style: const TextStyle(
            color: Color(0xFFC5C9D6),
            fontSize: 14.5,
            fontStyle: FontStyle.italic,
            height: 1.5,
          ),
        ),
      );
    }
    return widgets;
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.badgeText,
    required this.sourceType,
    required this.onClose,
  });

  final String badgeText;
  final OcrSourceType sourceType;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final Color badgeBg;
    final Color badgeFg;
    switch (sourceType) {
      case OcrSourceType.mlKitOcr:
        badgeBg = const Color(0xFF332619);
        badgeFg = const Color(0xFFE6A756);
        break;
      case OcrSourceType.nativePdfText:
        badgeBg = const Color(0xFF193229);
        badgeFg = const Color(0xFF62D49C);
        break;
      case OcrSourceType.desktopFallback:
        badgeBg = const Color(0xFF28283B);
        badgeFg = const Color(0xFFA6B2FF);
        break;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 16, 12),
      child: Row(
        children: [
          const Icon(
            Icons.document_scanner_outlined,
            color: Color(0xFF7B8EFF),
            size: 24,
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Scanned Page OCR',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              badgeText,
              style: TextStyle(
                color: badgeFg,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 10),
          InkWell(
            onTap: onClose,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                color: Color(0xFF262934),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.close_rounded,
                color: Color(0xFFD0D4E0),
                size: 18,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomActionBar extends StatelessWidget {
  const _BottomActionBar({
    required this.enabled,
    required this.onCopy,
    required this.onExplainWithAi,
  });

  final bool enabled;
  final VoidCallback onCopy;
  final VoidCallback onExplainWithAi;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: const BoxDecoration(
        color: Color(0xFF15171F),
        border: Border(
          top: BorderSide(color: Color(0xFF232632), width: 1),
        ),
      ),
      child: Row(
        children: [
          Tooltip(
            message: 'Copy passage',
            child: InkWell(
              onTap: enabled ? onCopy : null,
              borderRadius: BorderRadius.circular(28),
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: const Color(0xFF262934),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFF343846)),
                ),
                child: Icon(
                  Icons.copy_rounded,
                  color: enabled ? Colors.white : Colors.white38,
                  size: 21,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                onPressed: enabled ? onExplainWithAi : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF635BFF),
                  disabledBackgroundColor: const Color(0xFF313347),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                  elevation: 0,
                ),
                icon: const Icon(Icons.auto_awesome_rounded, size: 20),
                label: const Text(
                  'Explain with AI',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OcrProgressCard extends StatelessWidget {
  const _OcrProgressCard({
    required this.status,
    required this.pageNumber,
    required this.onCancel,
  });

  final OcrStatus status;
  final int pageNumber;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      OcrStatus.detectingPdfText => 'Checking page $pageNumber for text layer...',
      OcrStatus.renderingPage => 'Rendering page $pageNumber at high resolution...',
      OcrStatus.processingOcr => 'Recognizing text with ML Kit OCR...',
      _ => 'Processing page $pageNumber...',
    };

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFF1D1F29),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2B2E3B)),
      ),
      child: Column(
        children: [
          const CircularProgressIndicator(
            strokeWidth: 3,
            color: Color(0xFF6B7CFF),
          ),
          const SizedBox(height: 16),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 15),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: onCancel,
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}

class _OcrErrorOrEmptyCard extends StatelessWidget {
  const _OcrErrorOrEmptyCard({
    required this.isEmptyState,
    required this.message,
    required this.enhanceContrast,
    required this.selectedScript,
    required this.onRetry,
    required this.onToggleEnhance,
    required this.onScriptChanged,
  });

  final bool isEmptyState;
  final String message;
  final bool enhanceContrast;
  final OcrScript selectedScript;
  final VoidCallback onRetry;
  final VoidCallback onToggleEnhance;
  final ValueChanged<OcrScript> onScriptChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1D1F29),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2B2E3B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isEmptyState
                    ? Icons.text_snippet_outlined
                    : Icons.error_outline_rounded,
                color: isEmptyState
                    ? const Color(0xFFE6A756)
                    : const Color(0xFFFF6B6B),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isEmptyState ? 'No Text Recognized' : 'OCR Could Not Complete',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            message,
            style: const TextStyle(
              color: Color(0xFFC5C9D6),
              fontSize: 14,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry OCR'),
              ),
              OutlinedButton.icon(
                onPressed: onToggleEnhance,
                icon: const Icon(Icons.contrast_rounded, size: 18),
                label: Text(
                  enhanceContrast ? 'Disable Contrast Boost' : 'Boost Contrast',
                ),
              ),
              _ScriptPopupChip(
                current: selectedScript,
                onSelected: onScriptChanged,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF212433),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF31364A)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: Color(0xFF8EA2FF),
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Color(0xFFB5B9C8),
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

class _MiniChipButton extends StatelessWidget {
  const _MiniChipButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF2B3154) : const Color(0xFF222532),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active ? const Color(0xFF6B7CFF) : const Color(0xFF313546),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: const Color(0xFFD0D4E0)),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: Color(0xFFD0D4E0),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScriptPopupChip extends StatelessWidget {
  const _ScriptPopupChip({
    required this.current,
    required this.onSelected,
  });

  final OcrScript current;
  final ValueChanged<OcrScript> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<OcrScript>(
      initialValue: current,
      color: const Color(0xFF222532),
      onSelected: onSelected,
      itemBuilder: (context) {
        return OcrScript.values
            .map(
              (script) => PopupMenuItem<OcrScript>(
                value: script,
                child: Row(
                  children: [
                    Icon(
                      script == current
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      size: 16,
                      color: const Color(0xFF8EA2FF),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      script.label,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ],
                ),
              ),
            )
            .toList(growable: false);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF222532),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF313546)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.translate_rounded,
              size: 14,
              color: Color(0xFF8EA2FF),
            ),
            const SizedBox(width: 5),
            Text(
              current.name.toUpperCase(),
              style: const TextStyle(
                color: Color(0xFFD0D4E0),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContextGroupLabel extends StatelessWidget {
  const _ContextGroupLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: const TextStyle(
        color: Color(0xFF8EA2FF),
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.7,
      ),
    );
  }
}

class _ContextParagraphTile extends StatelessWidget {
  const _ContextParagraphTile({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF1F212B),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFF2B2E3B)),
        ),
        child: SelectableText(
          text,
          style: const TextStyle(
            color: Color(0xFFC5C9D6),
            fontSize: 14,
            fontStyle: FontStyle.italic,
            height: 1.45,
          ),
        ),
      ),
    );
  }
}
