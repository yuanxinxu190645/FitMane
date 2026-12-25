import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../state/fit_state.dart';
import 'ai_export.dart';
import 'local_store.dart';

class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.defaultModel,
    required this.suggestedModels,
  });

  final String id;
  final String label;
  final String baseUrl;
  final String defaultModel;
  final List<String> suggestedModels;
}

const List<AiProviderPreset> kAiProviderPresets = [
  AiProviderPreset(
    id: 'deepseek',
    label: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com/v1',
    defaultModel: 'deepseek-chat',
    suggestedModels: ['deepseek-chat', 'deepseek-reasoner'],
  ),
  AiProviderPreset(
    id: 'openai',
    label: 'ChatGPT / OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-4o',
    suggestedModels: ['gpt-4o', 'gpt-4.1', 'gpt-4o-mini', 'o3-mini'],
  ),
  AiProviderPreset(
    id: 'gemini',
    label: 'Gemini (OpenAI 兼容)',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    defaultModel: 'gemini-2.5-flash',
    suggestedModels: ['gemini-2.5-flash', 'gemini-2.5-pro'],
  ),
  AiProviderPreset(
    id: 'openrouter',
    label: 'OpenRouter',
    baseUrl: 'https://openrouter.ai/api/v1',
    defaultModel: 'openai/gpt-4o-mini',
    suggestedModels: ['openai/gpt-4o-mini', 'anthropic/claude-3.7-sonnet', 'deepseek/deepseek-r1'],
  ),
  AiProviderPreset(
    id: 'siliconflow',
    label: '硅基流动',
    baseUrl: 'https://api.siliconflow.cn/v1',
    defaultModel: 'deepseek-ai/DeepSeek-V3',
    suggestedModels: ['deepseek-ai/DeepSeek-V3', 'deepseek-ai/DeepSeek-R1'],
  ),
  AiProviderPreset(
    id: 'qwen',
    label: '通义千问',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultModel: 'qwen-plus',
    suggestedModels: ['qwen-plus', 'qwen-max', 'qwen-turbo'],
  ),
  AiProviderPreset(
    id: 'custom',
    label: '自定义兼容接口',
    baseUrl: 'https://',
    defaultModel: '',
    suggestedModels: [],
  ),
];

class AiApiProfile {
  const AiApiProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.presetId = 'custom',
  });

  final String id;
  final String name;
  final String baseUrl;
  final String apiKey;
  final String model;
  final String presetId;

  bool get isValid => baseUrl.trim().startsWith('http') && apiKey.trim().isNotEmpty && model.trim().isNotEmpty;

  /// Normalizes user-entered base URLs into a valid `/chat/completions` endpoint.
  Uri get endpointUri {
    var raw = baseUrl.trim();
    while (raw.endsWith('/')) {
      raw = raw.substring(0, raw.length - 1);
    }
    if (raw.endsWith('/chat/completions')) {
      return Uri.parse(raw);
    }
    return Uri.parse('$raw/chat/completions');
  }

  AiApiProfile copyWith({
    String? name,
    String? baseUrl,
    String? apiKey,
    String? model,
    String? presetId,
  }) =>
      AiApiProfile(
        id: id,
        name: name ?? this.name,
        baseUrl: baseUrl ?? this.baseUrl,
        apiKey: apiKey ?? this.apiKey,
        model: model ?? this.model,
        presetId: presetId ?? this.presetId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': baseUrl,
        'key': apiKey,
        'model': model,
        'preset': presetId,
      };

  factory AiApiProfile.fromJson(Map<String, dynamic> j) => AiApiProfile(
        id: j['id'] as String? ?? 'p_${DateTime.now().millisecondsSinceEpoch}',
        name: j['name'] as String? ?? 'AI',
        baseUrl: j['url'] as String? ?? '',
        apiKey: j['key'] as String? ?? '',
        model: j['model'] as String? ?? '',
        presetId: j['preset'] as String? ?? 'custom',
      );
}

