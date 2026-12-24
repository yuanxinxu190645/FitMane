import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:sync/sync.dart';

import '../state/fit_state.dart';
import 'ai_export.dart';
import 'auto_backup.dart';
import 'local_store.dart';

const String kCloudBackupFile = 'fitmane-backup.json.gz';
const String kCloudMarkdownFile = 'FitMane-AI-Summary.md';
const String kDefaultPrivateRepoName = 'fitmane-backup';

typedef CloudHttpResponse = ({int status, String body});
typedef CloudHttpTransport = Future<CloudHttpResponse> Function(
  String method,
  Uri url, {
  required Map<String, String> headers,
  String? body,
});

Future<CloudHttpResponse> _defaultHttpTransport(
  String method,
  Uri url, {
  required Map<String, String> headers,
  String? body,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await client.openUrl(method, url).timeout(const Duration(seconds: 12));
    headers.forEach(req.headers.set);
    if (body != null) {
      final bytes = utf8.encode(body);
      req.headers.contentLength = bytes.length;
      req.add(bytes);
    }
    final resp = await req.close().timeout(const Duration(seconds: 15));
    final text = await utf8.decoder.bind(resp).join().timeout(const Duration(seconds: 15));
    return (status: resp.statusCode, body: text);
  } finally {
    client.close(force: false);
  }
}

enum UnifiedSyncState { unconfigured, syncing, pending, failed, synced }

/// Direct HTTPS cloud sync to a private GitHub repository (`fitmane-backup.json.gz`
/// + `FitMane-AI-Summary.md`), bypassing Android SAF & Google Drive background queues.
class CloudSyncService extends ChangeNotifier {
  CloudSyncService._();
  static final CloudSyncService instance = CloudSyncService._();

  static const _noteKey = 'cloudSync';

  CloudHttpTransport transport = _defaultHttpTransport;

  String repo = ''; // "owner/repo"
  String token = '';
  bool autoSync = true;
  bool syncAiMarkdown = true;
  bool syncing = false;
  bool pulling = false;
  bool pendingRetry = false;
  bool lastFailed = false;
  String lastError = '';
  DateTime? lastSyncAt;

  String _backupSha = '';
  String _mdSha = '';
  int _lastCrc = 0;
  int _syncedRevision = 0;
  Timer? _debounce;

  bool get isConfigured => repo.contains('/') && token.trim().isNotEmpty;
  bool get isDirty =>
      isConfigured && autoSync && (pendingRetry || Store.instance.revision > _syncedRevision);

  void init() {
    _load();
    _syncedRevision = Store.instance.revision;
    Store.instance.revisionListenable.addListener(_onRevisionChanged);
    if (isConfigured && autoSync && pendingRetry) {
      Timer(const Duration(seconds: 2), () => unawaited(syncNow(silent: true)));
    }
  }

  void _load() {
    final raw = Store.instance.note(_noteKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      repo = j['repo'] as String? ?? '';
      token = j['token'] as String? ?? '';
      autoSync = j['auto'] as bool? ?? true;
      syncAiMarkdown = j['md'] as bool? ?? true;
      pendingRetry = j['pending'] as bool? ?? false;
      lastFailed = j['failed'] as bool? ?? false;
      lastError = j['err'] as String? ?? '';
      _backupSha = j['bSha'] as String? ?? '';
      _mdSha = j['mSha'] as String? ?? '';
      _lastCrc = (j['crc'] as num?)?.toInt() ?? 0;
      final at = (j['at'] as num?)?.toInt();
      lastSyncAt = at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
    } catch (_) {}
  }

  void _save() {
    Store.instance.setNote(
      _noteKey,
      jsonEncode({
        'repo': repo,
        'token': token,
        'auto': autoSync,
        'md': syncAiMarkdown,
        if (pendingRetry) 'pending': true,
        if (lastFailed) 'failed': true,
        if (lastError.isNotEmpty) 'err': lastError,
        if (_backupSha.isNotEmpty) 'bSha': _backupSha,
        if (_mdSha.isNotEmpty) 'mSha': _mdSha,
        'crc': _lastCrc,
        if (lastSyncAt != null) 'at': lastSyncAt!.millisecondsSinceEpoch,
      }),
    );
    notifyListeners();
  }

  void setAutoSync(bool v) {
    if (autoSync == v) return;
    autoSync = v;
    _save();
  }

  void setSyncAiMarkdown(bool v) {
    if (syncAiMarkdown == v) return;
    syncAiMarkdown = v;
    _save();
    if (v && isConfigured) {
      unawaited(syncNow(force: true, silent: true));
    }
  }

