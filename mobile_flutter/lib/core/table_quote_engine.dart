import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/archive_models.dart';
import 'document_layout_engine.dart';
import 'ooxml_engine.dart';

class ParsedEditBlock {
  const ParsedEditBlock({
    required this.raw,
    required this.trimmed,
    required this.kind, // 'heading' | 'paragraph' | 'table' | 'math-block' | 'page-break' | 'section-break' | 'toc'
    this.headingLevel,
    required this.content,
    this.tableRows,
    this.sectionId,
    this.sectionBreakType,
    this.tocId,
    this.tocMinLevel,
    this.tocMaxLevel,
    this.isQuote = false,
  });

  final String raw;
  final String trimmed;
  final String kind;
  final int? headingLevel;
  final String content;
  final List<List<String>>? tableRows;
  final String? sectionId;
  final String? sectionBreakType;
  final String? tocId;
  final int? tocMinLevel;
  final int? tocMaxLevel;
  final bool isQuote;
}

class DocumentTableSummary {
  const DocumentTableSummary({
    required this.tableIndex,
    required this.key,
    required this.rowCount,
    required this.colCount,
    required this.headerPreview,
    required this.rows,
  });

  final int tableIndex;
  final String key;
  final int rowCount;
  final int colCount;
  final String headerPreview;
  final List<List<String>> rows;
}

class LongQuoteCandidateItem {
  const LongQuoteCandidateItem({
    required this.blockIndex,
    required this.key,
    required this.plainText,
    required this.excerpt,
    required this.charCount,
    required this.estimatedLines,
    required this.sources,
    required this.reasonLabel,
    required this.baseCategory, // 'matched' | 'suspected' | 'other'
    required this.isLongQuote,
    this.overrideDecision,
  });

  final int blockIndex;
  final String key;
  final String plainText;
  final String excerpt;
  final int charCount;
  final int estimatedLines;
  final List<String> sources;
  final String reasonLabel;
  final String baseCategory;
  final bool isLongQuote;
  final String? overrideDecision; // 'include' | 'exclude'
}

class LongQuoteAnalysisResult {
  const LongQuoteAnalysisResult({
    required this.items,
    required this.matchedItems,
    required this.suspectedItems,
    required this.otherItems,
    required this.effectiveBlockIndices,
    required this.excludedExplicitBlockIndices,
  });

  final List<LongQuoteCandidateItem> items;
  final List<LongQuoteCandidateItem> matchedItems;
  final List<LongQuoteCandidateItem> suspectedItems;
  final List<LongQuoteCandidateItem> otherItems;
  final Set<int> effectiveBlockIndices;
  final Set<int> excludedExplicitBlockIndices;
}

class TableQuoteEngine {
  TableQuoteEngine._();

  static const String _wNs =
      'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
  static const String _builtinTs = '2026-01-01T00:00:00.000Z';
  static const TableBorderSpec _noneBorder =
      TableBorderSpec(style: 'none', sizeEighthPt: 0, color: 'auto');

  static const List<TableStylePreset> builtinTableStylePresets = [
    TableStylePreset(
      id: 'builtin_table_three_line',
      name: '学术三线表 (Three-Line)',
      description: '标准期刊/学位论文三线表：顶底 1.5pt 粗黑线，表头下 0.75pt 细黑线，无竖线与内部横线。',
      isBuiltin: true,
      source: 'builtin',
      createdAt: _builtinTs,
      updatedAt: _builtinTs,
      alignment: 'center',
      widthType: 'pct',
      widthValue: 5000,
      cellMarginTopTwips: 80,
      cellMarginBottomTwips: 80,
      cellMarginLeftTwips: 120,
      cellMarginRightTwips: 120,
      cellVAlign: 'center',
      repeatHeaderRow: true,
      cantSplitRows: true,
      borderTop: TableBorderSpec(style: 'single', sizeEighthPt: 12, color: '000000'),
      borderBottom: TableBorderSpec(style: 'single', sizeEighthPt: 12, color: '000000'),
      borderLeft: _noneBorder,
      borderRight: _noneBorder,
      borderInsideH: _noneBorder,
      borderInsideV: _noneBorder,
      headerBottomBorder: TableBorderSpec(style: 'single', sizeEighthPt: 6, color: '000000'),
      bandedRows: false,
      headerFontEastAsia: '宋体',
      headerFontAscii: 'Times New Roman',
      headerFontSizeHalfPt: 21,
      headerBold: true,
      headerColorHex: '000000',
      headerAlignment: 'center',
      bodyFontEastAsia: '宋体',
      bodyFontAscii: 'Times New Roman',
      bodyFontSizeHalfPt: 21,
      bodyColorHex: '000000',
      bodyAlignment: 'center',
      lineSpacing: 240,
    ),
    TableStylePreset(
      id: 'builtin_table_standard_grid',
      name: '标准网格表 (Standard Grid)',
      description: '全框 0.5pt 实线网格，浅灰表头底纹与加粗居中标题，适合数据明细展示。',
      isBuiltin: true,
      source: 'builtin',
      createdAt: _builtinTs,
      updatedAt: _builtinTs,
      alignment: 'center',
      widthType: 'pct',
      widthValue: 5000,
      cellMarginTopTwips: 80,
      cellMarginBottomTwips: 80,
      cellMarginLeftTwips: 120,
      cellMarginRightTwips: 120,
      cellVAlign: 'center',
      repeatHeaderRow: true,
      cantSplitRows: true,
      borderTop: TableBorderSpec(style: 'single', sizeEighthPt: 4, color: '333333'),
      borderBottom: TableBorderSpec(style: 'single', sizeEighthPt: 4, color: '333333'),
      borderLeft: TableBorderSpec(style: 'single', sizeEighthPt: 4, color: '333333'),
      borderRight: TableBorderSpec(style: 'single', sizeEighthPt: 4, color: '333333'),
      borderInsideH: TableBorderSpec(style: 'single', sizeEighthPt: 4, color: '333333'),
      borderInsideV: TableBorderSpec(style: 'single', sizeEighthPt: 4, color: '333333'),
      headerBottomBorder: TableBorderSpec(style: 'single', sizeEighthPt: 6, color: '333333'),
      headerFillHex: 'F3F4F6',
      bandedRows: false,
      headerFontEastAsia: '黑体',
      headerFontAscii: 'Times New Roman',
      headerFontSizeHalfPt: 21,
      headerBold: true,
      headerColorHex: '111827',
      headerAlignment: 'center',
      bodyFontEastAsia: '宋体',
      bodyFontAscii: 'Times New Roman',
      bodyFontSizeHalfPt: 21,
      bodyColorHex: '1F2937',
      bodyAlignment: 'left',
      lineSpacing: 240,
    ),
    TableStylePreset(
      id: 'builtin_table_banded_modern',
      name: '现代斑马纹表 (Modern Banded)',
      description: '蓝调主题顶底线配合浅色表头底纹与隔行斑马纹，兼顾阅读对比度。',
      isBuiltin: true,
      source: 'builtin',
      createdAt: _builtinTs,
      updatedAt: _builtinTs,
      alignment: 'center',
      widthType: 'pct',
      widthValue: 5000,
      cellMarginTopTwips: 90,
      cellMarginBottomTwips: 90,
      cellMarginLeftTwips: 120,
      cellMarginRightTwips: 120,
      cellVAlign: 'center',
      repeatHeaderRow: true,
      cantSplitRows: true,
      borderTop: TableBorderSpec(style: 'single', sizeEighthPt: 8, color: '2563EB'),
      borderBottom: TableBorderSpec(style: 'single', sizeEighthPt: 8, color: '2563EB'),
      borderLeft: _noneBorder,
      borderRight: _noneBorder,
      borderInsideH: TableBorderSpec(style: 'single', sizeEighthPt: 4, color: 'E2E8F0'),
      borderInsideV: _noneBorder,
      headerBottomBorder: TableBorderSpec(style: 'single', sizeEighthPt: 6, color: '2563EB'),
      headerFillHex: 'EFF6FF',
      bandedRows: true,
      bandedRowFillHex: 'F8FAFC',
      headerFontEastAsia: '微软雅黑',
      headerFontAscii: 'Calibri',
      headerFontSizeHalfPt: 21,
      headerBold: true,
      headerColorHex: '1E3A8A',
      headerAlignment: 'center',
      bodyFontEastAsia: '微软雅黑',
      bodyFontAscii: 'Calibri',
      bodyFontSizeHalfPt: 20,
      bodyColorHex: '1E293B',
      bodyAlignment: 'left',
      lineSpacing: 240,
    ),
    TableStylePreset(
      id: 'builtin_table_minimal_horizontal',
      name: '极简横线表 (Minimal Horizontal)',
      description: '干净的横线分隔表，无竖线与底纹，适合清爽排版。',
      isBuiltin: true,
      source: 'builtin',
      createdAt: _builtinTs,
      updatedAt: _builtinTs,
      alignment: 'center',
      widthType: 'pct',
      widthValue: 5000,
      cellMarginTopTwips: 70,
      cellMarginBottomTwips: 70,
      cellMarginLeftTwips: 110,
      cellMarginRightTwips: 110,
      cellVAlign: 'center',
      repeatHeaderRow: true,
      cantSplitRows: true,
      borderTop: TableBorderSpec(style: 'single', sizeEighthPt: 8, color: '111827'),
      borderBottom: TableBorderSpec(style: 'single', sizeEighthPt: 8, color: '111827'),
      borderLeft: _noneBorder,
      borderRight: _noneBorder,
      borderInsideH: TableBorderSpec(style: 'single', sizeEighthPt: 4, color: 'D1D5DB'),
      borderInsideV: _noneBorder,
      headerBottomBorder: TableBorderSpec(style: 'single', sizeEighthPt: 6, color: '111827'),
      bandedRows: false,
      headerFontEastAsia: '宋体',
      headerFontAscii: 'Times New Roman',
      headerFontSizeHalfPt: 21,
      headerBold: true,
      headerColorHex: '111827',
      headerAlignment: 'center',
      bodyFontEastAsia: '宋体',
      bodyFontAscii: 'Times New Roman',
      bodyFontSizeHalfPt: 21,
      bodyColorHex: '111827',
      bodyAlignment: 'left',
      lineSpacing: 240,
    ),
  ];

