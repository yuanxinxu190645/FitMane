import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/extra_strings.dart';
import '../l10n/l10n.dart';
import '../services/ai_coach.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'dialogs.dart';
import 'glass.dart';
import 'liquid_notch.dart';
import 'ui_kit.dart';

Future<void> showAiCoachConfigSheet(BuildContext context) {
  return showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _AiCoachConfigSheet(),
  );
}

class _AiCoachConfigSheet extends StatefulWidget {
  const _AiCoachConfigSheet();

  @override
  State<_AiCoachConfigSheet> createState() => _AiCoachConfigSheetState();
}

class _AiCoachConfigSheetState extends State<_AiCoachConfigSheet> {
  bool _editing = false;
  String? _editingId;
  String _presetId = 'deepseek';
  late final TextEditingController _nameCtrl = TextEditingController();
  late final TextEditingController _urlCtrl = TextEditingController();
  late final TextEditingController _keyCtrl = TextEditingController();
  late final TextEditingController _modelCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (AiCoachService.instance.profiles.isEmpty) {
      _startNewFromPreset(kAiProviderPresets.first);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  void _startNewFromPreset(AiProviderPreset preset) {
    setState(() {
      _editing = true;
      _editingId = null;
      _presetId = preset.id;
      _nameCtrl.text = preset.label;
      _urlCtrl.text = preset.baseUrl;
      _keyCtrl.text = '';
      _modelCtrl.text = preset.defaultModel;
    });
  }

  void _applyPreset(AiProviderPreset preset) {
    HapticFeedback.selectionClick();
    setState(() {
      _presetId = preset.id;
      if (_editingId == null || _nameCtrl.text.trim().isEmpty) {
        _nameCtrl.text = preset.label;
      }
      _urlCtrl.text = preset.baseUrl;
      if (preset.defaultModel.isNotEmpty) {
        _modelCtrl.text = preset.defaultModel;
      }
    });
  }

  void _startEdit(AiApiProfile p) {
    setState(() {
      _editing = true;
      _editingId = p.id;
      _presetId = p.presetId;
      _nameCtrl.text = p.name;
      _urlCtrl.text = p.baseUrl;
      _keyCtrl.text = p.apiKey;
      _modelCtrl.text = p.model;
    });
  }

  AiApiProfile _draftProfile() => AiApiProfile(
        id: _editingId ?? 'ai_${DateTime.now().millisecondsSinceEpoch}',
        name: _nameCtrl.text.trim().isEmpty ? 'AI' : _nameCtrl.text.trim(),
        baseUrl: _urlCtrl.text.trim(),
        apiKey: _keyCtrl.text.trim(),
        model: _modelCtrl.text.trim(),
        presetId: _presetId,
      );

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AiCoachService.instance,
      builder: (context, _) {
        final gc = context.gc;
        final svc = AiCoachService.instance;
        final currentPreset = kAiProviderPresets.firstWhere(
          (p) => p.id == _presetId,
          orElse: () => kAiProviderPresets.last,
        );

        return AppSheet(
          children: [
            SheetTitle(
              ExtraStrings.aiCoachConfigTitle,
              subtitle: ExtraStrings.aiCoachConfigSubtitle,
            ),
            const SizedBox(height: 12),
            if (!_editing) ...[
              for (final p in svc.profiles) ...[
                _profileTile(context, gc, svc, p),
                const SizedBox(height: 8),
              ],
              Pressable(
                scale: 0.98,
                onTap: () => _startNewFromPreset(kAiProviderPresets.first),
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: gc.ember,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(PhosphorIconsBold.plus, size: 14, color: gc.onEmber),
                      const SizedBox(width: 6),
                      Text(
                        ExtraStrings.aiCoachAddProfile,
                        style: AppTheme.f(14, weight: FontWeight.w800, color: gc.onEmber),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SoftCard(
                radius: 16,
                padding: const EdgeInsets.all(14),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => svc.setIncludeTrainingContext(!svc.includeTrainingContext),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ExtraStrings.aiCoachContextToggle,
                              style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              ExtraStrings.aiCoachContextHint,
                              style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.35),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      TinySwitch(on: svc.includeTrainingContext),
                    ],
                  ),
                ),
              ),
            ] else ...[
              Text(
                ExtraStrings.aiCoachPresetLabel,
                style: AppTheme.f(12, weight: FontWeight.w700, color: gc.textSecondary),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in kAiProviderPresets)
                    Pressable(
                      scale: 0.96,
                      onTap: () => _applyPreset(preset),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _presetId == preset.id ? gc.accentSoft : gc.bgRaised,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _presetId == preset.id
                                ? gc.accent.withValues(alpha: 0.5)
                                : Colors.transparent,
                          ),
                        ),
                        child: Text(
                          preset.label,
                          style: AppTheme.f(
                            12,
                            weight: FontWeight.w700,
                            color: _presetId == preset.id ? gc.accent : gc.textSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _field(gc, ExtraStrings.aiCoachNameLabel, _nameCtrl),
              const SizedBox(height: 10),
              _field(gc, ExtraStrings.aiCoachBaseUrlLabel, _urlCtrl),
              const SizedBox(height: 10),
              _field(
                gc,
                ExtraStrings.aiCoachKeyLabel,
                _keyCtrl,
                obscure: true,
                hint: ExtraStrings.aiCoachKeyHint,
              ),
              const SizedBox(height: 10),
              _field(
                gc,
                ExtraStrings.aiCoachModelLabel,
                _modelCtrl,
                hint: ExtraStrings.aiCoachModelHint,
              ),
              if (currentPreset.suggestedModels.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in currentPreset.suggestedModels)
                      Pressable(
                        scale: 0.96,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _modelCtrl.text = m);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: gc.bgRaised,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            m,
                            style: AppTheme.f(11, weight: FontWeight.w600, color: gc.textSecondary),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Pressable(
                      scale: 0.97,
                      onTap: svc.testing
                          ? null
                          : () async {
                              HapticFeedback.selectionClick();
                              final res = await svc.testProfile(_draftProfile());
                              if (context.mounted) {
                                showNotchToast(
                                  context,
                                  res.message,
                                  accent: res.ok ? gc.sage : gc.warn,
                                );
                              }
                            },
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: gc.bgRaised,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          svc.testing ? ExtraStrings.aiCoachTestingBtn : ExtraStrings.aiCoachTestBtn,
                          style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: Pressable(
                      scale: 0.97,
                      onTap: () {
                        final draft = _draftProfile();
                        if (!draft.isValid) {
                          showNotchToast(
                            context,
                            ExtraStrings.aiCoachKeyHint,
                            accent: gc.warn,
                          );
                          return;
                        }
                        HapticFeedback.mediumImpact();
                        svc.upsertProfile(draft, makeActive: true);
                        setState(() => _editing = false);
                      },
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: gc.ember,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          ExtraStrings.aiCoachSaveBtn,
                          style: AppTheme.f(14, weight: FontWeight.w800, color: gc.onEmber),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (svc.profiles.isNotEmpty) ...[
                const SizedBox(height: 8),
                Pressable(
                  scale: 0.98,
                  onTap: () => setState(() => _editing = false),
                  child: Container(
                    height: 36,
                    alignment: Alignment.center,
                    child: Text(
                      t.cancel,
                      style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.textSecondary),
                    ),
                  ),
                ),
              ],
            ],
          ],
        );
      },
    );
  }

  Widget _profileTile(
    BuildContext context,
    GymColors gc,
    AiCoachService svc,
    AiApiProfile p,
  ) {
    final active = svc.activeProfile?.id == p.id;
    return Pressable(
      scale: 0.985,
      onTap: () {
        HapticFeedback.selectionClick();
        svc.selectProfile(p.id);
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        decoration: BoxDecoration(
          color: active ? gc.accentSoft : gc.bgRaised,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? gc.accent.withValues(alpha: 0.45) : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Icon(
              active ? PhosphorIconsBold.check : PhosphorIconsRegular.sparkle,
              size: 15,
              color: active ? gc.accent : gc.textTertiary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.f(13.5, weight: FontWeight.w800, color: gc.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${p.model} · ${p.baseUrl}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.f(11, weight: FontWeight.w500, color: gc.textSecondary),
                  ),
                ],
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _startEdit(p),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(PhosphorIconsRegular.pencilSimple, size: 15, color: gc.textSecondary),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                final yes = await askConfirm(
                  context,
                  title: t.delete,
                  body: p.name,
                  confirmLabel: t.delete,
                  danger: true,
                );
                if (yes) svc.deleteProfile(p.id);
              },
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(PhosphorIconsRegular.trash, size: 15, color: gc.textTertiary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    GymColors gc,
    String label,
    TextEditingController ctrl, {
    bool obscure = false,
    String? hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTheme.f(12, weight: FontWeight.w700, color: gc.textSecondary),
        ),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: gc.bgRaised,
            borderRadius: BorderRadius.circular(14),
          ),
          child: TextField(
            controller: ctrl,
            obscureText: obscure,
            autocorrect: false,
            enableSuggestions: false,
            style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.text),
            decoration: InputDecoration(
              border: InputBorder.none,
              isDense: true,
              hintText: hint,
              hintStyle: AppTheme.f(12, weight: FontWeight.w500, color: gc.textTertiary),
              contentPadding: const EdgeInsets.symmetric(vertical: 11),
            ),
          ),
        ),
      ],
    );
  }
}