  void disconnect() {
    _debounce?.cancel();
    repo = '';
    token = '';
    _backupSha = '';
    _mdSha = '';
    _lastCrc = 0;
    pendingRetry = false;
    lastFailed = false;
    lastError = '';
    _save();
  }

  Map<String, String> _headers(String pat) => {
        'Authorization': 'Bearer ${pat.trim()}',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'FitMane-CloudSync',
        'Content-Type': 'application/json; charset=utf-8',
      };

  /// Connects [inputToken] and [inputRepo] (either `owner/repo` or bare `repoName`).
  /// If the repository does not exist yet and token permits creation, auto-creates a private repo.
  Future<({bool ok, String message})> connectAndSync({
    required String inputToken,
    required String inputRepo,
  }) async {
    final pat = inputToken.trim();
    var target = inputRepo.trim().replaceAll(RegExp(r'^https?://github\.com/'), '').replaceAll(RegExp(r'\.git$'), '');
    if (target.endsWith('/')) target = target.substring(0, target.length - 1);
    if (pat.isEmpty) return (ok: false, message: 'Token 不能为空');
    if (target.isEmpty) target = kDefaultPrivateRepoName;

    syncing = true;
    lastError = '';
    notifyListeners();

    try {
      String owner = '';
      String repoName = target;
      if (target.contains('/')) {
        final parts = target.split('/');
        owner = parts[0].trim();
        repoName = parts[1].trim();
      } else {
        final me = await transport(
          'GET',
          Uri.parse('https://api.github.com/user'),
          headers: _headers(pat),
        );
        if (me.status != 200) {
          syncing = false;
          lastFailed = true;
          lastError = 'Token 验证失败 (HTTP ${me.status})';
          notifyListeners();
          return (ok: false, message: lastError);
        }
        final j = jsonDecode(me.body) as Map<String, dynamic>;
        owner = (j['login'] as String? ?? '').trim();
        if (owner.isEmpty) {
          syncing = false;
          notifyListeners();
          return (ok: false, message: '无法获取 GitHub 用户名，请直接填写 用户名/仓库名');
        }
      }

      final fullRepo = '$owner/$repoName';
      final check = await transport(
        'GET',
        Uri.parse('https://api.github.com/repos/$fullRepo'),
        headers: _headers(pat),
      );

      if (check.status == 404) {
        final create = await transport(
          'POST',
          Uri.parse('https://api.github.com/user/repos'),
          headers: _headers(pat),
          body: jsonEncode({
            'name': repoName,
            'private': true,
            'auto_init': true,
            'description': 'FitMane private training backup & AI summary',
          }),
        );
        if (create.status != 201 && create.status != 200) {
          syncing = false;
          lastFailed = true;
          lastError = '找不到仓库 $fullRepo，且当前 Token 无自动建库权限 (HTTP ${create.status})。请先在 GitHub 手动新建私有库 $repoName。';
          notifyListeners();
          return (ok: false, message: lastError);
        }
      } else if (check.status != 200) {
        syncing = false;
        lastFailed = true;
        lastError = '访问仓库失败 (HTTP ${check.status})';
        notifyListeners();
        return (ok: false, message: lastError);
      }

      final changedRepo = repo != fullRepo;
      repo = fullRepo;
      token = pat;
      if (changedRepo) {
        _backupSha = '';
        _mdSha = '';
        _lastCrc = 0;
      }
      syncing = false;
      _save();

      final synced = await syncNow(force: true);
      return (
        ok: synced,
        message: synced ? '已连接 $fullRepo 并完成首次极速同步' : (lastError.isEmpty ? '同步失败' : lastError),
      );
    } catch (e) {
      syncing = false;
      lastFailed = true;
      lastError = '网络连接异常：$e';
      _save();
      return (ok: false, message: lastError);
    }
  }

