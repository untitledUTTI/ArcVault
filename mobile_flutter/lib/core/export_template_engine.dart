import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:uuid/uuid.dart';
import 'package:xml/xml.dart';

import '../models/archive_models.dart';
import 'cas_store.dart';
import 'document_layout_engine.dart';
import 'ooxml_engine.dart';
import 'table_quote_engine.dart';

class TemplateExemplarCandidate {
  const TemplateExemplarCandidate({
    required this.blockIndex,
    required this.kind,
    required this.previewText,
    this.headingLevel,
    this.pStyleId,
    this.resolvedSpec,
    this.tableStyleId,
    required this.rawXml,
  });

  final int blockIndex;
  final String kind;
  final String previewText;
  final int? headingLevel;
  final String? pStyleId;
  final WordParagraphStyleSpec? resolvedSpec;
  final String? tableStyleId;
  final String rawXml;
}

class WordTemplateInspectionResult {
  const WordTemplateInspectionResult({
    required this.sourceFileName,
    required this.rawBytes,
    required this.bundle,
    required this.candidates,
    required this.initialAssignments,
    required this.detectedCoverEndIndex,
    required this.coverXmlNodes,
    required this.coreProperties,
  });

  final String sourceFileName;
  final Uint8List rawBytes;
  final ParsedDocxBundle bundle;
  final List<TemplateExemplarCandidate> candidates;
  final Map<String, int> initialAssignments;
  final int detectedCoverEndIndex;
  final List<String> coverXmlNodes;
  final DocxCoreProperties coreProperties;
}

class LatexZipInspectionResult {
  const LatexZipInspectionResult({
    required this.sourceFileName,
    required this.rawBytes,
    required this.texFiles,
    required this.texFileContents,
    required this.clsFiles,
    required this.entryTexPath,
    required this.entryTexContent,
  });

  final String sourceFileName;
  final Uint8List rawBytes;
  final List<String> texFiles;
  final Map<String, String> texFileContents;
  final List<String> clsFiles;
  final String entryTexPath;
  final String entryTexContent;
}

class ExportTemplateEngine {
  ExportTemplateEngine._();

  static const List<ExportTemplate> builtinLatexTemplates = [
    ExportTemplate(
      id: 'builtin_latex_ctex_thesis',
      name: '中文学术论文 (ctexart)',
      kind: 'latex',
      isBuiltin: true,
      description: '适用于中文期刊、学位论文草稿，预置 ctex、amsmath 与 booktabs 宏包。',
      createdAt: '2026-01-01T00:00:00.000Z',
      updatedAt: '2026-01-01T00:00:00.000Z',
      latex: LatexTemplateConfig(
        mode: 'single-tex',
        placeholderToken: '{{BODY}}',
        preambleTex: r'''\documentclass[12pt,a4paper]{ctexart}
\usepackage{amsmath,amssymb,amsthm}
\usepackage{graphicx}
\usepackage{booktabs}
\usepackage{hyperref}
\usepackage{geometry}
\geometry{left=2.5cm,right=2.5cm,top=2.5cm,bottom=2.5cm}

\title{{{TITLE}}}
\author{{{AUTHOR}}}
\date{{{DATE}}}

\begin{document}
\maketitle

{{BODY}}

\end{document}
''',
      ),
    ),
    ExportTemplate(
      id: 'builtin_latex_ieee_article',
      name: '标准英文论文 (article)',
      kind: 'latex',
      isBuiltin: true,
      description: 'Clean English academic article preamble with amsmath, graphicx & booktabs.',
      createdAt: '2026-01-01T00:00:00.000Z',
      updatedAt: '2026-01-01T00:00:00.000Z',
      latex: LatexTemplateConfig(
        mode: 'single-tex',
        placeholderToken: '{{BODY}}',
        preambleTex: r'''\documentclass[11pt,a4paper]{article}
\usepackage[utf8]{inputenc}
\usepackage{amsmath,amssymb}
\usepackage{graphicx}
\usepackage{booktabs}
\usepackage{hyperref}

\title{{{TITLE}}}
\author{{{AUTHOR}}}
\date{{{DATE}}}

\begin{document}
\maketitle

{{BODY}}

\end{document}
''',
      ),
    ),
  ];

  static String _attr(XmlElement? el, String name) {
    if (el == null) return '';
    return el.getAttribute('w:$name') ??
        el.getAttribute('r:$name') ??
        el.getAttribute(name) ??
        '';
  }