class AiChatMessage {
  const AiChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
    this.reasoning = '',
    this.modelLabel = '',
    this.isError = false,
  });

  final String id;
  final String role; // 'user' | 'assistant'
  final String content;
  final DateTime createdAt;
  final String reasoning;
  final String modelLabel;
  final bool isError;

  AiChatMessage copyWith({
    String? content,
    String? reasoning,
    bool? isError,
  }) =>
      AiChatMessage(
        id: id,
        role: role,
        content: content ?? this.content,
        createdAt: createdAt,
        reasoning: reasoning ?? this.reasoning,
        modelLabel: modelLabel,
        isError: isError ?? this.isError,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'content': content,
        'at': createdAt.millisecondsSinceEpoch,
        if (reasoning.isNotEmpty) 'reasoning': reasoning,
        if (modelLabel.isNotEmpty) 'model': modelLabel,
        if (isError) 'err': true,
      };

  factory AiChatMessage.fromJson(Map<String, dynamic> j) => AiChatMessage(
        id: j['id'] as String? ?? 'm_${DateTime.now().millisecondsSinceEpoch}',
        role: j['role'] as String? ?? 'assistant',
        content: j['content'] as String? ?? '',
        createdAt: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
        reasoning: j['reasoning'] as String? ?? '',
        modelLabel: j['model'] as String? ?? '',
        isError: j['err'] == true,
      );
}

typedef AiStreamChunk = ({String content, String reasoning});

typedef AiStreamTransport = Stream<AiStreamChunk> Function({
  required Uri url,
  required Map<String, String> headers,
  required Map<String, dynamic> payload,
  required bool Function() isCancelled,
});

/// Parses a single SSE `data:` JSON line or a non-streaming OpenAI Chat Completions payload.
AiStreamChunk? parseOpenAiChunkJson(String rawJson) {
  try {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) return null;
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) return null;
    final first = choices.first;
    if (first is! Map) return null;
    final delta = first['delta'];
    if (delta is Map) {
      final c = delta['content'] as String? ?? '';
      final r = delta['reasoning_content'] as String? ?? '';
      if (c.isEmpty && r.isEmpty) return null;
      return (content: c, reasoning: r);
    }
    final msg = first['message'];
    if (msg is Map) {
      final c = msg['content'] as String? ?? '';
      final r = msg['reasoning_content'] as String? ?? '';
      if (c.isEmpty && r.isEmpty) return null;
      return (content: c, reasoning: r);
    }
  } catch (_) {}
  return null;
}

Stream<AiStreamChunk> _defaultAiStreamTransport({
  required Uri url,
  required Map<String, String> headers,
  required Map<String, dynamic> payload,
  required bool Function() isCancelled,
}) async* {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.postUrl(url).timeout(const Duration(seconds: 15));
    headers.forEach(req.headers.set);
    final bodyBytes = utf8.encode(jsonEncode(payload));
    req.headers.contentLength = bodyBytes.length;
    req.add(bodyBytes);
    final resp = await req.close().timeout(const Duration(seconds: 45));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final errBody = await utf8.decoder.bind(resp).join().timeout(const Duration(seconds: 10));
      String detail = errBody.trim();
      try {
        final j = jsonDecode(errBody);
        if (j is Map && j['error'] is Map && j['error']['message'] is String) {
          detail = j['error']['message'] as String;
        }
      } catch (_) {}
      if (detail.length > 220) detail = '${detail.substring(0, 220)}…';
      throw HttpException('HTTP ${resp.statusCode}: $detail');
    }

    final contentType = resp.headers.contentType?.mimeType.toLowerCase() ?? '';
    if (contentType.contains('application/json') && !contentType.contains('event-stream')) {
      final fullText = await utf8.decoder.bind(resp).join().timeout(const Duration(seconds: 45));
      final parsed = parseOpenAiChunkJson(fullText);
      if (parsed != null) yield parsed;
      return;
    }

    var buffer = '';
    await for (final textChunk in utf8.decoder.bind(resp)) {
      if (isCancelled()) break;
      buffer += textChunk;
      while (true) {
        final nl = buffer.indexOf('\n');
        if (nl < 0) break;
        final line = buffer.substring(0, nl).trim();
        buffer = buffer.substring(nl + 1);
        if (line.isEmpty || line.startsWith(':')) continue;
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trim();
        if (data == '[DONE]') return;
        final parsed = parseOpenAiChunkJson(data);
        if (parsed != null) yield parsed;
      }
    }
    final tail = buffer.trim();
    if (tail.startsWith('data:')) {
      final data = tail.substring(5).trim();
      if (data.isNotEmpty && data != '[DONE]') {
        final parsed = parseOpenAiChunkJson(data);
        if (parsed != null) yield parsed;
      }
    } else if (tail.startsWith('{')) {
      final parsed = parseOpenAiChunkJson(tail);
      if (parsed != null) yield parsed;
    }
  } finally {
    client.close(force: true);
  }
}

