import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/extra_strings.dart';
import '../l10n/l10n.dart';
import '../services/ai_coach.dart';
import '../services/plan_share.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_coach_config_sheet.dart';
import '../widgets/dialogs.dart';
import '../widgets/liquid_notch.dart';
import '../widgets/ui_kit.dart';
import 'plan_import_sheet.dart';

Future<void> openAiCoachScreen(BuildContext context) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const AiCoachScreen()),
  );
}

class AiCoachScreen extends StatefulWidget {
  const AiCoachScreen({super.key});

  @override
  State<AiCoachScreen> createState() => _AiCoachScreenState();
}

class _AiCoachScreenState extends State<AiCoachScreen> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final Set<String> _expandedReasoning = {};
  int _lastMsgCount = 0;

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send(String prompt) async {
    final text = prompt.trim();
    if (text.isEmpty) return;
    if (!AiCoachService.instance.hasValidProfile) {
      await showAiCoachConfigSheet(context);
      if (!AiCoachService.instance.hasValidProfile) return;
    }
    _inputCtrl.clear();
    HapticFeedback.selectionClick();
    _scrollToBottom();
    await AiCoachService.instance.sendMessage(text);
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Scaffold(
      backgroundColor: gc.bg,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: AiCoachService.instance,
          builder: (context, _) {
            final svc = AiCoachService.instance;
            final profile = svc.activeProfile;
            if (svc.messages.length != _lastMsgCount) {
              _lastMsgCount = svc.messages.length;
              _scrollToBottom();
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(context, gc, svc, profile),
                Expanded(
                  child: svc.messages.isEmpty
                      ? _emptyState(context, gc, svc)
                      : ListView.separated(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                          itemCount: svc.messages.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 12),
                          itemBuilder: (_, i) => _messageBubble(context, gc, svc.messages[i]),
                        ),
                ),
                if (!svc.hasValidProfile)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Pressable(
                      scale: 0.98,
                      onTap: () => showAiCoachConfigSheet(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: gc.accentSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Icon(PhosphorIconsBold.sparkle, size: 15, color: gc.accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                ExtraStrings.aiCoachNotConfigured,
                                style: AppTheme.f(13, weight: FontWeight.w700, color: gc.accent),
                              ),
                            ),
                            Icon(PhosphorIconsBold.caretRight, size: 13, color: gc.accent),
                          ],
                        ),
                      ),
                    ),
                  ),
                _inputBar(context, gc, svc),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    GymColors gc,
    AiCoachService svc,
    AiApiProfile? profile,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: gc.border.withValues(alpha: 0.45))),
      ),
      child: Row(
        children: [
          Pressable(
            scale: 0.92,
            onTap: () => Navigator.of(context).pop(),
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: gc.bgRaised,
                shape: BoxShape.circle,
              ),
              child: Icon(PhosphorIconsBold.caretLeft, size: 16, color: gc.text),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ExtraStrings.aiCoachTitle,
                  style: AppTheme.f(16, weight: FontWeight.w800, color: gc.text),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showAiCoachConfigSheet(context),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          profile != null && profile.isValid
                              ? '${profile.name} · ${profile.model}'
                              : ExtraStrings.aiCoachNotConfigured,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.f(11.5, weight: FontWeight.w600, color: gc.accent),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(PhosphorIconsBold.caretDown, size: 10, color: gc.accent),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (svc.messages.isNotEmpty)
            Pressable(
              scale: 0.92,
              onTap: () async {
                final yes = await askConfirm(
                  context,
                  title: ExtraStrings.aiCoachClearTitle,
                  body: ExtraStrings.aiCoachClearBody,
                  confirmLabel: t.delete,
                  danger: true,
                );
                if (yes) svc.clearChat();
              },
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: gc.bgRaised,
                  shape: BoxShape.circle,
                ),
                child: Icon(PhosphorIconsRegular.trash, size: 15, color: gc.textSecondary),
              ),
            ),
          const SizedBox(width: 6),
          Pressable(
            scale: 0.92,
            onTap: () => showAiCoachConfigSheet(context),
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: gc.bgRaised,
                shape: BoxShape.circle,
              ),
              child: Icon(PhosphorIconsRegular.gear, size: 16, color: gc.text),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(BuildContext context, GymColors gc, AiCoachService svc) {
    final quickPrompts = [
      (ExtraStrings.aiCoachQuick1Title, ExtraStrings.aiCoachQuick1Prompt, PhosphorIconsRegular.chartBar),
      (ExtraStrings.aiCoachQuick2Title, ExtraStrings.aiCoachQuick2Prompt, PhosphorIconsBold.lightning),
      (ExtraStrings.aiCoachQuick3Title, ExtraStrings.aiCoachQuick3Prompt, PhosphorIconsBold.trendUp),
      (ExtraStrings.aiCoachQuick4Title, ExtraStrings.aiCoachQuick4Prompt, PhosphorIconsRegular.scales),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: gc.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(PhosphorIconsBold.sparkle, size: 26, color: gc.accent),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            ExtraStrings.aiCoachEmptyTitle,
            textAlign: TextAlign.center,
            style: AppTheme.f(18, weight: FontWeight.w800, color: gc.text),
          ),
          const SizedBox(height: 6),
          Text(
            ExtraStrings.aiCoachEmptyHint,
            textAlign: TextAlign.center,
            style: AppTheme.f(13, weight: FontWeight.w500, color: gc.textSecondary, height: 1.45),
          ),
          const SizedBox(height: 22),
          for (final item in quickPrompts) ...[
            Pressable(
              scale: 0.985,
              onTap: () => _send(item.$2),
              child: SoftCard(
                radius: 16,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: gc.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(item.$3, size: 15, color: gc.accent),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        item.$1,
                        style: AppTheme.f(14, weight: FontWeight.w700, color: gc.text),
                      ),
                    ),
                    Icon(PhosphorIconsBold.caretRight, size: 13, color: gc.textTertiary),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  Widget _messageBubble(BuildContext context, GymColors gc, AiChatMessage msg) {
    final isUser = msg.role == 'user';
    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: gc.ember,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: Text(
            msg.content,
            style: AppTheme.f(14, weight: FontWeight.w600, color: gc.onEmber, height: 1.45),
          ),
        ),
      );
    }

    final hasPlan = msg.content.contains('{') && parsePlan(msg.content).isNotEmpty;
    final showReason = _expandedReasoning.contains(msg.id);

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.90),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        decoration: BoxDecoration(
          color: gc.bgRaised2,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomRight: Radius.circular(18),
            bottomLeft: Radius.circular(6),
          ),
          border: msg.isError ? Border.all(color: gc.warn.withValues(alpha: 0.5)) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (msg.modelLabel.isNotEmpty) ...[
              Text(
                msg.modelLabel,
                style: AppTheme.f(10.5, weight: FontWeight.w700, color: gc.accent),
              ),
              const SizedBox(height: 4),
            ],
            if (msg.reasoning.isNotEmpty) ...[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  if (showReason) {
                    _expandedReasoning.remove(msg.id);
                  } else {
                    _expandedReasoning.add(msg.id);
                  }
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: gc.bgRaised,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(PhosphorIconsRegular.sparkle, size: 11, color: gc.textSecondary),
                          const SizedBox(width: 5),
                          Text(
                            ExtraStrings.aiCoachReasoningTitle,
                            style: AppTheme.f(11, weight: FontWeight.w700, color: gc.textSecondary),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            showReason ? PhosphorIconsBold.caretUp : PhosphorIconsBold.caretDown,
                            size: 10,
                            color: gc.textTertiary,
                          ),
                        ],
                      ),
                      if (showReason) ...[
                        const SizedBox(height: 6),
                        SelectableText(
                          msg.reasoning,
                          style: AppTheme.f(12, weight: FontWeight.w400, color: gc.textSecondary, height: 1.45),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            SelectableText(
              msg.content.isEmpty ? '…' : msg.content,
              style: AppTheme.f(
                14,
                weight: FontWeight.w500,
                color: msg.isError ? gc.warn : gc.text,
                height: 1.5,
              ),
            ),
            if (msg.content.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Pressable(
                    scale: 0.95,
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: msg.content));
                      HapticFeedback.selectionClick();
                      showNotchToast(context, ExtraStrings.aiCoachCopiedToast);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: gc.bgRaised,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        ExtraStrings.aiCoachCopyReply,
                        style: AppTheme.f(11, weight: FontWeight.w600, color: gc.textSecondary),
                      ),
                    ),
                  ),
                  if (hasPlan)
                    Pressable(
                      scale: 0.95,
                      onTap: () => showPlanImportSheet(context, text: msg.content),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: gc.accentSoft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          ExtraStrings.aiCoachImportPlan,
                          style: AppTheme.f(11, weight: FontWeight.w700, color: gc.accent),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _inputBar(BuildContext context, GymColors gc, AiCoachService svc) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: gc.bg,
        border: Border(top: BorderSide(color: gc.border.withValues(alpha: 0.45))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: gc.bgRaised,
                borderRadius: BorderRadius.circular(20),
              ),
              child: TextField(
                controller: _inputCtrl,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (v) {
                  if (!svc.generating) _send(v);
                },
                style: AppTheme.f(14, weight: FontWeight.w500, color: gc.text),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  hintText: ExtraStrings.aiCoachInputHint,
                  hintStyle: AppTheme.f(13, weight: FontWeight.w500, color: gc.textTertiary),
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Pressable(
            scale: 0.94,
            onTap: () {
              if (svc.generating) {
                svc.cancelGeneration();
              } else {
                _send(_inputCtrl.text);
              }
            },
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: svc.generating ? gc.warn : gc.ember,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                svc.generating ? ExtraStrings.aiCoachStop : ExtraStrings.aiCoachSend,
                style: AppTheme.f(13.5, weight: FontWeight.w800, color: gc.onEmber),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