  static const LongQuoteConfig defaultLongQuoteConfig = LongQuoteConfig();

  static List<TableStylePreset> getAllTableStylePresets(
    List<TableStylePreset> customPresets,
  ) {
    final ids = customPresets.map((p) => p.id).toSet();
    return [
      ...customPresets,
      ...builtinTableStylePresets.where((b) => !ids.contains(b.id)),
    ];
  }

  static TableStylePreset createBlankTablePreset([String name = '自定义表格预设']) {
    final now = DateTime.now().toIso8601String();
    return builtinTableStylePresets.first.copyWith(
      id: 'tbl_preset_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      description: '自定义 Word 表格样式预设',
      isBuiltin: false,
      source: 'custom',
      createdAt: now,
      updatedAt: now,
    );
  }

  static String _escapeXml(String s) => s
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'), '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _attr(XmlElement? el, String name) {
    if (el == null) return '';
    return el.getAttribute('w:$name') ??
        el.getAttribute('r:$name') ??
        el.getAttribute(name) ??
        '';
  }

  static String _normalizeColorHex(String? hex, [String fallback = '000000']) {
    if (hex == null || hex.trim().isEmpty) return fallback;
    final cleaned = hex.trim().replaceFirst(RegExp(r'^#'), '');
    if (cleaned.isEmpty) return fallback;
    if (cleaned.toLowerCase() == 'auto') return 'auto';
    return cleaned.toUpperCase();
  }

  // ============================================================================
  // Shared Body Block Normalization & Classification
  // ============================================================================

  static List<String> normalizeBodyLines(String bodyText) {
    final cleaned = bodyText.replaceAll(OoxmlEngine.insertionAnchorToken, '');
    final lines = cleaned.split('\n');
    final blocks = <String>[];
    final buf = <String>[];
    String? activeEnv;

    void flush() {
      if (buf.isNotEmpty) {
        blocks.add(buf.join('\n'));
        buf.clear();
      }
    }

    for (final line in lines) {
      final t = line.trim();
      if (activeEnv != null) {
        buf.add(line);
        if (RegExp('\\\\end\\{$activeEnv\\}').hasMatch(t)) {
          activeEnv = null;
          flush();
        }
        continue;
      }

      final isBreak = DocumentLayoutEngine.parseStructureAnchorLine(t) != null;
      if (isBreak) {
        flush();
        blocks.add(t);
        continue;
      }

      final envOpen = RegExp(r'^\\begin\{(table|tabular|quote)\}').firstMatch(t);
      if (envOpen != null) {
        final envName = envOpen.group(1)!;
        if (RegExp('\\\\end\\{$envName\\}').hasMatch(t)) {
          flush();
          blocks.add(line);
        } else {
          flush();
          buf.add(line);
          activeEnv = envName;
        }
        continue;
      }

      if (t.isEmpty) {
        flush();
      } else {
        buf.add(line);
      }
    }
    flush();
    return blocks;
  }

  static List<List<String>> parseTableRowsFromMarkdown(String trimmed) {
    return trimmed
        .split('\n')
        .map((r) => r.trim())
        .where((r) => r.startsWith('|'))
        .map((r) => r
            .substring(1, r.endsWith('|') ? r.length - 1 : r.length)
            .split('|')
            .map((c) => c.trim())
            .toList())
        .where((cells) => !cells.every((c) => RegExp(r'^:?-+:?$').hasMatch(c)))
        .toList();
  }

  static List<List<String>> parseTableRowsFromLatex(String trimmed) {
    final tabM = RegExp(r'\\begin\{tabular\}(?:\{[^}]*\})?([\s\S]*?)\\end\{tabular\}')
        .firstMatch(trimmed);
    final inner = tabM?.group(1) ?? trimmed;
    final rows = <List<String>>[];
    for (final rawLine in inner.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (RegExp(r'^\\(?:hline|toprule|midrule|bottomrule|centering|caption|label)\b')
          .hasMatch(line)) {
        continue;
      }
      final cleanLine = line.replaceAll(RegExp(r'\s*\\\\(?:\[[^\]]*\])?\s*$'), '').trim();
      if (cleanLine.isEmpty) continue;
      if (cleanLine.contains('&')) {
        rows.add(cleanLine.split('&').map((c) => c.trim()).toList());
      } else if (!cleanLine.startsWith('\\')) {
        rows.add([cleanLine]);
      }
    }
    return rows;
  }

  static ParsedEditBlock? classifyEditedBlock(String block, EditorFormat format) {
    final trimmed = block.trim();
    if (trimmed.isEmpty) return null;
    if (RegExp(r'^\[\^fn\d+\]:').hasMatch(trimmed) ||
        RegExp(r'^%\s*\[Footnote').hasMatch(trimmed)) {
      return null;
    }
    final anchorParsed = DocumentLayoutEngine.parseStructureAnchorLine(trimmed);
    if (anchorParsed != null) {
      if (anchorParsed.kind == 'page-break') {
        return ParsedEditBlock(
          raw: block,
          trimmed: trimmed,
          kind: 'page-break',
          content: '',
        );
      }
      if (anchorParsed.kind == 'section-break') {
        return ParsedEditBlock(
          raw: block,
          trimmed: trimmed,
          kind: 'section-break',
          content: '',
          sectionId: anchorParsed.id,
          sectionBreakType: anchorParsed.breakType ?? 'nextPage',
        );
      }
      if (anchorParsed.kind == 'toc') {
        return ParsedEditBlock(
          raw: block,
          trimmed: trimmed,
          kind: 'toc',
          content: '',
          tocId: anchorParsed.id ?? 'toc-1',
          tocMinLevel: anchorParsed.minLevel,
          tocMaxLevel: anchorParsed.maxLevel,
        );
      }
    }

    if (trimmed.startsWith(r'$$') && trimmed.endsWith(r'$$') && trimmed.length >= 4) {
      return ParsedEditBlock(
        raw: block,
        trimmed: trimmed,
        kind: 'math-block',
        content: trimmed.substring(2, trimmed.length - 2).trim(),
      );
    }

    if (format == EditorFormat.markdown && trimmed.startsWith('|')) {
      final rows = parseTableRowsFromMarkdown(trimmed);
      if (rows.isNotEmpty) {
        return ParsedEditBlock(
          raw: block,
          trimmed: trimmed,
          kind: 'table',
          content: trimmed,
          tableRows: rows,
        );
      }
    }
    if (format == EditorFormat.latex && RegExp(r'\\begin\{tabular\}').hasMatch(trimmed)) {
      final rows = parseTableRowsFromLatex(trimmed);
      if (rows.isNotEmpty) {
        return ParsedEditBlock(
          raw: block,
          trimmed: trimmed,
          kind: 'table',
          content: trimmed,
          tableRows: rows,
        );
      }
    }

    if (format == EditorFormat.markdown) {
      final hm = RegExp(r'^(#{1,6})\s+(.+)$', dotAll: true).firstMatch(trimmed);
      if (hm != null) {
        return ParsedEditBlock(
          raw: block,
          trimmed: trimmed,
          kind: 'heading',
          headingLevel: hm.group(1)!.length,
          content: hm.group(2)!,
        );
      }
      final mdLines = trimmed.split('\n');
      if (mdLines.isNotEmpty && mdLines.every((l) => RegExp(r'^\s*>').hasMatch(l))) {
        final q = mdLines.map((l) => l.replaceFirst(RegExp(r'^\s*>\s?'), '')).join('\n').trim();
        return ParsedEditBlock(
          raw: block,
          trimmed: trimmed,
          kind: 'paragraph',
          content: q,
          isQuote: true,
        );
      }
    } else {
      final lm = RegExp(r'^\\(section|subsection|subsubsection)\{(.+)\}$', dotAll: true)
          .firstMatch(trimmed);
      if (lm != null) {
        final cmd = lm.group(1)!;
        final lvl = cmd == 'section' ? 1 : (cmd == 'subsection' ? 2 : 3);
        return ParsedEditBlock(
          raw: block,
          trimmed: trimmed,
          kind: 'heading',
          headingLevel: lvl,
          content: lm.group(2)!,
        );
      }
      final qm = RegExp(r'^\\begin\{quote\}([\s\S]*?)\\end\{quote\}$').firstMatch(trimmed);
      if (qm != null) {
        return ParsedEditBlock(
          raw: block,
          trimmed: trimmed,
          kind: 'paragraph',
          content: qm.group(1)!.trim(),
          isQuote: true,
        );
      }
    }

    return ParsedEditBlock(
      raw: block,
      trimmed: trimmed,
      kind: 'paragraph',
      content: trimmed,
    );
  }

