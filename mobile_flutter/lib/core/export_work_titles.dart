import 'dart:convert';

import 'package:xml/xml.dart';

import '../models/archive_models.dart';
import 'academic_engines.dart';
import 'export_template_engine.dart';
import 'export_typography.dart';
import 'table_quote_engine.dart';

class WorkTitleCandidate {
  const WorkTitleCandidate({
    required this.key,
    required this.blockIndex,
    required this.blockKey,
    required this.text,
    required this.startOffset,
    required this.endOffset,
    required this.excerpt,
    required this.suggestedStyle,
    required this.effectiveAction,
    required this.baseCategory,
    required this.source,
    required this.reasonLabel,
    this.wrappedInQuotes = false,
    this.semanticRole,
    this.overrideDecision,
  });

  final String key;
  final int blockIndex;
  final String blockKey;
  final String text;
  final int startOffset;
  final int endOffset;
  final String excerpt;
  final String suggestedStyle; // 'italic' | 'guillemet'
  final String effectiveAction; // 'italic' | 'guillemet' | 'ignore'
  final String baseCategory; // 'recommended' | 'suspected'
  final String source; // 'heuristic' | 'ai' | 'manual'
  final String reasonLabel;
  final bool wrappedInQuotes;
  final String? semanticRole;
  final String? overrideDecision;
}

class WorkTitleAnalysisResult {
  const WorkTitleAnalysisResult({
    required this.recommendedItems,
    required this.suspectedItems,
    required this.ignoredRecommendedItems,
    required this.allItems,
    required this.effectiveDecisions,
  });

  final List<WorkTitleCandidate> recommendedItems;
  final List<WorkTitleCandidate> suspectedItems;
  final List<WorkTitleCandidate> ignoredRecommendedItems;
  final List<WorkTitleCandidate> allItems;
  final List<WorkTitleExportDecision> effectiveDecisions;
}

class AiDetectedWorkTitle {
  const AiDetectedWorkTitle({
    required this.blockIndex,
    required this.text,
    this.style,
    this.reason,
  });

  final int blockIndex;
  final String text;
  final String? style;
  final String? reason;
}

class _TextSpan {
  const _TextSpan(this.start, this.end);
  final int start;
  final int end;
}

class _ProtectedInfo {
  const _ProtectedInfo({
    required this.allProtected,
    required this.alreadyGuillemet,
    required this.alreadyItalic,
  });

  final List<_TextSpan> allProtected;
  final List<_TextSpan> alreadyGuillemet;
  final List<_TextSpan> alreadyItalic;
}

class _RawCandidateHit {
  const _RawCandidateHit({
    required this.text,
    required this.start,
    required this.end,
    required this.suggestedStyle,
    required this.baseCategory,
    required this.source,
    required this.reasonLabel,
    this.wrappedInQuotes = false,
  });

  final String text;
  final int start;
  final int end;
  final String suggestedStyle;
  final String baseCategory;
  final String source;
  final String reasonLabel;
  final bool wrappedInQuotes;
}

class _TextReplacementOp {
  const _TextReplacementOp({
    required this.start,
    required this.end,
    required this.style,
    required this.replaceQuotes,
    required this.text,
  });

  final int start;
  final int end;
  final String style;
  final bool replaceQuotes;
  final String text;
}

class ExportWorkTitles {
  ExportWorkTitles._();

  static String _fnv1aHash(String str) {
    var hash = 2166136261;
    for (var i = 0; i < str.length; i++) {
      hash ^= str.codeUnitAt(i);
      hash = (hash * 16777619) & 0xFFFFFFFF;
    }
    return hash.toRadixString(36);
  }

  static String computeBlockKey(String plainText, [int occIndex = 0]) {
    final norm = plainText.replaceAll(RegExp(r'\s+'), ' ').trim();
    final sample = norm.length > 160 ? norm.substring(0, 160) : norm;
    return 'blk_${_fnv1aHash('$occIndex:${norm.length}:$sample')}';
  }

  static String computeCandidateKey(
    String blockKey,
    String text, [
    int occInBlock = 0,
  ]) {
    return 'wt_${_fnv1aHash('$blockKey::$occInBlock::$text')}';
  }

  static final RegExp _cjkRe = RegExp(r'[\u3400-\u4DBF\u4E00-\u9FFF]');

  static String suggestWorkTitleStyle(String text) =>
      _cjkRe.hasMatch(text) ? 'guillemet' : 'italic';

  static _ProtectedInfo _collectProtectedSpans(String text, EditorFormat format) {
    final allProtected = <_TextSpan>[];
    final alreadyGuillemet = <_TextSpan>[];
    final alreadyItalic = <_TextSpan>[];

    void addMatches(RegExp re, [List<_TextSpan>? target]) {
      for (final m in re.allMatches(text)) {
        final span = _TextSpan(m.start, m.end);
        allProtected.add(span);
        target?.add(span);
      }
    }

    addMatches(RegExp(r'\$\$[\s\S]*?\$\$'));
    addMatches(RegExp(r'\$[^$\n]+\$'));
    addMatches(RegExp(r'\[@(?:zotero|endnote):\d{3}\]'));
    addMatches(RegExp(r'\[\^fn\d+\]'));
    addMatches(RegExp(r'https?://\S+'));
    addMatches(RegExp(r'《[^》\n]+》'), alreadyGuillemet);

    if (format == EditorFormat.markdown) {
      addMatches(RegExp(r'`[^`\n]+`'));
      addMatches(RegExp(r'\*\*\*[^*\n]+\*\*\*'), alreadyItalic);
      addMatches(RegExp(r'(?<!\*)\*(?!\*)([^*\n]+)\*(?!\*)'), alreadyItalic);
    } else {
      addMatches(RegExp(r'\\textit\{[^{}]+\}'), alreadyItalic);
      addMatches(RegExp(r'\\emph\{[^{}]+\}'), alreadyItalic);
    }

    return _ProtectedInfo(
      allProtected: allProtected,
      alreadyGuillemet: alreadyGuillemet,
      alreadyItalic: alreadyItalic,
    );
  }

  static bool _overlapsAny(int start, int end, List<_TextSpan> spans) {
    for (final s in spans) {
      if (start < s.end && end > s.start) return true;
    }
    return false;
  }

