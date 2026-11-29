import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../controllers/pdf_ocr_controller.dart';
import '../models/ocr_models.dart';

/// Builds Google Lens-style interactive OCR bounding-box overlays and a
/// floating contextual action toolbar directly on top of a `pdfrx` PDF page.
class LensPageOverlay extends StatelessWidget {
  const LensPageOverlay({
    super.key,
    required this.controller,
    required this.pageRect,
    required this.pageNumber,
    required this.onOpenOcrSheet,
    required this.onExplainWithAi,
    required this.onTranslateWithAi,
  });

  final PdfOcrController controller;
  final Rect pageRect;
  final int pageNumber;
  final VoidCallback onOpenOcrSheet;
  final VoidCallback onExplainWithAi;
  final VoidCallback onTranslateWithAi;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.isLensModeActive) {
          return const SizedBox.shrink();
        }

        final pageResult = controller.resultForPage(pageNumber);
        if (pageResult == null || pageResult.blocks.isEmpty) {
          if (controller.isBusy && controller.currentPageNumber == pageNumber) {
            return Positioned(
              top: 16,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xE6181A22),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF393E52)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF8EA2FF),
                        ),
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Detecting text regions...',
                        style: TextStyle(color: Colors.white, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          return const SizedBox.shrink();
        }

        final pageSize = pageRect.size;
        final selectedIds = controller.selectedBlockIds;
        final selectedBlocks = pageResult.blocks
            .where((b) => selectedIds.contains(b.id))
            .toList(growable: false);

        Rect? selectionUnionRect;
        for (final block in selectedBlocks) {
          final rect = block.boundingBox.toRect(pageSize);
          selectionUnionRect = selectionUnionRect == null
              ? rect
              : selectionUnionRect.expandToInclude(rect);
        }

        return SizedBox(
          width: pageSize.width,
          height: pageSize.height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Subtle dim layer like Google Lens when blocks are highlighted
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: controller.clearBlockSelection,
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.06),
                  ),
                ),
              ),

              // Individual recognized OCR block highlights
              for (final block in pageResult.blocks)
                _BlockOverlayTile(
                  block: block,
                  rect: block.boundingBox.toRect(pageSize),
                  isSelected: selectedIds.contains(block.id),
                  onTap: () => controller.selectBlock(block),
                  onLongPress: () =>
                      controller.selectBlock(block, multiSelect: true),
                ),

              // Selection handles at start & end of selected passage
              if (selectionUnionRect != null) ...[
                _SelectionHandle(
                  center: Offset(
                    selectionUnionRect.left,
                    selectionUnionRect.bottom,
                  ),
                ),
                _SelectionHandle(
                  center: Offset(
                    selectionUnionRect.right,
                    selectionUnionRect.bottom,
                  ),
                ),
                _FloatingLensToolbar(
                  anchorRect: selectionUnionRect,
                  pageSize: pageSize,
                  onCopy: () async {
                    final text = controller.effectivePassage.trim();
                    if (text.isEmpty) return;
                    await Clipboard.setData(ClipboardData(text: text));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Selected OCR text copied'),
                          behavior: SnackBarBehavior.floating,
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  onTranslate: onTranslateWithAi,
                  onExplain: onExplainWithAi,
                  onInspectSheet: onOpenOcrSheet,
                  onExtend: () => controller.adjustSelectionByBlocks(1),
                  onShrink: () => controller.adjustSelectionByBlocks(-1),
                  onSelectAll: controller.selectAllBlocksOnPage,
                  onClear: controller.clearBlockSelection,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _BlockOverlayTile extends StatelessWidget {
  const _BlockOverlayTile({
    required this.block,
    required this.rect,
    required this.isSelected,
    required this.onTap,
    required this.onLongPress,
  });

  final OcrBlock block;
  final Rect rect;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final padded = Rect.fromLTRB(
      math.max(0, rect.left - 3),
      math.max(0, rect.top - 2),
      rect.right + 3,
      rect.bottom + 2,
    );

    return Positioned(
      left: padded.left,
      top: padded.top,
      width: math.max(16, padded.width),
      height: math.max(14, padded.height),
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF4C8BF5).withValues(alpha: 0.34)
                : Colors.white.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF3B82F6)
                  : Colors.white.withValues(alpha: 0.72),
              width: isSelected ? 1.6 : 0.9,
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectionHandle extends StatelessWidget {
  const _SelectionHandle({required this.center});
  final Offset center;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: center.dx - 7,
      top: center.dy - 2,
      child: IgnorePointer(
        child: Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: const Color(0xFF3B82F6),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 1.8),
            boxShadow: const [
              BoxShadow(
                color: Colors.black38,
                blurRadius: 4,
                offset: Offset(0, 2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatingLensToolbar extends StatelessWidget {
  const _FloatingLensToolbar({
    required this.anchorRect,
    required this.pageSize,
    required this.onCopy,
    required this.onTranslate,
    required this.onExplain,
    required this.onInspectSheet,
    required this.onExtend,
    required this.onShrink,
    required this.onSelectAll,
    required this.onClear,
  });

  final Rect anchorRect;
  final Size pageSize;
  final VoidCallback onCopy;
  final VoidCallback onTranslate;
  final VoidCallback onExplain;
  final VoidCallback onInspectSheet;
  final VoidCallback onExtend;
  final VoidCallback onShrink;
  final VoidCallback onSelectAll;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    const toolbarHeight = 42.0;
    final showAbove = anchorRect.top > toolbarHeight + 14;
    final top = showAbove
        ? anchorRect.top - toolbarHeight - 10
        : math.min(pageSize.height - toolbarHeight - 8, anchorRect.bottom + 12);

    const estimatedWidth = 310.0;
    final desiredLeft = anchorRect.center.dx - estimatedWidth / 2;
    final double maxLeft = math.max(8.0, pageSize.width - estimatedWidth - 8);
    final double left = desiredLeft.clamp(8.0, maxLeft).toDouble();

    return Positioned(
      top: top,
      left: left,
      child: Material(
        color: Colors.transparent,
        child: Container(
          height: toolbarHeight,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF22242E),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFF383C4C)),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ToolbarAction(label: 'Copy', onTap: onCopy),
              _ToolbarAction(label: 'Translate', onTap: onTranslate),
              _ToolbarAction(label: 'Explain AI', onTap: onExplain),
              _ToolbarAction(label: 'OCR Sheet', onTap: onInspectSheet),
              PopupMenuButton<String>(
                color: const Color(0xFF22242E),
                icon: const Icon(
                  Icons.more_vert_rounded,
                  color: Colors.white,
                  size: 18,
                ),
                padding: EdgeInsets.zero,
                onSelected: (value) {
                  switch (value) {
                    case 'extend':
                      onExtend();
                      break;
                    case 'shrink':
                      onShrink();
                      break;
                    case 'all':
                      onSelectAll();
                      break;
                    case 'clear':
                      onClear();
                      break;
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'extend',
                    child: Text(
                      'Extend selection (+1 block)',
                      style: TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'shrink',
                    child: Text(
                      'Shrink selection (-1 block)',
                      style: TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'all',
                    child: Text(
                      'Select all on page',
                      style: TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'clear',
                    child: Text(
                      'Clear selection',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarAction extends StatelessWidget {
  const _ToolbarAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