  static List<DocumentTableSummary> extractDocumentTables(
    String bodyText,
    EditorFormat format,
  ) {
    final out = <DocumentTableSummary>[];
    var idx = 0;
    for (final raw in normalizeBodyLines(bodyText)) {
      final blk = classifyEditedBlock(raw, format);
      if (blk != null && blk.kind == 'table' && blk.tableRows != null && blk.tableRows!.isNotEmpty) {
        final colCount = blk.tableRows!.map((r) => r.length).fold<int>(1, (a, b) => a > b ? a : b);
        final header = blk.tableRows!.first.join(' | ');
        out.add(DocumentTableSummary(
          tableIndex: idx,
          key: 'tbl-$idx',
          rowCount: blk.tableRows!.length,
          colCount: colCount,
          headerPreview: header.length > 80 ? header.substring(0, 80) : header,
          rows: blk.tableRows!,
        ));
        idx++;
      }
    }
    return out;
  }

  // ============================================================================
  // .docx Table Style Extraction
  // ============================================================================

  static String _normalizeBorderStyle(String? val) {
    final lower = (val ?? '').toLowerCase();
    if (lower == 'none' || lower == 'nil') return 'none';
    if (lower == 'double') return 'double';
    if (lower == 'dashed' || lower == 'dashsmallgap') return 'dashed';
    if (lower == 'dotted') return 'dotted';
    if (lower == 'thick') return 'thick';
    return 'single';
  }

  static TableBorderSpec? _parseBorderElement(XmlElement? el) {
    if (el == null) return null;
    final style = _normalizeBorderStyle(_attr(el, 'val'));
    final sz = int.tryParse(_attr(el, 'sz'));
    final color = _normalizeColorHex(_attr(el, 'color'), style == 'none' ? 'auto' : '000000');
    return TableBorderSpec(
      style: style,
      sizeEighthPt: style == 'none' ? 0 : (sz != null && sz > 0 ? sz : 4),
      color: color,
    );
  }

  static String? _parseShdFill(XmlElement? tcPrEl) {
    if (tcPrEl == null) return null;
    final shd = tcPrEl.childElements.where((e) => e.localName == 'shd').firstOrNull;
    if (shd == null) return null;
    final fill = _attr(shd, 'fill');
    if (fill.isEmpty || fill.toLowerCase() == 'auto') return null;
    return _normalizeColorHex(fill, '');
  }

  static ({
    String? fontEastAsia,
    String? fontAscii,
    int? fontSizeHalfPt,
    bool? bold,
    String? colorHex,
  }) _parseRPrTypo(XmlElement? rPrEl) {
    if (rPrEl == null) {
      return (fontEastAsia: null, fontAscii: null, fontSizeHalfPt: null, bold: null, colorHex: null);
    }
    String? ea;
    String? ascii;
    int? sz;
    bool? bold;
    String? color;
    for (final ch in rPrEl.childElements) {
      switch (ch.localName) {
        case 'rFonts':
          final e = _attr(ch, 'eastAsia');
          final a = _attr(ch, 'ascii');
          if (e.isNotEmpty) ea = e;
          if (a.isNotEmpty) ascii = a;
        case 'sz':
          final parsed = int.tryParse(_attr(ch, 'val'));
          if (parsed != null && parsed > 0) sz = parsed;
        case 'b':
          final v = _attr(ch, 'val').toLowerCase();
          bold = v != '0' && v != 'false';
        case 'color':
          final c = _attr(ch, 'val');
          if (c.isNotEmpty && c.toLowerCase() != 'auto') {
            color = _normalizeColorHex(c);
          }
      }
    }
    return (fontEastAsia: ea, fontAscii: ascii, fontSizeHalfPt: sz, bold: bold, colorHex: color);
  }

  static String? _parsePPrAlign(XmlElement? pPrEl) {
    if (pPrEl == null) return null;
    final jc = pPrEl.childElements.where((e) => e.localName == 'jc').firstOrNull;
    final v = _attr(jc, 'val');
    if (v == 'start') return 'left';
    if (v == 'end') return 'right';
    if (v == 'left' || v == 'center' || v == 'right' || v == 'both') return v;
    return null;
  }

