import 'dart:convert';

import 'package:archive/archive.dart';

import '../models/archive_models.dart';

class ParsedStructureAnchor {
  const ParsedStructureAnchor({
    required this.kind, // 'page-break' | 'section-break' | 'toc'
    this.id,
    this.breakType,
    this.minLevel,
    this.maxLevel,
    required this.raw,
  });

  final String kind;
  final String? id;
  final String? breakType;
  final int? minLevel;
  final int? maxLevel;
  final String raw;
}

class ScannedStructureAnchor {
  const ScannedStructureAnchor({
    required this.kind,
    this.id,
    this.breakType,
    this.minLevel,
    this.maxLevel,
    required this.raw,
    required this.lineIndex,
    required this.fromOffset,
    required this.toOffset,
  });

  final String kind;
  final String? id;
  final String? breakType;
  final int? minLevel;
  final int? maxLevel;
  final String raw;
  final int lineIndex;
  final int fromOffset;
  final int toOffset;
}

class TocHeadingEntry {
  const TocHeadingEntry({
    required this.level,
    required this.text,
    required this.lineIndex,
    required this.offset,
  });

  final int level;
  final String text;
  final int lineIndex;
  final int offset;
}

class SectionHeaderFooterRef {
  const SectionHeaderFooterRef({
    required this.type, // 'default' | 'first' | 'even'
    required this.rId,
  });

  final String type;
  final String rId;
}

class DocumentLayoutEngine {
  DocumentLayoutEngine._();

  static const String defaultSectionId = 'sec-default';
  static const String _wNs =
      'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
  static const String _rNs =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  static const String _relNs =
      'http://schemas.openxmlformats.org/package/2006/relationships';
  static const String _hdrRelType =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships/header';
  static const String _ftrRelType =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer';
  static const String _settingsRelType =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships/settings';
  static const String _hdrContentType =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml';
  static const String _ftrContentType =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml';
  static const String _settingsContentType =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml';

  static const double _twipsPerMm = 56.6929133858;

  static String _escapeXml(String s) => s
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'), '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static DocumentSectionConfig createDefaultSectionConfig({
    String id = defaultSectionId,
    String breakType = 'nextPage',
  }) {
    return DocumentSectionConfig(
      id: id,
      breakType: DocxSectionBreakEntry.normalizeBreakType(breakType),
      linkToPrevious: id != defaultSectionId,
    );
  }

  static DocumentTocConfig createDefaultTocConfig({
    String id = 'toc-1',
    bool isZh = true,
  }) {
    return DocumentTocConfig(
      id: id,
      title: isZh ? '目录' : 'Table of Contents',
    );
  }

  static ParsedStructureAnchor? parseStructureAnchorLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return null;

    if (RegExp(r'^<!--\s*arc:page-break\s*-->$', caseSensitive: false)
            .hasMatch(trimmed) ||
        RegExp(r'^\\(?:newpage|clearpage)\b$').hasMatch(trimmed) ||
        RegExp(r'^%\s*arc:page-break\b$', caseSensitive: false)
            .hasMatch(trimmed)) {
      return ParsedStructureAnchor(kind: 'page-break', raw: trimmed);
    }

    final mdSec = RegExp(
      r'^<!--\s*arc:section-break(?:\s+([^>]*?))?\s*-->$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    final texSec = mdSec == null
        ? RegExp(r'^%\s*arc:section-break(?:\s+(.*))?$', caseSensitive: false)
            .firstMatch(trimmed)
        : null;
    final secMatch = mdSec ?? texSec;
    if (secMatch != null) {
      final attrs = secMatch.group(1) ?? '';
      final idM =
          RegExp(r'\bid="([^"]+)"', caseSensitive: false).firstMatch(attrs);
      final typeM =
          RegExp(r'\btype="([^"]+)"', caseSensitive: false).firstMatch(attrs);
      return ParsedStructureAnchor(
        kind: 'section-break',
        id: idM?.group(1),
        breakType: DocxSectionBreakEntry.normalizeBreakType(typeM?.group(1)),
        raw: trimmed,
      );
    }

    final mdToc = RegExp(
      r'^<!--\s*arc:toc(?:\s+([^>]*?))?\s*-->$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    final texToc = mdToc == null
        ? RegExp(r'^%\s*arc:toc(?:\s+(.*))?$', caseSensitive: false)
            .firstMatch(trimmed)
        : null;
    final tocMatch = mdToc ?? texToc;
    if (tocMatch != null) {
      final attrs = tocMatch.group(1) ?? '';
      final idM =
          RegExp(r'\bid="([^"]+)"', caseSensitive: false).firstMatch(attrs);
      final levelsM = RegExp(r'\blevels="(\d)-(\d)"', caseSensitive: false)
          .firstMatch(attrs);
      final minL = levelsM != null
          ? int.tryParse(levelsM.group(1)!)?.clamp(1, 6)
          : null;
      final maxL = levelsM != null
          ? int.tryParse(levelsM.group(2)!)?.clamp(minL ?? 1, 6)
          : null;
      return ParsedStructureAnchor(
        kind: 'toc',
        id: idM?.group(1) ?? 'toc-1',
        minLevel: minL,
        maxLevel: maxL,
        raw: trimmed,
      );
    }

    if (RegExp(r'^\\tableofcontents\b').hasMatch(trimmed)) {
      return ParsedStructureAnchor(kind: 'toc', id: 'toc-1', raw: trimmed);
    }

    return null;
  }

  static String buildPageBreakAnchor(EditorFormat format) =>
      format == EditorFormat.markdown ? '<!-- arc:page-break -->' : r'\newpage';

  static String buildSectionBreakAnchor(
    String id,
    String breakType,
    EditorFormat format,
  ) {
    final norm = DocxSectionBreakEntry.normalizeBreakType(breakType);
    return format == EditorFormat.markdown
        ? '<!-- arc:section-break id="$id" type="$norm" -->'
        : '% arc:section-break id="$id" type="$norm"';
  }

  static String buildTocAnchor(String id, EditorFormat format) =>
      format == EditorFormat.markdown
          ? '<!-- arc:toc id="$id" -->'
          : '% arc:toc id="$id"';

  static List<ScannedStructureAnchor> scanDocumentStructureAnchors(
      String bodyText) {
    final out = <ScannedStructureAnchor>[];
    final lines = bodyText.split('\n');
    var offset = 0;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final parsed = parseStructureAnchorLine(line);
      if (parsed != null) {
        out.add(ScannedStructureAnchor(
          kind: parsed.kind,
          id: parsed.id,
          breakType: parsed.breakType,
          minLevel: parsed.minLevel,
          maxLevel: parsed.maxLevel,
          raw: parsed.raw,
          lineIndex: i,
          fromOffset: offset,
          toOffset: offset + line.length,
        ));
      }
      offset += line.length + 1;
    }
    return out;
  }