  void _onRevisionChanged() {
    if (!isConfigured || !autoSync) return;
    pendingRetry = true;
    notifyListeners();
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1800), () {
      unawaited(syncNow(silent: true));
    });
  }

  void flushIfDirty() {
    _debounce?.cancel();
    if (isConfigured && isDirty && !syncing) {
      unawaited(syncNow(silent: true));
    }
  }

  void onResume() {
    if (isConfigured && autoSync && pendingRetry && !syncing) {
      unawaited(syncNow(silent: true));
    }
  }

  Future<String?> _fetchRemoteSha(String path) async {
    final resp = await transport(
      'GET',
      Uri.parse('https://api.github.com/repos/$repo/contents/$path'),
      headers: _headers(token),
    );
    if (resp.status == 200) {
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      return j['sha'] as String?;
    }
    return null;
  }

  Future<String?> _putContent({
    required String path,
    required String base64Content,
    required String message,
    required String cachedSha,
  }) async {
    var shaToUse = cachedSha;
    if (shaToUse.isEmpty) {
      shaToUse = await _fetchRemoteSha(path) ?? '';
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      final payload = <String, dynamic>{
        'message': message,
        'content': base64Content,
        if (shaToUse.isNotEmpty) 'sha': shaToUse,
      };
      final resp = await transport(
        'PUT',
        Uri.parse('https://api.github.com/repos/$repo/contents/$path'),
        headers: _headers(token),
        body: jsonEncode(payload),
      );
      if (resp.status == 200 || resp.status == 201) {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        final contentObj = j['content'] as Map<String, dynamic>?;
        return (contentObj?['sha'] as String?) ?? shaToUse;
      }
      if ((resp.status == 409 || resp.status == 422) && attempt == 0) {
        shaToUse = await _fetchRemoteSha(path) ?? '';
        continue;
      }
      lastError = 'GitHub HTTP ${resp.status}';
      return null;
    }
    return null;
  }

  Future<bool> syncNow({bool force = false, bool silent = false}) async {
    if (!isConfigured || syncing) return false;
    _debounce?.cancel();
    final revAtStart = Store.instance.revision;
    syncing = true;
    lastFailed = false;
    if (!silent) notifyListeners();

    var ok = false;
    try {
      final snapshot = Store.finite(fit.toJson()) as Map<String, dynamic>;
      final encoded = await Isolate.run(() {
        final jsonBytes = utf8.encode(jsonEncode(snapshot));
        final crc = getCrc32(jsonBytes);
        final gzBytes = gzip.encode(jsonBytes);
        return (crc: crc, b64: base64Encode(gzBytes));
      });

      if (!force && encoded.crc == _lastCrc && lastSyncAt != null) {
        lastSyncAt = DateTime.now();
        _syncedRevision = revAtStart;
        pendingRetry = Store.instance.revision > _syncedRevision;
        syncing = false;
        _save();
        return true;
      }

      final now = DateTime.now();
      String p2(int n) => n.toString().padLeft(2, '0');
      final stampStr = '${now.year}-${p2(now.month)}-${p2(now.day)} ${p2(now.hour)}:${p2(now.minute)}';

      final newBackupSha = await _putContent(
        path: kCloudBackupFile,
        base64Content: encoded.b64,
        message: 'sync(backup): $stampStr (${fit.sessions.length} sessions)',
        cachedSha: _backupSha,
      );
      if (newBackupSha != null) {
        _backupSha = newBackupSha;
        if (syncAiMarkdown) {
          final report = buildAiTrainingReport(now: now);
          final mdB64 = base64Encode(utf8.encode(report));
          final newMdSha = await _putContent(
            path: kCloudMarkdownFile,
            base64Content: mdB64,
            message: 'sync(ai-summary): $stampStr',
            cachedSha: _mdSha,
          );
          if (newMdSha != null) _mdSha = newMdSha;
        }
        lastSyncAt = now;
        _lastCrc = encoded.crc;
        _syncedRevision = revAtStart;
        pendingRetry = Store.instance.revision > _syncedRevision;
        lastError = '';
        ok = true;
      } else {
        lastFailed = true;
        pendingRetry = true;
      }
    } catch (e) {
      lastFailed = true;
      pendingRetry = true;
      lastError = '$e';
      ok = false;
    }

    syncing = false;
    _save();
    if (ok && pendingRetry) {
      _debounce = Timer(const Duration(milliseconds: 1800), () => unawaited(syncNow(silent: true)));
    }
    return ok;
  }

  /// Downloads `fitmane-backup.json.gz` from GitHub and merges (`merge: true`)
  /// or overwrites (`merge: false`) local state while preserving local media references.
  Future<({bool ok, String message})> pullFromCloud({bool merge = true}) async {
    if (!isConfigured || pulling) return (ok: false, message: '尚未配置云同步');
    pulling = true;
    notifyListeners();
    try {
      final resp = await transport(
        'GET',
        Uri.parse('https://api.github.com/repos/$repo/contents/$kCloudBackupFile'),
        headers: _headers(token),
      );
      if (resp.status == 404) {
        pulling = false;
        notifyListeners();
        return (ok: false, message: '云端仓库暂无备份文件');
      }
      if (resp.status != 200) {
        pulling = false;
        notifyListeners();
        return (ok: false, message: '拉取失败 (HTTP ${resp.status})');
      }
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      _backupSha = (j['sha'] as String?) ?? _backupSha;
      String b64 = ((j['content'] as String?) ?? '').replaceAll(RegExp(r'\s+'), '');
      List<int> gzBytes;
      if (b64.isNotEmpty) {
        gzBytes = base64Decode(b64);
      } else {
        final sha = j['sha'] as String? ?? '';
        if (sha.isEmpty) {
          pulling = false;
          notifyListeners();
          return (ok: false, message: '云端备份内容为空');
        }
        final blobResp = await transport(
          'GET',
          Uri.parse('https://api.github.com/repos/$repo/git/blobs/$sha'),
          headers: _headers(token),
        );
        if (blobResp.status != 200) {
          pulling = false;
          notifyListeners();
          return (ok: false, message: '拉取大文件失败 (HTTP ${blobResp.status})');
        }
        final bj = jsonDecode(blobResp.body) as Map<String, dynamic>;
        gzBytes = base64Decode(((bj['content'] as String?) ?? '').replaceAll(RegExp(r'\s+'), ''));
      }

      final incoming = await Isolate.run(() {
        final rawBytes = gzip.decode(gzBytes);
        return jsonDecode(utf8.decode(rawBytes)) as Map<String, dynamic>;
      });

      final local = jsonDecode(jsonEncode(Store.finite(fit.toJson()))) as Map<String, dynamic>;
      final Map<String, dynamic> toApply;
      if (merge) {
        toApply = mergeStates(local, incoming, incomingNewer: true);
      } else {
        toApply = Map<String, dynamic>.of(incoming);
      }
      // Preserve local media mapping so local photos/videos remain intact
      if (local['media'] is Map && toApply['media'] == null) {
        toApply['media'] = local['media'];
      }

      final applied = fit.tryApplyBackup(toApply);
      pulling = false;
      _syncedRevision = Store.instance.revision;
      pendingRetry = false;
      _save();
      return (
        ok: applied,
        message: applied ? (merge ? '已从云端合并最新训练数据' : '已从云端完整恢复训练数据') : '备份数据解析失败',
      );
    } catch (e) {
      pulling = false;
      notifyListeners();
      return (ok: false, message: '云端恢复异常：$e');
    }
  }
}