  static TableStylePreset? _parseTableStyleElement(
    XmlElement styleEl, {
    String? sourceFileName,
  }) {
    final styleId = _attr(styleEl, 'styleId');
    if (styleId.isEmpty) return null;
    final nameEl = styleEl.childElements.where((e) => e.localName == 'name').firstOrNull;
    final styleName = _attr(nameEl, 'val').isNotEmpty ? _attr(nameEl, 'val') : styleId;

    final tblPr = styleEl.childElements.where((e) => e.localName == 'tblPr').firstOrNull;
    final tcPr = styleEl.childElements.where((e) => e.localName == 'tcPr').firstOrNull;
    final pPr = styleEl.childElements.where((e) => e.localName == 'pPr').firstOrNull;
    final rPr = styleEl.childElements.where((e) => e.localName == 'rPr').firstOrNull;
    final tblStylePrs = styleEl.childElements.where((e) => e.localName == 'tblStylePr').toList();

    final isTableNormal = styleId.toLowerCase() == 'tablenormal' ||
        styleName.toLowerCase() == 'normal table';
    final hasBordersOrShading =
        (tblPr != null && tblPr.childElements.any((e) => e.localName == 'tblBorders')) ||
            _parseShdFill(tcPr) != null ||
            tblStylePrs.isNotEmpty;
    if (isTableNormal && !hasBordersOrShading) return null;

    final now = DateTime.now().toIso8601String();
    var preset = createBlankTablePreset(styleName).copyWith(
      id: 'tbl_docx_${styleId}_${DateTime.now().millisecondsSinceEpoch}',
      name: styleName,
      description: sourceFileName != null ? '提取自 $sourceFileName ($styleId)' : 'Word 表格样式 ($styleId)',
      source: 'docx-extracted',
      sourceFileName: sourceFileName,
      createdAt: now,
      updatedAt: now,
      extractedStyleId: styleId,
      rawTableStyleXml: styleEl.toXmlString(),
      rawTblPrXml: tblPr?.toXmlString(),
    );

    if (tblPr != null) {
      for (final ch in tblPr.childElements) {
        switch (ch.localName) {
          case 'jc':
            final v = _attr(ch, 'val');
            if (v == 'left' || v == 'center' || v == 'right') {
              preset = preset.copyWith(alignment: v);
            } else if (v == 'start') {
              preset = preset.copyWith(alignment: 'left');
            } else if (v == 'end') {
              preset = preset.copyWith(alignment: 'right');
            }
          case 'tblW':
            final wt = _attr(ch, 'type');
            final w = int.tryParse(_attr(ch, 'w'));
            preset = preset.copyWith(
              widthType: (wt == 'pct' || wt == 'dxa' || wt == 'auto') ? wt : null,
              widthValue: (w != null && w >= 0) ? w : null,
            );
          case 'tblBorders':
            for (final b in ch.childElements) {
              final spec = _parseBorderElement(b);
              if (spec == null) continue;
              switch (b.localName) {
                case 'top':
                  preset = preset.copyWith(borderTop: spec);
                case 'bottom':
                  preset = preset.copyWith(borderBottom: spec);
                case 'left':
                case 'start':
                  preset = preset.copyWith(borderLeft: spec);
                case 'right':
                case 'end':
                  preset = preset.copyWith(borderRight: spec);
                case 'insideH':
                  preset = preset.copyWith(borderInsideH: spec);
                case 'insideV':
                  preset = preset.copyWith(borderInsideV: spec);
              }
            }
          case 'tblCellMar':
            for (final m in ch.childElements) {
              final w = int.tryParse(_attr(m, 'w'));
              if (w == null) continue;
              switch (m.localName) {
                case 'top':
                  preset = preset.copyWith(cellMarginTopTwips: w);
                case 'bottom':
                  preset = preset.copyWith(cellMarginBottomTwips: w);
                case 'left':
                case 'start':
                  preset = preset.copyWith(cellMarginLeftTwips: w);
                case 'right':
                case 'end':
                  preset = preset.copyWith(cellMarginRightTwips: w);
              }
            }
        }
      }
    }

    if (tcPr != null) {
      final vAlign = tcPr.childElements.where((e) => e.localName == 'vAlign').firstOrNull;
      final va = _attr(vAlign, 'val');
      if (va == 'top' || va == 'center' || va == 'bottom') {
        preset = preset.copyWith(cellVAlign: va);
      }
      final fill = _parseShdFill(tcPr);
      if (fill != null) preset = preset.copyWith(headerFillHex: fill);
    }

    if (pPr != null) {
      final align = _parsePPrAlign(pPr);
      if (align != null) {
        preset = preset.copyWith(bodyAlignment: align, headerAlignment: align);
      }
      final sp = pPr.childElements.where((e) => e.localName == 'spacing').firstOrNull;
      final line = int.tryParse(_attr(sp, 'line'));
      if (line != null && line > 0) preset = preset.copyWith(lineSpacing: line);
    }

    final bodyTypo = _parseRPrTypo(rPr);
    preset = preset.copyWith(
      bodyFontEastAsia: bodyTypo.fontEastAsia,
      bodyFontAscii: bodyTypo.fontAscii,
      bodyFontSizeHalfPt: bodyTypo.fontSizeHalfPt,
      bodyColorHex: bodyTypo.colorHex,
    );

    for (final tsp in tblStylePrs) {
      final type = _attr(tsp, 'type');
      final subTcPr = tsp.childElements.where((e) => e.localName == 'tcPr').firstOrNull;
      final subPPr = tsp.childElements.where((e) => e.localName == 'pPr').firstOrNull;
      final subRPr = tsp.childElements.where((e) => e.localName == 'rPr').firstOrNull;
      if (type == 'firstRow') {
        final hFill = _parseShdFill(subTcPr);
        if (hFill != null) preset = preset.copyWith(headerFillHex: hFill);
        final tcBorders =
            subTcPr?.childElements.where((e) => e.localName == 'tcBorders').firstOrNull;
        final bottomEl =
            tcBorders?.childElements.where((e) => e.localName == 'bottom').firstOrNull;
        final hb = _parseBorderElement(bottomEl);
        if (hb != null && hb.style != 'none') {
          preset = preset.copyWith(headerBottomBorder: hb);
        }
        final hAlign = _parsePPrAlign(subPPr);
        if (hAlign != null) preset = preset.copyWith(headerAlignment: hAlign);
        final hTypo = _parseRPrTypo(subRPr);
        preset = preset.copyWith(
          headerFontEastAsia: hTypo.fontEastAsia,
          headerFontAscii: hTypo.fontAscii,
          headerFontSizeHalfPt: hTypo.fontSizeHalfPt,
          headerBold: hTypo.bold,
          headerColorHex: hTypo.colorHex,
        );
      } else if (type == 'band1Horz') {
        final bandFill = _parseShdFill(subTcPr);
        if (bandFill != null) {
          preset = preset.copyWith(bandedRows: true, bandedRowFillHex: bandFill);
        }
      }
    }

    return preset;
  }

  static TableStylePreset? extractTablePresetFromSampleXml(
    String rawTableXml, {
    String name = '提取的表格样式',
    String? sourceFileName,
  }) {
    if (rawTableXml.trim().isEmpty) return null;
    try {
      final wrapped = rawTableXml.contains('xmlns:w=')
          ? rawTableXml
          : '<w:document xmlns:w="$_wNs">$rawTableXml</w:document>';
      final doc = XmlDocument.parse(wrapped);
      final tblEl = doc.rootElement.localName == 'tbl'
          ? doc.rootElement
          : doc.rootElement.childElements.where((e) => e.localName == 'tbl').firstOrNull;
      if (tblEl == null) return null;

      final tblPr = tblEl.childElements.where((e) => e.localName == 'tblPr').firstOrNull;
      final trs = tblEl.childElements.where((e) => e.localName == 'tr').toList();
      final now = DateTime.now().toIso8601String();
      var preset = createBlankTablePreset(name).copyWith(
        id: 'tbl_sample_${DateTime.now().millisecondsSinceEpoch}',
        name: name,
        description: sourceFileName != null ? '从 $sourceFileName 表格范例提取' : '从文档表格范例提取',
        source: 'docx-extracted',
        sourceFileName: sourceFileName,
        createdAt: now,
        updatedAt: now,
        rawTblPrXml: tblPr?.toXmlString(),
      );

      if (tblPr != null) {
        for (final ch in tblPr.childElements) {
          switch (ch.localName) {
            case 'tblStyle':
              final sid = _attr(ch, 'val');
              if (sid.isNotEmpty) preset = preset.copyWith(extractedStyleId: sid);
            case 'jc':
              final v = _attr(ch, 'val');
              if (v == 'left' || v == 'center' || v == 'right') {
                preset = preset.copyWith(alignment: v);
              }
            case 'tblW':
              final wt = _attr(ch, 'type');
              final w = int.tryParse(_attr(ch, 'w'));
              preset = preset.copyWith(
                widthType: (wt == 'pct' || wt == 'dxa' || wt == 'auto') ? wt : null,
                widthValue: (w != null && w >= 0) ? w : null,
              );
            case 'tblBorders':
              for (final b in ch.childElements) {
                final spec = _parseBorderElement(b);
                if (spec == null) continue;
                switch (b.localName) {
                  case 'top':
                    preset = preset.copyWith(borderTop: spec);
                  case 'bottom':
                    preset = preset.copyWith(borderBottom: spec);
                  case 'left':
                  case 'start':
                    preset = preset.copyWith(borderLeft: spec);
                  case 'right':
                  case 'end':
                    preset = preset.copyWith(borderRight: spec);
                  case 'insideH':
                    preset = preset.copyWith(borderInsideH: spec);
                  case 'insideV':
                    preset = preset.copyWith(borderInsideV: spec);
                }
              }
            case 'tblCellMar':
              for (final m in ch.childElements) {
                final w = int.tryParse(_attr(m, 'w'));
                if (w == null) continue;
                switch (m.localName) {
                  case 'top':
                    preset = preset.copyWith(cellMarginTopTwips: w);
                  case 'bottom':
                    preset = preset.copyWith(cellMarginBottomTwips: w);
                  case 'left':
                  case 'start':
                    preset = preset.copyWith(cellMarginLeftTwips: w);
                  case 'right':
                  case 'end':
                    preset = preset.copyWith(cellMarginRightTwips: w);
                }
              }
          }
        }
      }

      if (trs.isNotEmpty) {
        final trPr0 = trs.first.childElements.where((e) => e.localName == 'trPr').firstOrNull;
        if (trPr0 != null) {
          preset = preset.copyWith(
            repeatHeaderRow: trPr0.childElements.any((e) => e.localName == 'tblHeader'),
            cantSplitRows: trPr0.childElements.any((e) => e.localName == 'cantSplit'),
          );
        }
        final firstTc = trs.first.childElements.where((e) => e.localName == 'tc').firstOrNull;
        final firstTcPr = firstTc?.childElements.where((e) => e.localName == 'tcPr').firstOrNull;
        if (firstTcPr != null) {
          final fill = _parseShdFill(firstTcPr);
          if (fill != null) preset = preset.copyWith(headerFillHex: fill);
          final va = _attr(
            firstTcPr.childElements.where((e) => e.localName == 'vAlign').firstOrNull,
            'val',
          );
          if (va == 'top' || va == 'center' || va == 'bottom') {
            preset = preset.copyWith(cellVAlign: va);
          }
          final tcBorders =
              firstTcPr.childElements.where((e) => e.localName == 'tcBorders').firstOrNull;
          final hb = _parseBorderElement(
            tcBorders?.childElements.where((e) => e.localName == 'bottom').firstOrNull,
          );
          if (hb != null && hb.style != 'none') {
            preset = preset.copyWith(headerBottomBorder: hb);
          }
        }
        final firstP = firstTc?.childElements.where((e) => e.localName == 'p').firstOrNull;
        final firstPPr = firstP?.childElements.where((e) => e.localName == 'pPr').firstOrNull;
        final hAlign = _parsePPrAlign(firstPPr);
        if (hAlign != null) preset = preset.copyWith(headerAlignment: hAlign);
        final firstR = firstP?.childElements.where((e) => e.localName == 'r').firstOrNull;
        final firstRPr = firstR?.childElements.where((e) => e.localName == 'rPr').firstOrNull;
        final hTypo = _parseRPrTypo(firstRPr);
        preset = preset.copyWith(
          headerFontEastAsia: hTypo.fontEastAsia,
          headerFontAscii: hTypo.fontAscii,
          headerFontSizeHalfPt: hTypo.fontSizeHalfPt,
          headerBold: hTypo.bold,
          headerColorHex: hTypo.colorHex,
        );
      }

      if (trs.length > 1) {
        final bodyTc = trs[1].childElements.where((e) => e.localName == 'tc').firstOrNull;
        final bodyTcPr = bodyTc?.childElements.where((e) => e.localName == 'tcPr').firstOrNull;
        final bodyFill = _parseShdFill(bodyTcPr);
        if (bodyFill != null) {
          preset = preset.copyWith(bandedRows: true, bandedRowFillHex: bodyFill);
        }
        final bodyP = bodyTc?.childElements.where((e) => e.localName == 'p').firstOrNull;
        final bodyPPr = bodyP?.childElements.where((e) => e.localName == 'pPr').firstOrNull;
        final bAlign = _parsePPrAlign(bodyPPr);
        if (bAlign != null) preset = preset.copyWith(bodyAlignment: bAlign);
        final bodyR = bodyP?.childElements.where((e) => e.localName == 'r').firstOrNull;
        final bodyRPr = bodyR?.childElements.where((e) => e.localName == 'rPr').firstOrNull;
        final bTypo = _parseRPrTypo(bodyRPr);
        preset = preset.copyWith(
          bodyFontEastAsia: bTypo.fontEastAsia,
          bodyFontAscii: bTypo.fontAscii,
          bodyFontSizeHalfPt: bTypo.fontSizeHalfPt,
          bodyColorHex: bTypo.colorHex,
        );
      }

      return preset;
    } catch (_) {
      return null;
    }
  }