/// Universal OpenAI-compatible multi-provider BYOK AI Coach service.
/// Stores all API keys strictly locally in `Store.instance.note('aiCoach')`
/// (never included in `fit.toJson()` backups or GitHub sync archives).
class AiCoachService extends ChangeNotifier {
  AiCoachService._();
  static final AiCoachService instance = AiCoachService._();

  static const _noteKey = 'aiCoach';
  static const _maxStoredMessages = 40;

  AiStreamTransport transport = _defaultAiStreamTransport;

  final List<AiApiProfile> profiles = [];
  String activeProfileId = '';
  bool includeTrainingContext = true;
  final List<AiChatMessage> messages = [];

  bool generating = false;
  bool testing = false;
  bool _cancelRequested = false;

  AiApiProfile? get activeProfile {
    if (profiles.isEmpty) return null;
    for (final p in profiles) {
      if (p.id == activeProfileId) return p;
    }
    return profiles.first;
  }

  bool get hasValidProfile => activeProfile?.isValid ?? false;

  void init() {
    _load();
  }

  void _load() {
    final raw = Store.instance.note(_noteKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      profiles
        ..clear()
        ..addAll([
          for (final p in (j['profiles'] as List?) ?? const [])
            if (p is Map) AiApiProfile.fromJson(p.cast<String, dynamic>()),
        ]);
      activeProfileId = j['active'] as String? ?? (profiles.isNotEmpty ? profiles.first.id : '');
      includeTrainingContext = j['ctx'] as bool? ?? true;
      messages
        ..clear()
        ..addAll([
          for (final m in (j['msgs'] as List?) ?? const [])
            if (m is Map) AiChatMessage.fromJson(m.cast<String, dynamic>()),
        ]);
    } catch (_) {}
  }

  void _save() {
    final trimmedMsgs = messages.length > _maxStoredMessages
        ? messages.sublist(messages.length - _maxStoredMessages)
        : messages;
    Store.instance.setNote(
      _noteKey,
      jsonEncode({
        'profiles': [for (final p in profiles) p.toJson()],
        'active': activeProfileId,
        'ctx': includeTrainingContext,
        'msgs': [for (final m in trimmedMsgs) m.toJson()],
      }),
    );
    notifyListeners();
  }

