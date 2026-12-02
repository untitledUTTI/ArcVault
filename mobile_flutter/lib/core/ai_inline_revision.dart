import 'dart:convert';
import 'dart:math' as math;
import '../models/archive_models.dart';
import 'academic_engines.dart';
import 'phrasebank_data.dart';

enum InlineRevisionStage {
  skills,
  phrasebank,
  constraints,
  coherence,
}

class RelativeHighlightSpan {
  const RelativeHighlightSpan({required this.start, required this.end});

  final int start;
  final int end;
}

class PhrasebankCandidateBundle {
  const PhrasebankCandidateBundle({
    required this.matchedPhrases,
    required this.builderSentences,
    required this.everydayUpgrades,
    required this.isLikelyCompatible,
  });

  final List<String> matchedPhrases;
  final List<String> builderSentences;
  final List<String> everydayUpgrades;
  final bool isLikelyCompatible;
}

class AiInlineRevisionResult {
  const AiInlineRevisionResult({
    required this.originalTargetText,
    required this.revisedTargetText,
    required this.originalContainerText,
    required this.revisedContainerText,
    required this.originalHighlightSpans,
    required this.revisedHighlightSpans,
    required this.matchedAnnotationIds,
    required this.appliedSkillNames,
    required this.phrasebankUsed,
    required this.phrasebankFallback,
    required this.phrasebankReason,
    required this.coherencePassed,
    required this.coherenceNotes,
    required this.retriesUsed,
    required this.source,
  });

  final String originalTargetText;
  final String revisedTargetText;
  final String originalContainerText;
  final String revisedContainerText;
  final List<RelativeHighlightSpan> originalHighlightSpans;
  final List<RelativeHighlightSpan> revisedHighlightSpans;
  final List<String> matchedAnnotationIds;
  final List<String> appliedSkillNames;
  final bool phrasebankUsed;
  final bool phrasebankFallback;
  final String phrasebankReason;
  final bool coherencePassed;
  final List<String> coherenceNotes;
  final int retriesUsed;
  final String source;
}

List<AnnotationItem> collectOverlappingOpenAnnotations(
  List<AnnotationItem> annotations,
  int from,
  int to,
) {
  return annotations.where((ann) {
    if (ann.status != AnnotationStatus.open) return false;
    final aStart = math.min(ann.anchorStart, ann.anchorEnd);
    final aEnd = math.max(ann.anchorStart, ann.anchorEnd);
    if (aStart == aEnd) {
      return aStart >= from && aStart <= to;
    }
    return aStart < to && aEnd > from;
  }).toList();
}

bool _isPrimarilyChinese(String text) {
  final cjk = RegExp(r'[\u4e00-\u9fff]').allMatches(text).length;
  final latin = RegExp(r'[A-Za-z]').allMatches(text).length;
  return cjk > 0 && cjk >= latin * 0.4;
}

const Map<String, String> _everydayUpgrades = {
  'a lot of': 'considerable / substantial',
  'very big': 'substantial / pronounced',
  'good': 'effective / beneficial',
  'showed': 'demonstrated / revealed',
  'used': 'utilized / employed',
  'find out': 'ascertain / determine',
  'get rid of': 'eliminate / eradicate',
};