  static List<TableStylePreset> extractTablePresetsFromDocx(
    Uint8List bytes, {
    String sourceFileName = 'document.docx',
  }) {
    final arch = ZipDecoder().decodeBytes(bytes);
    final out = <TableStylePreset>[];
    final seenIds = <String>{};

    final stylesFile = arch.findFile('word/styles.xml');
    if (stylesFile != null) {
      final stylesXml = utf8.decode(stylesFile.content as List<int>, allowMalformed: true);
      final sDoc = XmlDocument.parse(stylesXml);
      for (final el in sDoc.descendants.whereType<XmlElement>()) {
        if (el.localName != 'style' || _attr(el, 'type') != 'table') continue;
        final preset = _parseTableStyleElement(el, sourceFileName: sourceFileName);
        if (preset != null) {
          out.add(preset);
          if (preset.extractedStyleId != null) seenIds.add(preset.extractedStyleId!);
        }
      }
    }

    final docFile = arch.findFile('word/document.xml');
    if (docFile != null) {
      final docXml = utf8.decode(docFile.content as List<int>, allowMalformed: true);
      final dDoc = XmlDocument.parse(docXml);
      var sampleSeq = 1;
      for (final el in dDoc.descendants.whereType<XmlElement>()) {
        if (el.localName != 'tbl') continue;
        final rawXml = el.toXmlString();
        final hasDirect = RegExp(r'<(?:w:)?(?:tblBorders|tcBorders|shd)\b').hasMatch(rawXml);
        if (out.isEmpty || hasDirect) {
          final stem = sourceFileName.replaceAll(RegExp(r'\.docx?$', caseSensitive: false), '');
          final extracted = extractTablePresetFromSampleXml(
            rawXml,
            name: '$stem 表格#$sampleSeq',
            sourceFileName: sourceFileName,
          );
          if (extracted != null) {
            if (extracted.extractedStyleId != null &&
                seenIds.contains(extracted.extractedStyleId) &&
                !hasDirect) {
              continue;
            }
            out.add(extracted);
            sampleSeq++;
          }
        }
      }
    }
    return out;
  }

  // ============================================================================
  // OOXML Table Rendering & Stylesheet Upsert
  // ============================================================================

  static String _borderTagXml(String tagName, TableBorderSpec spec) {
    if (spec.style == 'none' || spec.sizeEighthPt <= 0) {
      return '<w:$tagName w:val="none" w:sz="0" w:space="0" w:color="auto"/>';
    }
    final color = _normalizeColorHex(spec.color, '000000');
    final sz = spec.sizeEighthPt.clamp(2, 96);
    return '<w:$tagName w:val="${_escapeXml(spec.style)}" w:sz="$sz" w:space="0" w:color="${_escapeXml(color)}"/>';
  }

  static String _buildPresetCellRPrXml(TableStylePreset preset, bool isHeader) {
    final ea = isHeader ? preset.headerFontEastAsia : preset.bodyFontEastAsia;
    final ascii = isHeader ? preset.headerFontAscii : preset.bodyFontAscii;
    final sz = isHeader ? preset.headerFontSizeHalfPt : preset.bodyFontSizeHalfPt;
    final bold = isHeader ? preset.headerBold : false;
    final color = isHeader ? preset.headerColorHex : preset.bodyColorHex;

    final parts = <String>[];
    if ((ea != null && ea.isNotEmpty) || (ascii != null && ascii.isNotEmpty)) {
      final attrs = <String>[];
      if (ascii != null && ascii.isNotEmpty) attrs.add('w:ascii="${_escapeXml(ascii)}"');
      if (ea != null && ea.isNotEmpty) attrs.add('w:eastAsia="${_escapeXml(ea)}"');
      if (ascii != null && ascii.isNotEmpty) attrs.add('w:hAnsi="${_escapeXml(ascii)}"');
      parts.add('<w:rFonts ${attrs.join(' ')}/>');
    }
    if (bold) parts.add('<w:b/>');
    if (color != null && color.isNotEmpty && color.toLowerCase() != 'auto') {
      parts.add('<w:color w:val="${_escapeXml(_normalizeColorHex(color))}"/>');
    }
    if (sz != null && sz > 0) {
      parts.add('<w:sz w:val="$sz"/>');
      parts.add('<w:szCs w:val="$sz"/>');
    }
    return parts.isNotEmpty ? '<w:rPr>${parts.join()}</w:rPr>' : '';
  }