  void upsertProfile(AiApiProfile profile, {bool makeActive = true}) {
    final idx = profiles.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      profiles[idx] = profile;
    } else {
      profiles.add(profile);
    }
    if (makeActive || activeProfileId.isEmpty) {
      activeProfileId = profile.id;
    }
    _save();
  }

  void deleteProfile(String id) {
    profiles.removeWhere((p) => p.id == id);
    if (activeProfileId == id) {
      activeProfileId = profiles.isNotEmpty ? profiles.first.id : '';
    }
    _save();
  }

  void selectProfile(String id) {
    if (activeProfileId == id) return;
    if (profiles.any((p) => p.id == id)) {
      activeProfileId = id;
      _save();
    }
  }

  void setIncludeTrainingContext(bool v) {
    if (includeTrainingContext == v) return;
    includeTrainingContext = v;
    _save();
  }

  void clearChat() {
    if (generating) cancelGeneration();
    messages.clear();
    _save();
  }

  void cancelGeneration() {
    _cancelRequested = true;
  }

  /// Builds the system prompt embedding real-time training, recovery, PR, and body-comp data.
  String buildSystemPrompt() {
    final sb = StringBuffer();
    sb.writeln('你是 FitMane 内置的专业力量训练与体成分私人教练。');
    sb.writeln('请用简洁、结构化、可落地的中文回复，直接给出具体动作、组数、次数与建议重量（遵循用户当前单位制 ${fit.units.toUpperCase()}；哑铃默认按单只重量标注）。');
    sb.writeln('当用户要求生成可导入的训练课表时，除了文字说明外，可在回复末尾附上一个 ```json 代码块，格式为：{"name":"课表名","exercises":[{"name":"动作名","sets":4,"reps":10}]}。');
    if (includeTrainingContext) {
      sb.writeln();
      sb.writeln('以下是用户当前最新的真实训练与体成分数据：');
      sb.writeln(buildAiTrainingReport());
    }
    return sb.toString();
  }

  Future<({bool ok, String message})> testProfile(AiApiProfile profile) async {
    if (!profile.isValid) {
      return (ok: false, message: '请完整填写接口地址、API Key 和模型名称');
    }
    testing = true;
    notifyListeners();
    try {
      final headers = {
        'Authorization': 'Bearer ${profile.apiKey.trim()}',
        'Content-Type': 'application/json; charset=utf-8',
      };
      final payload = {
        'model': profile.model.trim(),
        'messages': [
          {'role': 'user', 'content': 'Reply OK'},
        ],
        'max_tokens': 16,
        'stream': false,
      };
      var gotAny = false;
      await for (final chunk in transport(
        url: profile.endpointUri,
        headers: headers,
        payload: payload,
        isCancelled: () => false,
      )) {
        if (chunk.content.isNotEmpty || chunk.reasoning.isNotEmpty) {
          gotAny = true;
          break;
        }
      }
      testing = false;
      notifyListeners();
      return (
        ok: gotAny,
        message: gotAny ? '连接成功！${profile.name} (${profile.model}) 可正常使用' : '接口已响应，但未返回内容',
      );
    } catch (e) {
      testing = false;
      notifyListeners();
      return (ok: false, message: '连接失败：$e');
    }
  }

  Future<void> sendMessage(String text) async {
    final trimmed = text.trim();
    final profile = activeProfile;
    if (trimmed.isEmpty || profile == null || !profile.isValid || generating) return;

    final now = DateTime.now();
    final userMsg = AiChatMessage(
      id: 'u_${now.microsecondsSinceEpoch}',
      role: 'user',
      content: trimmed,
      createdAt: now,
    );
    final assistantId = 'a_${now.microsecondsSinceEpoch + 1}';
    final assistantMsg = AiChatMessage(
      id: assistantId,
      role: 'assistant',
      content: '',
      createdAt: now,
      modelLabel: '${profile.name} · ${profile.model}',
    );

    messages.add(userMsg);
    messages.add(assistantMsg);
    generating = true;
    _cancelRequested = false;
    notifyListeners();

    final historyWindow = <Map<String, String>>[
      {'role': 'system', 'content': buildSystemPrompt()},
    ];
    final prior = messages.where((m) => m.id != assistantId && !m.isError).toList();
    final recent = prior.length > 10 ? prior.sublist(prior.length - 10) : prior;
    for (final m in recent) {
      historyWindow.add({'role': m.role, 'content': m.content});
    }

    var accContent = '';
    var accReasoning = '';
    var hadError = false;
    try {
      final headers = {
        'Authorization': 'Bearer ${profile.apiKey.trim()}',
        'Content-Type': 'application/json; charset=utf-8',
      };
      final payload = {
        'model': profile.model.trim(),
        'messages': historyWindow,
        'stream': true,
      };
      await for (final chunk in transport(
        url: profile.endpointUri,
        headers: headers,
        payload: payload,
        isCancelled: () => _cancelRequested,
      )) {
        if (_cancelRequested) break;
        accContent += chunk.content;
        accReasoning += chunk.reasoning;
        final idx = messages.indexWhere((m) => m.id == assistantId);
        if (idx >= 0) {
          messages[idx] = messages[idx].copyWith(
            content: accContent,
            reasoning: accReasoning,
          );
          notifyListeners();
        }
      }
      if (accContent.isEmpty && accReasoning.isEmpty && !_cancelRequested) {
        accContent = '未收到模型返回内容，请检查模型名或 API 额度。';
        hadError = true;
      }
    } catch (e) {
      hadError = true;
      accContent = accContent.isEmpty ? '请求失败：$e' : '$accContent\n\n[中断：$e]';
    }

    final idx = messages.indexWhere((m) => m.id == assistantId);
    if (idx >= 0) {
      messages[idx] = messages[idx].copyWith(
        content: accContent,
        reasoning: accReasoning,
        isError: hadError,
      );
    }
    generating = false;
    _cancelRequested = false;
    _save();
  }
}
