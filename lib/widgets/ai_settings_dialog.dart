import 'package:material_ui/material_ui.dart';

import '../controllers/pdf_ocr_controller.dart';
import '../models/ocr_models.dart';

/// In-app configuration dialog for any OpenAI-compatible AI endpoint.
class AiSettingsDialog extends StatefulWidget {
  const AiSettingsDialog({super.key, required this.controller});

  final PdfOcrController controller;

  static Future<bool?> show(
    BuildContext context, {
    required PdfOcrController controller,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (_) => AiSettingsDialog(controller: controller),
    );
  }

  @override
  State<AiSettingsDialog> createState() => _AiSettingsDialogState();
}

class _AiSettingsDialogState extends State<AiSettingsDialog> {
  late final TextEditingController _baseUrlController;
  late final TextEditingController _apiKeyController;
  late final TextEditingController _modelController;
  late double _temperature;
  bool _obscureKey = true;

  @override
  void initState() {
    super.initState();
    final cfg = widget.controller.aiConfig;
    _baseUrlController = TextEditingController(text: cfg.baseUrl);
    _apiKeyController = TextEditingController(text: cfg.apiKey);
    _modelController = TextEditingController(text: cfg.model);
    _temperature = cfg.temperature;
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    _apiKeyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  void _applyPreset(String url, String model) {
    setState(() {
      _baseUrlController.text = url;
      _modelController.text = model;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF181A22),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xFF2B2E3B)),
      ),
      title: const Row(
        children: [
          Icon(Icons.auto_awesome_rounded, color: Color(0xFF8EA2FF), size: 22),
          SizedBox(width: 10),
          Text(
            'AI Provider Settings',
            style: TextStyle(color: Colors.white, fontSize: 18),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Presets',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _PresetChip(
                    label: 'OpenAI',
                    onTap: () => _applyPreset(
                      'https://api.openai.com/v1',
                      'gpt-4o-mini',
                    ),
                  ),
                  _PresetChip(
                    label: 'OpenRouter',
                    onTap: () => _applyPreset(
                      'https://openrouter.ai/api/v1',
                      'openai/gpt-4o-mini',
                    ),
                  ),
                  _PresetChip(
                    label: 'Groq',
                    onTap: () => _applyPreset(
                      'https://api.groq.com/openai/v1',
                      'llama-3.3-70b-versatile',
                    ),
                  ),
                  _PresetChip(
                    label: 'Ollama Local',
                    onTap: () => _applyPreset(
                      'http://localhost:11434/v1',
                      'llama3.2',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _baseUrlController,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: _inputDecoration(
                  label: 'Base URL (OpenAI-compatible)',
                  hint: 'https://api.openai.com/v1',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _apiKeyController,
                obscureText: _obscureKey,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: _inputDecoration(
                  label: 'API Key',
                  hint: 'sk-...',
                ).copyWith(
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureKey ? Icons.visibility_off : Icons.visibility,
                      color: Colors.white54,
                      size: 18,
                    ),
                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _modelController,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: _inputDecoration(
                  label: 'Model',
                  hint: 'gpt-4o-mini',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text(
                    'Temperature',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const Spacer(),
                  Text(
                    _temperature.toStringAsFixed(1),
                    style: const TextStyle(color: Color(0xFF8EA2FF)),
                  ),
                ],
              ),
              Slider(
                value: _temperature,
                min: 0.0,
                max: 1.0,
                divisions: 10,
                activeColor: const Color(0xFF635BFF),
                onChanged: (v) => setState(() => _temperature = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF635BFF),
          ),
          onPressed: () async {
            final config = AiProviderConfig(
              baseUrl: _baseUrlController.text.trim(),
              apiKey: _apiKeyController.text.trim(),
              model: _modelController.text.trim(),
              temperature: _temperature,
            );
            await widget.controller.saveAiConfig(config);
            if (context.mounted) {
              Navigator.of(context).pop(true);
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }

  InputDecoration _inputDecoration({
    required String label,
    required String hint,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(color: Colors.white70, fontSize: 13),
      hintStyle: const TextStyle(color: Colors.white30, fontSize: 13),
      filled: true,
      fillColor: const Color(0xFF1F212B),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF2E3242)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF2E3242)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF635BFF)),
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      backgroundColor: const Color(0xFF232634),
      side: const BorderSide(color: Color(0xFF34384A)),
      label: Text(
        label,
        style: const TextStyle(color: Colors.white, fontSize: 12),
      ),
      onPressed: onTap,
    );
  }
}