PhrasebankCandidateBundle gatherPhrasebankCandidates(
  String targetText,
  String contextText, {
  math.Random? random,
}) {
  final rng = random ?? math.Random();
  final combined = '$targetText\n$contextText'.toLowerCase();
  final matchedPhrases = <String>[];
  final buildersPool = <PhraseBuilderDef>[];

  for (final sec in PhrasebankData.sections) {
    for (final p in sec.phrases) {
      final words = p.en.toLowerCase().split(RegExp(r'\s+'));
      final hasOverlap = words.any((w) => w.length >= 5 && combined.contains(w));
      if (hasOverlap && !matchedPhrases.contains(p.en)) {
        matchedPhrases.add(p.en);
        if (matchedPhrases.length >= 6) break;
      }
    }
    for (final b in sec.builders) {
      buildersPool.add(b);
    }
  }

  if (matchedPhrases.isEmpty) {
    for (final sec in PhrasebankData.sections) {
      for (final p in sec.phrases.where((x) => x.isCore)) {
        matchedPhrases.add(p.en);
        if (matchedPhrases.length >= 4) break;
      }
      if (matchedPhrases.length >= 4) break;
    }
  }

  final builderSentences = <String>[];
  final copyBuilders = List<PhraseBuilderDef>.from(buildersPool);
  for (var i = 0; i < 3 && copyBuilders.isNotEmpty; i++) {
    final b = copyBuilders.removeAt(rng.nextInt(copyBuilders.length));
    final indices = b.columns
        .map((c) => c.options.isEmpty ? 0 : rng.nextInt(c.options.length))
        .toList();
    final assembled = b.assemble(indices);
    if (assembled.isNotEmpty && !builderSentences.contains(assembled)) {
      builderSentences.add(assembled);
    }
  }

  final upgrades = <String>[];
  for (final entry in _everydayUpgrades.entries) {
    if (targetText.toLowerCase().contains(entry.key)) {
      upgrades.add('${entry.key} -> ${entry.value}');
    }
  }

  final hasLatin = RegExp(r'[A-Za-z]{2,}').hasMatch(targetText);
  final singleShortToken =
      targetText.trim().split(RegExp(r'\s+')).length <= 1 && targetText.trim().length <= 12;
  final isLikelyCompatible =
      !_isPrimarilyChinese(targetText) && hasLatin && (!singleShortToken || upgrades.isNotEmpty);

  return PhrasebankCandidateBundle(
    matchedPhrases: matchedPhrases,
    builderSentences: builderSentences,
    everydayUpgrades: upgrades,
    isLikelyCompatible: isLikelyCompatible,
  );
}

String _buildAnnotationConstraintsBlock(List<AnnotationItem> anns) {
  if (anns.isEmpty) return '无重合批注或修订。';
  final buf = StringBuffer();
  for (var i = 0; i < anns.length; i++) {
    final ann = anns[i];
    final kind = ann.type == AnnotationType.comment
        ? '批注 (Comment)'
        : '修订 (${ann.revisionKind?.name ?? 'replace'})';
    buf.writeln('[强制约束 #${i + 1}] $kind · 作者: ${ann.author}');
    buf.writeln('- 锚定原文片段: "${ann.originalText}"');
    if ((ann.commentText ?? '').trim().isNotEmpty) {
      buf.writeln('- 批注要求: ${ann.commentText!.trim()}');
    }
    if (ann.suggestedText != null) {
      buf.writeln(
        ann.revisionKind == RevisionKind.delete
            ? '- 修订要求: 删除 "${ann.originalText}"'
            : '- 修订建议改为: "${ann.suggestedText}"',
      );
    }
    if (ann.replies.isNotEmpty) {
      for (final r in ann.replies) {
        buf.writeln('  * ${r.author}: ${r.text}');
      }
    }
    buf.writeln();
  }
  return buf.toString();
}

({bool passed, List<String> notes}) _checkDeterministicCoherence({
  required String fullOriginalText,
  required int targetFrom,
  required int targetTo,
  required String originalTargetText,
  required String candidateTargetText,
  required List<CitationSidecarEntry> citationsSidecar,
  required bool isZhLocale,
}) {
  final notes = <String>[];
  if (candidateTargetText.trim().isEmpty) {
    notes.add(isZhLocale ? '生成文本为空。' : 'Generated text is empty.');
    return (passed: false, notes: notes);
  }

  for (final m in RegExp(r'\[@(?:zotero|endnote):\d{3}\]').allMatches(originalTargetText)) {
    final tok = m.group(0)!;
    if (!candidateTargetText.contains(tok)) {
      notes.add(isZhLocale ? '缺少原文献占位符 $tok' : 'Missing citation placeholder $tok');
    }
  }

  for (final m in RegExp(r'\\(?:cite|ref|eqref|label)\{[^}]+\}').allMatches(originalTargetText)) {
    final tok = m.group(0)!;
    if (!candidateTargetText.contains(tok)) {
      notes.add(isZhLocale ? '缺少原 LaTeX 引用标记 $tok' : 'Missing LaTeX reference $tok');
    }
  }

  final stripped = candidateTargetText.replaceAll(RegExp(r'\$\$[\s\S]*?\$\$'), '');
  final singleDollars = RegExp(r'(?<!\\)\$').allMatches(stripped).length;
  if (singleDollars.isOdd) {
    notes.add(isZhLocale ? r'修改后行内公式定界符 $ 未成对闭合。' : r'Unbalanced inline math $ delimiters.');
  }

  final baseline = ConsistencyChecker.runCheck(fullOriginalText, citationsSidecar: citationsSidecar);
  final spliced = fullOriginalText.substring(0, targetFrom) +
      candidateTargetText +
      fullOriginalText.substring(targetTo);
  final next = ConsistencyChecker.runCheck(spliced, citationsSidecar: citationsSidecar);
  final baseKeys = baseline.map((i) => '${i.category}:${i.title}').toSet();
  for (final issue in next) {
    if (issue.severity == 'error' && !baseKeys.contains('${issue.category}:${issue.title}')) {
      notes.add('${issue.title}: ${issue.detail}');
    }
  }

  return (passed: notes.isEmpty, notes: notes);
}