  static String _buildExcerpt(String text, int start, int end, [int maxRadius = 26]) {
    final left = (start - maxRadius).clamp(0, text.length);
    final right = (end + maxRadius).clamp(0, text.length);
    final prefix = left > 0 ? '…' : '';
    final suffix = right < text.length ? '…' : '';
    return '$prefix${text.substring(left, right).replaceAll(RegExp(r'\s+'), ' ')}$suffix';
  }

  static const List<(String, String)> _quotePairs = [
    ('“', '”'),
    ('"', '"'),
    ('‘', '’'),
    ("'", "'"),
  ];

  static bool _hasSurroundingQuotes(String text, int start, int end) {
    if (start <= 0 || end >= text.length) return false;
    final before = text[start - 1];
    final after = text[end];
    return _quotePairs.any((p) => p.$1 == before && p.$2 == after);
  }

  static final RegExp _zhLeadingStripRe = RegExp(
    r'^(?:参见|详见|引用|引自|出自|摘自|阅读|研读|重读|基于|著有|出版了|撰写了|所著|写的|在于|关于|对于|以及|或者|但是|然而|在|于|据|见|对|将|把|从|由|其|该|这|此|本|的|与|和|及|或|中|里)+',
  );

  static const Set<String> _zhStopTitles = {
    '这', '该', '此', '上述', '有关', '相关', '经典', '重要', '学术', '研究',
    '以下', '如下', '这些', '那些', '著作', '专著', '论文', '文章', '作品',
    '书籍', '若干', '多部', '一部', '一本', '其他', '作者', '学者', '文献',
    '理论', '方法',
  };

  static const List<String> _canonicalZhClassics = [
    '红楼梦', '三国演义', '水浒传', '西游记', '资治通鉴', '道德经', '文心雕龙',
    '世说新语', '梦溪笔谈', '天工开物', '本草纲目', '黄帝内经', '孙子兵法',
    '共产党宣言', '道德情操论', '社会契约论', '论法的精神', '尼各马可伦理学',
    '纯粹理性批判', '存在与时间', '精神现象学', '物种起源', '乡土中国',
    '江村经济', '中国哲学简史', '万历十五年', '枪炮、病菌与钢铁', '人类简史',
    '乌合之众', '君主论', '利维坦', '梦的解析', '自私的基因', '科学革命的结构',
    '规训与惩罚', '疯癫与文明', '想象的共同体', '百年孤独', '追忆似水年华',
    '战争与和平', '罪与罚', '悲惨世界', '傲慢与偏见', '麦田里的守望者',
    '时间简史', '思考，快与慢', '浪潮之巅', '平凡的世界', '白鹿原',
    '资本论', '国富论', '理想国', '东方学', '史记',
  ];

  static const List<String> _canonicalEnClassics = [
    'The Structure of Scientific Revolutions',
    'On the Origin of Species',
    'The Origin of Species',
    'The Wealth of Nations',
    'Critique of Pure Reason',
    'Being and Time',
    'The Social Contract',
    'The Spirit of the Laws',
    'Nicomachean Ethics',
    'Das Kapital',
    'The Communist Manifesto',
    'Discipline and Punish',
    'Imagined Communities',
    'Thinking, Fast and Slow',
    'Guns, Germs, and Steel',
    'A Brief History of Time',
    'The Art of Computer Programming',
    'One Hundred Years of Solitude',
    'Crime and Punishment',
    'Pride and Prejudice',
    'The Great Gatsby',
    'To Kill a Mockingbird',
    'The Interpretation of Dreams',
    'The Selfish Gene',
    'Silent Spring',
    'War and Peace',
    'Les Misérables',
    'The Republic',
    'The Prince',
    'Orientalism',
    'Leviathan',
  ];

  static const Set<String> _enStopLastWords = {
    'university', 'institute', 'department', 'laboratory', 'association',
    'corporation', 'company', 'foundation', 'committee', 'ministry',
    'conference', 'symposium', 'proceedings', 'model', 'models', 'network',
    'networks', 'algorithm', 'algorithms', 'method', 'methods', 'framework',
    'frameworks', 'system', 'systems', 'architecture', 'dataset', 'datasets',
    'benchmark', 'benchmarks', 'learning', 'intelligence', 'table', 'figure',
    'section', 'chapter', 'appendix', 'states', 'kingdom', 'republic',
    'china', 'america', 'europe', 'york', 'london', 'beijing', 'shanghai',
    'paris', 'berlin', 'tokyo', 'al', 'et',
  };

  static final RegExp _enExplicitWorkNouns = RegExp(
    r'(?:book|monograph|treatise|novel|textbook|volume|classic|journal|magazine|newspaper|titled|entitled|wrote|authored|published|edition\s+of|translation\s+of)\b',
    caseSensitive: false,
  );

  static const String _enTitleWord = r"(?:[A-Z][A-Za-z0-9'’\-]*|[A-Z]{2,})";
  static const String _enMinorWord =
      r'(?:of|the|and|in|on|to|for|a|an|with|by|from|at|as|into|or|nor|but|via|&)';
  static final String _enTitlePhrase =
      '$_enTitleWord(?:\\s+(?:$_enMinorWord\\s+)*$_enTitleWord){1,10}(?::\\s+$_enTitleWord(?:\\s+(?:$_enMinorWord\\s+)*$_enTitleWord){0,6})?';

  static final RegExp _enPreCueRe = RegExp(
    '\\b(?:[Ii]n|[Ff]rom|[Ss]ee|[Cc]f\\.|[Rr]ead(?:ing)?|[Aa]uthored|[Ww]rote|[Pp]ublished|[Tt]itled|[Ee]ntitled|[Bb]ook|[Mm]onograph|[Tt]reatise|[Nn]ovel|[Tt]extbook|[Vv]olume|[Cc]lassic|[Jj]ournal|[Mm]agazine|[Nn]ewspaper|[Ee]dition\\s+of|[Tt]ranslation\\s+of)\\s+(?:the\\s+(?:book|monograph|novel|treatise|textbook|work|journal|volume)\\s+)?(?:(?:his|her|their|its|[A-Z][a-z]+[\'’]s)\\s+)?(["“\'‘])?($_enTitlePhrase)(["”\'’])?',
  );