/// Aggregated sync status across CloudSyncService, AutoBackup, and AiExportService.
({UnifiedSyncState state, DateTime? lastAt}) currentUnifiedSyncStatus() {
  final cloud = CloudSyncService.instance;
  final auto = AutoBackup.instance;
  final ai = AiExportService.instance;

  if (cloud.syncing || auto.running || ai.exporting) {
    return (state: UnifiedSyncState.syncing, lastAt: cloud.lastSyncAt ?? auto.lastAt ?? ai.lastExportAt);
  }
  final anyConfigured =
      cloud.isConfigured || (auto.hasFolder && auto.mode != AutoBackupMode.off) || (ai.hasTarget && ai.autoSync);
  if (!anyConfigured) {
    return (state: UnifiedSyncState.unconfigured, lastAt: null);
  }
  if ((cloud.isConfigured && cloud.lastFailed) ||
      (auto.hasFolder && auto.failed) ||
      (ai.hasTarget && ai.lastFailed)) {
    return (state: UnifiedSyncState.failed, lastAt: cloud.lastSyncAt ?? auto.lastAt ?? ai.lastExportAt);
  }
  if (cloud.isDirty || auto.isDirty || ai.isDirty) {
    return (state: UnifiedSyncState.pending, lastAt: cloud.lastSyncAt ?? auto.lastAt ?? ai.lastExportAt);
  }
  DateTime? latest;
  for (final dt in [cloud.lastSyncAt, auto.lastAt, ai.lastExportAt]) {
    if (dt != null && (latest == null || dt.isAfter(latest))) latest = dt;
  }
  return (state: UnifiedSyncState.synced, lastAt: latest);
}

Future<void> triggerUnifiedSyncNow() async {
  final futures = <Future<Object?>>[];
  if (CloudSyncService.instance.isConfigured) {
    futures.add(CloudSyncService.instance.syncNow(force: true));
  }
  if (AutoBackup.instance.supported && AutoBackup.instance.hasFolder) {
    futures.add(AutoBackup.instance.run());
  }
  if (AiExportService.instance.supported && AiExportService.instance.hasTarget) {
    futures.add(AiExportService.instance.exportOverwrite());
  }
  if (futures.isNotEmpty) await Future.wait(futures);
}