  static String buildStyledTableXml({
    required List<List<String>> rows,
    required TableStylePreset preset,
    required String Function(String cellText, String defaultRPrXml) renderCellInline,
  }) {
    final colCount = rows.map((r) => r.length).fold<int>(1, (a, b) => a > b ? a : b);
    final totalWidth = preset.widthType == 'dxa' ? preset.widthValue.clamp(2400, 20000) : 9000;
    final colW = (totalWidth ~/ colCount).clamp(600, 12000);

    final tblPr = StringBuffer();
    if (preset.extractedStyleId != null && preset.extractedStyleId!.isNotEmpty) {
      tblPr.write('<w:tblStyle w:val="${_escapeXml(preset.extractedStyleId!)}"/>');
    }
    tblPr.write(
        '<w:tblW w:w="${preset.widthValue < 0 ? 0 : preset.widthValue}" w:type="${_escapeXml(preset.widthType)}"/>');
    tblPr.write('<w:jc w:val="${_escapeXml(preset.alignment)}"/>');
    tblPr.write(
      '<w:tblBorders>${_borderTagXml('top', preset.borderTop)}${_borderTagXml('left', preset.borderLeft)}${_borderTagXml('bottom', preset.borderBottom)}${_borderTagXml('right', preset.borderRight)}${_borderTagXml('insideH', preset.borderInsideH)}${_borderTagXml('insideV', preset.borderInsideV)}</w:tblBorders>',
    );
    tblPr.write(
      '<w:tblCellMar><w:top w:w="${preset.cellMarginTopTwips}" w:type="dxa"/><w:left w:w="${preset.cellMarginLeftTwips}" w:type="dxa"/><w:bottom w:w="${preset.cellMarginBottomTwips}" w:type="dxa"/><w:right w:w="${preset.cellMarginRightTwips}" w:type="dxa"/></w:tblCellMar>',
    );
    tblPr.write(
      '<w:tblLook w:val="04A0" w:firstRow="1" w:lastRow="0" w:firstColumn="0" w:lastColumn="0" w:noHBand="${preset.bandedRows ? '0' : '1'}" w:noVBand="1"/>',
    );

    final tblGrid = '<w:tblGrid>${'<w:gridCol w:w="$colW"/>' * colCount}</w:tblGrid>';
    final headerRPr = _buildPresetCellRPrXml(preset, true);
    final bodyRPr = _buildPresetCellRPrXml(preset, false);

    final trsBuf = StringBuffer();
    for (var rIdx = 0; rIdx < rows.length; rIdx++) {
      final row = rows[rIdx];
      final isHeader = rIdx == 0;
      final trPr = StringBuffer();
      if (preset.cantSplitRows) trPr.write('<w:cantSplit/>');
      if (isHeader && preset.repeatHeaderRow) trPr.write('<w:tblHeader/>');
      final trPrXml = trPr.isNotEmpty ? '<w:trPr>$trPr</w:trPr>' : '';

      final rowAlign = isHeader ? preset.headerAlignment : preset.bodyAlignment;
      final pPrBuf = StringBuffer();
      if (preset.lineSpacing != null && preset.lineSpacing! > 0) {
        pPrBuf.write(
            '<w:spacing w:before="0" w:after="0" w:line="${preset.lineSpacing}" w:lineRule="auto"/>');
      } else {
        pPrBuf.write('<w:spacing w:before="0" w:after="0"/>');
      }
      if (rowAlign != null && rowAlign.isNotEmpty) {
        pPrBuf.write('<w:jc w:val="${_escapeXml(rowAlign)}"/>');
      }
      final cellPPrXml = '<w:pPr>$pPrBuf</w:pPr>';

      final rowFill = isHeader
          ? preset.headerFillHex
          : (preset.bandedRows && rIdx % 2 == 1 ? preset.bandedRowFillHex : null);

      trsBuf.write('<w:tr>$trPrXml');
      for (var cIdx = 0; cIdx < colCount; cIdx++) {
        final cellText = cIdx < row.length ? row[cIdx] : '';
        final tcPr = StringBuffer('<w:tcW w:w="$colW" w:type="dxa"/>');
        if (isHeader &&
            preset.headerBottomBorder != null &&
            preset.headerBottomBorder!.style != 'none') {
          tcPr.write('<w:tcBorders>${_borderTagXml('bottom', preset.headerBottomBorder!)}</w:tcBorders>');
        }
        if (rowFill != null && rowFill.isNotEmpty && rowFill.toLowerCase() != 'auto') {
          tcPr.write(
              '<w:shd w:val="clear" w:color="auto" w:fill="${_escapeXml(_normalizeColorHex(rowFill))}"/>');
        }
        tcPr.write('<w:vAlign w:val="${_escapeXml(preset.cellVAlign)}"/>');
        final runs = renderCellInline(cellText, isHeader ? headerRPr : bodyRPr);
        trsBuf.write('<w:tc><w:tcPr>$tcPr</w:tcPr><w:p>$cellPPrXml$runs</w:p></w:tc>');
      }
      trsBuf.write('</w:tr>');
    }

    return '<w:tbl><w:tblPr>$tblPr</w:tblPr>$tblGrid$trsBuf</w:tbl>';
  }

  static void upsertTableStyleInFileMap(
    Map<String, ArchiveFile> targetFiles,
    TableStylePreset preset,
  ) {
    if (preset.rawTableStyleXml == null ||
        preset.rawTableStyleXml!.trim().isEmpty ||
        preset.extractedStyleId == null ||
        preset.extractedStyleId!.trim().isEmpty) {
      return;
    }
    final existingFile = targetFiles['word/styles.xml'];
    final existingStr = existingFile != null
        ? utf8.decode(existingFile.content as List<int>, allowMalformed: true)
        : '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<w:styles xmlns:w="$_wNs"><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style></w:styles>';
    final doc = XmlDocument.parse(existingStr);
    final root = doc.rootElement;
    root.children.removeWhere(
      (n) => n is XmlElement && n.localName == 'style' && _attr(n, 'styleId') == preset.extractedStyleId,
    );
    final wrapped = preset.rawTableStyleXml!.contains('xmlns:w=')
        ? preset.rawTableStyleXml!
        : preset.rawTableStyleXml!.replaceFirst(RegExp(r'^<w:style\b'), '<w:style xmlns:w="$_wNs"');
    root.children.add(XmlDocument.parse(wrapped).rootElement.copy());
    final outBytes = utf8.encode(doc.toXmlString());
    targetFiles['word/styles.xml'] = ArchiveFile('word/styles.xml', outBytes.length, outBytes);
  }

  // ============================================================================
  // Long Quote Style Synthesis, Extraction & 3-Layer Detection
  // ============================================================================