  static WordParagraphStyleSpec _parsePPrIntoSpec(
    String? pPrXml,
    WordParagraphStyleSpec spec,
  ) {
    if (pPrXml == null || pPrXml.trim().isEmpty) return spec;
    try {
      final wrapped = pPrXml.contains('xmlns:w=')
          ? pPrXml
          : pPrXml.replaceFirst(
              RegExp(r'^<w:pPr\b'),
              '<w:pPr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"',
            );
      final root = XmlDocument.parse(wrapped).rootElement;
      var next = spec;
      for (final ch in root.childElements) {
        switch (ch.localName) {
          case 'jc':
            final val = _attr(ch, 'val');
            if (val == 'start') {
              next = next.copyWith(alignment: 'left');
            } else if (val == 'end') {
              next = next.copyWith(alignment: 'right');
            } else if (val == 'left' ||
                val == 'center' ||
                val == 'right' ||
                val == 'both' ||
                val == 'distribute') {
              next = next.copyWith(alignment: val);
            }
          case 'ind':
            final fl = int.tryParse(_attr(ch, 'firstLine'));
            final flc = int.tryParse(_attr(ch, 'firstLineChars'));
            final l = int.tryParse(
              _attr(ch, 'left').isNotEmpty ? _attr(ch, 'left') : _attr(ch, 'start'),
            );
            final r = int.tryParse(
              _attr(ch, 'right').isNotEmpty ? _attr(ch, 'right') : _attr(ch, 'end'),
            );
            final h = int.tryParse(_attr(ch, 'hanging'));
            next = next.copyWith(
              firstLineIndentTwips: fl,
              firstLineChars: flc,
              leftIndentTwips: l,
              rightIndentTwips: r,
              hangingIndentTwips: h,
            );
          case 'spacing':
            final b = int.tryParse(_attr(ch, 'before'));
            final a = int.tryParse(_attr(ch, 'after'));
            final l = int.tryParse(_attr(ch, 'line'));
            final lr = _attr(ch, 'lineRule');
            next = next.copyWith(
              spaceBeforeTwips: b,
              spaceAfterTwips: a,
              lineSpacing: l,
              lineRule: (lr == 'auto' || lr == 'exact' || lr == 'atLeast') ? lr : null,
            );
          case 'outlineLvl':
            final lvl = int.tryParse(_attr(ch, 'val'));
            if (lvl != null && lvl >= 0 && lvl <= 9) {
              next = next.copyWith(outlineLvl: lvl);
            }
        }
      }
      return next;
    } catch (_) {
      return spec;
    }
  }

  static WordParagraphStyleSpec _parseRPrIntoSpec(
    String? rPrXml,
    WordParagraphStyleSpec spec,
  ) {
    if (rPrXml == null || rPrXml.trim().isEmpty) return spec;
    try {
      final wrapped = rPrXml.contains('xmlns:w=')
          ? rPrXml
          : rPrXml.replaceFirst(
              RegExp(r'^<w:rPr\b'),
              '<w:rPr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"',
            );
      final root = XmlDocument.parse(wrapped).rootElement;
      var next = spec;
      for (final ch in root.childElements) {
        switch (ch.localName) {
          case 'rFonts':
            final ascii = _attr(ch, 'ascii');
            final ea = _attr(ch, 'eastAsia');
            final ha = _attr(ch, 'hAnsi');
            final cs = _attr(ch, 'cs');
            next = next.copyWith(
              fontAscii: ascii.isNotEmpty ? ascii : null,
              fontEastAsia: ea.isNotEmpty ? ea : null,
              fontHAnsi: ha.isNotEmpty ? ha : null,
              fontCs: cs.isNotEmpty ? cs : null,
            );
          case 'sz':
            final sz = int.tryParse(_attr(ch, 'val'));
            if (sz != null && sz > 0) next = next.copyWith(fontSizeHalfPt: sz);
          case 'b':
            final v = _attr(ch, 'val').toLowerCase();
            next = next.copyWith(bold: v != '0' && v != 'false');
          case 'i':
            final v = _attr(ch, 'val').toLowerCase();
            next = next.copyWith(italic: v != '0' && v != 'false');
          case 'color':
            final c = _attr(ch, 'val');
            if (c.isNotEmpty && c.toLowerCase() != 'auto') {
              next = next.copyWith(colorHex: c);
            }
        }
      }
      return next;
    } catch (_) {
      return spec;
    }
  }