({String revisedText, bool usedPhrasebank, String phrasebankReason}) _parseJsonAiResponse(
  String raw,
  bool fallbackUsedPb,
) {
  final cleaned = raw.trim();
  final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```', caseSensitive: false).firstMatch(cleaned);
  final jsonCandidate = fence != null ? fence.group(1)!.trim() : cleaned;
  final firstBrace = jsonCandidate.indexOf('{');
  final lastBrace = jsonCandidate.lastIndexOf('}');
  if (firstBrace >= 0 && lastBrace > firstBrace) {
    try {
      final map = jsonDecode(jsonCandidate.substring(firstBrace, lastBrace + 1))
          as Map<String, dynamic>;
      final txt = map['revisedText']?.toString().trim() ?? '';
      if (txt.isNotEmpty) {
        return (
          revisedText: txt,
          usedPhrasebank: map['usedPhrasebank'] is bool
              ? map['usedPhrasebank'] as bool
              : fallbackUsedPb,
          phrasebankReason: map['phrasebankReason']?.toString().trim() ?? '',
        );
      }
    } catch (_) {
      // fall through
    }
  }
  return (revisedText: cleaned, usedPhrasebank: fallbackUsedPb, phrasebankReason: '');
}

({List<RelativeHighlightSpan> origSpans, List<RelativeHighlightSpan> revSpans})
    _computeHighlightSpans({
  required int targetOffsetInContainer,
  required String originalTargetText,
  required String revisedTargetText,
  required bool isSubParagraphSelection,
}) {
  if (isSubParagraphSelection) {
    return (
      origSpans: [
        RelativeHighlightSpan(
          start: targetOffsetInContainer,
          end: targetOffsetInContainer + originalTargetText.length,
        ),
      ],
      revSpans: [
        RelativeHighlightSpan(
          start: targetOffsetInContainer,
          end: targetOffsetInContainer + revisedTargetText.length,
        ),
      ],
    );
  }

  // Find longest common prefix and suffix to highlight changed core cleanly
  var prefix = 0;
  final minLen = math.min(originalTargetText.length, revisedTargetText.length);
  while (prefix < minLen && originalTargetText[prefix] == revisedTargetText[prefix]) {
    prefix++;
  }
  var origEnd = originalTargetText.length;
  var revEnd = revisedTargetText.length;
  while (origEnd > prefix &&
      revEnd > prefix &&
      originalTargetText[origEnd - 1] == revisedTargetText[revEnd - 1]) {
    origEnd--;
    revEnd--;
  }

  return (
    origSpans: origEnd > prefix
        ? [
            RelativeHighlightSpan(
              start: targetOffsetInContainer + prefix,
              end: targetOffsetInContainer + origEnd,
            ),
          ]
        : const [],
    revSpans: revEnd > prefix
        ? [
            RelativeHighlightSpan(
              start: targetOffsetInContainer + prefix,
              end: targetOffsetInContainer + revEnd,
            ),
          ]
        : const [],
  );
}

({String revisedText, bool usedPhrasebank, String phrasebankReason})
    _buildOfflineFallbackRevision({
  required String originalTargetText,
  required List<AnnotationItem> overlappingAnns,
  required PhrasebankCandidateBundle pbCandidates,
  required List<AiSkillModel> appliedSkills,
  required bool isZhLocale,
}) {
  var nextText = originalTargetText;

  for (final ann in overlappingAnns) {
    if (ann.type == AnnotationType.revision) {
      if (ann.revisionKind == RevisionKind.delete &&
          ann.originalText.isNotEmpty &&
          nextText.contains(ann.originalText)) {
        nextText = nextText.replaceFirst(ann.originalText, '');
      } else if (ann.suggestedText != null &&
          ann.originalText.isNotEmpty &&
          nextText.contains(ann.originalText)) {
        nextText = nextText.replaceFirst(ann.originalText, ann.suggestedText!);
      }
    }
  }

  nextText = SkillRegistry.applyOfflineSkillsToText(nextText, appliedSkills);

  var usedPb = false;
  var reason = isZhLocale
      ? '当前语境/语种未适配内置英文学术句库句式，已自由优化。'
      : 'Academic Phrasebank frames did not fit this selection; composed freely.';

  if (pbCandidates.isLikelyCompatible) {
    for (final entry in _everydayUpgrades.entries) {
      final firstReplacement = entry.value.split('/').first.trim();
      final re = RegExp('\\b${RegExp.escape(entry.key)}\\b', caseSensitive: false);
      if (re.hasMatch(nextText)) {
        nextText = nextText.replaceAll(re, firstReplacement);
        usedPb = true;
        reason = isZhLocale
            ? '已结合内置学术句库词汇进行学术化替换。'
            : 'Applied Academic Phrasebank vocabulary upgrade.';
      }
    }
  }

  nextText = nextText.replaceAll(RegExp(r'[ \t]{2,}'), ' ').trim();
  if (nextText.isEmpty) nextText = originalTargetText;

  return (revisedText: nextText, usedPhrasebank: usedPb, phrasebankReason: reason);
}

Future<AiInlineRevisionResult> runAiInlineRevisionPipeline({
  required String fullText,
  required int targetFrom,
  required int targetTo,
  required int containerFrom,
  required int containerTo,
  required bool isSubParagraphSelection,
  required EditorFormat format,
  required AppSettingsModel settings,
  required AiPrivacyPolicy policy,
  required List<AnnotationItem> annotations,
  List<CitationSidecarEntry> citationsSidecar = const [],
  String userInstruction = '',
  void Function(InlineRevisionStage stage)? onStageChange,
  math.Random? random,
}) async {
  final isZhLocale = settings.locale.isZh;
  final originalTargetText = fullText.substring(targetFrom, targetTo);
  final originalContainerText = fullText.substring(containerFrom, containerTo);
  final targetOffsetInContainer = math.max(0, targetFrom - containerFrom);

  final beforeContext = fullText.substring(math.max(0, targetFrom - 420), targetFrom);
  final afterContext =
      fullText.substring(targetTo, math.min(fullText.length, targetTo + 420));

  onStageChange?.call(InlineRevisionStage.skills);
  final appliedSkills = SkillRegistry.enabledSkills(settings.skills);

  onStageChange?.call(InlineRevisionStage.phrasebank);
  final pbCandidates = gatherPhrasebankCandidates(
    originalTargetText,
    '$beforeContext\n$afterContext',
    random: random,
  );

  onStageChange?.call(InlineRevisionStage.constraints);
  final overlappingAnns =
      collectOverlappingOpenAnnotations(annotations, targetFrom, targetTo);
  final matchedAnnotationIds = overlappingAnns.map((a) => a.id).toList();
  final constraintsBlock = _buildAnnotationConstraintsBlock(overlappingAnns);

  final systemPrompt = [
    'You are ArcVault (文溯) Academic Precision Editor performing an inline replacement.',
    'Document format: ${format.name.toUpperCase()}. Preserve language, citations, and LaTeX math.',
    '1. Strictly follow every enabled Skill instruction attached.',
    '2. Evaluate the provided Built-in Academic Phrasebank words/frames and randomized PhraseBuilder sentences; adopt if suitable (`"usedPhrasebank": true`), otherwise abandon and compose freely (`"usedPhrasebank": false`) with `phrasebankReason`.',
    '3. Meticulously satisfy every overlapping open annotation/revision requirement.',
    '4. Ensure seamless coherence with preceding and following context.',
    '5. Output ONLY JSON: {"revisedText":"...","usedPhrasebank":true|false,"phrasebankReason":"..."}',
  ].join('\n');

  String buildUserPrompt([List<String>? retryFeedback]) {
    final buf = StringBuffer()
      ..writeln('[前文上下文]\n${beforeContext.isEmpty ? '(开头)' : beforeContext}')
      ..writeln('\n[待修改选中原文]\n$originalTargetText')
      ..writeln('\n[后文上下文]\n${afterContext.isEmpty ? '(结尾)' : afterContext}');
    if (userInstruction.trim().isNotEmpty) {
      buf.writeln('\n[用户微调要求]\n${userInstruction.trim()}');
    }
    buf.writeln(
      '\n[内置学术句库与随机拼句候选]\n- 匹配句式: ${pbCandidates.matchedPhrases.join(' | ')}\n- 随机拼句骨架: ${pbCandidates.builderSentences.join(' | ')}\n- 词汇升级: ${pbCandidates.everydayUpgrades.join(' | ')}',
    );
    buf.writeln('\n[批注与修订强约束]\n$constraintsBlock');
    if (retryFeedback != null && retryFeedback.isNotEmpty) {
      buf.writeln('\n[上轮检验未通过，请修复后重输出]\n- ${retryFeedback.join('\n- ')}');
    }
    return buf.toString();
  }

  var finalRevisedTarget = originalTargetText;
  var usedPhrasebank = false;
  var phrasebankReason = '';
  var appliedSkillNames = appliedSkills.map((s) => s.slug).toList();
  var source = 'offline-smart';
  var coherenceNotes = <String>[];
  var coherencePassed = true;
  var retriesUsed = 0;
  List<String>? retryFeedback;

  const maxRetries = 2;
  for (var attempt = 0; attempt <= maxRetries; attempt++) {
    final res = await AiGateway.callChat(
      settings: settings,
      policy: policy,
      systemPrompt: systemPrompt,
      userPrompt: buildUserPrompt(retryFeedback),
      fallback: () {
        final off = _buildOfflineFallbackRevision(
          originalTargetText: originalTargetText,
          overlappingAnns: overlappingAnns,
          pbCandidates: pbCandidates,
          appliedSkills: appliedSkills,
          isZhLocale: isZhLocale,
        );
        return jsonEncode({
          'revisedText': off.revisedText,
          'usedPhrasebank': off.usedPhrasebank,
          'phrasebankReason': off.phrasebankReason,
        });
      },
    );

    source = res.source;
    if (res.appliedSkillNames.isNotEmpty) {
      appliedSkillNames = res.appliedSkillNames;
    }

    final parsed = _parseJsonAiResponse(res.text, pbCandidates.isLikelyCompatible);
    finalRevisedTarget = parsed.revisedText;
    usedPhrasebank = parsed.usedPhrasebank;
    phrasebankReason = parsed.phrasebankReason.isNotEmpty
        ? parsed.phrasebankReason
        : (usedPhrasebank
            ? (isZhLocale ? '已参考内置学术句库句式优化表达。' : 'Adapted Academic Phrasebank patterns.')
            : (isZhLocale
                ? '当前语境不适合套用学术句库固定句式，AI 已自由发挥生成。'
                : 'Academic Phrasebank frames did not fit this selection; composed freely.'));

    onStageChange?.call(InlineRevisionStage.coherence);
    final det = _checkDeterministicCoherence(
      fullOriginalText: fullText,
      targetFrom: targetFrom,
      targetTo: targetTo,
      originalTargetText: originalTargetText,
      candidateTargetText: finalRevisedTarget,
      citationsSidecar: citationsSidecar,
      isZhLocale: isZhLocale,
    );

    coherenceNotes = det.notes;
    coherencePassed = det.passed;

    if (coherencePassed || source == 'offline-smart' || attempt == maxRetries) {
      retriesUsed = attempt;
      break;
    }

    retryFeedback = det.notes;
    retriesUsed = attempt + 1;
  }

  final revisedContainerText =
      originalContainerText.substring(0, targetOffsetInContainer) +
          finalRevisedTarget +
          originalContainerText.substring(
            targetOffsetInContainer + originalTargetText.length,
          );

  final hl = _computeHighlightSpans(
    targetOffsetInContainer: targetOffsetInContainer,
    originalTargetText: originalTargetText,
    revisedTargetText: finalRevisedTarget,
    isSubParagraphSelection: isSubParagraphSelection,
  );

  return AiInlineRevisionResult(
    originalTargetText: originalTargetText,
    revisedTargetText: finalRevisedTarget,
    originalContainerText: originalContainerText,
    revisedContainerText: revisedContainerText,
    originalHighlightSpans: hl.origSpans,
    revisedHighlightSpans: hl.revSpans,
    matchedAnnotationIds: matchedAnnotationIds,
    appliedSkillNames: appliedSkillNames,
    phrasebankUsed: usedPhrasebank,
    phrasebankFallback: !usedPhrasebank,
    phrasebankReason: phrasebankReason,
    coherencePassed: coherencePassed,
    coherenceNotes: coherenceNotes,
    retriesUsed: retriesUsed,
    source: source,
  );
}