  static DocumentLayoutSidecar ensureDocumentLayoutSidecar(
    DocumentLayoutSidecar? sidecar,
    String bodyText, {
    bool isZh = true,
  }) {
    final anchors = scanDocumentStructureAnchors(bodyText);
    final existingSections = <String, DocumentSectionConfig>{};
    for (final s in sidecar?.sections ?? const <DocumentSectionConfig>[]) {
      existingSections[s.id] = s;
    }
    final existingTocs = <String, DocumentTocConfig>{};
    for (final t in sidecar?.tocBlocks ?? const <DocumentTocConfig>[]) {
      existingTocs[t.id] = t;
    }

    final orderedSections = <DocumentSectionConfig>[];
    final seenSecIds = <String>{};

    orderedSections.add(
      existingSections[defaultSectionId] ?? createDefaultSectionConfig(),
    );
    seenSecIds.add(defaultSectionId);

    var autoIdx = 2;
    for (final a in anchors) {
      if (a.kind != 'section-break') continue;
      final sid = (a.id != null && a.id!.isNotEmpty)
          ? a.id!
          : 'sec-auto-${autoIdx++}';
      if (!seenSecIds.add(sid)) continue;
      final existing = existingSections[sid];
      if (existing != null) {
        if (a.breakType != null &&
            existing.breakType != a.breakType &&
            !existing.customized) {
          orderedSections.add(existing.copyWith(breakType: a.breakType));
        } else {
          orderedSections.add(existing);
        }
      } else {
        orderedSections.add(createDefaultSectionConfig(
          id: sid,
          breakType: a.breakType ?? 'nextPage',
        ));
      }
    }

    for (final s in sidecar?.sections ?? const <DocumentSectionConfig>[]) {
      if (seenSecIds.add(s.id)) {
        orderedSections.add(s);
      }
    }

    final orderedTocs = <DocumentTocConfig>[];
    final seenTocIds = <String>{};
    for (final a in anchors) {
      if (a.kind != 'toc') continue;
      final tid = (a.id != null && a.id!.isNotEmpty) ? a.id! : 'toc-1';
      if (!seenTocIds.add(tid)) continue;
      final existing = existingTocs[tid];
      if (existing != null) {
        orderedTocs.add(existing);
      } else {
        final def = createDefaultTocConfig(id: tid, isZh: isZh);
        orderedTocs.add(def.copyWith(
          minLevel: a.minLevel,
          maxLevel: a.maxLevel,
        ));
      }
    }
    for (final t in sidecar?.tocBlocks ?? const <DocumentTocConfig>[]) {
      if (seenTocIds.add(t.id)) {
        orderedTocs.add(t);
      }
    }

    return DocumentLayoutSidecar(
      sections: orderedSections,
      tocBlocks: orderedTocs,
    );
  }

  static String generateNextSectionId(
    String bodyText,
    DocumentLayoutSidecar? sidecar,
  ) {
    final used = <String>{defaultSectionId};
    for (final s in sidecar?.sections ?? const <DocumentSectionConfig>[]) {
      used.add(s.id);
    }
    for (final a in scanDocumentStructureAnchors(bodyText)) {
      if (a.kind == 'section-break' && a.id != null) used.add(a.id!);
    }
    var n = 2;
    while (used.contains('sec-$n')) {
      n++;
    }
    return 'sec-$n';
  }

  static String generateNextTocId(
    String bodyText,
    DocumentLayoutSidecar? sidecar,
  ) {
    final used = <String>{};
    for (final t in sidecar?.tocBlocks ?? const <DocumentTocConfig>[]) {
      used.add(t.id);
    }
    for (final a in scanDocumentStructureAnchors(bodyText)) {
      if (a.kind == 'toc' && a.id != null) used.add(a.id!);
    }
    var n = 1;
    while (used.contains('toc-$n')) {
      n++;
    }
    return 'toc-$n';
  }

