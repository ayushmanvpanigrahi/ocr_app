import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../controllers/pdf_ocr_controller.dart';
import '../models/ocr_models.dart';
import 'ai_settings_dialog.dart';

/// Bottom sheet displaying AI explanations, translations, word breakdowns, and
/// follow-up Q&A grounded in the selected passage and its surrounding context.
class AiExplanationSheet extends StatefulWidget {
  const AiExplanationSheet({
    super.key,
    required this.controller,
  });

  final PdfOcrController controller;

  static Future<void> show(
    BuildContext context, {
    required PdfOcrController controller,
    AiActionKind initialAction = AiActionKind.explain,
  }) {
    // Trigger initial request right away if configured, or open sheet to prompt setup.
    if (controller.aiMessages.isEmpty ||
        initialAction != AiActionKind.explain) {
      controller.askAi(action: initialAction, resetConversation: true);
    }

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) {
        return DraggableScrollableSheet(
          initialChildSize: 0.76,
          minChildSize: 0.45,
          maxChildSize: 0.96,
          expand: false,
          builder: (context, scrollController) {
            return AiExplanationSheet(controller: controller);
          },
        );
      },
    );
  }

  @override
  State<AiExplanationSheet> createState() => _AiExplanationSheetState();
}

class _AiExplanationSheetState extends State<AiExplanationSheet> {
  final TextEditingController _questionController = TextEditingController();

  @override
  void dispose() {
    _questionController.dispose();
    super.dispose();
  }

  void _sendFollowUp() {
    final text = _questionController.text.trim();
    if (text.isEmpty || widget.controller.isAiLoading) return;
    _questionController.clear();
    widget.controller.askAi(
      action: AiActionKind.explain,
      customQuestion: text,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final bottomInset = MediaQuery.of(context).viewInsets.bottom;

        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xFF15171F),
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(
                top: BorderSide(color: Color(0xFF2B2E3B), width: 1),
              ),
            ),
            child: Column(
              children: [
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 12, 10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        color: Color(0xFF8EA2FF),
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'AI Passage Understanding',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Model: ${ctrl.aiConfig.model} · Context attached: ${ctrl.surroundingContext?.isEmpty == false ? 'Yes' : 'Passage only'}',
                              style: const TextStyle(
                                color: Color(0xFF9BA0B4),
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'AI Settings',
                        icon: const Icon(
                          Icons.settings_outlined,
                          color: Color(0xFFB5B9C8),
                          size: 20,
                        ),
                        onPressed: () async {
                          final saved = await AiSettingsDialog.show(
                            context,
                            controller: ctrl,
                          );
                          if (saved == true && ctrl.aiMessages.isEmpty) {
                            await ctrl.askAi(
                              action: AiActionKind.explain,
                              resetConversation: true,
                            );
                          }
                        },
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Color(0xFFD0D4E0),
                        ),
                        onPressed: () {
                          if (ctrl.isAiLoading) {
                            ctrl.cancelAiRequest();
                          }
                          Navigator.of(context).pop();
                        },
                      ),
                    ],
                  ),
                ),
                // Quick AI Action Chips
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: AiActionKind.values.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final action = AiActionKind.values[idx];
                      return ActionChip(
                        backgroundColor: const Color(0xFF212432),
                        side: const BorderSide(color: Color(0xFF313548)),
                        label: Text(
                          action.label,
                          style: const TextStyle(
                            color: Color(0xFFE0E3F0),
                            fontSize: 12,
                          ),
                        ),
                        onPressed: ctrl.isAiLoading
                            ? null
                            : () => ctrl.askAi(action: action),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                const Divider(height: 1, color: Color(0xFF252836)),
                // Passage preview + conversation
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1D1F29),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF2B2E3B)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'SELECTED PASSAGE',
                              style: TextStyle(
                                color: Color(0xFF8EA2FF),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              ctrl.effectivePassage,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      for (final msg in ctrl.aiMessages) ...[
                        _AiMessageCard(
                          message: msg,
                          onRetry: msg.isError ? ctrl.retryLastAi : null,
                          onOpenSettings: msg.isError
                              ? () => AiSettingsDialog.show(
                                    context,
                                    controller: ctrl,
                                  )
                              : null,
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (ctrl.isAiLoading)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1D1F29),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFF2B2E3B)),
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Color(0xFF635BFF),
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Text(
                                  'Analyzing passage with surrounding context...',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: ctrl.cancelAiRequest,
                                child: const Text('Cancel'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                // Follow-up input bar
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  decoration: const BoxDecoration(
                    color: Color(0xFF15171F),
                    border: Border(top: BorderSide(color: Color(0xFF252836))),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _questionController,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _sendFollowUp(),
                          decoration: InputDecoration(
                            hintText: 'Ask a follow-up question...',
                            hintStyle: const TextStyle(
                              color: Colors.white38,
                              fontSize: 14,
                            ),
                            filled: true,
                            fillColor: const Color(0xFF1E202B),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide:
                                  const BorderSide(color: Color(0xFF2E3242)),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide:
                                  const BorderSide(color: Color(0xFF2E3242)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFF635BFF),
                        ),
                        onPressed: ctrl.isAiLoading ? null : _sendFollowUp,
                        icon: const Icon(Icons.send_rounded, size: 19),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AiMessageCard extends StatelessWidget {
  const _AiMessageCard({
    required this.message,
    this.onRetry,
    this.onOpenSettings,
  });

  final AiMessage message;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF3B368E),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            message.content,
            style: const TextStyle(color: Colors.white, fontSize: 13.5),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: message.isError
            ? const Color(0xFF2B1D22)
            : const Color(0xFF1D1F29),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: message.isError
              ? const Color(0xFF703440)
              : const Color(0xFF2B2E3B),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                message.isError
                    ? Icons.warning_amber_rounded
                    : Icons.auto_awesome_rounded,
                size: 16,
                color: message.isError
                    ? const Color(0xFFFF7D7D)
                    : const Color(0xFF8EA2FF),
              ),
              const SizedBox(width: 6),
              Text(
                message.isError ? 'AI Error' : 'AI Explanation',
                style: TextStyle(
                  color: message.isError
                      ? const Color(0xFFFFA0A0)
                      : const Color(0xFF8EA2FF),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (!message.isError)
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () async {
                    await Clipboard.setData(
                      ClipboardData(text: message.content),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('AI response copied'),
                          behavior: SnackBarBehavior.floating,
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      Icons.copy_rounded,
                      size: 15,
                      color: Colors.white54,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            message.content,
            style: const TextStyle(
              color: Color(0xFFECEEF4),
              fontSize: 14,
              height: 1.55,
            ),
          ),
          if (message.isError) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                if (onRetry != null)
                  OutlinedButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Retry'),
                  ),
                if (onOpenSettings != null)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF635BFF),
                    ),
                    onPressed: onOpenSettings,
                    icon: const Icon(Icons.settings_outlined, size: 16),
                    label: const Text('AI Settings'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
