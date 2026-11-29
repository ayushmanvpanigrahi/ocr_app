import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ocr_models.dart';

/// Persists OpenAI-compatible provider settings and executes AI understanding
/// requests for extracted passages and surrounding context.
class AiService {
  static const _keyBaseUrl = 'ai_base_url';
  static const _keyApiKey = 'ai_api_key';
  static const _keyModel = 'ai_model';
  static const _keyTemp = 'ai_temperature';

  http.Client? _activeClient;

  Future<AiProviderConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    return AiProviderConfig(
      baseUrl: prefs.getString(_keyBaseUrl) ?? 'https://api.openai.com/v1',
      apiKey: prefs.getString(_keyApiKey) ?? '',
      model: prefs.getString(_keyModel) ?? 'gpt-4o-mini',
      temperature: prefs.getDouble(_keyTemp) ?? 0.3,
    );
  }

  Future<void> saveConfig(AiProviderConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyBaseUrl, config.baseUrl.trim());
    await prefs.setString(_keyApiKey, config.apiKey.trim());
    await prefs.setString(_keyModel, config.model.trim());
    await prefs.setDouble(_keyTemp, config.temperature);
  }

  void cancelActiveRequest() {
    _activeClient?.close();
    _activeClient = null;
  }

  /// Sends [passage], [surroundingContext], and optional [conversationHistory]
  /// to the configured OpenAI-compatible `/chat/completions` endpoint.
  Future<String> askAboutPassage({
    required AiProviderConfig config,
    required String documentName,
    required int pageNumber,
    required String passage,
    required SurroundingContext? surroundingContext,
    required String userInstruction,
    List<AiMessage> conversationHistory = const [],
    Duration timeout = const Duration(seconds: 45),
  }) async {
    if (!config.isConfigured) {
      throw const AiServiceException(
        'AI provider is not configured. Open AI Settings to set your Base URL, API key, and model.',
        isConfigError: true,
      );
    }

    final normalizedBase = config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final endpoint = normalizedBase.endsWith('/chat/completions')
        ? Uri.parse(normalizedBase)
        : Uri.parse('$normalizedBase/chat/completions');

    final messages = <Map<String, String>>[
      {
        'role': 'system',
        'content':
            'You are a scholarly reading assistant embedded in a PDF book reader. '
            'Explain, translate, or analyze passages faithfully based on the '
            'provided passage and its surrounding document context. '
            'Preserve original Sanskrit/Devanagari or foreign terms alongside '
            'clear explanations, and clearly distinguish document text from '
            'your own commentary.',
      },
      {
        'role': 'user',
        'content': _buildInitialContextPrompt(
          documentName: documentName,
          pageNumber: pageNumber,
          passage: passage,
          surroundingContext: surroundingContext,
          userInstruction: conversationHistory.isEmpty
              ? userInstruction
              : 'Explain this passage in context.',
        ),
      },
    ];

    for (final msg in conversationHistory) {
      if (msg.isError) continue;
      messages.add({
        'role': msg.isUser ? 'user' : 'assistant',
        'content': msg.content,
      });
    }

    if (conversationHistory.isNotEmpty) {
      messages.add({
        'role': 'user',
        'content': userInstruction,
      });
    }

    cancelActiveRequest();
    final client = http.Client();
    _activeClient = client;

    try {
      final response = await client
          .post(
            endpoint,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${config.apiKey.trim()}',
            },
            body: jsonEncode({
              'model': config.model.trim(),
              'temperature': config.temperature,
              'messages': messages,
            }),
          )
          .timeout(timeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AiServiceException(_formatHttpError(response.statusCode, response.body));
      }

      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final choices = decoded['choices'] as List<dynamic>?;
      if (choices == null || choices.isEmpty) {
        throw const AiServiceException(
          'AI provider returned an empty response.',
        );
      }

      final messageObj =
          (choices.first as Map<String, dynamic>)['message'] as Map<String, dynamic>?;
      final content = messageObj?['content']?.toString().trim() ?? '';
      if (content.isEmpty) {
        throw const AiServiceException(
          'AI provider returned an empty message body.',
        );
      }
      return content;
    } on TimeoutException {
      throw const AiServiceException(
        'AI request timed out. Check your connection or increase timeout.',
      );
    } on http.ClientException catch (e) {
      throw AiServiceException(
        'Request cancelled or network error: ${e.message}',
      );
    } on FormatException {
      throw const AiServiceException(
        'Received invalid JSON from the AI provider.',
      );
    } finally {
      if (identical(_activeClient, client)) {
        _activeClient = null;
      }
      client.close();
    }
  }

  String _buildInitialContextPrompt({
    required String documentName,
    required int pageNumber,
    required String passage,
    required SurroundingContext? surroundingContext,
    required String userInstruction,
  }) {
    final buffer = StringBuffer()
      ..writeln('Document: $documentName (Page $pageNumber)')
      ..writeln()
      ..writeln('=== SELECTED PASSAGE ===')
      ..writeln(passage.trim());

    if (surroundingContext != null && !surroundingContext.isEmpty) {
      buffer.writeln();
      if (surroundingContext.beforeParagraphs.isNotEmpty) {
        buffer
          ..writeln('=== SURROUNDING CONTEXT (BEFORE) ===')
          ..writeln(surroundingContext.beforeParagraphs.join('\n\n'));
      }
      if (surroundingContext.afterParagraphs.isNotEmpty) {
        buffer
          ..writeln()
          ..writeln('=== SURROUNDING CONTEXT (AFTER) ===')
          ..writeln(surroundingContext.afterParagraphs.join('\n\n'));
      }
    }

    buffer
      ..writeln()
      ..writeln('=== TASK ===')
      ..writeln(userInstruction);

    return buffer.toString();
  }

  String _formatHttpError(int statusCode, String body) {
    String? apiMsg;
    try {
      final parsed = jsonDecode(body);
      if (parsed is Map<String, dynamic>) {
        final err = parsed['error'];
        if (err is Map<String, dynamic>) {
          apiMsg = err['message']?.toString();
        }
      }
    } catch (_) {}

    if (statusCode == 401 || statusCode == 403) {
      return 'Authentication failed ($statusCode). Check your API key in AI Settings.${apiMsg != null ? '\n$apiMsg' : ''}';
    }
    if (statusCode == 404) {
      return 'Endpoint or model not found (404). Verify Base URL and model name.${apiMsg != null ? '\n$apiMsg' : ''}';
    }
    if (statusCode == 429) {
      return 'Rate limit exceeded (429). Please wait and retry.${apiMsg != null ? '\n$apiMsg' : ''}';
    }
    return 'AI request failed (HTTP $statusCode).${apiMsg != null ? ' $apiMsg' : ''}';
  }
}

class AiServiceException implements Exception {
  const AiServiceException(this.message, {this.isConfigError = false});

  final String message;
  final bool isConfigError;

  @override
  String toString() => message;
}