  static List<TocHeadingEntry> extractDocumentHeadingsForToc(
    String bodyText,
    EditorFormat format, {
    int minLevel = 1,
    int maxLevel = 3,
  }) {
    final lo = minLevel.clamp(1, 6);
    final hi = maxLevel.clamp(lo, 6);
    final out = <TocHeadingEntry>[];
    final lines = bodyText.split('\n');
    var offset = 0;
    var inCodeFence = false;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();
      if (trimmed.startsWith('```')) {
        inCodeFence = !inCodeFence;
        offset += line.length + 1;
        continue;
      }
      if (!inCodeFence) {
        var level = 0;
        var title = '';
        if (format == EditorFormat.markdown) {
          final m = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);
          if (m != null) {
            level = m.group(1)!.length;
            title = m.group(2)!.replaceAll(RegExp(r'\s+#+\s*$'), '').trim();
          }
        } else {
          final m = RegExp(
            r'^\\(section|subsection|subsubsection|paragraph|subparagraph)\*?\{(.+)\}$',
          ).firstMatch(trimmed);
          if (m != null) {
            const lvlMap = {
              'section': 1,
              'subsection': 2,
              'subsubsection': 3,
              'paragraph': 4,
              'subparagraph': 5,
            };
            level = lvlMap[m.group(1)!] ?? 1;
            title = m.group(2)!.trim();
          }
        }
        if (level >= lo && level <= hi && title.isNotEmpty) {
          out.add(TocHeadingEntry(
            level: level,
            text: title,
            lineIndex: i,
            offset: offset,
          ));
        }
      }
      offset += line.length + 1;
    }

    return out;
  }

  static String removeAnchorFromText(
    String bodyText,
    int fromOffset,
    int toOffset,
  ) {
    final safeFrom = fromOffset.clamp(0, bodyText.length);
    var safeTo = toOffset.clamp(safeFrom, bodyText.length);
    if (safeTo < bodyText.length && bodyText[safeTo] == '\n') {
      safeTo += 1;
    }
    final combined = bodyText.substring(0, safeFrom) + bodyText.substring(safeTo);
    return combined
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .replaceFirst(RegExp(r'^\n+'), '')
        .replaceFirst(RegExp(r'\n+$'), '');
  }

  static String updateSectionBreakAnchorType(
    String bodyText,
    String sectionId,
    String nextBreakType,
    EditorFormat format,
  ) {
    final lines = bodyText.split('\n');
    var changed = false;
    final nextLines = lines.map((line) {
      final parsed = parseStructureAnchorLine(line);
      if (parsed?.kind == 'section-break' && parsed?.id == sectionId) {
        changed = true;
        return buildSectionBreakAnchor(sectionId, nextBreakType, format);
      }
      return line;
    }).toList();
    return changed ? nextLines.join('\n') : bodyText;
  }

  static String formatPageNumberSample(String format, [int num = 1]) {
    final n = num < 1 ? 1 : num;
    switch (format) {
      case 'none':
        return '';
      case 'lowerRoman':
        return _toRoman(n).toLowerCase();
      case 'upperRoman':
        return _toRoman(n);
      case 'lowerLetter':
        return String.fromCharCode(97 + ((n - 1) % 26));
      case 'upperLetter':
        return String.fromCharCode(65 + ((n - 1) % 26));
      default:
        return '$n';
    }
  }

  static String _toRoman(int num) {
    const vals = <(int, String)>[
      (1000, 'M'),
      (900, 'CM'),
      (500, 'D'),
      (400, 'CD'),
      (100, 'C'),
      (90, 'XC'),
      (50, 'L'),
      (40, 'XL'),
      (10, 'X'),
      (9, 'IX'),
      (5, 'V'),
      (4, 'IV'),
      (1, 'I'),
    ];
    var rem = num;
    final buf = StringBuffer();
    for (final (v, s) in vals) {
      while (rem >= v) {
        buf.write(s);
        rem -= v;
      }
    }
    return buf.isEmpty ? 'I' : buf.toString();
  }

  static bool hasCustomizedLayoutSections(DocumentLayoutSidecar? sidecar) {
    if (sidecar == null) return false;
    return sidecar.sections.any((s) => s.customized);
  }

  // ============================================================================
  // OOXML Synthesis & Parsing Helpers
  // ============================================================================

  static int mmToTwips(double mm) =>
      mm <= 0 ? 0 : (mm * _twipsPerMm).round();

  static double twipsToMm(int twips) =>
      ((twips / _twipsPerMm) * 10).round() / 10.0;

  static ({int widthTwips, int heightTwips, String? orient})
      getPaperDimensionsTwips(
    String paperSize,
    String orientation, {
    double? customWidthMm,
    double? customHeightMm,
  }) {
    var w = 11906;
    var h = 16838;
    if (paperSize == 'Letter') {
      w = 12240;
      h = 15840;
    } else if (paperSize == 'B5') {
      w = 10319;
      h = 14571;
    } else if (paperSize == 'custom') {
      w = mmToTwips(
        customWidthMm != null && customWidthMm > 20 ? customWidthMm : 210,
      );
      h = mmToTwips(
        customHeightMm != null && customHeightMm > 20 ? customHeightMm : 297,
      );
    }
    if (orientation == 'landscape') {
      return (
        widthTwips: w > h ? w : h,
        heightTwips: w < h ? w : h,
        orient: 'landscape',
      );
    }
    return (
      widthTwips: w < h ? w : h,
      heightTwips: w > h ? w : h,
      orient: null,
    );
  }

  static bool _hasAnySlotText(HeaderFooterSlotConfig? slot) {
    if (slot == null) return false;
    return slot.left.trim().isNotEmpty ||
        slot.center.trim().isNotEmpty ||
        slot.right.trim().isNotEmpty;
  }

  static HeaderFooterSlotConfig resolveEffectiveSlotWithPageNumber(
    String kind, // 'header' | 'footer'
    String variant, // 'default' | 'first' | 'even'
    DocumentSectionConfig section,
  ) {
    final base = variant == 'first'
        ? (kind == 'header'
            ? (section.headerFirst ?? const HeaderFooterSlotConfig(showRule: true))
            : (section.footerFirst ?? const HeaderFooterSlotConfig(showRule: false)))
        : variant == 'even'
            ? (kind == 'header'
                ? (section.headerEven ?? section.headerDefault)
                : (section.footerEven ?? section.footerDefault))
            : (kind == 'header' ? section.headerDefault : section.footerDefault);

    final pn = section.pageNumber;
    if (!pn.enabled || pn.format == 'none' || pn.position == 'custom') {
      return base.copyWith();
    }
    if (variant == 'first' && section.differentFirstPage) {
      return base.copyWith();
    }

    final companionHdr =
        variant == 'even' ? (section.headerEven ?? section.headerDefault) : section.headerDefault;
    final companionFtr =
        variant == 'even' ? (section.footerEven ?? section.footerDefault) : section.footerDefault;
    final alreadyHasPageToken = companionHdr.left.contains('{PAGE}') ||
        companionHdr.center.contains('{PAGE}') ||
        companionHdr.right.contains('{PAGE}') ||
        companionFtr.left.contains('{PAGE}') ||
        companionFtr.center.contains('{PAGE}') ||
        companionFtr.right.contains('{PAGE}');
    if (alreadyHasPageToken) {
      return base.copyWith();
    }

    final token =
        (pn.template != null && pn.template!.trim().isNotEmpty) ? pn.template!.trim() : '{PAGE}';
    if (kind == 'footer') {
      if (pn.position == 'footer-center' && base.center.trim().isEmpty) {
        return base.copyWith(center: token);
      }
      if (pn.position == 'footer-right' && base.right.trim().isEmpty) {
        return base.copyWith(right: token);
      }
      if (pn.position == 'footer-left' && base.left.trim().isEmpty) {
        return base.copyWith(left: token);
      }
    } else {
      if (pn.position == 'header-right' && base.right.trim().isEmpty) {
        return base.copyWith(right: token);
      }
      if (pn.position == 'header-center' && base.center.trim().isEmpty) {
        return base.copyWith(center: token);
      }
    }
    return base.copyWith();
  }

  static String _buildFieldRunsXml(String fieldName) =>
      '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
      '<w:r><w:instrText xml:space="preserve"> $fieldName </w:instrText></w:r>'
      '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
      '<w:r><w:t>1</w:t></w:r>'
      '<w:r><w:fldChar w:fldCharType="end"/></w:r>';

  static String _renderSlotTextRunsXml(
    String text, {
    String? title,
    String? sectionLabel,
  }) {
    final expanded = text
        .replaceAll('{TITLE}', (title?.trim().isNotEmpty ?? false) ? title!.trim() : 'Document')
        .replaceAll('{SECTION}', sectionLabel?.trim() ?? '');
    final buf = StringBuffer();
    var cursor = 0;
    for (final m in RegExp(r'\{PAGE\}|\{NUMPAGES\}').allMatches(expanded)) {
      if (m.start > cursor) {
        final plain = expanded.substring(cursor, m.start);
        buf.write('<w:r><w:t xml:space="preserve">${_escapeXml(plain)}</w:t></w:r>');
      }
      final tok = m.group(0)!;
      buf.write(_buildFieldRunsXml(tok == '{PAGE}' ? 'PAGE' : 'NUMPAGES'));
      cursor = m.end;
    }
    if (cursor < expanded.length) {
      buf.write('<w:r><w:t xml:space="preserve">${_escapeXml(expanded.substring(cursor))}</w:t></w:r>');
    }
    return buf.toString();
  }

  static String buildHeaderFooterXml(
    String partKind, // 'hdr' | 'ftr'
    HeaderFooterSlotConfig slot,
    int contentWidthTwips, {
    String? title,
    String? sectionLabel,
  }) {
    final rootTag = partKind == 'hdr' ? 'w:hdr' : 'w:ftr';
    final styleId = partKind == 'hdr' ? 'Header' : 'Footer';
    final safeWidth = contentWidthTwips < 2400 ? 2400 : contentWidthTwips;
    final centerTab = safeWidth ~/ 2;
    final hasContent = _hasAnySlotText(slot);
    final showRule =
        hasContent && (partKind == 'hdr' ? slot.showRule != false : slot.showRule == true);
    final pBdr = showRule
        ? (partKind == 'hdr'
            ? '<w:pBdr><w:bottom w:val="single" w:sz="6" w:space="1" w:color="444444"/></w:pBdr>'
            : '<w:pBdr><w:top w:val="single" w:sz="6" w:space="1" w:color="444444"/></w:pBdr>')
        : '';
    final tabs =
        '<w:tabs><w:tab w:val="center" w:pos="$centerTab"/><w:tab w:val="right" w:pos="$safeWidth"/></w:tabs>';
    final pPr = '<w:pPr><w:pStyle w:val="$styleId"/>$pBdr$tabs</w:pPr>';

    final runs = StringBuffer();
    if (slot.left.trim().isNotEmpty) {
      runs.write(_renderSlotTextRunsXml(slot.left, title: title, sectionLabel: sectionLabel));
    }
    if (slot.center.trim().isNotEmpty || slot.right.trim().isNotEmpty) {
      runs.write('<w:r><w:tab/></w:r>');
      if (slot.center.trim().isNotEmpty) {
        runs.write(_renderSlotTextRunsXml(slot.center, title: title, sectionLabel: sectionLabel));
      }
    }
    if (slot.right.trim().isNotEmpty) {
      runs.write('<w:r><w:tab/></w:r>');
      runs.write(_renderSlotTextRunsXml(slot.right, title: title, sectionLabel: sectionLabel));
    }

    return '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<$rootTag xmlns:w="$_wNs" xmlns:r="$_rNs">
  <w:p>$pPr$runs</w:p>
</$rootTag>''';
  }

  static String buildSectPrXml(
    DocumentSectionConfig section, {
    required List<SectionHeaderFooterRef> headerRefs,
    required List<SectionHeaderFooterRef> footerRefs,
    required bool includeBreakType,
  }) {
    final parts = <String>[];
    for (final hr in headerRefs) {
      parts.add('<w:headerReference w:type="${hr.type}" r:id="${_escapeXml(hr.rId)}"/>');
    }
    for (final fr in footerRefs) {
      parts.add('<w:footerReference w:type="${fr.type}" r:id="${_escapeXml(fr.rId)}"/>');
    }
    if (includeBreakType) {
      parts.add('<w:type w:val="${section.breakType}"/>');
    }
    final dim = getPaperDimensionsTwips(
      section.paperSize,
      section.orientation,
      customWidthMm: section.customWidthMm,
      customHeightMm: section.customHeightMm,
    );
    final orientAttr = dim.orient != null ? ' w:orient="${dim.orient}"' : '';
    parts.add('<w:pgSz w:w="${dim.widthTwips}" w:h="${dim.heightTwips}"$orientAttr/>');

    final m = section.marginsMm;
    parts.add(
      '<w:pgMar w:top="${mmToTwips(m.top)}" w:right="${mmToTwips(m.right)}" w:bottom="${mmToTwips(m.bottom)}" w:left="${mmToTwips(m.left)}" w:header="${mmToTwips(m.header)}" w:footer="${mmToTwips(m.footer)}" w:gutter="0"/>',
    );

    if (section.pageNumber.format != 'none') {
      final startAttr = section.pageNumber.restartNumbering
          ? ' w:start="${section.pageNumber.startAt < 0 ? 0 : section.pageNumber.startAt}"'
          : '';
      parts.add('<w:pgNumType w:fmt="${section.pageNumber.format}"$startAttr/>');
    }

    parts.add('<w:cols w:space="720"/>');
    if (section.differentFirstPage) {
      parts.add('<w:titlePg/>');
    }
    parts.add('<w:docGrid w:type="lines" w:linePitch="312"/>');
    return '<w:sectPr>${parts.join()}</w:sectPr>';
  }

  static String buildTocFieldXml(
    DocumentTocConfig tocConfig,
    List<TocHeadingEntry> headings,
  ) {
    final lo = tocConfig.minLevel.clamp(1, 6);
    final hi = tocConfig.maxLevel.clamp(lo, 6);
    final titleTrimmed = tocConfig.title.trim();
    final titleXml = titleTrimmed.isNotEmpty
        ? '<w:p><w:pPr><w:pStyle w:val="TOCHeading"/><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:b/><w:sz w:val="32"/></w:rPr><w:t xml:space="preserve">${_escapeXml(titleTrimmed)}</w:t></w:r></w:p>'
        : '';

    final instr =
        ' TOC \\o "$lo-$hi"${tocConfig.hyperlinks ? ' \\h' : ''} \\z${!tocConfig.showPageNumbers ? ' \\n' : ''} \\u ';
    final previewItems = headings.where((h) => h.level >= lo && h.level <= hi).toList();
    final previewRuns = StringBuffer();
    if (previewItems.isNotEmpty) {
      for (var i = 0; i < previewItems.length; i++) {
        final h = previewItems[i];
        final indent = '  ' * (h.level - lo).clamp(0, 5);
        previewRuns.write(
          '<w:r><w:t xml:space="preserve">${_escapeXml('$indent${h.text}')}</w:t></w:r>',
        );
        if (i < previewItems.length - 1) {
          previewRuns.write('<w:r><w:br/></w:r>');
        }
      }
    } else {
      previewRuns.write(
        '<w:r><w:t xml:space="preserve">右键更新域以刷新目录 / Update field to refresh TOC</w:t></w:r>',
      );
    }

    return '$titleXml<w:p><w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve">${_escapeXml(instr)}</w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r>$previewRuns<w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>';
  }

  static String _allocateNextRId(String relsXml) {
    final used = <int>{};
    for (final m in RegExp(r'\bId="rId(\d+)"').allMatches(relsXml)) {
      used.add(int.tryParse(m.group(1) ?? '') ?? 0);
    }
    var n = 1;
    while (used.contains(n)) {
      n++;
    }
    return 'rId$n';
  }

  static String _appendDocRelInFileMap(
    Map<String, ArchiveFile> files,
    String type,
    String target,
  ) {
    const relsPath = 'word/_rels/document.xml.rels';
    final existing = files[relsPath];
    var relsXml = existing != null
        ? utf8.decode(existing.content as List<int>, allowMalformed: true)
        : '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="$_relNs"></Relationships>';
    final rId = _allocateNextRId(relsXml);
    final relTag =
        '<Relationship Id="$rId" Type="$type" Target="${_escapeXml(target)}"/>';
    if (relsXml.contains('</Relationships>')) {
      relsXml = relsXml.replaceFirst('</Relationships>', '  $relTag\n</Relationships>');
    }
    final bytes = utf8.encode(relsXml);
    files[relsPath] = ArchiveFile(relsPath, bytes.length, bytes);
    return rId;
  }

  static void _ensureContentTypeOverrideInFileMap(
    Map<String, ArchiveFile> files,
    String partName,
    String contentType,
  ) {
    const ctPath = '[Content_Types].xml';
    final existing = files[ctPath];
    if (existing == null) return;
    var ctXml = utf8.decode(existing.content as List<int>, allowMalformed: true);
    final norm = partName.startsWith('/') ? partName : '/$partName';
    if (!ctXml.contains('PartName="$norm"') && ctXml.contains('</Types>')) {
      ctXml = ctXml.replaceFirst(
        '</Types>',
        '  <Override PartName="$norm" ContentType="$contentType"/>\n</Types>',
      );
      final bytes = utf8.encode(ctXml);
      files[ctPath] = ArchiveFile(ctPath, bytes.length, bytes);
    }
  }

  static void ensureSettingsXmlFlagsInFileMap(
    Map<String, ArchiveFile> files, {
    required bool updateFields,
    required bool evenAndOddHeaders,
  }) {
    if (!updateFields && !evenAndOddHeaders) return;
    const settingsPath = 'word/settings.xml';
    final existing = files[settingsPath];
    var settingsXml = existing != null
        ? utf8.decode(existing.content as List<int>, allowMalformed: true)
        : '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<w:settings xmlns:w="$_wNs"/>';

    if (RegExp(r'\/>$').hasMatch(settingsXml.trim())) {
      settingsXml = settingsXml.replaceFirstMapped(
        RegExp(r'<w:settings([^>]*)\/>'),
        (m) => '<w:settings${m.group(1)}></w:settings>',
      );
    }
    if (evenAndOddHeaders && !RegExp(r'<(?:w:)?evenAndOddHeaders\b').hasMatch(settingsXml)) {
      settingsXml =
          settingsXml.replaceFirst('</w:settings>', '  <w:evenAndOddHeaders/>\n</w:settings>');
    }
    if (updateFields && !RegExp(r'<(?:w:)?updateFields\b').hasMatch(settingsXml)) {
      settingsXml = settingsXml.replaceFirst(
        '</w:settings>',
        '  <w:updateFields w:val="true"/>\n</w:settings>',
      );
    }
    final sBytes = utf8.encode(settingsXml);
    files[settingsPath] = ArchiveFile(settingsPath, sBytes.length, sBytes);
    _ensureContentTypeOverrideInFileMap(files, '/word/settings.xml', _settingsContentType);

    final relsFile = files['word/_rels/document.xml.rels'];
    final relsStr = relsFile != null
        ? utf8.decode(relsFile.content as List<int>, allowMalformed: true)
        : '';
    if (!relsStr.contains('relationships/settings')) {
      _appendDocRelInFileMap(files, _settingsRelType, 'settings.xml');
    }
  }

  static ({
    List<SectionHeaderFooterRef> headerRefs,
    List<SectionHeaderFooterRef> footerRefs,
    bool hasPageFields,
  }) registerSectionHeaderFooterPartsInFileMap(
    Map<String, ArchiveFile> files,
    DocumentSectionConfig section,
    int sectionIdx,
    bool isFirstSection, {
    String? title,
  }) {
    if (!isFirstSection && section.linkToPrevious) {
      return (headerRefs: const [], footerRefs: const [], hasPageFields: false);
    }
    final dim = getPaperDimensionsTwips(
      section.paperSize,
      section.orientation,
      customWidthMm: section.customWidthMm,
      customHeightMm: section.customHeightMm,
    );
    final contentWidth = (dim.widthTwips -
            mmToTwips(section.marginsMm.left) -
            mmToTwips(section.marginsMm.right))
        .clamp(2400, 30000);

    final variants = <String>['default'];
    if (section.differentFirstPage) variants.add('first');
    if (section.differentOddEven) variants.add('even');

    final headerRefs = <SectionHeaderFooterRef>[];
    final footerRefs = <SectionHeaderFooterRef>[];
    var hasPageFields = false;
    final sectionLabel =
        section.label ?? (sectionIdx == 0 ? '正文' : '第 ${sectionIdx + 1} 节');

    for (final variant in variants) {
      final hdrSlot = resolveEffectiveSlotWithPageNumber('header', variant, section);
      if (_hasAnySlotText(hdrSlot) || variant == 'first') {
        if (hdrSlot.left.contains('{PAGE}') ||
            hdrSlot.center.contains('{PAGE}') ||
            hdrSlot.right.contains('{PAGE}') ||
            hdrSlot.left.contains('{NUMPAGES}') ||
            hdrSlot.center.contains('{NUMPAGES}') ||
            hdrSlot.right.contains('{NUMPAGES}')) {
          hasPageFields = true;
        }
        final target = 'arc_header_${sectionIdx}_$variant.xml';
        final xml = buildHeaderFooterXml(
          'hdr',
          hdrSlot,
          contentWidth,
          title: title,
          sectionLabel: sectionLabel,
        );
        final bytes = utf8.encode(xml);
        files['word/$target'] = ArchiveFile('word/$target', bytes.length, bytes);
        _ensureContentTypeOverrideInFileMap(files, '/word/$target', _hdrContentType);
        final rId = _appendDocRelInFileMap(files, _hdrRelType, target);
        headerRefs.add(SectionHeaderFooterRef(type: variant, rId: rId));
      }

      final ftrSlot = resolveEffectiveSlotWithPageNumber('footer', variant, section);
      if (_hasAnySlotText(ftrSlot) || variant == 'first') {
        if (ftrSlot.left.contains('{PAGE}') ||
            ftrSlot.center.contains('{PAGE}') ||
            ftrSlot.right.contains('{PAGE}') ||
            ftrSlot.left.contains('{NUMPAGES}') ||
            ftrSlot.center.contains('{NUMPAGES}') ||
            ftrSlot.right.contains('{NUMPAGES}')) {
          hasPageFields = true;
        }
        final target = 'arc_footer_${sectionIdx}_$variant.xml';
        final xml = buildHeaderFooterXml(
          'ftr',
          ftrSlot,
          contentWidth,
          title: title,
          sectionLabel: sectionLabel,
        );
        final bytes = utf8.encode(xml);
        files['word/$target'] = ArchiveFile('word/$target', bytes.length, bytes);
        _ensureContentTypeOverrideInFileMap(files, '/word/$target', _ftrContentType);
        final rId = _appendDocRelInFileMap(files, _ftrRelType, target);
        footerRefs.add(SectionHeaderFooterRef(type: variant, rId: rId));
      }
    }

    return (
      headerRefs: headerRefs,
      footerRefs: footerRefs,
      hasPageFields: hasPageFields,
    );
  }

  static String _normalizePageNumFmt(String? raw) {
    switch (raw) {
      case 'decimal':
      case 'lowerRoman':
      case 'upperRoman':
      case 'lowerLetter':
      case 'upperLetter':
        return raw!;
      default:
        return 'decimal';
    }
  }

  static DocumentSectionConfig parseSectPrToSectionConfig(
    String sectPrXml,
    String id, {
    Map<String, String> headerTextByRId = const {},
    Map<String, String> footerTextByRId = const {},
    bool evenAndOddHeaders = false,
    bool isFirstSection = false,
  }) {
    final base = createDefaultSectionConfig(id: id);
    if (sectPrXml.isEmpty) return base;

    final typeM = RegExp(r'<(?:w:)?type\b[^>]*\b(?:w:)?val="([^"]+)"').firstMatch(sectPrXml);
    final breakType = DocxSectionBreakEntry.normalizeBreakType(typeM?.group(1));

    var orientation = 'portrait';
    var paperSize = 'A4';
    double? customWidthMm;
    double? customHeightMm;

    final pgSzM = RegExp(r'<(?:w:)?pgSz\b([^>]*)\/?>').firstMatch(sectPrXml);
    if (pgSzM != null) {
      final attrs = pgSzM.group(1)!;
      final w = int.tryParse(RegExp(r'\b(?:w:)?w="(\d+)"').firstMatch(attrs)?.group(1) ?? '') ?? 11906;
      final h = int.tryParse(RegExp(r'\b(?:w:)?h="(\d+)"').firstMatch(attrs)?.group(1) ?? '') ?? 16838;
      final o = RegExp(r'\b(?:w:)?orient="([^"]+)"').firstMatch(attrs)?.group(1);
      if (o == 'landscape' || w > h) {
        orientation = 'landscape';
      }
      final minSide = w < h ? w : h;
      final maxSide = w > h ? w : h;
      if ((minSide - 11906).abs() < 120 && (maxSide - 16838).abs() < 120) {
        paperSize = 'A4';
      } else if ((minSide - 12240).abs() < 120 && (maxSide - 15840).abs() < 120) {
        paperSize = 'Letter';
      } else if ((minSide - 10319).abs() < 120 && (maxSide - 14571).abs() < 120) {
        paperSize = 'B5';
      } else {
        paperSize = 'custom';
        customWidthMm = twipsToMm(minSide);
        customHeightMm = twipsToMm(maxSide);
      }
    }

    var marginsMm = const PageMarginsMm();
    final pgMarM = RegExp(r'<(?:w:)?pgMar\b([^>]*)\/?>').firstMatch(sectPrXml);
    if (pgMarM != null) {
      final attrs = pgMarM.group(1)!;
      double? readTwips(String k) {
        final m = RegExp('\\b(?:w:)?$k="(\\d+)"').firstMatch(attrs);
        return m != null ? twipsToMm(int.parse(m.group(1)!)) : null;
      }
      marginsMm = marginsMm.copyWith(
        top: readTwips('top'),
        bottom: readTwips('bottom'),
        left: readTwips('left'),
        right: readTwips('right'),
        header: readTwips('header'),
        footer: readTwips('footer'),
      );
    }

    var pageNumber = const PageNumberConfig();
    final pgNumM = RegExp(r'<(?:w:)?pgNumType\b([^>]*)\/?>').firstMatch(sectPrXml);
    if (pgNumM != null) {
      final attrs = pgNumM.group(1)!;
      final fmt = RegExp(r'\b(?:w:)?fmt="([^"]+)"').firstMatch(attrs)?.group(1);
      final start = int.tryParse(RegExp(r'\b(?:w:)?start="(\d+)"').firstMatch(attrs)?.group(1) ?? '');
      pageNumber = pageNumber.copyWith(
        format: fmt != null ? _normalizePageNumFmt(fmt) : null,
        restartNumbering: start != null ? true : null,
        startAt: start,
      );
    }

    final differentFirstPage = RegExp(r'<(?:w:)?titlePg\b').hasMatch(sectPrXml);
    var headerDefault = const HeaderFooterSlotConfig(showRule: true);
    var footerDefault = const HeaderFooterSlotConfig(showRule: false);
    HeaderFooterSlotConfig? headerFirst;
    HeaderFooterSlotConfig? footerFirst;
    HeaderFooterSlotConfig? headerEven;
    HeaderFooterSlotConfig? footerEven;
    var hasOwnRefs = false;

    for (final m in RegExp(r'<(?:w:)?headerReference\b([^>]*)\/?>').allMatches(sectPrXml)) {
      hasOwnRefs = true;
      final attrs = m.group(1)!;
      final type = RegExp(r'\b(?:w:)?type="([^"]+)"').firstMatch(attrs)?.group(1) ?? 'default';
      final rId = RegExp(r'\b(?:r:)?id="([^"]+)"').firstMatch(attrs)?.group(1) ?? '';
      final txt = headerTextByRId[rId] ?? '';
      if (type == 'first') {
        headerFirst = HeaderFooterSlotConfig(center: txt, showRule: true);
      } else if (type == 'even') {
        headerEven = HeaderFooterSlotConfig(center: txt, showRule: true);
      } else {
        headerDefault = headerDefault.copyWith(center: txt);
      }
    }

    for (final m in RegExp(r'<(?:w:)?footerReference\b([^>]*)\/?>').allMatches(sectPrXml)) {
      hasOwnRefs = true;
      final attrs = m.group(1)!;
      final type = RegExp(r'\b(?:w:)?type="([^"]+)"').firstMatch(attrs)?.group(1) ?? 'default';
      final rId = RegExp(r'\b(?:r:)?id="([^"]+)"').firstMatch(attrs)?.group(1) ?? '';
      final txt = footerTextByRId[rId] ?? '';
      if (type == 'first') {
        footerFirst = HeaderFooterSlotConfig(center: txt, showRule: false);
      } else if (type == 'even') {
        footerEven = HeaderFooterSlotConfig(center: txt, showRule: false);
      } else {
        footerDefault = footerDefault.copyWith(center: txt);
      }
    }

    return base.copyWith(
      breakType: breakType,
      orientation: orientation,
      paperSize: paperSize,
      customWidthMm: customWidthMm,
      customHeightMm: customHeightMm,
      marginsMm: marginsMm,
      linkToPrevious: isFirstSection ? false : !hasOwnRefs,
      differentFirstPage: differentFirstPage,
      differentOddEven: evenAndOddHeaders,
      headerDefault: headerDefault,
      footerDefault: footerDefault,
      headerFirst: headerFirst,
      footerFirst: footerFirst,
      headerEven: headerEven,
      footerEven: footerEven,
      pageNumber: pageNumber,
      customized: false,
    );
  }

  // ============================================================================
  // LaTeX Layout Emitter
  // ============================================================================

  static String _escapeLatexHeaderToken(String s) => s
      .replaceAll('{PAGE}', r'\thepage{}')
      .replaceAll('{NUMPAGES}', r'\pageref{LastPage}')
      .replaceAllMapped(RegExp(r'([&%$#_])'), (m) => '\\${m.group(1)}');

  static String _latexPageNumberStyle(String fmt) {
    switch (fmt) {
      case 'lowerRoman':
        return 'roman';
      case 'upperRoman':
        return 'Roman';
      case 'lowerLetter':
        return 'alph';
      case 'upperLetter':
        return 'Alph';
      case 'none':
        return 'gobble';
      default:
        return 'arabic';
    }
  }

  static List<String> _buildLatexSectionCommands(
    DocumentSectionConfig section,
    String? title,
    Set<String> requiredPackages,
  ) {
    final cmds = <String>[];
    if (!section.customized) return cmds;

    final m = section.marginsMm;
    requiredPackages.add('geometry');
    cmds.add(
      '\\newgeometry{top=${m.top}mm,bottom=${m.bottom}mm,left=${m.left}mm,right=${m.right}mm}',
    );

    final hdr = resolveEffectiveSlotWithPageNumber('header', 'default', section);
    final ftr = resolveEffectiveSlotWithPageNumber('footer', 'default', section);
    final sectionLabel = section.label ?? '';
    String expand(String val) => _escapeLatexHeaderToken(
          val
              .replaceAll('{TITLE}', (title?.trim().isNotEmpty ?? false) ? title!.trim() : 'Document')
              .replaceAll('{SECTION}', sectionLabel),
        );

    final hasCustomHF =
        _hasAnySlotText(hdr) || _hasAnySlotText(ftr) || section.pageNumber.enabled;
    if (hasCustomHF) {
      requiredPackages.add('fancyhdr');
      if (hdr.left.contains('{NUMPAGES}') ||
          hdr.center.contains('{NUMPAGES}') ||
          hdr.right.contains('{NUMPAGES}') ||
          ftr.left.contains('{NUMPAGES}') ||
          ftr.center.contains('{NUMPAGES}') ||
          ftr.right.contains('{NUMPAGES}')) {
        requiredPackages.add('lastpage');
      }
      cmds.add(r'\pagestyle{fancy}');
      cmds.add(r'\fancyhf{}');
      if (hdr.left.trim().isNotEmpty) cmds.add('\\fancyhead[L]{${expand(hdr.left)}}');
      if (hdr.center.trim().isNotEmpty) cmds.add('\\fancyhead[C]{${expand(hdr.center)}}');
      if (hdr.right.trim().isNotEmpty) cmds.add('\\fancyhead[R]{${expand(hdr.right)}}');
      if (ftr.left.trim().isNotEmpty) cmds.add('\\fancyfoot[L]{${expand(ftr.left)}}');
      if (ftr.center.trim().isNotEmpty) cmds.add('\\fancyfoot[C]{${expand(ftr.center)}}');
      if (ftr.right.trim().isNotEmpty) cmds.add('\\fancyfoot[R]{${expand(ftr.right)}}');
      cmds.add(
        '\\renewcommand{\\headrulewidth}{${_hasAnySlotText(hdr) && hdr.showRule != false ? '0.4pt' : '0pt'}}',
      );
      cmds.add(
        '\\renewcommand{\\footrulewidth}{${_hasAnySlotText(ftr) && ftr.showRule == true ? '0.4pt' : '0pt'}}',
      );
    }

    if (section.pageNumber.enabled) {
      cmds.add('\\pagenumbering{${_latexPageNumberStyle(section.pageNumber.format)}}');
      if (section.pageNumber.restartNumbering) {
        cmds.add('\\setcounter{page}{${section.pageNumber.startAt < 1 ? 1 : section.pageNumber.startAt}}');
      }
    } else {
      cmds.add(r'\pagenumbering{gobble}');
    }

    return cmds;
  }

  static ({String bodyTex, List<String> requiredPackages})
      applyDocumentLayoutToLatex(
    String bodyTex,
    DocumentLayoutSidecar? layoutSidecar, {
    String? title,
  }) {
    final requiredPackages = <String>{};
    final ensured = ensureDocumentLayoutSidecar(layoutSidecar, bodyTex);
    final sectionMap = {for (final s in ensured.sections) s.id: s};
    final tocMap = {for (final t in ensured.tocBlocks) t.id: t};

    final lines = bodyTex.split('\n');
    final out = <String>[];
    var inLandscape = false;

    final firstSec = sectionMap[defaultSectionId];
    if (firstSec != null && firstSec.customized) {
      out.addAll(_buildLatexSectionCommands(firstSec, title, requiredPackages));
      if (firstSec.orientation == 'landscape') {
        requiredPackages.add('pdflscape');
        out.add(r'\begin{landscape}');
        inLandscape = true;
      }
    }

    for (final line in lines) {
      final parsed = parseStructureAnchorLine(line);
      if (parsed == null) {
        out.add(line);
        continue;
      }

      if (parsed.kind == 'page-break') {
        out.add(r'\newpage');
        continue;
      }

      if (parsed.kind == 'toc') {
        final tocCfg =
            tocMap[parsed.id ?? 'toc-1'] ?? createDefaultTocConfig(id: parsed.id ?? 'toc-1');
        final hi = tocCfg.maxLevel.clamp(1, 6);
        if (hi != 3) {
          out.add('\\setcounter{tocdepth}{$hi}');
        }
        if (tocCfg.title.trim().isNotEmpty) {
          out.add(
            '\\renewcommand{\\contentsname}{${_escapeLatexHeaderToken(tocCfg.title.trim())}}',
          );
        }
        out.add(r'\tableofcontents');
        continue;
      }

      if (parsed.kind == 'section-break') {
        final sec = parsed.id != null ? sectionMap[parsed.id!] : null;
        final breakType = sec?.breakType ?? parsed.breakType ?? 'nextPage';
        if (inLandscape && (sec == null || !sec.customized || sec.orientation != 'landscape')) {
          out.add(r'\end{landscape}');
          inLandscape = false;
        }
        if (breakType == 'oddPage') {
          out.add(r'\cleardoublepage');
        } else if (breakType == 'continuous') {
          out.add('% arc:section-break id="${parsed.id ?? ''}" type="continuous"');
        } else {
          out.add(r'\clearpage');
        }
        if (sec != null && sec.customized) {
          out.addAll(_buildLatexSectionCommands(sec, title, requiredPackages));
          if (sec.orientation == 'landscape' && !inLandscape) {
            requiredPackages.add('pdflscape');
            out.add(r'\begin{landscape}');
            inLandscape = true;
          }
        }
      }
    }

    if (inLandscape) {
      out.add(r'\end{landscape}');
    }

    return (
      bodyTex: out.join('\n'),
      requiredPackages: requiredPackages.toList(),
    );
  }

  static String injectLatexRequiredPackages(
    String fullTex,
    List<String> requiredPackages,
  ) {
    if (requiredPackages.isEmpty) return fullTex;
    final missing = requiredPackages.where((pkg) {
      final esc = RegExp.escape(pkg);
      return !RegExp(
        '\\\\usepackage(?:\\[[^\\]]*\\])?\\{[^}]*\\b$esc\\b[^}]*\\}',
      ).hasMatch(fullTex);
    }).toList();
    if (missing.isEmpty) return fullTex;
    final pkgLines = missing.map((p) => '\\usepackage{$p}').join('\n');
    if (RegExp(r'\\begin\{document\}').hasMatch(fullTex)) {
      return fullTex.replaceFirst(
        RegExp(r'\\begin\{document\}'),
        '$pkgLines\n\n\\begin{document}',
      );
    }
    return '$pkgLines\n$fullTex';
  }
}