  static final RegExp _enPostCueRe = RegExp(
    '(["“\'‘])?($_enTitlePhrase)(["”\'’])?(?=\\s*\\((?:1[5-9]\\d{2}|20\\d{2})\\)|\\s+by\\s+[A-Z][a-z]+\\s+[A-Z][a-z]+|\\s*一书)',
  );

  static final RegExp _apaRefBookRe = RegExp(
    r'''\(\d{4}[a-z]?\)\.\s+([^.?!\n]{4,120})\.\s+(?:[^.\n]*(?:Press|Publishers?|Publishing|Books|Springer|Elsevier|Routledge|Wiley|Penguin|Harper|Macmillan|McGraw-Hill|Pearson|Sage|Palgrave|Addison-Wesley|O'Reilly|Clarendon|Vintage|Basic Books|Norton|Random House|Simon\s*&\s*Schuster))''',
  );

  static final RegExp _editedVolRe = RegExp(
    r'\bIn\s+[^(\n]{2,60}\((?:Eds?\.?)\),\s*([A-Z][^(\n]{3,100}?)\s*\(pp?\.\s*\d+',
  );

  static final RegExp _latinSuspectedRe = RegExp(
    r'\b(?:in\s+situ|in\s+vivo|in\s+vitro|a\s+priori|a\s+posteriori|per\s+se|de\s+facto|ceteris\s+paribus|inter\s+alia|mutatis\s+mutandis|et\s+al\.)\b',
  );

