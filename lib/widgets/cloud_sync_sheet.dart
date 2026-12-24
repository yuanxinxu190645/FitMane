import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/extra_strings.dart';
import '../l10n/l10n.dart';
import '../services/ai_export.dart';
import '../services/auto_backup.dart';
import '../services/cloud_sync.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'dialogs.dart';
import 'glass.dart';
import 'liquid_notch.dart';
import 'ui_kit.dart';

void showCloudSyncSheet(BuildContext context) {
  showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _CloudSyncSheet(),
  );
}

/// Live compact sync-status capsule for Quick Log & Settings headers.
class SyncStatusPill extends StatelessWidget {
  const SyncStatusPill({super.key});

  String _formatLabel(UnifiedSyncState state, DateTime? lastAt) {
    switch (state) {
      case UnifiedSyncState.syncing:
        return ExtraStrings.syncPillSyncing;
      case UnifiedSyncState.pending:
        return ExtraStrings.syncPillPending;
      case UnifiedSyncState.failed:
        return ExtraStrings.syncPillFailed;
      case UnifiedSyncState.unconfigured:
        return ExtraStrings.syncPillUnconfigured;
      case UnifiedSyncState.synced:
        if (lastAt == null) return ExtraStrings.syncPillSyncedJustNow();
        final diff = DateTime.now().difference(lastAt);
        if (diff.inSeconds < 90) return ExtraStrings.syncPillSyncedJustNow();
        String p2(int n) => n.toString().padLeft(2, '0');
        return ExtraStrings.syncPillSyncedAt('${p2(lastAt.hour)}:${p2(lastAt.minute)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final merged = Listenable.merge([
      CloudSyncService.instance,
      AutoBackup.instance,
      AiExportService.instance,
    ]);
    return AnimatedBuilder(
      animation: merged,
      builder: (context, _) {
        final gc = context.gc;
        final status = currentUnifiedSyncStatus();
        final (Color fg, Color bg, IconData icon) = switch (status.state) {
          UnifiedSyncState.syncing => (
              gc.info,
              gc.info.withValues(alpha: 0.14),
              PhosphorIconsRegular.clockCounterClockwise,
            ),
          UnifiedSyncState.pending => (
              gc.info,
              gc.info.withValues(alpha: 0.14),
              PhosphorIconsBold.lightning,
            ),
          UnifiedSyncState.failed => (
              gc.warn,
              gc.warn.withValues(alpha: 0.16),
              PhosphorIconsRegular.clockCounterClockwise,
            ),
          UnifiedSyncState.synced => (
              gc.sage,
              gc.sage.withValues(alpha: 0.15),
              PhosphorIconsBold.check,
            ),
          UnifiedSyncState.unconfigured => (
              gc.textSecondary,
              gc.bgRaised2,
              PhosphorIconsRegular.database,
            ),
        };

        return Pressable(
          scale: 0.95,
          onTap: () {
            HapticFeedback.selectionClick();
            if (status.state == UnifiedSyncState.pending ||
                status.state == UnifiedSyncState.failed) {
              triggerUnifiedSyncNow();
            } else {
              showCloudSyncSheet(context);
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(100),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 11.5, color: fg),
                const SizedBox(width: 5),
                Text(
                  _formatLabel(status.state, status.lastAt),
                  style: AppTheme.f(11, weight: FontWeight.w700, color: fg),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CloudSyncSheet extends StatefulWidget {
  const _CloudSyncSheet();

  @override
  State<_CloudSyncSheet> createState() => _CloudSyncSheetState();
}

class _CloudSyncSheetState extends State<_CloudSyncSheet> {
  late final TextEditingController _repoCtrl;
  late final TextEditingController _tokenCtrl;

  @override
  void initState() {
    super.initState();
    final svc = CloudSyncService.instance;
    _repoCtrl = TextEditingController(
      text: svc.repo.isNotEmpty ? svc.repo : kDefaultPrivateRepoName,
    );
    _tokenCtrl = TextEditingController(text: svc.token);
  }

  @override
  void dispose() {
    _repoCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  String _formatSyncTime(DateTime? dt) {
    if (dt == null) return ExtraStrings.aiCloudNeverSynced;
    String p2(int n) => n.toString().padLeft(2, '0');
    return ExtraStrings.aiCloudLastSynced(
      '${dt.month}/${dt.day} ${p2(dt.hour)}:${p2(dt.minute)}:${p2(dt.second)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: CloudSyncService.instance,
      builder: (context, _) {
        final gc = context.gc;
        final svc = CloudSyncService.instance;
        final connected = svc.isConfigured;

        return AppSheet(
          children: [
            SheetTitle(
              ExtraStrings.cloudSyncTitle,
              subtitle: ExtraStrings.cloudSyncSubtitle,
            ),
            const SizedBox(height: 12),
            if (!connected) ...[
              SoftCard(
                radius: 16,
                padding: const EdgeInsets.all(14),
                child: Text(
                  ExtraStrings.cloudSyncGuide,
                  style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textSecondary, height: 1.45),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                ExtraStrings.cloudSyncRepoLabel,
                style: AppTheme.f(12, weight: FontWeight.w700, color: gc.textSecondary),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: gc.bgRaised,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: TextField(
                  controller: _repoCtrl,
                  autocorrect: false,
                  style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.text),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                ExtraStrings.cloudSyncTokenLabel,
                style: AppTheme.f(12, weight: FontWeight.w700, color: gc.textSecondary),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: gc.bgRaised,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: TextField(
                  controller: _tokenCtrl,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.text),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    hintText: ExtraStrings.cloudSyncTokenHint,
                    hintStyle: AppTheme.f(12, weight: FontWeight.w500, color: gc.textTertiary),
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              if (svc.lastError.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  svc.lastError,
                  style: AppTheme.f(11.5, weight: FontWeight.w600, color: gc.warn),
                ),
              ],
              const SizedBox(height: 14),
              Pressable(
                scale: 0.98,
                onTap: svc.syncing
                    ? null
                    : () async {
                        HapticFeedback.mediumImpact();
                        final res = await svc.connectAndSync(
                          inputToken: _tokenCtrl.text,
                          inputRepo: _repoCtrl.text,
                        );
                        if (context.mounted) {
                          showNotchToast(
                            context,
                            res.message,
                            accent: res.ok ? gc.sage : gc.warn,
                          );
                        }
                      },
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: gc.ember,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    svc.syncing ? ExtraStrings.syncPillSyncing : ExtraStrings.cloudSyncConnectBtn,
                    style: AppTheme.f(14.5, weight: FontWeight.w800, color: gc.onEmber),
                  ),
                ),
              ),
            ] else ...[
              SoftCard(
                radius: 16,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(PhosphorIconsBold.check, size: 15, color: gc.sage),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            ExtraStrings.cloudSyncConnectedTo(svc.repo),
                            style: AppTheme.f(13.5, weight: FontWeight.w800, color: gc.text),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _formatSyncTime(svc.lastSyncAt),
                      style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textSecondary),
                    ),
                    if (svc.lastError.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        svc.lastError,
                        style: AppTheme.f(11.5, weight: FontWeight.w600, color: gc.warn),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Pressable(
                scale: 0.98,
                onTap: svc.syncing
                    ? null
                    : () async {
                        HapticFeedback.mediumImpact();
                        final ok = await svc.syncNow(force: true);
                        if (context.mounted) {
                          showNotchToast(
                            context,
                            ok ? ExtraStrings.syncPillSyncedJustNow() : svc.lastError,
                            accent: ok ? gc.sage : gc.warn,
                          );
                        }
                      },
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: gc.ember,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    svc.syncing ? ExtraStrings.syncPillSyncing : ExtraStrings.cloudSyncNowBtn,
                    style: AppTheme.f(14, weight: FontWeight.w800, color: gc.onEmber),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Pressable(
                      scale: 0.97,
                      onTap: svc.pulling
                          ? null
                          : () async {
                              HapticFeedback.selectionClick();
                              final res = await svc.pullFromCloud(merge: true);
                              if (context.mounted) {
                                showNotchToast(
                                  context,
                                  res.message,
                                  accent: res.ok ? gc.sage : gc.warn,
                                );
                              }
                            },
                      child: Container(
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: gc.bgRaised,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          ExtraStrings.cloudSyncPullMergeBtn,
                          style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.text),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Pressable(
                      scale: 0.97,
                      onTap: svc.pulling
                          ? null
                          : () async {
                              final yes = await askConfirm(
                                context,
                                title: ExtraStrings.cloudSyncPullOverwriteBtn,
                                body: ExtraStrings.cloudSyncPullOverwriteConfirm,
                                confirmLabel: ExtraStrings.cloudSyncPullOverwriteBtn,
                                danger: true,
                              );
                              if (!yes) return;
                              final res = await svc.pullFromCloud(merge: false);
                              if (context.mounted) {
                                showNotchToast(
                                  context,
                                  res.message,
                                  accent: res.ok ? gc.sage : gc.warn,
                                );
                              }
                            },
                      child: Container(
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: gc.bgRaised,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          ExtraStrings.cloudSyncPullOverwriteBtn,
                          style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.textSecondary),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SoftCard(
                radius: 16,
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => svc.setAutoSync(!svc.autoSync),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  ExtraStrings.cloudSyncAutoToggle,
                                  style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  ExtraStrings.cloudSyncAutoHint,
                                  style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.35),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          TinySwitch(on: svc.autoSync),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(height: 1, color: gc.border.withValues(alpha: 0.45)),
                    const SizedBox(height: 12),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => svc.setSyncAiMarkdown(!svc.syncAiMarkdown),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  ExtraStrings.cloudSyncMdToggle,
                                  style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  ExtraStrings.cloudSyncMdHint,
                                  style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.35),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          TinySwitch(on: svc.syncAiMarkdown),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Pressable(
                scale: 0.98,
                onTap: () async {
                  final yes = await askConfirm(
                    context,
                    title: ExtraStrings.cloudSyncDisconnect,
                    body: svc.repo,
                    confirmLabel: t.delete,
                    danger: true,
                  );
                  if (yes) svc.disconnect();
                },
                child: Container(
                  height: 38,
                  alignment: Alignment.center,
                  child: Text(
                    ExtraStrings.cloudSyncDisconnect,
                    style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.danger),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
