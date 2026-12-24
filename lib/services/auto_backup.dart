import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sync/sync.dart';
import 'package:path_provider/path_provider.dart';

import '../state/fit_state.dart';
import 'backup_zip.dart';
import 'local_store.dart';

enum AutoBackupMode { off, workout, daily, weekly }

class AutoBackup extends ChangeNotifier {
  AutoBackup._();
  static final AutoBackup instance = AutoBackup._();

  static const _channel = MethodChannel('gymmane/backup');
  static const _key = 'autoBackup';
  static const prefix = syncPrefix;
  static const keepOptions = [1, 3, 5, 10, 20];

  bool get supported => !kIsWeb && Platform.isAndroid;

  AutoBackupMode mode = AutoBackupMode.off;
  String folderUri = '';
  String folderName = '';
  String _fastDocUri = '';
  bool fastDataOnly = true;
  bool pendingRetry = false;
  int keep = 5;
  DateTime? lastAt;
  int _lastCrc = 0;
  int _syncedRevision = 0;
  bool failed = false;
  bool running = false;
  String device = '';
  final Map<String, int> _pulled = {};
  DateTime? pulledAt;
  int pulledCount = 0;
  bool pulling = false;
  Timer? _afterWorkout;

  bool get hasFolder => folderUri.isNotEmpty;
  bool get isDirty => hasFolder && mode == AutoBackupMode.workout && Store.instance.revision > _syncedRevision;

  void init() {
    _load();
    _syncedRevision = Store.instance.revision;
    if (!supported) return;
    Store.instance.revisionListenable.addListener(_onRevisionChanged);
    unawaited(_checkFolder().then((_) async {
      await pull();
      if (pendingRetry || due) unawaited(run());
    }));
    Timer(const Duration(seconds: 6), onLeave);
  }

  void _load() {
    final raw = Store.instance.note(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      mode = AutoBackupMode.values.asNameMap()[j['mode']] ?? AutoBackupMode.off;
      folderUri = j['uri'] as String? ?? '';
      folderName = j['name'] as String? ?? '';
      _fastDocUri = j['fastDocUri'] as String? ?? '';
      fastDataOnly = j['fast'] as bool? ?? true;
      pendingRetry = j['pendingRetry'] as bool? ?? false;
      final k = (j['keep'] as num?)?.toInt() ?? 5;
      keep = keepOptions.contains(k) ? k : 5;
      final at = (j['at'] as num?)?.toInt();
      lastAt = at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
      _lastCrc = (j['crc'] as num?)?.toInt() ?? 0;
      failed = j['failed'] as bool? ?? false;
      device = j['device'] as String? ?? '';
      ((j['pulled'] as Map?) ?? const {}).forEach((k, v) {
        if (k is String && v is num) _pulled[k] = v.toInt();
      });
      final pa = (j['pulledAt'] as num?)?.toInt();
      pulledAt = pa == null ? null : DateTime.fromMillisecondsSinceEpoch(pa);
      pulledCount = (j['pulledCount'] as num?)?.toInt() ?? 0;
    } catch (_) {}
    if (device.isEmpty) {
      final r = math.Random.secure();
      device = String.fromCharCodes([for (var i = 0; i < 6; i++) 97 + r.nextInt(26)]);
      if (device == 'server') device = 'serves';
      _save();
    }
  }

  void _save() {
    Store.instance.setNote(
        _key,
        jsonEncode({
          'mode': mode.name,
          'uri': folderUri,
          'name': folderName,
          if (_fastDocUri.isNotEmpty) 'fastDocUri': _fastDocUri,
          'fast': fastDataOnly,
          if (pendingRetry) 'pendingRetry': true,
          'keep': keep,
          if (lastAt != null) 'at': lastAt!.millisecondsSinceEpoch,
          'crc': _lastCrc,
          if (failed) 'failed': true,
          'device': device,
          'pulled': _pulled,
          if (pulledAt != null) 'pulledAt': pulledAt!.millisecondsSinceEpoch,
          'pulledCount': pulledCount,
        }));
    notifyListeners();
  }

  Future<void> _checkFolder() async {
    if (!hasFolder) return;
    try {
      final ok = await _channel.invokeMethod<bool>('check', {'uri': folderUri}) ?? false;
      if (!ok && !failed) {
        failed = true;
        _save();
      }
    } catch (_) {}
  }

  Future<bool> pickFolder() async {
    try {
      final picked = await _channel.invokeMapMethod<String, dynamic>('pick');
      if (picked == null) return false;
      folderUri = picked['uri'] as String? ?? '';
      folderName = picked['name'] as String? ?? '';
      _fastDocUri = '';
      failed = false;
      pendingRetry = false;
      _lastCrc = 0;
      _save();
      return hasFolder;
    } catch (_) {
      return false;
    }
  }

  void setMode(AutoBackupMode m) {
    mode = m;
    _save();
  }

  void setKeep(int k) {
    if (!keepOptions.contains(k)) return;
    keep = k;
    _save();
  }