  static bool _isPlausibleEnWorkTitle(
    String phrase,
    bool hasExplicitNounOrPostCue,
    bool quoted,
  ) {
    final words = phrase.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.length < 2 || words.length > 12) return false;
    final lastRaw = words.last
        .replaceAll(RegExp(r'^[^A-Za-z]+|[^A-Za-z]+$'), '')
        .toLowerCase();
    if (lastRaw.isEmpty || _enStopLastWords.contains(lastRaw)) return false;
    if (!hasExplicitNounOrPostCue && !quoted && words.length < 3) return false;
    if (words.every((w) => RegExp(r'^[A-Z0-9\-]+$').hasMatch(w))) return false;
    return true;
  }

  static bool _isGbtReferenceEntry(String content, String? semanticRole) {
    if (semanticRole == 'refBody' &&
        RegExp(r'\[[MJCDRNSP](?:/[A-Z]+)?\]').hasMatch(content)) {
      return true;
    }
    return RegExp(r'\[\d+\]\s+.+\[[MJCDRNSP](?:/[A-Z]+)?\]').hasMatch(content);
  }

  static ({String text, int leadTrimmed}) _cleanZhCandidate(String raw) {
    var s = raw;
    var leadTrimmed = 0;
    final ctxSep = RegExp(
      r'^.*?(?:参见|详见|引用|引自|出自|摘自|阅读|研读|重读|基于|所著|编写的|编著的|撰写的|著的|写的|著有|出版了|撰写了|在于|关于|对于|(?:作者|学者|本文|文中|其|他|她|他们|我们|人们)?(?:在|据|见|从|由|把|将|对))',
    ).firstMatch(s);
    if (ctxSep != null && s.length - ctxSep.group(0)!.length >= 2) {
      leadTrimmed += ctxSep.group(0)!.length;
      s = s.substring(ctxSep.group(0)!.length);
    }
    final stripped = s.replaceFirst(_zhLeadingStripRe, '');
    if (stripped.length >= 2) {
      leadTrimmed += s.length - stripped.length;
      s = stripped;
    }
    return (text: s.trim(), leadTrimmed: leadTrimmed);
  }

  static List<_RawCandidateHit> _findCustomTermMatchesInBlock(
    String content,
    CustomWorkTitleTerm term,
    _ProtectedInfo protectedInfo,
  ) {
    final q = term.text.trim();
    if (q.isEmpty) return const [];
    final hits = <_RawCandidateHit>[];
    final startsAscii = RegExp(r'^[A-Za-z0-9]').hasMatch(q);
    final endsAscii = RegExp(r'[A-Za-z0-9]$').hasMatch(q);

    var fromIdx = 0;
    while (fromIdx < content.length) {
      final idx = content.indexOf(q, fromIdx);
      if (idx < 0) break;
      final end = idx + q.length;
      fromIdx = idx + 1;

      if (startsAscii && idx > 0 && RegExp(r'[A-Za-z0-9]').hasMatch(content[idx - 1])) {
        continue;
      }
      if (endsAscii &&
          end < content.length &&
          RegExp(r'[A-Za-z0-9]').hasMatch(content[end])) {
        continue;
      }
      if (_overlapsAny(idx, end, protectedInfo.allProtected)) continue;

      hits.add(_RawCandidateHit(
        text: q,
        start: idx,
        end: end,
        suggestedStyle: term.style,
        baseCategory: 'recommended',
        source: 'manual',
        reasonLabel: '手动添加',
        wrappedInQuotes: _hasSurroundingQuotes(content, idx, end),
      ));
    }
    return hits;
  }

  static List<_RawCandidateHit> _collectHeuristicHitsInBlock(
    String content,
    EditorFormat format,
    String? semanticRole,
    _ProtectedInfo protectedInfo,
  ) {
    final hits = <_RawCandidateHit>[];
    final isGbtRef = _isGbtReferenceEntry(content, semanticRole);

    if (!isGbtRef) {
      final zhPostRe = RegExp(
        r'([\u4e00-\u9fff][\u4e00-\u9fff·：:]{1,18})(?=(?:一书|专著|原著|译著|全书|名著|巨著))',
      );
      for (final m in zhPostRe.allMatches(content)) {
        final cleaned = _cleanZhCandidate(m.group(1)!);
        if (cleaned.text.length < 2 || _zhStopTitles.contains(cleaned.text)) continue;
        final start = m.start + cleaned.leadTrimmed;
        final end = start + cleaned.text.length;
        if (_overlapsAny(start, end, protectedInfo.allProtected)) continue;
        hits.add(_RawCandidateHit(
          text: cleaned.text,
          start: start,
          end: end,
          suggestedStyle: 'guillemet',
          baseCategory: 'recommended',
          source: 'heuristic',
          reasonLabel: '书籍语境匹配',
          wrappedInQuotes: _hasSurroundingQuotes(content, start, end),
        ));
      }

      final zhPreRe = RegExp(
        r'''(?:著作|专著|代表作|名著|经典著作|长篇小说|中篇小说|短篇小说|译著|原著|书名(?:为|是)|著有|编著了?|合著了?|出版了?)\s*([“"‘'])?([\u4e00-\u9fff][\u4e00-\u9fff·：:\-]{1,20})([”"’'])?''',
      );
      for (final m in zhPreRe.allMatches(content)) {
        final fullMatch = m.group(0)!;
        final qOpen = m.group(1) ?? '';
        final rawGroup2 = m.group(2)!;
        final qClose = m.group(3) ?? '';
        final rawTitle = rawGroup2.replaceFirst(
          RegExp(r'(?:一书|专著|全书|[中是的为与和及等])$'),
          '',
        );
        if (rawTitle.length < 2 || _zhStopTitles.contains(rawTitle)) continue;
        final start = m.start + fullMatch.indexOf(rawGroup2);
        final end = start + rawTitle.length;
        if (_overlapsAny(start, end, protectedInfo.allProtected)) continue;
        final quoted = (qOpen.isNotEmpty && qClose.isNotEmpty) ||
            _hasSurroundingQuotes(content, start, end);
        hits.add(_RawCandidateHit(
          text: rawTitle,
          start: start,
          end: end,
          suggestedStyle: 'guillemet',
          baseCategory: 'recommended',
          source: 'heuristic',
          reasonLabel: '著作引出语',
          wrappedInQuotes: quoted,
        ));
      }

      for (final classic in _canonicalZhClassics) {
        var from = 0;
        while (from < content.length) {
          final idx = content.indexOf(classic, from);
          if (idx < 0) break;
          final end = idx + classic.length;
          from = idx + 1;
          if (_overlapsAny(idx, end, protectedInfo.allProtected)) continue;
          hits.add(_RawCandidateHit(
            text: classic,
            start: idx,
            end: end,
            suggestedStyle: 'guillemet',
            baseCategory: 'recommended',
            source: 'heuristic',
            reasonLabel: '经典著作名',
            wrappedInQuotes: _hasSurroundingQuotes(content, idx, end),
          ));
        }
      }

      final zhQuotedSuspectRe = RegExp(
        r'[“"]([\u4e00-\u9fff][\u4e00-\u9fff·]{1,16}(?:论|史|传|志|集|导论|概论|原理|指南|手册|演义|通史|简史|纲要|全书|辞典|词典|白皮书|蓝皮书))[”"]',
      );
      for (final m in zhQuotedSuspectRe.allMatches(content)) {
        final title = m.group(1)!;
        if (_zhStopTitles.contains(title)) continue;
        final start = m.start + 1;
        final end = start + title.length;
        if (_overlapsAny(start, end, protectedInfo.allProtected)) continue;
        hits.add(_RawCandidateHit(
          text: title,
          start: start,
          end: end,
          suggestedStyle: 'guillemet',
          baseCategory: 'suspected',
          source: 'heuristic',
          reasonLabel: '疑似书名（引号内）',
          wrappedInQuotes: true,
        ));
      }
    }

    for (final m in _enPreCueRe.allMatches(content)) {
      final fullMatch = m.group(0)!;
      final qOpen = m.group(1) ?? '';
      final phrase = m.group(2)!;
      final qClose = m.group(3) ?? '';
      final phraseRel = fullMatch.indexOf(phrase);
      final start = m.start + phraseRel;
      final end = start + phrase.length;
      if (_overlapsAny(start, end, protectedInfo.allProtected)) continue;
      final hasExplicitNoun =
          _enExplicitWorkNouns.hasMatch(fullMatch.substring(0, phraseRel));
      final quoted = (qOpen.isNotEmpty && qClose.isNotEmpty) ||
          _hasSurroundingQuotes(content, start, end);
      if (!_isPlausibleEnWorkTitle(phrase, hasExplicitNoun, quoted)) continue;
      hits.add(_RawCandidateHit(
        text: phrase,
        start: start,
        end: end,
        suggestedStyle: 'italic',
        baseCategory: 'recommended',
        source: 'heuristic',
        reasonLabel: '英文书籍/著作语境',
        wrappedInQuotes: quoted,
      ));
    }

    for (final m in _enPostCueRe.allMatches(content)) {
      final fullMatch = m.group(0)!;
      final qOpen = m.group(1) ?? '';
      final phrase = m.group(2)!;
      final qClose = m.group(3) ?? '';
      final start = m.start + fullMatch.indexOf(phrase);
      final end = start + phrase.length;
      if (_overlapsAny(start, end, protectedInfo.allProtected)) continue;
      final quoted = (qOpen.isNotEmpty && qClose.isNotEmpty) ||
          _hasSurroundingQuotes(content, start, end);
      if (!_isPlausibleEnWorkTitle(phrase, true, quoted)) continue;
      hits.add(_RawCandidateHit(
        text: phrase,
        start: start,
        end: end,
        suggestedStyle: 'italic',
        baseCategory: 'recommended',
        source: 'heuristic',
        reasonLabel: '书名与年份/作者语境',
        wrappedInQuotes: quoted,
      ));
    }

    if (semanticRole == 'refBody' || RegExp(r'^\[\d+\]\s+').hasMatch(content)) {
      for (final m in _apaRefBookRe.allMatches(content)) {
        final title = m.group(1)!.trim();
        if (title.isEmpty || title.contains('*') || title.contains(r'\textit')) {
          continue;
        }
        final start = m.start + m.group(0)!.indexOf(title);
        final end = start + title.length;
        if (_overlapsAny(start, end, protectedInfo.allProtected)) continue;
        hits.add(_RawCandidateHit(
          text: title,
          start: start,
          end: end,
          suggestedStyle: 'italic',
          baseCategory: 'recommended',
          source: 'heuristic',
          reasonLabel: '参考文献书名',
          wrappedInQuotes: _hasSurroundingQuotes(content, start, end),
        ));
      }
      for (final m in _editedVolRe.allMatches(content)) {
        final title = m.group(1)!.trim();
        if (title.isEmpty || title.contains('*') || title.contains(r'\textit')) {
          continue;
        }
        final start = m.start + m.group(0)!.indexOf(title);
        final end = start + title.length;
        if (_overlapsAny(start, end, protectedInfo.allProtected)) continue;
        hits.add(_RawCandidateHit(
          text: title,
          start: start,
          end: end,
          suggestedStyle: 'italic',
          baseCategory: 'recommended',
          source: 'heuristic',
          reasonLabel: '参考文献编著书名',
          wrappedInQuotes: _hasSurroundingQuotes(content, start, end),
        ));
      }
    }

    for (final classic in _canonicalEnClassics) {
      var from = 0;
      while (from < content.length) {
        final idx = content.indexOf(classic, from);
        if (idx < 0) break;
        final end = idx + classic.length;
        from = idx + 1;
        if (idx > 0 && RegExp(r'[A-Za-z0-9]').hasMatch(content[idx - 1])) continue;
        if (end < content.length &&
            RegExp(r'[A-Za-z0-9]').hasMatch(content[end])) {
          continue;
        }
        if (_overlapsAny(idx, end, protectedInfo.allProtected)) continue;
        hits.add(_RawCandidateHit(
          text: classic,
          start: idx,
          end: end,
          suggestedStyle: 'italic',
          baseCategory: 'recommended',
          source: 'heuristic',
          reasonLabel: '经典英文著作',
          wrappedInQuotes: _hasSurroundingQuotes(content, idx, end),
        ));
      }
    }

    for (final m in _latinSuspectedRe.allMatches(content)) {
      final start = m.start;
      final end = m.end;
      if (_overlapsAny(start, end, protectedInfo.allProtected)) continue;
      hits.add(_RawCandidateHit(
        text: m.group(0)!,
        start: start,
        end: end,
        suggestedStyle: 'italic',
        baseCategory: 'suspected',
        source: 'heuristic',
        reasonLabel: '拉丁学术短语（疑似需斜体）',
      ));
    }

    return hits;
  }

  static WorkTitleAnalysisResult analyzeWorkTitles({
    required String bodyText,
    required EditorFormat format,
    required String paperLanguage, // 'zh' | 'en'
    Map<String, String> overrides = const {},
    List<CustomWorkTitleTerm> customTerms = const [],
    List<AiDetectedWorkTitle> aiCandidates = const [],
  }) {
    final rawBlocks = TableQuoteEngine.normalizeBodyLines(bodyText);
    final parsedBlocks = <ParsedEditBlock>[];
    for (final raw in rawBlocks) {
      final pb = TableQuoteEngine.classifyEditedBlock(raw, format);
      if (pb != null) parsedBlocks.add(pb);
    }
    final semanticRoles =
        ExportTemplateEngine.resolveExportSemanticRoles(parsedBlocks);

    final aiByBlock = <int, List<AiDetectedWorkTitle>>{};
    for (final ai in aiCandidates) {
      if (ai.text.trim().isEmpty) continue;
      aiByBlock.putIfAbsent(ai.blockIndex, () => []).add(ai);
    }

    final blockOccCounts = <String, int>{};
    final allItems = <WorkTitleCandidate>[];

    for (var blockIdx = 0; blockIdx < parsedBlocks.length; blockIdx++) {
      final blk = parsedBlocks[blockIdx];
      if (blk.kind != 'paragraph' &&
          blk.kind != 'heading' &&
          blk.kind != 'table') {
        continue;
      }
      final content = blk.content;
      if (content.trim().isEmpty) continue;

      final norm = content.replaceAll(RegExp(r'\s+'), ' ').trim();
      final blkOcc = blockOccCounts[norm] ?? 0;
      blockOccCounts[norm] = blkOcc + 1;
      final blockKey = computeBlockKey(content, blkOcc);
      final semanticRole =
          blockIdx < semanticRoles.length ? semanticRoles[blockIdx] : null;
      final protectedInfo = _collectProtectedSpans(content, format);

      final rawHits = <_RawCandidateHit>[];

      for (final term in customTerms) {
        rawHits.addAll(_findCustomTermMatchesInBlock(content, term, protectedInfo));
      }

      rawHits.addAll(_collectHeuristicHitsInBlock(
        content,
        format,
        semanticRole,
        protectedInfo,
      ));

      for (final ai in aiByBlock[blockIdx] ?? const <AiDetectedWorkTitle>[]) {
        final q = ai.text.trim();
        var from = 0;
        while (from < content.length) {
          final idx = content.indexOf(q, from);
          if (idx < 0) break;
          final end = idx + q.length;
          from = idx + 1;
          if (_overlapsAny(idx, end, protectedInfo.allProtected)) continue;
          rawHits.add(_RawCandidateHit(
            text: q,
            start: idx,
            end: end,
            suggestedStyle: ai.style ?? suggestWorkTitleStyle(q),
            baseCategory: 'recommended',
            source: 'ai',
            reasonLabel: (ai.reason != null && ai.reason!.trim().isNotEmpty)
                ? ai.reason!.trim()
                : 'AI 深度识别',
            wrappedInQuotes: _hasSurroundingQuotes(content, idx, end),
          ));
        }
      }

      int priorityScore(_RawCandidateHit h) {
        final src = h.source == 'manual'
            ? 3000
            : (h.baseCategory == 'recommended' ? 2000 : 1000);
        return src + (h.end - h.start);
      }

      rawHits.sort((a, b) {
        final cmp = priorityScore(b).compareTo(priorityScore(a));
        return cmp != 0 ? cmp : a.start.compareTo(b.start);
      });

      final accepted = <_RawCandidateHit>[];
      for (final h in rawHits) {
        if (accepted.any((a) => h.start < a.end && h.end > a.start)) continue;
        accepted.add(h);
      }
      accepted.sort((a, b) => a.start.compareTo(b.start));

      final textOccInBlock = <String, int>{};
      for (final h in accepted) {
        final tOcc = textOccInBlock[h.text] ?? 0;
        textOccInBlock[h.text] = tOcc + 1;
        final key = computeCandidateKey(blockKey, h.text, tOcc);
        final overrideDecision = overrides[key];
        final effectiveAction = overrideDecision ??
            (h.baseCategory == 'recommended' ? h.suggestedStyle : 'ignore');

        allItems.add(WorkTitleCandidate(
          key: key,
          blockIndex: blockIdx,
          blockKey: blockKey,
          text: h.text,
          startOffset: h.start,
          endOffset: h.end,
          excerpt: _buildExcerpt(content, h.start, h.end),
          suggestedStyle: h.suggestedStyle,
          effectiveAction: effectiveAction,
          baseCategory: h.baseCategory,
          source: h.source,
          reasonLabel: h.reasonLabel,
          wrappedInQuotes: h.wrappedInQuotes,
          semanticRole: semanticRole,
          overrideDecision: overrideDecision,
        ));
      }
    }

    final recommendedItems =
        allItems.where((it) => it.effectiveAction != 'ignore').toList();
    final suspectedItems = allItems
        .where((it) =>
            it.baseCategory == 'suspected' && it.effectiveAction == 'ignore')
        .toList();
    final ignoredRecommendedItems = allItems
        .where((it) =>
            it.baseCategory == 'recommended' && it.effectiveAction == 'ignore')
        .toList();

    final effectiveDecisions = recommendedItems
        .map((it) => WorkTitleExportDecision(
              blockIndex: it.blockIndex,
              text: it.text,
              style: it.effectiveAction,
              replaceSurroundingQuotes: it.wrappedInQuotes,
            ))
        .toList();

    return WorkTitleAnalysisResult(
      recommendedItems: recommendedItems,
      suspectedItems: suspectedItems,
      ignoredRecommendedItems: ignoredRecommendedItems,
      allItems: allItems,
      effectiveDecisions: effectiveDecisions,
    );
  }

  static List<_TextReplacementOp> _findBlockReplacementOps(
    String plainText,
    List<WorkTitleExportDecision> decisions,
    _ProtectedInfo protectedInfo,
  ) {
    if (plainText.isEmpty || decisions.isEmpty) return const [];
    final sorted = List<WorkTitleExportDecision>.from(decisions)
      ..sort((a, b) => b.text.length.compareTo(a.text.length));
    final ops = <_TextReplacementOp>[];

    for (final dec in sorted) {
      final q = dec.text;
      if (q.isEmpty) continue;
      final startsAscii = RegExp(r'^[A-Za-z0-9]').hasMatch(q);
      final endsAscii = RegExp(r'[A-Za-z0-9]$').hasMatch(q);
      var from = 0;
      while (from < plainText.length) {
        final idx = plainText.indexOf(q, from);
        if (idx < 0) break;
        final end = idx + q.length;
        from = idx + 1;

        if (startsAscii && idx > 0 && RegExp(r'[A-Za-z0-9]').hasMatch(plainText[idx - 1])) {
          continue;
        }
        if (endsAscii &&
            end < plainText.length &&
            RegExp(r'[A-Za-z0-9]').hasMatch(plainText[end])) {
          continue;
        }
        if (_overlapsAny(idx, end, protectedInfo.allProtected)) continue;
        if (dec.style == 'guillemet' &&
            idx > 0 &&
            plainText[idx - 1] == '《' &&
            end < plainText.length &&
            plainText[end] == '》') {
          continue;
        }
        if (ops.any((o) => idx < o.end && end > o.start)) continue;

        final replaceQuotes = dec.replaceSurroundingQuotes &&
            _hasSurroundingQuotes(plainText, idx, end);
        ops.add(_TextReplacementOp(
          start: replaceQuotes ? idx - 1 : idx,
          end: replaceQuotes ? end + 1 : end,
          style: dec.style,
          replaceQuotes: replaceQuotes,
          text: q,
        ));
      }
    }

    ops.sort((a, b) => a.start.compareTo(b.start));
    return ops;
  }

  static String applyWorkTitlesToBlockText(
    String content,
    EditorFormat format,
    List<WorkTitleExportDecision> decisions,
  ) {
    if (content.isEmpty || decisions.isEmpty) return content;
    final protectedInfo = _collectProtectedSpans(content, format);
    final ops = _findBlockReplacementOps(content, decisions, protectedInfo);
    if (ops.isEmpty) return content;

    final out = StringBuffer();
    var cursor = 0;
    for (final op in ops) {
      if (op.start < cursor) continue;
      out.write(content.substring(cursor, op.start));
      if (op.style == 'guillemet') {
        out.write('《${op.text}》');
      } else {
        out.write(format == EditorFormat.markdown
            ? '*${op.text}*'
            : '\\textit{${op.text}}');
      }
      cursor = op.end;
    }
    out.write(content.substring(cursor));
    return out.toString();
  }

  static String applyWorkTitlesToDocumentText(
    String bodyText,
    EditorFormat format,
    List<WorkTitleExportDecision> decisions,
  ) {
    if (bodyText.isEmpty || decisions.isEmpty) return bodyText;
    final byBlock = <int, List<WorkTitleExportDecision>>{};
    for (final d in decisions) {
      byBlock.putIfAbsent(d.blockIndex, () => []).add(d);
    }

    final rawBlocks = TableQuoteEngine.normalizeBodyLines(bodyText);
    final out = <String>[];
    var parsedIdx = 0;
    var changed = false;

    for (final raw in rawBlocks) {
      final blk = TableQuoteEngine.classifyEditedBlock(raw, format);
      if (blk == null) {
        out.add(raw);
        continue;
      }
      final curIdx = parsedIdx++;
      final blockDecs = byBlock[curIdx];
      if (blockDecs == null || blockDecs.isEmpty) {
        out.add(raw);
        continue;
      }

      if (blk.kind == 'paragraph') {
        final updated = applyWorkTitlesToBlockText(blk.content, format, blockDecs);
        if (updated != blk.content) {
          changed = true;
          if (blk.isQuote) {
            out.add(format == EditorFormat.markdown
                ? updated.split('\n').map((l) => '> $l').join('\n')
                : '\\begin{quote}\n$updated\n\\end{quote}');
          } else {
            out.add(updated);
          }
          continue;
        }
      } else if (blk.kind == 'heading' && blk.headingLevel != null) {
        final updated = applyWorkTitlesToBlockText(blk.content, format, blockDecs);
        if (updated != blk.content) {
          changed = true;
          if (format == EditorFormat.markdown) {
            out.add('${'#' * blk.headingLevel!} $updated');
          } else {
            final cmd = blk.headingLevel! <= 1
                ? 'section'
                : blk.headingLevel == 2
                    ? 'subsection'
                    : 'subsubsection';
            out.add('\\$cmd{$updated}');
          }
          continue;
        }
      } else if (blk.kind == 'table' &&
          blk.tableRows != null &&
          blk.tableRows!.isNotEmpty &&
          format == EditorFormat.markdown) {
        final lines = raw.split('\n');
        var tblChanged = false;
        final nextLines = lines.map((line) {
          if (RegExp(r'^\s*\|?(?:\s*:?-{3,}:?\s*\|)+\s*:?-{3,}:?\s*\|?\s*$')
              .hasMatch(line)) {
            return line;
          }
          if (!line.contains('|')) return line;
          final updatedLine = applyWorkTitlesToBlockText(line, format, blockDecs);
          if (updatedLine != line) tblChanged = true;
          return updatedLine;
        }).toList();
        if (tblChanged) {
          changed = true;
          out.add(nextLines.join('\n'));
          continue;
        }
      }

      out.add(raw);
    }

    return changed ? out.join('\n\n') : bodyText;
  }

  static bool _isRunItalicEnabled(XmlElement? rPrEl) {
    if (rPrEl == null) return false;
    final iEl = rPrEl.childElements.where((c) => c.localName == 'i').firstOrNull;
    if (iEl == null) return false;
    final val = (iEl.getAttribute('w:val') ?? iEl.getAttribute('val') ?? '').toLowerCase();
    return val != '0' && val != 'false';
  }

  static String _escapeXmlText(String str) => str
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'), '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String applyWorkTitlesToOoxml(
    String rawBlockXml,
    List<WorkTitleExportDecision> decisions,
  ) {
    if (rawBlockXml.isEmpty || decisions.isEmpty) return rawBlockXml;

    try {
      final dom = XmlDocument.parse(ExportTypography.wrapXmlFragment(rawBlockXml));
      final root = dom.rootElement;
      final paragraphs =
          root.descendants.whereType<XmlElement>().where((e) => e.localName == 'p').toList();
      final containers = paragraphs.isNotEmpty ? paragraphs : [root];

      var anyModified = false;
      for (final container in containers) {
        final collected = ExportTypography.collectVisibleRunsInContainer(container);
        if (collected.slots.isEmpty) continue;

        final plainText = collected.slots.map((s) => s.rawText).join();
        final charItalic = List<bool>.filled(plainText.length, false);
        final slotGlobalRanges = <XmlElement, ({int start, int end})>{};

        var offset = 0;
        for (final s in collected.slots) {
          final rPrEl = s.runEl.childElements
              .where((c) => c.localName == 'rPr')
              .firstOrNull;
          final isItalic = _isRunItalicEnabled(rPrEl);
          final start = offset;
          final end = start + s.rawText.length;
          slotGlobalRanges[s.textEl] = (start: start, end: end);
          for (var k = start; k < end; k++) {
            charItalic[k] = isItalic;
          }
          offset = end;
        }

        final protectedInfo =
            _collectProtectedSpans(plainText, EditorFormat.markdown);
        final ops = _findBlockReplacementOps(plainText, decisions, protectedInfo);
        if (ops.isEmpty) continue;

        final addItalic = List<bool>.filled(plainText.length, false);
        final replaceCharWith = <int, String>{};
        final insertBeforeChar = <int, String>{};
        final insertAfterChar = <int, String>{};

        var containerModified = false;
        for (final op in ops) {
          final innerStart = op.replaceQuotes ? op.start + 1 : op.start;
          final innerEnd = op.replaceQuotes ? op.end - 1 : op.end;

          if (op.style == 'italic') {
            var allAlreadyItalic = true;
            for (var k = innerStart; k < innerEnd; k++) {
              if (!charItalic[k]) {
                allAlreadyItalic = false;
                break;
              }
            }
            if (allAlreadyItalic && !op.replaceQuotes) continue;
            if (op.replaceQuotes) {
              replaceCharWith[op.start] = '';
              replaceCharWith[op.end - 1] = '';
            }
            for (var k = innerStart; k < innerEnd; k++) {
              addItalic[k] = true;
            }
            containerModified = true;
          } else {
            if (op.replaceQuotes) {
              replaceCharWith[op.start] = '《';
              replaceCharWith[op.end - 1] = '》';
            } else {
              insertBeforeChar[innerStart] =
                  '${insertBeforeChar[innerStart] ?? ''}《';
              insertAfterChar[innerEnd - 1] =
                  '》${insertAfterChar[innerEnd - 1] ?? ''}';
            }
            containerModified = true;
          }
        }

        if (!containerModified) continue;

        for (final runEl in collected.runsWithVisibleText) {
          final parent = runEl.parent;
          if (parent == null) continue;
          final rChildren = runEl.childElements.toList();
          final rPrEl =
              rChildren.where((c) => c.localName == 'rPr').firstOrNull;
          final baseRPrXml = rPrEl?.toXmlString().replaceAll(
                RegExp(
                  r'\s+xmlns:w="http://schemas\.openxmlformats\.org/wordprocessingml/2006/main"',
                ),
                '',
              );
          final italicRPrXml =
              ExportTypography.mergeRPrXml(baseRPrXml, italic: true);

          final tNodes = rChildren.where((c) => c.localName == 't');
          final touchesRun = tNodes.any((tn) {
            final range = slotGlobalRanges[tn];
            if (range == null) return false;
            for (var g = range.start; g < range.end; g++) {
              if (addItalic[g] ||
                  replaceCharWith.containsKey(g) ||
                  insertBeforeChar.containsKey(g) ||
                  insertAfterChar.containsKey(g)) {
                return true;
              }
            }
            return false;
          });
          if (!touchesRun) continue;

          final fragments = StringBuffer();
          final baseRPrOut = baseRPrXml ?? '';
          for (final rc in rChildren) {
            final ln = rc.localName;
            if (ln == 'rPr') continue;
            if (ln != 't') {
              final serialized = rc.toXmlString().replaceAll(
                    RegExp(
                      r'\s+xmlns:w="http://schemas\.openxmlformats\.org/wordprocessingml/2006/main"',
                    ),
                    '',
                  );
              fragments.write('<w:r>$baseRPrOut$serialized</w:r>');
              continue;
            }
            final range = slotGlobalRanges[rc];
            final txt = rc.innerText;
            if (range == null) {
              fragments.write(
                '<w:r>$baseRPrOut<w:t xml:space="preserve">${_escapeXmlText(txt)}</w:t></w:r>',
              );
              continue;
            }

            bool? curItalic;
            final buf = StringBuffer();
            void flushBuf() {
              if (curItalic == null || buf.isEmpty) return;
              final rPr = curItalic ? italicRPrXml : baseRPrOut;
              fragments.write(
                '<w:r>$rPr<w:t xml:space="preserve">${_escapeXmlText(buf.toString())}</w:t></w:r>',
              );
              buf.clear();
            }

            for (var i = 0; i < txt.length; i++) {
              final g = range.start + i;
              final before = insertBeforeChar[g] ?? '';
              final after = insertAfterChar[g] ?? '';
              final ch =
                  replaceCharWith.containsKey(g) ? replaceCharWith[g]! : txt[i];
              final pieceItalic = addItalic[g];

              if (before.isNotEmpty) {
                if (curItalic != null && curItalic != false) flushBuf();
                curItalic = false;
                buf.write(before);
              }
              if (ch.isNotEmpty) {
                if (curItalic != null && curItalic != pieceItalic) flushBuf();
                curItalic = pieceItalic;
                buf.write(ch);
              }
              if (after.isNotEmpty) {
                if (curItalic != null && curItalic != false) flushBuf();
                curItalic = false;
                buf.write(after);
              }
            }
            flushBuf();
          }

          final parsedFrag = XmlDocument.parse(
            ExportTypography.wrapXmlFragment(fragments.toString()),
          );
          final newRuns =
              parsedFrag.rootElement.childElements.map((e) => e.copy()).toList();
          final pIdx = parent.children.indexOf(runEl);
          if (pIdx >= 0) {
            parent.children.removeAt(pIdx);
            parent.children.insertAll(pIdx, newRuns);
            anyModified = true;
          }
        }
      }

      if (!anyModified) return rawBlockXml;
      return ExportTypography.unwrapSerializedFragment(root.toXmlString());
    } catch (_) {
      return rawBlockXml;
    }
  }

  static List<AiDetectedWorkTitle> parseAiWorkTitleResponse(
    String rawResponse,
    List<ParsedEditBlock> parsedBlocks,
  ) {
    if (rawResponse.isEmpty) return const [];
    final cleaned = rawResponse
        .replaceAll(
          RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false),
          '',
        )
        .trim();
    final jsonMatch = RegExp(r'\[[\s\S]*\]').firstMatch(cleaned);
    if (jsonMatch == null) return const [];

    try {
      final decoded = jsonDecode(jsonMatch.group(0)!);
      if (decoded is! List) return const [];
      final verified = <AiDetectedWorkTitle>[];
      final seen = <String>{};

      for (final item in decoded) {
        if (item is! Map) continue;
        final blockIndex = int.tryParse(item['blockIndex']?.toString() ?? '');
        final text = item['text']?.toString().trim() ?? '';
        if (blockIndex == null ||
            blockIndex < 0 ||
            blockIndex >= parsedBlocks.length) {
          continue;
        }
        if (text.length < 2 || text.length > 120) continue;
        final blk = parsedBlocks[blockIndex];
        if (blk.kind != 'paragraph' &&
            blk.kind != 'heading' &&
            blk.kind != 'table') {
          continue;
        }
        if (!blk.content.contains(text)) continue;

        final rawStyle = item['style']?.toString().trim().toLowerCase() ?? '';
        final style = (rawStyle == 'guillemet' || rawStyle == 'italic')
            ? rawStyle
            : suggestWorkTitleStyle(text);
        final reason = item['reason']?.toString().trim();
        final dedupKey = '$blockIndex::$text';
        if (seen.contains(dedupKey)) continue;
        seen.add(dedupKey);

        verified.add(AiDetectedWorkTitle(
          blockIndex: blockIndex,
          text: text,
          style: style,
          reason: reason,
        ));
      }
      return verified;
    } catch (_) {
      return const [];
    }
  }

  static Future<List<AiDetectedWorkTitle>> detectWorkTitlesWithAi({
    required String bodyText,
    required EditorFormat format,
    required String paperLanguage,
    required AppSettingsModel settings,
    required AiPrivacyPolicy policy,
  }) async {
    final rawBlocks = TableQuoteEngine.normalizeBodyLines(bodyText);
    final parsedBlocks = <ParsedEditBlock>[];
    for (final raw in rawBlocks) {
      final pb = TableQuoteEngine.classifyEditedBlock(raw, format);
      if (pb != null) parsedBlocks.add(pb);
    }
    if (parsedBlocks.isEmpty) return const [];

    final chunks = <List<({int idx, String content})>>[];
    var currentChunk = <({int idx, String content})>[];
    var currentChars = 0;

    for (var i = 0; i < parsedBlocks.length; i++) {
      final blk = parsedBlocks[i];
      if (blk.kind != 'paragraph' &&
          blk.kind != 'heading' &&
          blk.kind != 'table') {
        continue;
      }
      final text = blk.content.trim();
      if (text.isEmpty) continue;
      if (currentChars + text.length > 10000 && currentChunk.isNotEmpty) {
        chunks.add(currentChunk);
        currentChunk = [];
        currentChars = 0;
      }
      currentChunk.add((idx: i, content: text));
      currentChars += text.length;
    }
    if (currentChunk.isNotEmpty) chunks.add(currentChunk);

    final systemPrompt =
        'You are an academic copy-editor. Identify ONLY unformatted book titles, monograph titles, journal/newspaper titles, classical works, or Latin/foreign terms in the numbered paragraphs below that require guillemets (《...》) or italics (*...* / \\textit{...}). '
        'Do NOT include titles already wrapped in 《...》, *...*, or \\textit{...}. Do NOT include author names, universities, software libraries, or generic technical concepts. '
        'Paper primary language: ${paperLanguage == 'en' ? 'English' : 'Chinese'}. '
        'Return strictly a JSON array of objects: [{"blockIndex": <number>, "text": "<exact substring from that paragraph>", "style": "guillemet" | "italic", "reason": "<short label>"}]. If none, return [].';

    final allDetected = <AiDetectedWorkTitle>[];
    for (final chunk in chunks.take(4)) {
      final userPrompt =
          chunk.map((c) => '[${c.idx}] ${c.content}').join('\n\n');
      final resp = await AiGateway.callChat(
        settings: settings,
        policy: policy,
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        fallback: () => '[]',
        allowNetworkFallback: true,
      );
      allDetected.addAll(parseAiWorkTitleResponse(resp.text, parsedBlocks));
    }

    return allDetected;
  }
}
