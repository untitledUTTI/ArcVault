import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../core/ai_inline_revision.dart';
import '../core/arc_typography.dart';
import '../models/archive_models.dart';
import '../theme/arc_theme.dart';

class AiInlineAuraPalette {
  const AiInlineAuraPalette({
    required this.mode,
    required this.borderStops,
    required this.noiseBase,
    required this.noiseAccent,
    required this.particleColor,
    required this.markOriginalBg,
    required this.markOriginalBorder,
    required this.markRevisedBg,
    required this.markRevisedBorder,
    required this.scrimBg,
  });

  final String mode; // 'classic-rainbow' | 'themed'
  final List<Color> borderStops;
  final Color noiseBase;
  final Color noiseAccent;
  final Color particleColor;
  final Color markOriginalBg;
  final Color markOriginalBorder;
  final Color markRevisedBg;
  final Color markRevisedBorder;
  final Color scrimBg;
}

AiInlineAuraPalette resolveInlineAuraPalette(
  MobileThemeId theme,
  MonetSettingsModel? monet,
) {
  switch (theme) {
    case MobileThemeId.light:
      return const AiInlineAuraPalette(
        mode: 'classic-rainbow',
        borderStops: [
          Color(0xFF3B5BDB),
          Color(0xFF4F46E5),
          Color(0xFFD97706),
          Color(0xFF0EA5E9),
        ],
        noiseBase: Color(0xFF3B5BDB),
        noiseAccent: Color(0xFF4F46E5),
        particleColor: Color(0x333B5BDB),
        markOriginalBg: Color(0x29D97706),
        markOriginalBorder: Color(0xFFD97706),
        markRevisedBg: Color(0x243B5BDB),
        markRevisedBorder: Color(0xFF3B5BDB),
        scrimBg: Color(0xFFFFFFFF),
      );
    case MobileThemeId.dark:
      return const AiInlineAuraPalette(
        mode: 'classic-rainbow',
        borderStops: [
          Color(0xFF60A5FA),
          Color(0xFF818CF8),
          Color(0xFFFBBF24),
          Color(0xFF38BDF8),
        ],
        noiseBase: Color(0xFF60A5FA),
        noiseAccent: Color(0xFF818CF8),
        particleColor: Color(0x3360A5FA),
        markOriginalBg: Color(0x2EFBBF24),
        markOriginalBorder: Color(0xFFFBBF24),
        markRevisedBg: Color(0x3360A5FA),
        markRevisedBorder: Color(0xFF60A5FA),
        scrimBg: Color(0xFF1A222E),
      );
    case MobileThemeId.paper:
      return const AiInlineAuraPalette(
        mode: 'themed',
        borderStops: [
          Color(0xFF8C5A2B),
          Color(0xFFB47843),
          Color(0xFFD99B52),
          Color(0xFF6B8F71),
        ],
        noiseBase: Color(0xFF8C5A2B),
        noiseAccent: Color(0xFFB47843),
        particleColor: Color(0x338C5A2B),
        markOriginalBg: Color(0x2EB47843),
        markOriginalBorder: Color(0xFFB47843),
        markRevisedBg: Color(0x2E6B8F71),
        markRevisedBorder: Color(0xFF6B8F71),
        scrimBg: Color(0xFFFFFDF7),
      );
    case MobileThemeId.m3Expressive:
      final seed = monet != null
          ? ArcThemeTokens.parseHex(monet.seedColor, const Color(0xFF6750A4))
          : const Color(0xFF6750A4);
      final isDark = monet?.isDark ?? false;
      return AiInlineAuraPalette(
        mode: 'themed',
        borderStops: [
          seed,
          const Color(0xFF7D5260),
          const Color(0xFF9B5DE5),
          const Color(0xFF38BDF8),
        ],
        noiseBase: seed,
        noiseAccent: const Color(0xFF7D5260),
        particleColor: seed.withValues(alpha: 0.2),
        markOriginalBg: const Color(0x29D97706),
        markOriginalBorder: const Color(0xFFD97706),
        markRevisedBg: seed.withValues(alpha: 0.18),
        markRevisedBorder: seed,
        scrimBg: isDark ? const Color(0xFF1D1629) : const Color(0xFFFFFFFF),
      );
  }
}

class AiInlineRevisionCard extends StatefulWidget {
  const AiInlineRevisionCard({
    super.key,
    required this.theme,
    this.monet,
    required this.typography,
    required this.isZh,
    required this.phase,
    required this.stage,
    required this.originalContainerText,
    this.result,
    required this.shouldAutoDemo,
    this.onAutoDemoFinished,
    required this.onConfirmReplace,
    required this.onRegenerate,
    required this.onDiscard,
    this.onHaptic,
  });

  final MobileThemeId theme;
  final MonetSettingsModel? monet;
  final TypographySettingsModel typography;
  final bool isZh;
  final String phase; // 'generating' | 'ready'
  final InlineRevisionStage stage;
  final String originalContainerText;
  final AiInlineRevisionResult? result;
  final bool shouldAutoDemo;
  final VoidCallback? onAutoDemoFinished;
  final VoidCallback onConfirmReplace;
  final VoidCallback onRegenerate;
  final VoidCallback onDiscard;
  final ValueChanged<HapticPattern>? onHaptic;

