import '../models/archive_models.dart';

enum SelectionGranularity {
  word,
  sentence,
  paragraph,
  heading4,
  heading3,
  heading2,
  heading1,
}

enum SelectionCycleAction {
  expandSentence,
  expandParagraph,
  expandH4,
  expandH3,
  expandH2,
  expandH1,
  shrinkWord,
}

class TextSpanRange {
  const TextSpanRange({required this.from, required this.to});

  final int from;
  final int to;

  int get length => to - from;

  @override
  bool operator ==(Object other) =>
      other is TextSpanRange && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

class HeadingSectionSpan {
  const HeadingSectionSpan({
    required this.level,
    required this.title,
    required this.from,
    required this.to,
  });

  final int level;
  final String title;
  final int from;
  final int to;
}

class SelectionCycleState {
  const SelectionCycleState({
    required this.currentLevel,
    required this.nextAction,
    required this.nextRange,
    required this.availableSteps,
  });

  final SelectionGranularity currentLevel;
  final SelectionCycleAction nextAction;
  final TextSpanRange nextRange;
  final List<SelectionGranularity> availableSteps;
}

class _LineMeta {
  const _LineMeta({
    required this.text,
    required this.from,
    required this.to,
    required this.headingLevel,
    required this.headingTitle,
  });