  static WordParagraphStyleSpec resolveBlockStyleSpec(
    ParsedBlock block,
    Map<String, DocxStyleDef> stylesMap, {
    String? docDefaultsPPrXml,
    String? docDefaultsRPrXml,
  }) {
    var spec = const WordParagraphStyleSpec();
    spec = _parsePPrIntoSpec(docDefaultsPPrXml, spec);
    spec = _parseRPrIntoSpec(docDefaultsRPrXml, spec);

    final chain = <DocxStyleDef>[];
    var curId = block.pStyleId ?? '';
    final visited = <String>{};
    for (var hop = 0; hop < 12 && curId.isNotEmpty && visited.add(curId); hop++) {
      final def = stylesMap[curId];
      if (def == null) break;
      chain.insert(0, def);
      curId = def.basedOn ?? '';
    }
    for (final def in chain) {
      spec = _parsePPrIntoSpec(def.pPrXml, spec);
      spec = _parseRPrIntoSpec(def.rPrXml, spec);
    }

    final leaf = block.pStyleId != null ? stylesMap[block.pStyleId] : null;
    if (leaf != null) {
      spec = spec.copyWith(
        styleId: leaf.styleId,
        styleName: leaf.name,
        basedOn: leaf.basedOn,
        nextStyleId: leaf.next,
        outlineLvl: leaf.outlineLvl,
      );
    } else if (block.pStyleId != null) {
      spec = spec.copyWith(styleId: block.pStyleId);
    }

    spec = _parsePPrIntoSpec(block.pPrXml, spec);
    spec = _parseRPrIntoSpec(block.dominantRPrXml, spec);
    if (block.headingLevel != null && spec.outlineLvl == null) {
      spec = spec.copyWith(outlineLvl: block.headingLevel! - 1);
    }
    spec = spec.copyWith(
      rawPPrXml: block.pPrXml ?? leaf?.pPrXml,
      rawRPrXml: block.dominantRPrXml ?? leaf?.rPrXml,
    );
    return spec;
  }

  static List<String> collectCoverXmlNodes(
    ParsedDocxBundle bundle,
    int coverEndBlockIndex,
  ) {
    final safeCutoff = coverEndBlockIndex.clamp(0, bundle.blocks.length);
    if (safeCutoff == 0) return const [];
    if (bundle.bodyRawNodes.isNotEmpty) {
      final collected = <String>[];
      for (final node in bundle.bodyRawNodes) {
        if (node.blockIndex != null && node.blockIndex! >= safeCutoff) break;
        collected.add(node.rawXml);
      }
      return collected;
    }
    return bundle.blocks.sublist(0, safeCutoff).map((b) => b.rawXml).toList();
  }

  static const List<String> wordParagraphRoleKeys = [
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'body',
    'bodyIndent',
    'longQuote',
    'zhAbstractTitle',
    'zhAbstractBody',
    'zhAbstractKeywords',
    'enAbstractTitle',
    'enAbstractBody',
    'enAbstractKeywords',
    'refAckTitle',
    'refBody',
  ];