  @override
  State<AiInlineRevisionCard> createState() => _AiInlineRevisionCardState();
}

class _AiInlineRevisionCardState extends State<AiInlineRevisionCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slideCtrl;
  double _slideProgress = 0.0;
  bool _isDragging = false;
  double _lastMeasuredWidth = 0;
  double _cachedPaneHeight = 48;

  @override
  void initState() {
    super.initState();
    _slideCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
    )..addListener(() {
        if (!_isDragging && mounted) {
          setState(() => _slideProgress = _slideCtrl.value);
        }
      });
    _syncPhaseState();
  }

  @override
  void didUpdateWidget(covariant AiInlineRevisionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase || oldWidget.result != widget.result) {
      _lastMeasuredWidth = 0;
      _syncPhaseState();
    }
  }

  void _syncPhaseState() {
    if (widget.phase == 'ready' && widget.result != null) {
      _slideCtrl.value = 1.0;
      _slideProgress = 1.0;
      if (widget.shouldAutoDemo) {
        widget.onAutoDemoFinished?.call();
      }
      widget.onHaptic?.call(HapticPattern.success);
    } else {
      _slideCtrl.value = 0.0;
      _slideProgress = 0.0;
    }
  }

  void _measureTextHeight(double maxWidth, TextStyle style) {
    final contentWidth = math.max(80.0, maxWidth - 28);
    if ((_lastMeasuredWidth - maxWidth).abs() < 1.0) {
      return;
    }
    _lastMeasuredWidth = maxWidth;

    final origText = widget.result?.originalContainerText ?? widget.originalContainerText;
    final aiText = widget.result?.revisedContainerText ?? '';

    double measure(String text) {
      if (text.isEmpty) return 24.0;
      final tp = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: contentWidth);
      return tp.height + 6;
    }

    _cachedPaneHeight = math.max(40.0, math.max(measure(origText), measure(aiText)));
  }

  @override
  void dispose() {
    _slideCtrl.dispose();
    super.dispose();
  }

  TextSpan _buildHighlightedSpan(
    String text,
    List<RelativeHighlightSpan> spans,
    TextStyle baseStyle,
    Color bg,
  ) {
    if (text.isEmpty) return TextSpan(text: '\u200B', style: baseStyle);
    if (spans.isEmpty) return TextSpan(text: text, style: baseStyle);

    final sorted = spans
        .map((s) => RelativeHighlightSpan(
              start: s.start.clamp(0, text.length),
              end: s.end.clamp(0, text.length),
            ))
        .where((s) => s.end > s.start)
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    final children = <InlineSpan>[];
    var cursor = 0;
    for (final sp in sorted) {
      if (sp.start > cursor) {
        children.add(TextSpan(text: text.substring(cursor, sp.start), style: baseStyle));
      }
      final segStart = math.max(cursor, sp.start);
      if (sp.end > segStart) {
        children.add(TextSpan(
          text: text.substring(segStart, sp.end),
          style: baseStyle.copyWith(backgroundColor: bg),
        ));
        cursor = sp.end;
      }
    }
    if (cursor < text.length) {
      children.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }
    return TextSpan(children: children);
  }

  String _stageText() {
    if (widget.isZh) {
      return switch (widget.stage) {
        InlineRevisionStage.skills => '正在加载已启用的 Skills...',
        InlineRevisionStage.phrasebank => '正在检索学术句库与拼句组合...',
        InlineRevisionStage.constraints => '正在核对选区批注与修订要求...',
        InlineRevisionStage.coherence => '正在检验上下文连贯性与一致性...',
      };
    }
    return switch (widget.stage) {
      InlineRevisionStage.skills => 'Applying enabled Skills...',
      InlineRevisionStage.phrasebank => 'Searching Academic Phrasebank...',
      InlineRevisionStage.constraints => 'Checking annotation constraints...',
      InlineRevisionStage.coherence => 'Verifying context coherence...',
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<ArcThemeTokens>()!;
    final palette = resolveInlineAuraPalette(widget.theme, widget.monet);
    final editorStyle = ArcTypography.resolveEditorTextStyle(
      widget.typography,
      baseStyle: TextStyle(color: t.textPrimary),
    );
    final res = widget.result;
    final inAi = _slideProgress >= 0.5;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 340.0;
        _measureTextHeight(maxW, editorStyle);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: widget.phase == 'ready'
              ? (_) => _isDragging = true
              : null,
          onHorizontalDragUpdate: widget.phase == 'ready'
              ? (details) {
                  final vpW = math.max(120.0, maxW - 28);
                  setState(() {
                    _slideProgress =
                        (_slideProgress - details.delta.dx / vpW).clamp(0.0, 1.0);
                    _slideCtrl.value = _slideProgress;
                  });
                }
              : null,
          onHorizontalDragEnd: widget.phase == 'ready'
              ? (_) {
                  _isDragging = false;
                  final target = _slideProgress >= 0.45 ? 1.0 : 0.0;
                  widget.onHaptic?.call(HapticPattern.light);
                  _slideCtrl.animateTo(target, curve: Curves.easeOut);
                }
              : null,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: t.bgElevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: t.borderStrong),
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: t.accent, width: 3),
                ),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Plain Header
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.sparkles, size: 13, color: t.accent),
                          const SizedBox(width: 6),
                          if (widget.phase == 'generating')
                            Text(
                              _stageText(),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: t.textPrimary,
                              ),
                            )
                          else
                            Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: t.bgSubtle,
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(color: t.borderSubtle),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _PlainTabButton(
                                    label: widget.isZh ? '原文' : 'Original',
                                    active: !inAi,
                                    accent: t.accent,
                                    accentText: t.accentText,
                                    textColor: t.textSecondary,
                                    onTap: () {
                                      widget.onHaptic?.call(HapticPattern.selection);
                                      _slideCtrl.animateTo(0.0, curve: Curves.easeOut);
                                    },
                                  ),
                                  _PlainTabButton(
                                    label: widget.isZh ? 'AI 修改' : 'AI Edit',
                                    active: inAi,
                                    accent: t.accent,
                                    accentText: t.accentText,
                                    textColor: t.textSecondary,
                                    onTap: () {
                                      widget.onHaptic?.call(HapticPattern.selection);
                                      _slideCtrl.animateTo(1.0, curve: Curves.easeOut);
                                    },
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      if (widget.phase == 'ready' && res != null)
                        Text(
                          [
                            res.phrasebankFallback
                                ? (widget.isZh ? '句库不适配，已自由发挥' : 'Free Compose')
                                : (widget.isZh ? '已结合学术句库' : 'Phrasebank Applied'),
                            if (res.appliedSkillNames.isNotEmpty)
                              'Skills ×${res.appliedSkillNames.length}',
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: res.phrasebankFallback
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: res.phrasebankFallback
                                ? Colors.amber.shade700
                                : t.textMuted,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Swipe Carousel (height = max(orig, ai))
                  ClipRect(
                    child: SizedBox(
                      height: _cachedPaneHeight,
                      child: LayoutBuilder(
                        builder: (ctx, vpConstraints) {
                          final vpW = vpConstraints.maxWidth;
                          return Stack(
                            children: [
                              Transform.translate(
                                offset: Offset(-_slideProgress * vpW, 0),
                                child: Opacity(
                                  opacity: _slideProgress > 0.985 ? 0.0 : 1.0,
                                  child: SizedBox(
                                    width: vpW,
                                    child: SelectableText.rich(
                                      _buildHighlightedSpan(
                                        res?.originalContainerText ??
                                            widget.originalContainerText,
                                        res?.originalHighlightSpans ?? const [],
                                        editorStyle,
                                        palette.markOriginalBg,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (widget.phase == 'ready' && res != null)
                                Transform.translate(
                                  offset: Offset((1.0 - _slideProgress) * vpW, 0),
                                  child: Opacity(
                                    opacity: _slideProgress > 0.015 ? 1.0 : 0.0,
                                    child: SizedBox(
                                      width: vpW,
                                      child: SelectableText.rich(
                                        _buildHighlightedSpan(
                                          res.revisedContainerText,
                                          res.revisedHighlightSpans,
                                          editorStyle,
                                          palette.markRevisedBg,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),

                  const SizedBox(height: 8),
                  Divider(height: 1, color: t.borderSubtle),
                  const SizedBox(height: 8),

                  // Plain Footer Actions
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      Text(
                        widget.phase == 'generating'
                            ? (widget.isZh ? '正在生成并检验连贯性...' : 'Generating & checking...')
                            : (widget.isZh ? '左右滑动切换对比' : 'Swipe left / right'),
                        style: TextStyle(fontSize: 11, color: t.textMuted),
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () {
                              widget.onHaptic?.call(HapticPattern.light);
                              widget.onDiscard();
                            },
                            icon: const Icon(LucideIcons.x, size: 12),
                            label: Text(
                              widget.isZh ? '放弃关闭' : 'Discard',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: widget.phase == 'generating'
                                ? null
                                : () {
                                    widget.onHaptic?.call(HapticPattern.medium);
                                    widget.onRegenerate();
                                  },
                            icon: const Icon(LucideIcons.rotateCw, size: 12),
                            label: Text(
                              widget.isZh ? '重新生成' : 'Regenerate',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: (widget.phase != 'ready' || res == null)
                                ? null
                                : () {
                                    widget.onHaptic?.call(HapticPattern.success);
                                    widget.onConfirmReplace();
                                  },
                            icon: const Icon(LucideIcons.check, size: 12),
                            label: Text(
                              widget.isZh ? '确认替换' : 'Confirm Replace',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 11),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PlainTabButton extends StatelessWidget {
  const _PlainTabButton({
    required this.label,
    required this.active,
    required this.accent,
    required this.accentText,
    required this.textColor,
    required this.onTap,
  });

  final String label;
  final bool active;
  final Color accent;
  final Color accentText;
  final Color textColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: active ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: active ? accentText : textColor,
          ),
        ),
      ),
    );
  }
}