  void setFastDataOnly(bool v) {
    if (fastDataOnly == v) return;
    fastDataOnly = v;
    _save();
  }

  void _onRevisionChanged() {
    if (!supported || !hasFolder || mode != AutoBackupMode.workout) return;
    pendingRetry = true;
    _afterWorkout?.cancel();
    _afterWorkout = Timer(const Duration(seconds: 2), () => unawaited(run()));
  }

  bool get due {
    if (!hasFolder) return false;
    if (pendingRetry || isDirty) return true;
    final last = lastAt;
    final now = DateTime.now();
    return switch (mode) {
      AutoBackupMode.off => false,
      AutoBackupMode.workout => isDirty,
      AutoBackupMode.daily => last == null || DateTime(last.year, last.month, last.day) != DateTime(now.year, now.month, now.day),
      AutoBackupMode.weekly => last == null || now.difference(last) >= const Duration(days: 7),
    };
  }

  void onLeave() {
    _afterWorkout?.cancel();
    if (supported && due) unawaited(run());
  }

  void onResume() {
    if (!supported || !hasFolder) return;
    unawaited(pull());
    if (pendingRetry || due) unawaited(run());
  }

  Future<bool> run({bool force = false}) async {
    if (!supported || !hasFolder || running) return false;
    _afterWorkout?.cancel();
    final revAtStart = Store.instance.revision;
    running = true;
    notifyListeners();
    var ok = false;
    try {
      ok = await _write(force);
    } catch (e) {
      debugPrint('AutoBackup failed: $e');
    }
    running = false;
    failed = !ok;
    if (ok) {
      _syncedRevision = revAtStart;
      pendingRetry = Store.instance.revision > _syncedRevision;
    } else {
      pendingRetry = true;
    }
    _save();
    if (ok && pendingRetry) {
      _afterWorkout = Timer(const Duration(seconds: 2), () => unawaited(run()));
    }
    return ok;
  }

  Future<bool> _write(bool force) async {
    final snapshot = Store.finite(fit.toJson()) as Map<String, dynamic>;
    final crc = getCrc32(utf8.encode(jsonEncode(snapshot)));
    if (!force && crc == _lastCrc && lastAt != null) {
      lastAt = DateTime.now();
      return true;
    }
    final useFast = fastDataOnly && !force;
    final Uint8List zip;
    if (useFast) {
      zip = await buildFastDataBackupZip(snapshot);
      if (!looksLikeZip(zip)) return false;
    } else {
      zip = await buildBackupZip();
      if (!isValidBackupZip(zip)) return false;
    }
    final now = DateTime.now();
    final name = useFast ? 'fitmane-fast-$device.zip' : syncName(device, now);
    final tmp = File('${(await getTemporaryDirectory()).path}/$name');
    await tmp.writeAsBytes(zip, flush: true);
    try {
      if (useFast) {
        final docUri = await _channel.invokeMethod<String>('writeOverwrite', {
          'uri': folderUri,
          'path': tmp.path,
          'name': name,
          if (_fastDocUri.isNotEmpty) 'docUri': _fastDocUri,
        });
        if (docUri == null || docUri.isEmpty) return false;
        _fastDocUri = docUri;
      } else {
        final saved = await _channel.invokeMethod<bool>('write', {
              'uri': folderUri,
              'path': tmp.path,
              'name': name,
              'prefix': '$prefix$device-',
              'keep': keep,
            }) ??
            false;
        if (!saved) return false;
      }
    } finally {
      try {
        await tmp.delete();
      } catch (_) {}
    }
    lastAt = now;
    _lastCrc = crc;
    return true;
  }

  Future<int> pull() async {
    if (!supported || !hasFolder || pulling) return 0;
    pulling = true;
    notifyListeners();
    var merged = 0;
    try {
      final names = await _channel.invokeListMethod<String>('list', {'uri': folderUri, 'prefix': prefix}) ?? const [];
      final newest = newestByDevice(names, self: device);
      for (final f in newest.values) {
        final seen = _pulled[f.device] ?? 0;
        if (f.at.millisecondsSinceEpoch <= seen) continue;
        final tmp = File('${(await getTemporaryDirectory()).path}/pull-${f.name}');
        try {
          final ok = await _channel.invokeMethod<bool>('read', {'uri': folderUri, 'name': f.name, 'path': tmp.path}) ?? false;
          if (!ok) continue;
          final last = lastAt;
          final result = await mergeBackupZip(await tmp.readAsBytes(), incomingNewer: last == null || f.at.isAfter(last));
          if (result == null) continue;
          _pulled[f.device] = f.at.millisecondsSinceEpoch;
          if (result) merged++;
        } finally {
          try {
            await tmp.delete();
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('AutoBackup pull failed: $e');
    }
    pulling = false;
    if (merged > 0 || pulledAt == null) {
      pulledAt = DateTime.now();
      pulledCount = merged;
    }
    _save();
    return merged;
  }

}