  final String text;
  final int from;
  final int to;
  final int? headingLevel;
  final String headingTitle;
}

List<_LineMeta> _splitLinesWithOffsets(String text) {
  final lines = <_LineMeta>[];
  final rawLines = text.split('\n');
  var offset = 0;
  var inFence = false;
  final mdHeadingRe = RegExp(r'^\s*(#{1,4})\s+(.+?)\s*$');
  final texHeadingRe = RegExp(
    r'^\s*\\(section|subsection|subsubsection|paragraph)\*?(?:\[[^\]]*\])?\{(.+?)\}\s*$',
  );

  for (final raw in rawLines) {
    final from = offset;
    final to = offset + raw.length;
    final trimmed = raw.trim();

    if (trimmed.startsWith('```') ||
        RegExp(r'^\\begin\{(?:verbatim|lstlisting|minted)\}').hasMatch(trimmed)) {
      inFence = !inFence;
    }

    int? headingLevel;
    var headingTitle = '';

    if (!inFence) {
      final mdMatch = mdHeadingRe.firstMatch(raw);
      if (mdMatch != null) {
        headingLevel = mdMatch.group(1)!.length;
        headingTitle = mdMatch.group(2)!;
      } else {
        final texMatch = texHeadingRe.firstMatch(raw);
        if (texMatch != null) {
          headingLevel = switch (texMatch.group(1)) {
            'section' => 1,
            'subsection' => 2,
            'subsubsection' => 3,
            _ => 4,
          };
          headingTitle = texMatch.group(2)!;
        }
      }
    }

    lines.add(_LineMeta(
      text: raw,
      from: from,
      to: to,
      headingLevel: headingLevel,
      headingTitle: headingTitle,
    ));
    offset = to + 1;
  }

  return lines;
}

TextSpanRange _clampRange(String text, TextSpanRange range) {
  final maxLen = text.length;
  final from = range.from.clamp(0, maxLen);
  final to = range.to.clamp(from, maxLen);
  return TextSpanRange(from: from, to: to);
}

TextSpanRange _trimWhitespace(String text, TextSpanRange range) {
  final clamped = _clampRange(text, range);
  var from = clamped.from;
  var to = clamped.to;
  final ws = RegExp(r'\s');
  while (from < to && ws.hasMatch(text[from])) {
    from++;
  }
  while (to > from && ws.hasMatch(text[to - 1])) {
    to--;
  }
  return TextSpanRange(from: from, to: to);
}

int _findLineIndexAt(List<_LineMeta> lines, int pos) {
  final safe = pos < 0 ? 0 : pos;
  for (var i = 0; i < lines.length; i++) {
    if (safe <= lines[i].to || i == lines.length - 1) {
      return i;
    }
  }
  return 0;
}

List<HeadingSectionSpan> parseHeadingSections(
  String text, {
  EditorFormat format = EditorFormat.markdown,
}) {
  final lines = _splitLinesWithOffsets(text);
  final headings = <HeadingSectionSpan>[];

  for (var i = 0; i < lines.length; i++) {
    final ln = lines[i];
    if (ln.headingLevel == null) continue;
    final lvl = ln.headingLevel!;
    var endIdx = lines.length - 1;
    for (var j = i + 1; j < lines.length; j++) {
      final nextLvl = lines[j].headingLevel;
      if (nextLvl != null && nextLvl <= lvl) {
        endIdx = j - 1;
        break;
      }
    }
    while (endIdx > i && lines[endIdx].text.trim().isEmpty) {
      endIdx--;
    }
    headings.add(HeadingSectionSpan(
      level: lvl,
      title: ln.headingTitle,
      from: ln.from,
      to: lines[endIdx].to,
    ));
  }
  return headings;
}

TextSpanRange getParagraphRange(String text, int from, int to) {
  if (text.isEmpty) return const TextSpanRange(from: 0, to: 0);
  final lines = _splitLinesWithOffsets(text);
  final clamped = _clampRange(text, TextSpanRange(from: from, to: to));
  final startLineIdx = _findLineIndexAt(lines, clamped.from);
  final endPos = clamped.to > clamped.from ? clamped.to - 1 : clamped.to;
  final endLineIdx = _findLineIndexAt(lines, endPos);

  if (startLineIdx == endLineIdx && lines[startLineIdx].headingLevel != null) {
    return _trimWhitespace(
      text,
      TextSpanRange(from: lines[startLineIdx].from, to: lines[startLineIdx].to),
    );
  }

  var s = startLineIdx;
  while (s > 0 && lines[s - 1].text.trim().isNotEmpty && lines[s - 1].headingLevel == null) {
    s--;
  }
  var e = endLineIdx;
  while (e < lines.length - 1 &&
      lines[e + 1].text.trim().isNotEmpty &&
      lines[e + 1].headingLevel == null) {
    e++;
  }
  return _trimWhitespace(text, TextSpanRange(from: lines[s].from, to: lines[e].to));
}

bool _isProtectedPeriod(String segment, int periodIdx) {
  final before = segment.substring(
    (periodIdx - 12).clamp(0, segment.length),
    periodIdx + 1,
  );
  final after = segment.substring(
    periodIdx + 1,
    (periodIdx + 4).clamp(0, segment.length),
  );
  if (periodIdx > 0 &&
      RegExp(r'\d').hasMatch(segment[periodIdx - 1]) &&
      RegExp(r'^\d').hasMatch(after)) {
    return true;
  }
  if (RegExp(
    r'(?:e\.g\.|i\.e\.|et al\.|Fig\.|Eq\.|Sec\.|Tab\.|Ref\.|No\.|Dr\.|Prof\.|vs\.)$',
    caseSensitive: false,
  ).hasMatch(before)) {
    return true;
  }
  return false;
}

List<TextSpanRange> _splitParagraphIntoSentences(String text, TextSpanRange para) {
  final slice = text.substring(para.from, para.to);
  if (slice.trim().isEmpty) return [para];

  final ranges = <TextSpanRange>[];
  var segStart = 0;
  var mathInline = false;

  for (var i = 0; i < slice.length; i++) {
    final ch = slice[i];
    if (ch == r'$' && (i == 0 || slice[i - 1] != r'\')) {
      mathInline = !mathInline;
      continue;
    }
    if (mathInline) continue;

    final isZhEnd = ch == '。' || ch == '！' || ch == '？' || ch == '；';
    final isEnEnd = (ch == '.' || ch == '!' || ch == '?') && !_isProtectedPeriod(slice, i);

    if (isZhEnd || isEnEnd) {
      var endIdx = i + 1;
      while (endIdx < slice.length && RegExp(r'''[”’"')\]\}》】]''').hasMatch(slice[endIdx])) {
        endIdx++;
      }
      if (isEnEnd &&
          endIdx < slice.length &&
          !RegExp(r'[\s\n\r]').hasMatch(slice[endIdx])) {
        continue;
      }
      final trimmed = _trimWhitespace(
        text,
        TextSpanRange(from: para.from + segStart, to: para.from + endIdx),
      );
      if (trimmed.to > trimmed.from) {
        ranges.add(trimmed);
      }
      segStart = endIdx;
      i = endIdx - 1;
    }
  }

  if (segStart < slice.length) {
    final tail = _trimWhitespace(
      text,
      TextSpanRange(from: para.from + segStart, to: para.to),
    );
    if (tail.to > tail.from) {
      ranges.add(tail);
    }
  }

  return ranges.isNotEmpty ? ranges : [para];
}

TextSpanRange getSentenceRange(String text, int from, int to) {
  final para = getParagraphRange(text, from, to);
  final clamped = _trimWhitespace(text, TextSpanRange(from: from, to: to));
  final sentences = _splitParagraphIntoSentences(text, para);
  final overlapping =
      sentences.where((s) => s.to > clamped.from && s.from < clamped.to).toList();
  if (overlapping.isNotEmpty) {
    return TextSpanRange(from: overlapping.first.from, to: overlapping.last.to);
  }
  for (final s in sentences) {
    if (clamped.from >= s.from && clamped.from <= s.to) {
      return s;
    }
  }
  return sentences.isNotEmpty ? sentences.first : para;
}

TextSpanRange getWordRange(String text, int pos) {
  if (text.isEmpty) return const TextSpanRange(from: 0, to: 0);
  final safePos = pos.clamp(0, text.length - 1);
  final para = getParagraphRange(text, safePos, safePos + 1);
  final slice = text.substring(para.from, para.to);
  final relPos = (safePos - para.from).clamp(0, slice.length - 1);

  final asciiWord = RegExp(r'[A-Za-z0-9_-]');
  if (asciiWord.hasMatch(slice[relPos])) {
    var l = relPos;
    var r = relPos + 1;
    while (l > 0 && asciiWord.hasMatch(slice[l - 1])) {
      l--;
    }
    while (r < slice.length && asciiWord.hasMatch(slice[r])) {
      r++;
    }
    return TextSpanRange(from: para.from + l, to: para.from + r);
  }

  final cjkWord = RegExp(r'[\u4e00-\u9fff]');
  if (cjkWord.hasMatch(slice[relPos])) {
    final r = (relPos + 2 <= slice.length && cjkWord.hasMatch(slice[relPos + 1]))
        ? relPos + 2
        : relPos + 1;
    return TextSpanRange(from: para.from + relPos, to: para.from + r);
  }

  return TextSpanRange(from: para.from + relPos, to: para.from + relPos + 1);
}

List<HeadingSectionSpan> resolveEnclosingHeadings(
  String text,
  int from,
  int to, {
  EditorFormat format = EditorFormat.markdown,
}) {
  final sections = parseHeadingSections(text, format: format);
  final clamped = _trimWhitespace(text, TextSpanRange(from: from, to: to));
  final enclosing = sections
      .where((s) => s.from <= clamped.from && s.to >= clamped.to)
      .toList()
    ..sort((a, b) => b.level.compareTo(a.level));
  return enclosing;
}

SelectionGranularity _headingLevelToGranularity(int level) => switch (level) {
      4 => SelectionGranularity.heading4,
      3 => SelectionGranularity.heading3,
      2 => SelectionGranularity.heading2,
      _ => SelectionGranularity.heading1,
    };

SelectionCycleAction _granularityToAction(SelectionGranularity g) => switch (g) {
      SelectionGranularity.word => SelectionCycleAction.shrinkWord,
      SelectionGranularity.sentence => SelectionCycleAction.expandSentence,
      SelectionGranularity.paragraph => SelectionCycleAction.expandParagraph,
      SelectionGranularity.heading4 => SelectionCycleAction.expandH4,
      SelectionGranularity.heading3 => SelectionCycleAction.expandH3,
      SelectionGranularity.heading2 => SelectionCycleAction.expandH2,
      SelectionGranularity.heading1 => SelectionCycleAction.expandH1,
    };

String cycleActionLabel(SelectionCycleAction action, {required bool isZh}) {
  return switch (action) {
    SelectionCycleAction.expandSentence => isZh ? '扩选到句子' : 'Expand to Sentence',
    SelectionCycleAction.expandParagraph => isZh ? '扩选到段落' : 'Expand to Paragraph',
    SelectionCycleAction.expandH4 => isZh ? '扩选到四级标题' : 'Expand to H4',
    SelectionCycleAction.expandH3 => isZh ? '扩选到三级标题' : 'Expand to H3',
    SelectionCycleAction.expandH2 => isZh ? '扩选到二级标题' : 'Expand to H2',
    SelectionCycleAction.expandH1 => isZh ? '扩选到一级标题' : 'Expand to H1',
    SelectionCycleAction.shrinkWord => isZh ? '缩选到词' : 'Shrink to Word',
  };
}

SelectionCycleState inspectSelectionCycle(
  String text,
  TextSpanRange anchorRange,
  TextSpanRange currentRange, {
  EditorFormat format = EditorFormat.markdown,
}) {
  final cleanAnchor = _trimWhitespace(text, anchorRange);
  final cleanCurrent = _trimWhitespace(text, currentRange);
  final wordAnchor =
      cleanAnchor.to > cleanAnchor.from ? cleanAnchor : getWordRange(text, cleanAnchor.from);

  final sentenceRange = getSentenceRange(text, wordAnchor.from, wordAnchor.to);
  final paragraphRange = getParagraphRange(text, wordAnchor.from, wordAnchor.to);
  final enclosing = resolveEnclosingHeadings(
    text,
    paragraphRange.from,
    paragraphRange.to,
    format: format,
  );

  final steps = <SelectionGranularity>[
    SelectionGranularity.word,
    SelectionGranularity.sentence,
    SelectionGranularity.paragraph,
  ];
  final stepRanges = <SelectionGranularity, TextSpanRange>{
    SelectionGranularity.word: wordAnchor,
    SelectionGranularity.sentence: sentenceRange,
    SelectionGranularity.paragraph: paragraphRange,
  };

  for (final h in enclosing) {
    final gran = _headingLevelToGranularity(h.level);
    steps.add(gran);
    stepRanges[gran] = _trimWhitespace(text, TextSpanRange(from: h.from, to: h.to));
  }

  var currentLevel = SelectionGranularity.word;
  for (var i = steps.length - 1; i >= 0; i--) {
    final gran = steps[i];
    final r = stepRanges[gran]!;
    if (gran == SelectionGranularity.word) {
      currentLevel = SelectionGranularity.word;
      break;
    }
    if (cleanCurrent.from <= r.from && cleanCurrent.to >= r.to) {
      currentLevel = gran;
      break;
    }
    if (gran == SelectionGranularity.sentence &&
        cleanCurrent.from >= r.from &&
        cleanCurrent.to <= r.to &&
        cleanCurrent.length >= (r.length * 0.85).round().clamp(1, r.length)) {
      currentLevel = SelectionGranularity.sentence;
      break;
    }
    if (gran == SelectionGranularity.paragraph &&
        cleanCurrent.from >= r.from &&
        cleanCurrent.to <= r.to &&
        cleanCurrent.length > sentenceRange.length) {
      currentLevel = SelectionGranularity.paragraph;
      break;
    }
  }

  final curIdx = steps.indexOf(currentLevel);
  final nextIdx = (curIdx >= 0 && curIdx + 1 < steps.length) ? curIdx + 1 : 0;
  final nextLevel = steps[nextIdx];
  final nextRange = nextLevel == SelectionGranularity.word
      ? wordAnchor
      : (stepRanges[nextLevel] ?? wordAnchor);

  return SelectionCycleState(
    currentLevel: currentLevel,
    nextAction: _granularityToAction(nextLevel),
    nextRange: nextRange,
    availableSteps: steps,
  );
}

({int containerFrom, int containerTo, bool isSubParagraphSelection})
    resolveContainerBlockRange(
  String text,
  int from,
  int to, {
  EditorFormat format = EditorFormat.markdown,
}) {
  final clean = _trimWhitespace(text, TextSpanRange(from: from, to: to));
  final para = getParagraphRange(text, clean.from, clean.to);
  final headings = resolveEnclosingHeadings(text, clean.from, clean.to, format: format);
  final insideSinglePara = clean.from >= para.from &&
      clean.to <= para.to &&
      (clean.from > para.from || clean.to < para.to);
  final isHeadingExact = headings.any(
    (h) => clean.from <= h.from + 1 && clean.to >= h.to - 1,
  );

  if (insideSinglePara && !isHeadingExact) {
    return (
      containerFrom: para.from,
      containerTo: para.to,
      isSubParagraphSelection: true,
    );
  }

  final lines = _splitLinesWithOffsets(text);
  final sIdx = _findLineIndexAt(lines, clean.from);
  final eIdx = _findLineIndexAt(
    lines,
    clean.to > clean.from ? clean.to - 1 : clean.from,
  );
  return (
    containerFrom: lines[sIdx].from,
    containerTo: lines[eIdx].to,
    isSubParagraphSelection: false,
  );
}