  static String _cleanRoleMatchText(String raw) => raw
      .replaceAll(RegExp(r'[*_`~]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static ({String? role, String nextContext, bool handled}) _classifyAcademicBlockRole(
    String kind,
    String rawText,
    String context, {
    int? headingLevel,
    String? styleLabel,
  }) {
    final cleaned = _cleanRoleMatchText(rawText);
    if (cleaned.isEmpty) {
      if (kind == 'section-break' || kind == 'toc') {
        return (role: null, nextContext: 'none', handled: true);
      }
      return (role: null, nextContext: context, handled: false);
    }

    final compact = cleaned.replaceAll(RegExp(r'\s+'), '');
    final lowerStyle = (styleLabel ?? '').toLowerCase();
    final normalizedHeadingCompact = kind == 'heading'
        ? compact.replaceFirst(RegExp(r'^(?:\d+(?:\.\d+)*|第[一二三四五六七八九十百]+[章节条])\s*'), '')
        : compact;

    final isShortTitleCandidate = kind == 'heading' || compact.length <= 24;
    if (isShortTitleCandidate) {
      if (RegExp(r'^(?:中文)?摘要$').hasMatch(normalizedHeadingCompact) ||
          RegExp(r'摘要标题|zh.*abstract.*title|abstract.*zh.*title').hasMatch(lowerStyle)) {
        return (role: 'zhAbstractTitle', nextContext: 'zhAbstract', handled: true);
      }
      if (RegExp(r'^abstract$', caseSensitive: false).hasMatch(cleaned) ||
          RegExp(r'en.*abstract.*title|abstract.*en.*title').hasMatch(lowerStyle)) {
        return (role: 'enAbstractTitle', nextContext: 'enAbstract', handled: true);
      }
      if (RegExp(
            r'^(?:目录|contents|tableofcontents|参考文献|致谢|鸣谢|谢辞|references|bibliography|acknowledg(?:e)?ments?)$',
            caseSensitive: false,
          ).hasMatch(normalizedHeadingCompact) ||
          RegExp(r'toc.*heading|toc.*title|目录标题').hasMatch(lowerStyle)) {
        final nextCtx = (RegExp(r'^(?:目录|contents|tableofcontents)$', caseSensitive: false)
                    .hasMatch(normalizedHeadingCompact) ||
                RegExp(r'toc.*heading|toc.*title|目录标题').hasMatch(lowerStyle))
            ? 'none'
            : (RegExp(r'^(?:致谢|鸣谢|谢辞|acknowledg)', caseSensitive: false)
                    .hasMatch(normalizedHeadingCompact)
                ? 'ack'
                : 'ref');
        return (role: 'refAckTitle', nextContext: nextCtx, handled: true);
      }
    }

    if (kind == 'heading') {
      final role = (headingLevel != null && headingLevel >= 1 && headingLevel <= 5)
          ? 'h$headingLevel'
          : null;
      return (role: role, nextContext: 'none', handled: true);
    }

    if (kind == 'section-break' || kind == 'toc') {
      return (role: null, nextContext: 'none', handled: true);
    }

    if (kind == 'paragraph') {
      if (RegExp(r'^(?:[\[【]\s*)?关\s*键\s*词(?:\s*[\]】])?\s*[:：]').hasMatch(cleaned) ||
          (context == 'zhAbstract' && RegExp(r'^(?:[\[【]\s*)?关\s*键\s*词').hasMatch(compact))) {
        return (role: 'zhAbstractKeywords', nextContext: 'none', handled: true);
      }
      if (RegExp(r'^(?:[\[【]\s*)?key\s*words?(?:\s*[\]】])?\s*[:：]', caseSensitive: false).hasMatch(cleaned) ||
          (context == 'enAbstract' &&
              RegExp(
                r'^(?:[\[【]\s*)?key\s*words?(?!\s+(?:are|is|were|was|have|has|had|can|could|will|would|may|might|should|must|do|did|does)\b)\b',
                caseSensitive: false,
              ).hasMatch(cleaned))) {
        return (role: 'enAbstractKeywords', nextContext: 'none', handled: true);
      }
      if (context == 'zhAbstract' || RegExp(r'摘要正文|zh.*abstract.*body').hasMatch(lowerStyle)) {
        return (role: 'zhAbstractBody', nextContext: 'zhAbstract', handled: true);
      }
      if (context == 'enAbstract' || RegExp(r'en.*abstract.*body').hasMatch(lowerStyle)) {
        return (role: 'enAbstractBody', nextContext: 'enAbstract', handled: true);
      }
      if (context == 'ref' ||
          RegExp(r'^\[\d+\]\s+\S').hasMatch(cleaned) ||
          RegExp(r'reference|bibliography|参考文献').hasMatch(lowerStyle)) {
        return (role: 'refBody', nextContext: context, handled: true);
      }
    }

    return (role: null, nextContext: context, handled: false);
  }

  static List<String?> resolveExportSemanticRoles(List<ParsedEditBlock> blocks) {
    var sectionContext = 'none';
    return blocks.map((blk) {
      final res = _classifyAcademicBlockRole(
        blk.kind,
        blk.content,
        sectionContext,
        headingLevel: blk.headingLevel,
      );
      sectionContext = res.nextContext;
      return res.role;
    }).toList();
  }

  static Map<String, int> autoDetectTemplateRoles(
    List<TemplateExemplarCandidate> candidates,
    int coverEndIndex,
  ) {
    final assignments = <String, int>{};
    final bodyPool = candidates.where((c) => c.blockIndex >= coverEndIndex).toList();
    final pools = bodyPool.isNotEmpty ? [bodyPool, candidates] : [candidates];

    for (final pool in pools) {
      var sectionContext = 'none';
      for (final c in pool) {
        if (c.kind == 'table') {
          assignments.putIfAbsent('table', () => c.blockIndex);
          continue;
        }
        final styleLabel = '${c.pStyleId ?? ''} ${c.resolvedSpec?.styleName ?? ''}';
        final semantic = _classifyAcademicBlockRole(
          c.kind,
          c.previewText,
          sectionContext,
          headingLevel: c.headingLevel,
          styleLabel: styleLabel,
        );
        sectionContext = semantic.nextContext;

        if (semantic.handled) {
          if (semantic.role != null) {
            assignments.putIfAbsent(semantic.role!, () => c.blockIndex);
          }
          continue;
        }

        if (c.kind == 'paragraph' && c.previewText.trim().isNotEmpty) {
          final label = styleLabel.toLowerCase();
          final isQuote = RegExp(r'quote|quotation|引文|引用|摘录|blocktext').hasMatch(label) ||
              ((c.resolvedSpec?.leftIndentTwips ?? 0) >= 400 &&
                  (c.resolvedSpec?.firstLineIndentTwips ?? 0) == 0);
          if (isQuote) {
            assignments.putIfAbsent('longQuote', () => c.blockIndex);
            continue;
          }
          final hasIndent = (c.resolvedSpec?.firstLineIndentTwips ?? 0) > 0 ||
              (c.resolvedSpec?.firstLineChars ?? 0) > 0;
          if (hasIndent) {
            assignments.putIfAbsent('bodyIndent', () => c.blockIndex);
          }
          assignments.putIfAbsent('body', () => c.blockIndex);
        }
      }
    }
    return assignments;
  }

  static WordTemplateInspectionResult inspectDocxForTemplate(
    Uint8List bytes, {
    String sourceFileName = 'template.docx',
  }) {
    final bundle = OoxmlEngine.parseDocxBytes(bytes);
    final candidates = bundle.blocks.map((b) {
      if (b.kind == 'table') {
        final tblStyle = RegExp(r'<(?:w:)?tblStyle\b[^>]*\b(?:w:)?val="([^"]+)"')
            .firstMatch(b.rawXml)
            ?.group(1);
        return TemplateExemplarCandidate(
          blockIndex: b.index,
          kind: b.kind,
          previewText: b.previewText,
          tableStyleId: tblStyle,
          rawXml: b.rawXml,
        );
      }
      final spec = (b.kind == 'heading' || b.kind == 'paragraph')
          ? resolveBlockStyleSpec(
              b,
              bundle.stylesMap,
              docDefaultsPPrXml: bundle.docDefaultsPPrXml,
              docDefaultsRPrXml: bundle.docDefaultsRPrXml,
            )
          : null;
      return TemplateExemplarCandidate(
        blockIndex: b.index,
        kind: b.kind,
        previewText: b.previewText,
        headingLevel: b.headingLevel,
        pStyleId: b.pStyleId,
        resolvedSpec: spec,
        rawXml: b.rawXml,
      );
    }).toList();

    final coverEnd = bundle.detectedCoverEndIndex;
    final coverNodes = collectCoverXmlNodes(bundle, coverEnd);
    final initialAssignments = autoDetectTemplateRoles(candidates, coverEnd);

    return WordTemplateInspectionResult(
      sourceFileName: sourceFileName,
      rawBytes: bytes,
      bundle: bundle,
      candidates: candidates,
      initialAssignments: initialAssignments,
      detectedCoverEndIndex: coverEnd,
      coverXmlNodes: coverNodes,
      coreProperties: bundle.coreProperties,
    );
  }

  static ExportTemplate buildWordTemplateFromInspection({
    required WordTemplateInspectionResult inspection,
    required CasObjectStore cas,
    required String name,
    String? description,
    required int coverEndBlockIndex,
    required Map<String, int> assignments,
    Map<String, WordParagraphStyleSpec> roleStyleOverrides = const {},
    String? defaultTablePresetId,
    DocxCoreProperties? corePropertiesOverride,
    String? existingId,
    String? createdAt,
  }) {
    final putRes = cas.putBytes(inspection.rawBytes);
    final candMap = {for (final c in inspection.candidates) c.blockIndex: c};

    final roleStyles = <String, WordParagraphStyleSpec>{};
    for (final role in wordParagraphRoleKeys) {
      final override = roleStyleOverrides[role];
      final blockIdx = assignments[role];
      final base = blockIdx != null ? candMap[blockIdx]?.resolvedSpec : null;
      if (override != null) {
        final merged = WordParagraphStyleSpec(
          styleId: override.styleId ?? base?.styleId,
          styleName: override.styleName ?? base?.styleName,
          basedOn: override.basedOn ?? base?.basedOn,
          nextStyleId: override.nextStyleId ?? base?.nextStyleId,
          outlineLvl: override.outlineLvl ?? base?.outlineLvl,
          alignment: override.alignment ?? base?.alignment,
          fontAscii: override.fontAscii ?? base?.fontAscii,
          fontEastAsia: override.fontEastAsia ?? base?.fontEastAsia,
          fontHAnsi: override.fontHAnsi ?? base?.fontHAnsi,
          fontCs: override.fontCs ?? base?.fontCs,
          fontSizeHalfPt: override.fontSizeHalfPt ?? base?.fontSizeHalfPt,
          bold: override.bold ?? base?.bold,
          italic: override.italic ?? base?.italic,
          colorHex: override.colorHex ?? base?.colorHex,
          firstLineIndentTwips: override.firstLineIndentTwips ?? base?.firstLineIndentTwips,
          firstLineChars: override.firstLineChars ?? base?.firstLineChars,
          leftIndentTwips: override.leftIndentTwips ?? base?.leftIndentTwips,
          rightIndentTwips: override.rightIndentTwips ?? base?.rightIndentTwips,
          hangingIndentTwips: override.hangingIndentTwips ?? base?.hangingIndentTwips,
          spaceBeforeTwips: override.spaceBeforeTwips ?? base?.spaceBeforeTwips,
          spaceAfterTwips: override.spaceAfterTwips ?? base?.spaceAfterTwips,
          lineSpacing: override.lineSpacing ?? base?.lineSpacing,
          lineRule: override.lineRule ?? base?.lineRule,
        );
        final synthP = OoxmlEngine.synthesizePPrXml(merged);
        final synthR = OoxmlEngine.synthesizeRPrXml(merged);
        roleStyles[role] = merged.copyWith(
          rawPPrXml: synthP.isNotEmpty ? synthP : (override.rawPPrXml ?? base?.rawPPrXml),
          rawRPrXml: synthR.isNotEmpty ? synthR : (override.rawRPrXml ?? base?.rawRPrXml),
        );
      } else if (base != null) {
        roleStyles[role] = base;
      }
    }

    final tableCand = assignments['table'] != null ? candMap[assignments['table']!] : null;
    final coverNodes = collectCoverXmlNodes(inspection.bundle, coverEndBlockIndex);
    final now = DateTime.now().toIso8601String();
    final stem = inspection.sourceFileName.replaceAll(RegExp(r'\.docx?$', caseSensitive: false), '');

    return ExportTemplate(
      id: existingId ?? 'tpl_word_${const Uuid().v4().substring(0, 8)}',
      name: name.trim().isNotEmpty ? name.trim() : (stem.isNotEmpty ? stem : 'Word 模板'),
      kind: 'word',
      description: (description != null && description.trim().isNotEmpty) ? description.trim() : null,
      createdAt: createdAt ?? now,
      updatedAt: now,
      word: WordTemplateConfig(
        baseDocxCasHash: putRes.hash,
        sourceFileName: inspection.sourceFileName,
        coverXmlNodes: coverNodes,
        coverEndBlockIndex: coverEndBlockIndex,
        roleStyles: roleStyles,
        tableSampleXml: tableCand?.rawXml,
        tableStyleId: tableCand?.tableStyleId,
        defaultTablePresetId:
            (defaultTablePresetId != null && defaultTablePresetId.isNotEmpty)
                ? defaultTablePresetId
                : null,
        coreProperties: inspection.coreProperties.merge(corePropertiesOverride),
      ),
    );
  }

  static String _escapeLatexText(String s) => s
      .replaceAll('\\', r'\textbackslash{}')
      .replaceAllMapped(RegExp(r'([&%$#_{}])'), (m) => '\\${m.group(1)}');

  static String renderLatexWithSingleTemplate(
    String preambleTex,
    String bodyTex, {
    String? title,
    String? author,
    String? date,
    String placeholderToken = '{{BODY}}',
    List<String> requiredPackages = const [],
  }) {
    var out = preambleTex;
    final safeTitle = _escapeLatexText((title ?? '').trim().isNotEmpty ? title!.trim() : 'Untitled');
    final safeAuthor =
        _escapeLatexText((author ?? '').trim().isNotEmpty ? author!.trim() : 'ArcVault Author');
    final safeDate = (date != null && date.trim().isNotEmpty)
        ? _escapeLatexText(date.trim())
        : r'\today';

    out = out
        .replaceAll('{{TITLE}}', safeTitle)
        .replaceAll('{{AUTHOR}}', safeAuthor)
        .replaceAll('{{DATE}}', safeDate);

    final custom = placeholderToken.trim().isNotEmpty ? placeholderToken.trim() : '{{BODY}}';
    final candidates = {custom, '{{BODY}}', '% ARCVAULT_BODY', '%%BODY%%'}.toList();
    String rendered;
    final matchedTok = candidates.where((tok) => out.contains(tok)).firstOrNull;
    if (matchedTok != null) {
      rendered = out.replaceAll(matchedTok, bodyTex);
    } else if (RegExp(r'\\end\{document\}').hasMatch(out)) {
      rendered = out.replaceFirst(RegExp(r'\\end\{document\}'), '$bodyTex\n\n\\end{document}');
    } else if (RegExp(r'\\begin\{document\}').hasMatch(out)) {
      rendered = '${out.trimRight()}\n\n$bodyTex\n\n\\end{document}\n';
    } else {
      rendered = '${out.trimRight()}\n\n\\begin{document}\n\n$bodyTex\n\n\\end{document}\n';
    }
    return DocumentLayoutEngine.injectLatexRequiredPackages(rendered, requiredPackages);
  }

  static LatexZipInspectionResult inspectLatexZipTemplate(
    Uint8List bytes, {
    String sourceFileName = 'latex_template.zip',
  }) {
    final arch = ZipDecoder().decodeBytes(bytes);
    final texFiles = <String>[];
    final clsFiles = <String>[];
    final texContents = <String, String>{};

    for (final f in arch.files) {
      if (!f.isFile) continue;
      if (RegExp(r'\.tex$', caseSensitive: false).hasMatch(f.name)) {
        texFiles.add(f.name);
        texContents[f.name] = utf8.decode(f.content as List<int>, allowMalformed: true);
      } else if (RegExp(r'\.(cls|sty|bst)$', caseSensitive: false).hasMatch(f.name)) {
        clsFiles.add(f.name);
      }
    }

    if (texFiles.isEmpty) {
      throw const FormatException('压缩包中未找到任何 .tex 入口文件');
    }

    texFiles.sort((a, b) {
      final ad = a.split('/').length;
      final bd = b.split('/').length;
      if (ad != bd) return ad.compareTo(bd);
      return a.compareTo(b);
    });
    clsFiles.sort();

    var entryPath = texFiles.first;
    var entryContent = texContents[entryPath] ?? '';
    for (final cand in texFiles) {
      final content = texContents[cand] ?? '';
      if (RegExp(r'\\documentclass(?:\[[^\]]*\])?\{[^}]+\}').hasMatch(content) &&
          RegExp(r'\\begin\{document\}').hasMatch(content)) {
        entryPath = cand;
        entryContent = content;
        break;
      }
    }

    return LatexZipInspectionResult(
      sourceFileName: sourceFileName,
      rawBytes: bytes,
      texFiles: texFiles,
      texFileContents: texContents,
      clsFiles: clsFiles,
      entryTexPath: entryPath,
      entryTexContent: entryContent,
    );
  }

  static ExportTemplate buildLatexZipTemplateFromInspection({
    required LatexZipInspectionResult inspection,
    required CasObjectStore cas,
    required String name,
    String? description,
    required String entryTexPath,
    required String preambleTex,
    String placeholderToken = '{{BODY}}',
    String? existingId,
    String? createdAt,
  }) {
    final putRes = cas.putBytes(inspection.rawBytes);
    final now = DateTime.now().toIso8601String();
    final stem = inspection.sourceFileName.replaceAll(RegExp(r'\.(zip|tex)$', caseSensitive: false), '');
    return ExportTemplate(
      id: existingId ?? 'tpl_tex_${const Uuid().v4().substring(0, 8)}',
      name: name.trim().isNotEmpty ? name.trim() : (stem.isNotEmpty ? stem : 'LaTeX 整包模板'),
      kind: 'latex',
      description: description,
      createdAt: createdAt ?? now,
      updatedAt: now,
      latex: LatexTemplateConfig(
        mode: 'zip-bundle',
        sourceFileName: inspection.sourceFileName,
        preambleTex: preambleTex,
        placeholderToken: placeholderToken.trim().isNotEmpty ? placeholderToken.trim() : '{{BODY}}',
        entryTexPath: entryTexPath,
        bundleZipCasHash: putRes.hash,
        clsFiles: inspection.clsFiles,
      ),
    );
  }

  static Uint8List exportLatexZipBundle({
    required Uint8List zipBytes,
    required String entryTexPath,
    required String bodyTex,
    String? title,
    String? author,
    String? date,
    String placeholderToken = '{{BODY}}',
    String? overrideEntryTex,
    List<String> requiredPackages = const [],
  }) {
    final inArchive = ZipDecoder().decodeBytes(zipBytes);
    final outArchive = Archive();
    String? existingEntry;
    for (final f in inArchive.files) {
      if (!f.isFile) continue;
      if (f.name == entryTexPath) {
        existingEntry = utf8.decode(f.content as List<int>, allowMalformed: true);
        continue;
      }
      final data = List<int>.from(f.content as List<int>);
      outArchive.addFile(ArchiveFile(f.name, data.length, data));
    }

    final baseEntry = overrideEntryTex ??
        existingEntry ??
        '\\documentclass{article}\n\\begin{document}\n{{BODY}}\n\\end{document}\n';
    final rendered = renderLatexWithSingleTemplate(
      baseEntry,
      bodyTex,
      title: title,
      author: author,
      date: date,
      placeholderToken: placeholderToken,
      requiredPackages: requiredPackages,
    );
    final outBytes = utf8.encode(rendered);
    outArchive.addFile(ArchiveFile(entryTexPath, outBytes.length, outBytes));
    return Uint8List.fromList(ZipEncoder().encode(outArchive));
  }

  static const String templateBackupFormat = 'arcvault-template-backup';
  static const int templateBackupVersion = 1;

  /// Serializes one or more [ExportTemplate] items along with their referenced
  /// CAS binary blobs into a cross-platform self-contained JSON string.
  static String serializeTemplateBackup(
    List<ExportTemplate> templates,
    CasObjectStore cas,
  ) {
    final casObjects = <String, String>{};
    for (final tpl in templates) {
      final wordHash = tpl.word?.baseDocxCasHash;
      if (wordHash != null) {
        final blob = cas.get(wordHash);
        if (blob != null) casObjects[wordHash] = blob;
      }
      final latexHash = tpl.latex?.bundleZipCasHash;
      if (latexHash != null) {
        final blob = cas.get(latexHash);
        if (blob != null) casObjects[latexHash] = blob;
      }
    }
    final payload = <String, dynamic>{
      'format': templateBackupFormat,
      'version': templateBackupVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'templates': templates.map((t) => t.copyWith(isBuiltin: false).toJson()).toList(),
      'casObjects': casObjects,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static bool _isValidTemplateMap(Map<String, dynamic> map) {
    final name = map['name']?.toString().trim() ?? '';
    final kind = map['kind']?.toString() ?? '';
    if (name.isEmpty) return false;
    if (kind == 'word') return map['word'] is Map;
    if (kind == 'latex') return map['latex'] is Map;
    return false;
  }

  /// Parses a shared template backup JSON (supports dedicated template backups,
  /// full workspace backups containing `exportTemplates`, or a single template JSON).
  static ({List<ExportTemplate> templates, Map<String, String> casObjects})?
      parseTemplateBackup(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);

      final rawList = <dynamic>[];
      if (map['templates'] is List) {
        rawList.addAll(map['templates'] as List);
      } else if (map['exportTemplates'] is List) {
        rawList.addAll(map['exportTemplates'] as List);
      } else if (_isValidTemplateMap(map)) {
        rawList.add(map);
      } else {
        return null;
      }

      final templates = <ExportTemplate>[];
      for (final item in rawList) {
        if (item is! Map) continue;
        final itemMap = Map<String, dynamic>.from(item);
        if (!_isValidTemplateMap(itemMap)) continue;
        final parsed = ExportTemplate.fromJson(itemMap);
        final id = parsed.id.trim().isNotEmpty
            ? parsed.id.trim()
            : 'tpl_imp_${const Uuid().v4().substring(0, 8)}';
        templates.add(parsed.copyWith(id: id, isBuiltin: false));
      }
      if (templates.isEmpty) return null;

      final casObjects = <String, String>{};
      if (map['casObjects'] is Map) {
        for (final entry in (map['casObjects'] as Map).entries) {
          if (entry.value is String) {
            casObjects[entry.key.toString()] = entry.value as String;
          }
        }
      }
      return (templates: templates, casObjects: casObjects);
    } catch (_) {
      return null;
    }
  }
}
