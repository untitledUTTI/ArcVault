import 'dart:math' as math;

import 'package:arcvault_mobile/core/academic_engines.dart';
import 'package:arcvault_mobile/core/ai_inline_revision.dart';
import 'package:arcvault_mobile/core/selection_scope.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:arcvault_mobile/widgets/ai_inline_revision_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AppSettingsModel defaults aiInlineRevisionEnabled to true and round-trips', () {
    const def = AppSettingsModel();
    expect(def.aiInlineRevisionEnabled, true);
    final decoded = AppSettingsModel.fromJson(def.toJson());
    expect(decoded.aiInlineRevisionEnabled, true);

    final disabled = def.copyWith(aiInlineRevisionEnabled: false);
    expect(AppSettingsModel.fromJson(disabled.toJson()).aiInlineRevisionEnabled, false);
  });

  test('selectionScope cycles word -> sentence -> paragraph -> H3 -> H2 -> H1 -> shrinkWord', () {
    const doc = '# Chapter 1\n\n## Section 1.1\n\n### Subsection 1.1.1\n\n'
        'This method achieves strong accuracy on benchmarks. Furthermore, it reduces latency.\n\n'
        'Second paragraph.\n\n## Section 1.2\nOther.';

    final wordStart = doc.indexOf('accuracy');
    final anchor = TextSpanRange(from: wordStart, to: wordStart + 'accuracy'.length);

    final s1 = inspectSelectionCycle(doc, anchor, anchor);
    expect(s1.currentLevel, SelectionGranularity.word);
    expect(s1.nextAction, SelectionCycleAction.expandSentence);
    expect(doc.substring(s1.nextRange.from, s1.nextRange.to),
        'This method achieves strong accuracy on benchmarks.');

    final s2 = inspectSelectionCycle(doc, anchor, s1.nextRange);
    expect(s2.currentLevel, SelectionGranularity.sentence);
    expect(s2.nextAction, SelectionCycleAction.expandParagraph);

    final s3 = inspectSelectionCycle(doc, anchor, s2.nextRange);
    expect(s3.currentLevel, SelectionGranularity.paragraph);
    expect(s3.nextAction, SelectionCycleAction.expandH3);

    final s4 = inspectSelectionCycle(doc, anchor, s3.nextRange);
    expect(s4.currentLevel, SelectionGranularity.heading3);
    expect(s4.nextAction, SelectionCycleAction.expandH2);

    final s5 = inspectSelectionCycle(doc, anchor, s4.nextRange);
    expect(s5.currentLevel, SelectionGranularity.heading2);
    expect(s5.nextAction, SelectionCycleAction.expandH1);

    final s6 = inspectSelectionCycle(doc, anchor, s5.nextRange);
    expect(s6.currentLevel, SelectionGranularity.heading1);
    expect(s6.nextAction, SelectionCycleAction.shrinkWord);
    expect(s6.nextRange, anchor);

    final s7 = inspectSelectionCycle(doc, anchor, s6.nextRange);
    expect(s7.nextAction, SelectionCycleAction.expandSentence);
  });

  test('aiInlineRevision pipeline runs skills, phrasebank, annotations & coherence checks', () async {
    const fullText = '# Methodology\n\n'
        'This method delves into a lot of data and achieves 92.5% accuracy.\n\n'
        'In conclusion, accuracy stays 92.5%.';
    const target = 'This method delves into a lot of data';
    final targetFrom = fullText.indexOf(target);
    final targetTo = targetFrom + target.length;
    final container = resolveContainerBlockRange(fullText, targetFrom, targetTo);
    expect(container.isSubParagraphSelection, true);

    final annotations = [
      AnnotationItem(
        id: 'rev_1',
        type: AnnotationType.revision,
        revisionKind: RevisionKind.replace,
        author: 'Reviewer',
        date: '2026-12-02',
        originalText: 'data',
        suggestedText: 'archival records',
        anchorStart: fullText.indexOf('data'),
        anchorEnd: fullText.indexOf('data') + 4,
        status: AnnotationStatus.open,
      ),
    ];

    final enabledSkills = SkillRegistry.builtinSkills
        .map((s) => s.slug == 'humanizer' ? s.copyWith(enabled: true) : s)
        .toList();

    final stages = <InlineRevisionStage>[];
    final res = await runAiInlineRevisionPipeline(
      fullText: fullText,
      targetFrom: targetFrom,
      targetTo: targetTo,
      containerFrom: container.containerFrom,
      containerTo: container.containerTo,
      isSubParagraphSelection: container.isSubParagraphSelection,
      format: EditorFormat.markdown,
      settings: AppSettingsModel(skills: enabledSkills),
      policy: AiPrivacyPolicy.cloudOrLocal,
      annotations: annotations,
      onStageChange: stages.add,
      random: math.Random(7),
    );

    expect(stages, [
      InlineRevisionStage.skills,
      InlineRevisionStage.phrasebank,
      InlineRevisionStage.constraints,
      InlineRevisionStage.coherence,
    ]);
    expect(res.appliedSkillNames, contains('humanizer'));
    expect(res.matchedAnnotationIds, ['rev_1']);
    expect(res.revisedTargetText, contains('archival records'));
    expect(res.phrasebankUsed, true);
    expect(res.coherencePassed, true);
  });

  test('resolveInlineAuraPalette adapts themes cleanly', () {
    expect(resolveInlineAuraPalette(MobileThemeId.light, null).mode, 'classic-rainbow');
    expect(resolveInlineAuraPalette(MobileThemeId.dark, null).mode, 'classic-rainbow');
    expect(resolveInlineAuraPalette(MobileThemeId.paper, null).mode, 'themed');
    expect(resolveInlineAuraPalette(MobileThemeId.m3Expressive, null).mode, 'themed');
  });
}