  static String computeLongQuoteParagraphKey(String plainText, [int occurrenceIndex = 0]) {
    final normalized = plainText.replaceAll(RegExp(r'\s+'), ' ').trim();
    var hash = 0x811c9dc5;
    for (var i = 0; i < normalized.length; i++) {
      hash = (hash ^ normalized.codeUnitAt(i)) & 0xffffffff;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return 'lq_${hash.toRadixString(16).padLeft(8, '0')}_$occurrenceIndex';
  }

  static String synthesizeLongQuotePPrXml(
    LongQuoteStyleSpec style, {
    String styleId = 'ArcLongQuote',
  }) {
    final parts = <String>[];
    if (styleId.isNotEmpty) {
      parts.add('<w:pStyle w:val="${_escapeXml(styleId)}"/>');
    }
    if (style.leftBorderColorHex != null &&
        style.leftBorderColorHex!.isNotEmpty &&
        (style.leftBorderSizeEighthPt ?? 0) > 0) {
      final bColor = _normalizeColorHex(style.leftBorderColorHex, 'CBD5E1');
      final bSz = (style.leftBorderSizeEighthPt ?? 12).clamp(2, 96);
      parts.add(
          '<w:pBdr><w:left w:val="single" w:sz="$bSz" w:space="8" w:color="${_escapeXml(bColor)}"/></w:pBdr>');
    }
    if (style.shadingFillHex != null &&
        style.shadingFillHex!.isNotEmpty &&
        style.shadingFillHex!.toLowerCase() != 'auto') {
      parts.add(
          '<w:shd w:val="clear" w:color="auto" w:fill="${_escapeXml(_normalizeColorHex(style.shadingFillHex))}"/>');
    }
    if (style.spaceBeforeTwips != null ||
        style.spaceAfterTwips != null ||
        style.lineSpacing != null ||
        style.lineRule != null) {
      final attrs = <String>[];
      if (style.spaceBeforeTwips != null) attrs.add('w:before="${style.spaceBeforeTwips}"');
      if (style.spaceAfterTwips != null) attrs.add('w:after="${style.spaceAfterTwips}"');
      if (style.lineSpacing != null) attrs.add('w:line="${style.lineSpacing}"');
      if (style.lineRule != null && style.lineRule!.isNotEmpty) {
        attrs.add('w:lineRule="${_escapeXml(style.lineRule!)}"');
      }
      parts.add('<w:spacing ${attrs.join(' ')}/>');
    }
    if (style.leftIndentTwips != null ||
        style.rightIndentTwips != null ||
        style.firstLineIndentTwips != null) {
      final attrs = <String>[];
      if (style.leftIndentTwips != null) attrs.add('w:left="${style.leftIndentTwips}"');
      if (style.rightIndentTwips != null) attrs.add('w:right="${style.rightIndentTwips}"');
      if (style.firstLineIndentTwips != null) {
        attrs.add('w:firstLine="${style.firstLineIndentTwips}"');
      }
      parts.add('<w:ind ${attrs.join(' ')}/>');
    }
    if (style.alignment != null && style.alignment!.isNotEmpty) {
      parts.add('<w:jc w:val="${_escapeXml(style.alignment!)}"/>');
    }
    return parts.isNotEmpty ? '<w:pPr>${parts.join()}</w:pPr>' : '';
  }

  static String synthesizeLongQuoteRPrXml(LongQuoteStyleSpec style) {
    final parts = <String>[];
    final ea = style.fontEastAsia;
    final ascii = style.fontAscii;
    if ((ea != null && ea.isNotEmpty) || (ascii != null && ascii.isNotEmpty)) {
      final attrs = <String>[];
      if (ascii != null && ascii.isNotEmpty) attrs.add('w:ascii="${_escapeXml(ascii)}"');
      if (ea != null && ea.isNotEmpty) attrs.add('w:eastAsia="${_escapeXml(ea)}"');
      if (ascii != null && ascii.isNotEmpty) attrs.add('w:hAnsi="${_escapeXml(ascii)}"');
      parts.add('<w:rFonts ${attrs.join(' ')}/>');
    }
    if (style.bold) parts.add('<w:b/>');
    if (style.italic) parts.add('<w:i/>');
    if (style.colorHex != null &&
        style.colorHex!.isNotEmpty &&
        style.colorHex!.toLowerCase() != 'auto') {
      parts.add('<w:color w:val="${_escapeXml(_normalizeColorHex(style.colorHex))}"/>');
    }
    if (style.fontSizeHalfPt != null && style.fontSizeHalfPt! > 0) {
      parts.add('<w:sz w:val="${style.fontSizeHalfPt}"/>');
      parts.add('<w:szCs w:val="${style.fontSizeHalfPt}"/>');
    }
    return parts.isNotEmpty ? '<w:rPr>${parts.join()}</w:rPr>' : '';
  }

  static void upsertLongQuoteStyleInFileMap(
    Map<String, ArchiveFile> targetFiles,
    LongQuoteStyleSpec style, {
    String styleId = 'ArcLongQuote',
  }) {
    final existingFile = targetFiles['word/styles.xml'];
    final existingStr = existingFile != null
        ? utf8.decode(existingFile.content as List<int>, allowMalformed: true)
        : '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<w:styles xmlns:w="$_wNs"><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style></w:styles>';
    final doc = XmlDocument.parse(existingStr);
    final root = doc.rootElement;
    root.children.removeWhere(
      (n) => n is XmlElement && n.localName == 'style' && _attr(n, 'styleId') == styleId,
    );
    final pPrXml = synthesizeLongQuotePPrXml(style, styleId: '');
    final rPrXml = synthesizeLongQuoteRPrXml(style);
    final styleXml =
        '<w:style xmlns:w="$_wNs" w:type="paragraph" w:styleId="${_escapeXml(styleId)}"><w:name w:val="Arc Long Quote"/><w:basedOn w:val="Normal"/>$pPrXml$rPrXml</w:style>';
    root.children.add(XmlDocument.parse(styleXml).rootElement.copy());
    final outBytes = utf8.encode(doc.toXmlString());
    targetFiles['word/styles.xml'] = ArchiveFile('word/styles.xml', outBytes.length, outBytes);
  }

  static LongQuoteStyleSpec? extractLongQuoteStyleFromTemplate(ExportTemplate? tpl) {
    final spec = tpl?.kind == 'word' ? tpl?.word?.roleStyles['longQuote'] : null;
    if (spec == null) return null;
    const def = LongQuoteStyleSpec();
    return LongQuoteStyleSpec(
      fontEastAsia: spec.fontEastAsia ?? def.fontEastAsia,
      fontAscii: spec.fontAscii ?? def.fontAscii,
      fontSizeHalfPt: spec.fontSizeHalfPt ?? def.fontSizeHalfPt,
      italic: spec.italic ?? false,
      bold: spec.bold ?? false,
      colorHex: spec.colorHex ?? def.colorHex,
      alignment: spec.alignment == 'distribute' ? 'both' : (spec.alignment ?? 'both'),
      leftIndentTwips: spec.leftIndentTwips ?? 720,
      rightIndentTwips: spec.rightIndentTwips ?? 360,
      firstLineIndentTwips: spec.firstLineIndentTwips ?? 0,
      spaceBeforeTwips: spec.spaceBeforeTwips ?? 120,
      spaceAfterTwips: spec.spaceAfterTwips ?? 120,
      lineSpacing: spec.lineSpacing ?? 276,
      lineRule: spec.lineRule ?? 'auto',
      leftBorderColorHex: def.leftBorderColorHex,
      leftBorderSizeEighthPt: def.leftBorderSizeEighthPt,
    );
  }

  static LongQuoteStyleSpec _parsePPrXmlIntoLongQuoteStyle(
    String? pPrXml,
    LongQuoteStyleSpec base,
  ) {
    if (pPrXml == null || pPrXml.trim().isEmpty) return base;
    try {
      final wrapped = pPrXml.contains('xmlns:w=')
          ? pPrXml
          : pPrXml.replaceFirst(RegExp(r'^<w:pPr\b'), '<w:pPr xmlns:w="$_wNs"');
      final root = XmlDocument.parse(wrapped).rootElement;
      var out = base;
      for (final ch in root.childElements) {
        switch (ch.localName) {
          case 'ind':
            final l = int.tryParse(_attr(ch, 'left').isNotEmpty ? _attr(ch, 'left') : _attr(ch, 'start'));
            final r = int.tryParse(_attr(ch, 'right').isNotEmpty ? _attr(ch, 'right') : _attr(ch, 'end'));
            final fl = int.tryParse(_attr(ch, 'firstLine'));
            out = out.copyWith(
              leftIndentTwips: l,
              rightIndentTwips: r,
              firstLineIndentTwips: fl,
            );
          case 'spacing':
            final b = int.tryParse(_attr(ch, 'before'));
            final a = int.tryParse(_attr(ch, 'after'));
            final line = int.tryParse(_attr(ch, 'line'));
            final lr = _attr(ch, 'lineRule');
            out = out.copyWith(
              spaceBeforeTwips: b,
              spaceAfterTwips: a,
              lineSpacing: line,
              lineRule: (lr == 'auto' || lr == 'exact' || lr == 'atLeast') ? lr : null,
            );
          case 'jc':
            final val = _attr(ch, 'val');
            if (val == 'left' || val == 'center' || val == 'right' || val == 'both') {
              out = out.copyWith(alignment: val);
            }
          case 'pBdr':
            final leftB = ch.childElements.where((e) => e.localName == 'left').firstOrNull;
            if (leftB != null) {
              final c = _attr(leftB, 'color');
              final sz = int.tryParse(_attr(leftB, 'sz'));
              out = out.copyWith(
                leftBorderColorHex:
                    (c.isNotEmpty && c.toLowerCase() != 'auto') ? _normalizeColorHex(c) : null,
                leftBorderSizeEighthPt: (sz != null && sz > 0) ? sz : null,
              );
            }
          case 'shd':
            final fill = _attr(ch, 'fill');
            if (fill.isNotEmpty && fill.toLowerCase() != 'auto') {
              out = out.copyWith(shadingFillHex: _normalizeColorHex(fill));
            }
        }
      }
      return out;
    } catch (_) {
      return base;
    }
  }

  static LongQuoteStyleSpec? extractLongQuoteStyleFromDocx(Uint8List bytes) {
    final bundle = OoxmlEngine.parseDocxBytes(bytes);
    final quoteRegex = RegExp(r'quote|quotation|引文|引用|摘录|blocktext', caseSensitive: false);

    for (final b in bundle.blocks) {
      if (b.kind != 'paragraph') continue;
      final styleDef = b.pStyleId != null ? bundle.stylesMap[b.pStyleId] : null;
      final isNameHit = quoteRegex.hasMatch('${b.pStyleId ?? ''} ${styleDef?.name ?? ''}');
      var out = defaultLongQuoteConfig.style;
      out = _parsePPrXmlIntoLongQuoteStyle(styleDef?.pPrXml, out);
      out = _parsePPrXmlIntoLongQuoteStyle(b.pPrXml, out);
      final isIndentHit = (out.leftIndentTwips ?? 0) >= 400 && (out.firstLineIndentTwips ?? 0) == 0;
      if (!isNameHit && !isIndentHit) continue;

      for (final rawRPr in [styleDef?.rPrXml, b.dominantRPrXml]) {
        if (rawRPr == null || rawRPr.isEmpty) continue;
        final wrapped = rawRPr.contains('xmlns:w=')
            ? rawRPr
            : rawRPr.replaceFirst(RegExp(r'^<w:rPr\b'), '<w:rPr xmlns:w="$_wNs"');
        final root = XmlDocument.parse(wrapped).rootElement;
        final typo = _parseRPrTypo(root);
        out = out.copyWith(
          fontEastAsia: typo.fontEastAsia,
          fontAscii: typo.fontAscii,
          fontSizeHalfPt: typo.fontSizeHalfPt,
          bold: typo.bold,
          colorHex: typo.colorHex,
        );
        final iEl = root.childElements.where((e) => e.localName == 'i').firstOrNull;
        if (iEl != null) {
          final iv = _attr(iEl, 'val').toLowerCase();
          out = out.copyWith(italic: iv != '0' && iv != 'false');
        }
      }
      return out;
    }

    for (final def in bundle.stylesMap.values) {
      if (def.type != 'paragraph') continue;
      if (!quoteRegex.hasMatch('${def.styleId} ${def.name}')) continue;
      var out = defaultLongQuoteConfig.style;
      out = _parsePPrXmlIntoLongQuoteStyle(def.pPrXml, out);
      if (def.rPrXml != null && def.rPrXml!.isNotEmpty) {
        final wrapped = def.rPrXml!.contains('xmlns:w=')
            ? def.rPrXml!
            : def.rPrXml!.replaceFirst(RegExp(r'^<w:rPr\b'), '<w:rPr xmlns:w="$_wNs"');
        final typo = _parseRPrTypo(XmlDocument.parse(wrapped).rootElement);
        out = out.copyWith(
          fontEastAsia: typo.fontEastAsia,
          fontAscii: typo.fontAscii,
          fontSizeHalfPt: typo.fontSizeHalfPt,
          bold: typo.bold,
          colorHex: typo.colorHex,
        );
      }
      return out;
    }

    return null;
  }

  static Set<String> extractDocxQuoteKeysFromBase64(String? baseDocxBase64) {
    if (baseDocxBase64 == null || baseDocxBase64.trim().isEmpty) return const {};
    try {
      final bytes = base64Decode(baseDocxBase64);
      final bundle = OoxmlEngine.parseDocxBytes(bytes);
      final quoteRegex = RegExp(r'quote|quotation|引文|引用|摘录|blocktext', caseSensitive: false);
      final keys = <String>{};
      final occByNorm = <String, int>{};

      for (var i = 0; i < bundle.blocks.length; i++) {
        final b = bundle.blocks[i];
        if (b.kind != 'paragraph') continue;
        final plain = b.segments.map((s) => s.text).join().trim();
        if (plain.isEmpty) continue;
        final norm = plain.replaceAll(RegExp(r'\s+'), ' ').trim();
        final occ = occByNorm[norm] ?? 0;
        occByNorm[norm] = occ + 1;

        final styleDef = b.pStyleId != null ? bundle.stylesMap[b.pStyleId] : null;
        final label = '${b.pStyleId ?? ''} ${styleDef?.name ?? ''}';
        var isQuoteStyle = quoteRegex.hasMatch(label);
        if (!isQuoteStyle) {
          final pPr = b.pPrXml ?? styleDef?.pPrXml ?? '';
          if (pPr.isNotEmpty && !RegExp(r'<(?:w:)?numPr\b').hasMatch(pPr)) {
            final indM = RegExp(r'<(?:w:)?ind\b([^>]*)').firstMatch(pPr);
            if (indM != null) {
              final attrs = indM.group(1)!;
              final leftM = RegExp(r'\b(?:w:)?(?:left|start)="(\d+)"').firstMatch(attrs);
              final firstM = RegExp(r'\b(?:w:)?firstLine="(\d+)"').firstMatch(attrs);
              final leftTwips = int.tryParse(leftM?.group(1) ?? '') ?? 0;
              final firstTwips = int.tryParse(firstM?.group(1) ?? '') ?? 0;
              if (leftTwips >= 400 && firstTwips == 0) {
                isQuoteStyle = true;
              }
            }
          }
        }
        if (isQuoteStyle) {
          keys.add(computeLongQuoteParagraphKey(plain, occ));
        }
      }
      return keys;
    } catch (_) {
      return const {};
    }
  }

  static bool _isQuotationWrapped(String text) {
    final t = text.trim();
    if (t.isEmpty) return false;
    const pairs = [
      ('“', '”'),
      ('"', '"'),
      ('「', '」'),
      ('『', '』'),
      ('‘', '’'),
    ];
    for (final p in pairs) {
      if (t.startsWith(p.$1) &&
          (t.endsWith(p.$2) || (t.length > 1 && t.substring(0, t.length - 1).endsWith(p.$2)))) {
        return true;
      }
    }
    var quotedChars = 0;
    for (final m in RegExp(r'“[^”]{10,}”|"[^"]{10,}"|「[^」]{10,}」|『[^』]{10,}』')
        .allMatches(t)) {
      quotedChars += m.group(0)!.length;
    }
    return quotedChars / t.length >= 0.65;
  }

  static LongQuoteAnalysisResult analyzeLongQuotes({
    required String bodyText,
    required EditorFormat format,
    LongQuoteConfig config = defaultLongQuoteConfig,
    Set<String> docxQuoteKeys = const {},
    Map<String, String> overrides = const {},
  }) {
    final rawBlocks = normalizeBodyLines(bodyText);
    final parsedBlocks = <ParsedEditBlock>[];
    for (final raw in rawBlocks) {
      final blk = classifyEditedBlock(raw, format);
      if (blk != null) parsedBlocks.add(blk);
    }

    final items = <LongQuoteCandidateItem>[];
    final matchedItems = <LongQuoteCandidateItem>[];
    final suspectedItems = <LongQuoteCandidateItem>[];
    final otherItems = <LongQuoteCandidateItem>[];
    final effectiveBlockIndices = <int>{};
    final excludedExplicitBlockIndices = <int>{};

    final charsPerLine = config.estimatedCharsPerLine < 12 ? 35 : config.estimatedCharsPerLine;
    final occCounts = <String, int>{};

    for (var i = 0; i < parsedBlocks.length; i++) {
      final blk = parsedBlocks[i];
      if (blk.kind != 'paragraph') continue;
      final plain = blk.content.trim();
      if (plain.isEmpty) continue;

      final norm = plain.replaceAll(RegExp(r'\s+'), ' ').trim();
      final occ = occCounts[norm] ?? 0;
      occCounts[norm] = occ + 1;
      final key = computeLongQuoteParagraphKey(plain, occ);

      final charCount = plain.replaceAll(RegExp(r'\s+'), '').length;
      final explicitLines = plain.split('\n').length;
      final est = (charCount / charsPerLine).ceil();
      final estimatedLines = explicitLines > est ? explicitLines : est;

      final sources = <String>[];
      final reasons = <String>[];

      if (config.detectExplicitSyntax && blk.isQuote) {
        sources.add('explicit');
        reasons.add(format == EditorFormat.markdown ? 'Markdown > 引文' : 'LaTeX quote 环境');
      }
      if (config.detectDocxQuoteStyle && docxQuoteKeys.contains(key)) {
        sources.add('docx-style');
        reasons.add('原文档引文样式');
      }
      if (config.detectHeuristic) {
        final isQuoted = _isQuotationWrapped(plain);
        final meetsLength =
            charCount >= config.heuristicMinChars || estimatedLines >= config.heuristicMinLines;
        if (isQuoted && meetsLength) {
          sources.add('heuristic-quoted');
          reasons.add('引号包裹 · $charCount字/$estimatedLines行');
        } else if (!config.heuristicRequireQuotes &&
            estimatedLines >= config.heuristicMinLines) {
          sources.add('heuristic-multiline');
          reasons.add('多行段落 · $charCount字/$estimatedLines行');
        }
      }

      final hasConfirmed =
          sources.contains('explicit') || sources.contains('docx-style');
      final hasHeuristic =
          sources.contains('heuristic-quoted') || sources.contains('heuristic-multiline');

      final baseCategory = hasConfirmed
          ? 'matched'
          : hasHeuristic
              ? 'suspected'
              : 'other';

      final overrideDecision = overrides[key];
      var isLongQuote = false;
      if (config.enabled) {
        if (overrideDecision == 'include') {
          isLongQuote = true;
        } else if (overrideDecision == 'exclude') {
          isLongQuote = false;
        } else {
          isLongQuote = baseCategory == 'matched';
        }
      }

      if (isLongQuote) {
        effectiveBlockIndices.add(i);
        if (overrideDecision == 'include' && sources.isEmpty) {
          sources.add('manual');
          reasons.add('手动补选');
        }
      } else if (blk.isQuote && overrideDecision == 'exclude') {
        excludedExplicitBlockIndices.add(i);
      }

      final item = LongQuoteCandidateItem(
        blockIndex: i,
        key: key,
        plainText: plain,
        excerpt: plain.length > 120 ? '${plain.substring(0, 120)}…' : plain,
        charCount: charCount,
        estimatedLines: estimatedLines,
        sources: sources,
        reasonLabel: reasons.isNotEmpty ? reasons.join(' · ') : '$charCount字 · 约$estimatedLines行',
        baseCategory: baseCategory,
        isLongQuote: isLongQuote,
        overrideDecision: overrideDecision,
      );

      items.add(item);
      if (isLongQuote) {
        matchedItems.add(item);
      } else if (baseCategory == 'suspected' && overrideDecision != 'exclude') {
        suspectedItems.add(item);
      } else {
        otherItems.add(item);
      }
    }

    return LongQuoteAnalysisResult(
      items: items,
      matchedItems: matchedItems,
      suspectedItems: suspectedItems,
      otherItems: otherItems,
      effectiveBlockIndices: effectiveBlockIndices,
      excludedExplicitBlockIndices: excludedExplicitBlockIndices,
    );
  }

  static String applyLongQuotesToLatex(
    String latexText,
    LongQuoteAnalysisResult analysis,
  ) {
    final rawBlocks = normalizeBodyLines(latexText);
    final out = <String>[];
    var parsedIdx = 0;

    for (final raw in rawBlocks) {
      final blk = classifyEditedBlock(raw, EditorFormat.latex);
      if (blk == null) {
        out.add(raw);
        continue;
      }
      final curIdx = parsedIdx++;
      if (blk.kind == 'paragraph') {
        if (analysis.effectiveBlockIndices.contains(curIdx)) {
          out.add(blk.isQuote ? raw : '\\begin{quote}\n${blk.content}\n\\end{quote}');
          continue;
        }
        if (analysis.excludedExplicitBlockIndices.contains(curIdx) && blk.isQuote) {
          out.add(blk.content);
          continue;
        }
      }
      out.add(raw);
    }

    return out.join('\n\n');
  }
}
