import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:diff_match_patch/diff_match_patch.dart';
import 'package:xml/xml.dart';

import '../models/archive_models.dart';
import 'document_layout_engine.dart';
import 'export_template_engine.dart';
import 'export_typography.dart';
import 'export_work_titles.dart';
import 'revision_coalescer.dart';
import 'table_quote_engine.dart';

class ParsedSegment {
  const ParsedSegment({
    required this.text,
    this.commentIds = const [],
    this.revisionId,
    this.rPrXml,
  });

  final String text;
  final List<String> commentIds;
  final String? revisionId;
  final String? rPrXml;
}

class BodyRawNode {
  const BodyRawNode({
    required this.localName,
    required this.rawXml,
    this.blockIndex,
  });

  final String localName;
  final String rawXml;
  final int? blockIndex;
}

class ParsedBlock {
  const ParsedBlock({
    required this.index,
    required this.kind, // 'heading' | 'paragraph' | 'table' | 'page-break' | 'section-break' | 'toc' | 'sdt-cover'
    this.headingLevel,
    this.pStyleId,
    this.pPrXml,
    this.dominantRPrXml,
    required this.previewText,
    required this.rawXml,
    this.bodyRawXml,
    required this.hasExplicitBreakAfter,
    this.hasPageBreakBefore = false,
    this.hasPageBreakAfter = false,
    this.sectionBreakXml,
    this.sectionBreakType,
    this.tocMinLevel,
    this.tocMaxLevel,
    this.tocShowPageNumbers,
    this.tocHyperlinks,
    required this.isCoverSdt,
    this.segments = const [],
    this.tableRows,
  });

  final int index;
  final String kind;
  final int? headingLevel;
  final String? pStyleId;
  final String? pPrXml;
  final String? dominantRPrXml;
  final String previewText;
  final String rawXml;
  final String? bodyRawXml;
  final bool hasExplicitBreakAfter;
  final bool hasPageBreakBefore;
  final bool hasPageBreakAfter;
  final String? sectionBreakXml;
  final String? sectionBreakType;
  final int? tocMinLevel;
  final int? tocMaxLevel;
  final bool? tocShowPageNumbers;
  final bool? tocHyperlinks;
  final bool isCoverSdt;
  final List<ParsedSegment> segments;
  final List<List<String>>? tableRows;
}

class CommentMeta {
  const CommentMeta({
    required this.id,
    required this.author,
    required this.date,
    required this.text,
  });

  final String id;
  final String author;
  final String date;
  final String text;
}

class RevisionMeta {
  const RevisionMeta({
    required this.id,
    required this.kind, // 'delete' | 'insert' | 'replace'
    required this.author,
    required this.date,
    required this.originalText,
    required this.suggestedText,
  });

  final String id;
  final String kind;
  final String author;
  final String date;
  final String originalText;
  final String suggestedText;
}

class ParsedDocxBundle {
  const ParsedDocxBundle({
    required this.rawBytes,
    required this.blocks,
    this.bodyRawNodes = const [],
    required this.detectedCoverEndIndex,
    required this.commentsMap,
    required this.revisionsMap,
    required this.footnotesMap,
    required this.citationsSidecar,
    required this.mediaAssets,
    this.stylesMap = const {},
    this.docDefaultsPPrXml,
    this.docDefaultsRPrXml,
    this.coreProperties = const DocxCoreProperties(),
    this.headerTextByRId = const {},
    this.footerTextByRId = const {},
    this.evenAndOddHeaders = false,
    this.bodySectPrXml = '<w:sectPr/>',
  });

  final Uint8List rawBytes;
  final List<ParsedBlock> blocks;
  final List<BodyRawNode> bodyRawNodes;
  final int detectedCoverEndIndex;
  final Map<String, CommentMeta> commentsMap;
  final Map<String, RevisionMeta> revisionsMap;
  final Map<String, String> footnotesMap;
  final List<CitationSidecarEntry> citationsSidecar;
  final Map<String, MediaAsset> mediaAssets;
  final Map<String, DocxStyleDef> stylesMap;
  final String? docDefaultsPPrXml;
  final String? docDefaultsRPrXml;
  final DocxCoreProperties coreProperties;
  final Map<String, String> headerTextByRId;
  final Map<String, String> footerTextByRId;
  final bool evenAndOddHeaders;
  final String bodySectPrXml;
}

class ExtractedDocContent {
  const ExtractedDocContent({
    required this.format,
    required this.text,
    required this.annotations,
    required this.coverXmlNodes,
    required this.coverBlockCount,
    required this.citationsSidecar,
    this.sectionBreaksSidecar = const [],
    this.layoutSidecar,
    required this.mediaAssets,
    this.coreProperties = const DocxCoreProperties(),
  });

  final EditorFormat format;
  final String text;
  final List<AnnotationItem> annotations;
  final List<String> coverXmlNodes;
  final int coverBlockCount;
  final List<CitationSidecarEntry> citationsSidecar;
  final List<DocxSectionBreakEntry> sectionBreaksSidecar;
  final DocumentLayoutSidecar? layoutSidecar;
  final Map<String, MediaAsset> mediaAssets;
  final DocxCoreProperties coreProperties;
}

class _ComplexFieldFrame {
  _ComplexFieldFrame({
    String? initialXml,
  }) : nodesXml = initialXml != null ? <String>[initialXml] : <String>[];

  bool inResult = false;
  final StringBuffer instr = StringBuffer();
  final StringBuffer resultText = StringBuffer();
  final List<String> nodesXml;
}

class _IntermediateBodyItem {
  _IntermediateBodyItem({
    required this.origIndex,
    required this.kind,
    this.block,
    this.rawXml,
    this.headingLevel,
    this.pStyleId,
    this.pPrXml,
    this.pPrRPrXml,
    this.hasPageBreakBefore = false,
    this.hasPageBreakAfter = false,
    this.sectionBreakXml,
    this.sectionBreakType,
    this.detectedTocField,
    this.unclosedTocField,
    this.unclosedTocDepth,
    this.fieldDepthDelta = 0,
    this.paraMarkRevision,
    this.tokens,
  });

  final int origIndex;
  final String kind; // 'paragraph-draft' | 'block'
  final ParsedBlock? block;
  final String? rawXml;
  final int? headingLevel;
  final String? pStyleId;
  final String? pPrXml;
  final String? pPrRPrXml;
  final bool hasPageBreakBefore;
  bool hasPageBreakAfter;
  String? sectionBreakXml;
  String? sectionBreakType;
  ({int minLevel, int maxLevel, bool showPageNumbers, bool hyperlinks})? detectedTocField;
  ({int minLevel, int maxLevel, bool showPageNumbers, bool hyperlinks})? unclosedTocField;
  int? unclosedTocDepth;
  int fieldDepthDelta;
  ParaMarkRevision? paraMarkRevision;
  List<ParagraphToken>? tokens;
}

class OoxmlEngine {
  OoxmlEngine._();

  static const String insertionAnchorToken = '⟨待插入⟩';

  static String markdownToLatex(String md) {
    final lines = md.split('\n');
    final out = <String>[];
    var inTable = false;
    var tableRows = <List<String>>[];
    var inQuote = false;
    var quoteLines = <String>[];

    String convertInline(String raw) {
      var converted = raw.replaceAllMapped(
        RegExp(r'\*\*(.+?)\*\*'),
        (m) => '\\textbf{${m.group(1)}}',
      );
      converted = converted.replaceAllMapped(
        RegExp(r'\*(.+?)\*'),
        (m) => '\\textit{${m.group(1)}}',
      );
      return converted;
    }

    void flushTable() {
      if (!inTable || tableRows.isEmpty) return;
      final cols = tableRows.first.length;
      out.add(r'\begin{table}[htbp]');
      out.add(r'\centering');
      out.add('\\begin{tabular}{${'l' * cols}}');
      out.add(r'\hline');
      for (var i = 0; i < tableRows.length; i++) {
        out.add('${tableRows[i].join(' & ')} \\\\');
        if (i == 0) out.add(r'\hline');
      }
      out.add(r'\hline');
      out.add(r'\end{tabular}');
      out.add(r'\end{table}');
      inTable = false;
      tableRows = [];
    }

    void flushQuote() {
      if (!inQuote || quoteLines.isEmpty) return;
      out.add(r'\begin{quote}');
      for (final ql in quoteLines) {
        out.add(convertInline(ql));
      }
      out.add(r'\end{quote}');
      inQuote = false;
      quoteLines = [];
    }

    for (final line in lines) {
      final trimmed = line.trim();
      if (RegExp(r'^<!--\s*arc:page-break\s*-->$', caseSensitive: false).hasMatch(trimmed)) {
        if (inTable) flushTable();
        if (inQuote) flushQuote();
        out.add(r'\newpage');
        continue;
      }
      final secMatch = RegExp(
        r'^<!--\s*arc:section-break(?:\s+([^>]*?))?\s*-->$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (secMatch != null) {
        if (inTable) flushTable();
        if (inQuote) flushQuote();
        final attrs = secMatch.group(1)?.trim() ?? '';
        out.add(attrs.isNotEmpty ? '% arc:section-break $attrs' : '% arc:section-break');
        continue;
      }
      final tocMatch = RegExp(
        r'^<!--\s*arc:toc(?:\s+([^>]*?))?\s*-->$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (tocMatch != null) {
        if (inTable) flushTable();
        if (inQuote) flushQuote();
        final attrs = tocMatch.group(1)?.trim() ?? '';
        out.add(attrs.isNotEmpty ? '% arc:toc $attrs' : '% arc:toc');
        continue;
      }
      if (RegExp(r'^\s*>').hasMatch(line)) {
        if (inTable) flushTable();
        inQuote = true;
        quoteLines.add(line.replaceFirst(RegExp(r'^\s*>\s?'), ''));
        continue;
      } else if (inQuote) {
        flushQuote();
      }
      if (trimmed.startsWith('|') && trimmed.endsWith('|')) {
        final cells = trimmed.substring(1, trimmed.length - 1).split('|').map((c) => c.trim()).toList();
        if (cells.every((c) => RegExp(r'^:?-+:?$').hasMatch(c))) {
          inTable = true;
          continue;
        }
        inTable = true;
        tableRows.add(cells);
        continue;
      } else if (inTable) {
        flushTable();
      }

      final h1 = RegExp(r'^#\s+(.+)$').firstMatch(line);
      if (h1 != null) {
        out.add('\\section{${h1.group(1)}}');
        continue;
      }
      final h2 = RegExp(r'^##\s+(.+)$').firstMatch(line);
      if (h2 != null) {
        out.add('\\subsection{${h2.group(1)}}');
        continue;
      }
      final h3 = RegExp(r'^###\s+(.+)$').firstMatch(line);
      if (h3 != null) {
        out.add('\\subsubsection{${h3.group(1)}}');
        continue;
      }
      final fn = RegExp(r'^\[\^fn(\d+)\]:\s*(.+)$').firstMatch(line);
      if (fn != null) {
        out.add('% [Footnote ${fn.group(1)}]: ${fn.group(2)}');
        continue;
      }

      out.add(convertInline(line));
    }

    if (inQuote) flushQuote();
    if (inTable) flushTable();
    return out.join('\n');
  }

  static String latexToMarkdown(String tex) {
    final lines = tex.split('\n');
    final out = <String>[];
    var inQuote = false;

    String convertInline(String raw) {
      var converted = raw.replaceAllMapped(
        RegExp(r'\\textbf\{(.+?)\}'),
        (m) => '**${m.group(1)}**',
      );
      converted = converted.replaceAllMapped(
        RegExp(r'\\textit\{(.+?)\}'),
        (m) => '*${m.group(1)}*',
      );
      return converted.replaceAll(RegExp(r'\s*\\\\$'), '');
    }

    for (final line in lines) {
      final trimmed = line.trim();
      if (RegExp(r'^\\(?:newpage|clearpage)\b').hasMatch(trimmed) ||
          RegExp(r'^%\s*arc:page-break\b', caseSensitive: false).hasMatch(trimmed)) {
        out.add('<!-- arc:page-break -->');
        continue;
      }
      final secMatch = RegExp(
        r'^%\s*arc:section-break(?:\s+(.*))?$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (secMatch != null) {
        final attrs = secMatch.group(1)?.trim() ?? '';
        out.add(attrs.isNotEmpty
            ? '<!-- arc:section-break $attrs -->'
            : '<!-- arc:section-break -->');
        continue;
      }
      final tocMatch = RegExp(
        r'^%\s*arc:toc(?:\s+(.*))?$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (tocMatch != null) {
        final attrs = tocMatch.group(1)?.trim() ?? '';
        out.add(attrs.isNotEmpty ? '<!-- arc:toc $attrs -->' : '<!-- arc:toc -->');
        continue;
      }
      if (RegExp(r'^\\tableofcontents\b').hasMatch(trimmed)) {
        out.add('<!-- arc:toc id="toc-1" -->');
        continue;
      }
      final inlineQuote = RegExp(r'^\\begin\{quote\}([\s\S]*)\\end\{quote\}$').firstMatch(trimmed);
      if (inlineQuote != null) {
        final inner = inlineQuote.group(1)!.trim();
        if (inner.isNotEmpty) {
          for (final ql in inner.split('\n')) {
            out.add('> ${convertInline(ql.trim())}');
          }
        }
        continue;
      }
      if (RegExp(r'^\\begin\{quote\}\s*$').hasMatch(trimmed)) {
        inQuote = true;
        continue;
      }
      if (RegExp(r'^\\end\{quote\}\s*$').hasMatch(trimmed)) {
        inQuote = false;
        continue;
      }
      if (inQuote) {
        if (trimmed.isNotEmpty) {
          out.add('> ${convertInline(trimmed)}');
        }
        continue;
      }

      final s1 = RegExp(r'^\\section\{(.+)\}$').firstMatch(line);
      if (s1 != null) {
        out.add('# ${s1.group(1)}');
        continue;
      }
      final s2 = RegExp(r'^\\subsection\{(.+)\}$').firstMatch(line);
      if (s2 != null) {
        out.add('## ${s2.group(1)}');
        continue;
      }
      final s3 = RegExp(r'^\\subsubsection\{(.+)\}$').firstMatch(line);
      if (s3 != null) {
        out.add('### ${s3.group(1)}');
        continue;
      }
      if (RegExp(r'^\\begin\{(table|tabular|figure)\}').hasMatch(line) ||
          RegExp(r'^\\end\{(table|tabular|figure)\}').hasMatch(line) ||
          line.trim() == r'\centering' ||
          line.trim() == r'\hline') {
        continue;
      }
      final fnComment = RegExp(r'^%\s*\[Footnote (\d+)\]:\s*(.+)$').firstMatch(line);
      if (fnComment != null) {
        out.add('[^fn${fnComment.group(1)}]: ${fnComment.group(2)}');
        continue;
      }
      out.add(convertInline(line));
    }
    return out.join('\n');
  }

  static String syncFormatText(
    String sourceText,
    EditorFormat fromFormat,
    EditorFormat toFormat,
  ) {
    if (fromFormat == toFormat) return sourceText;
    return fromFormat == EditorFormat.markdown
        ? markdownToLatex(sourceText)
        : latexToMarkdown(sourceText);
  }

  static String ommlElementToLatex(XmlElement el) {
    final local = el.localName;
    if (local == 'oMathPara' || local == 'oMath' || local == 'e' || local == 'num' || local == 'den' || local == 'sub' || local == 'sup') {
      return el.childElements.map(ommlElementToLatex).join();
    }
    if (local == 'r') {
      return el.descendants
          .whereType<XmlElement>()
          .where((e) => e.localName == 't')
          .map((e) => e.innerText)
          .join();
    }
    if (local == 'f') {
      final numEl = el.childElements.where((c) => c.localName == 'num').firstOrNull;
      final denEl = el.childElements.where((c) => c.localName == 'den').firstOrNull;
      final numTxt = numEl != null ? ommlElementToLatex(numEl) : '';
      final denTxt = denEl != null ? ommlElementToLatex(denEl) : '';
      return '\\frac{$numTxt}{$denTxt}';
    }
    if (local == 'sSup') {
      final eEl = el.childElements.where((c) => c.localName == 'e').firstOrNull;
      final supEl = el.childElements.where((c) => c.localName == 'sup').firstOrNull;
      return '${eEl != null ? ommlElementToLatex(eEl) : ''}^{${supEl != null ? ommlElementToLatex(supEl) : ''}}';
    }
    if (local == 'sSub') {
      final eEl = el.childElements.where((c) => c.localName == 'e').firstOrNull;
      final subEl = el.childElements.where((c) => c.localName == 'sub').firstOrNull;
      return '${eEl != null ? ommlElementToLatex(eEl) : ''}_{${subEl != null ? ommlElementToLatex(subEl) : ''}}';
    }
    if (local == 'nary') {
      final chrEl = el.descendants
          .whereType<XmlElement>()
          .where((e) => e.localName == 'chr')
          .firstOrNull;
      final sym = chrEl?.getAttribute('m:val') ?? chrEl?.getAttribute('val') ?? '∑';
      final op = sym == '∫' ? r'\int' : r'\sum';
      final subEl = el.childElements.where((c) => c.localName == 'sub').firstOrNull;
      final supEl = el.childElements.where((c) => c.localName == 'sup').firstOrNull;
      final eEl = el.childElements.where((c) => c.localName == 'e').firstOrNull;
      final sub = subEl != null ? '_{${ommlElementToLatex(subEl)}}' : '';
      final sup = supEl != null ? '^{${ommlElementToLatex(supEl)}}' : '';
      return '$op$sub$sup ${eEl != null ? ommlElementToLatex(eEl) : ''}';
    }
    return el.childElements.map(ommlElementToLatex).join();
  }

  static ParsedDocxBundle parseDocxBytes(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);

    // 0. Parse word/styles.xml & docProps/core.xml
    final stylesFile = archive.findFile('word/styles.xml');
    final stylesXmlStr = stylesFile != null
        ? utf8.decode(stylesFile.content as List<int>, allowMalformed: true)
        : null;
    final parsedStyles = _parseStylesXml(stylesXmlStr);
    final stylesMap = parsedStyles.stylesMap;
    final docDefaultsPPrXml = parsedStyles.docDefaultsPPrXml;
    final docDefaultsRPrXml = parsedStyles.docDefaultsRPrXml;

    final coreFile = archive.findFile('docProps/core.xml');
    final coreXmlStr = coreFile != null
        ? utf8.decode(coreFile.content as List<int>, allowMalformed: true)
        : null;
    final coreProperties = parseCorePropertiesXml(coreXmlStr);

    // 1. Parse comments.xml
    final commentsMap = <String, CommentMeta>{};
    final commentsFile = archive.findFile('word/comments.xml');
    if (commentsFile != null) {
      final doc = XmlDocument.parse(
        utf8.decode(commentsFile.content as List<int>, allowMalformed: true),
      );
      for (final c in doc.descendants.whereType<XmlElement>().where((e) => e.localName == 'comment')) {
        final id = _attr(c, 'id');
        if (id.isEmpty) continue;
        final text = c.descendants
            .whereType<XmlElement>()
            .where((e) => e.localName == 't')
            .map((e) => e.innerText)
            .join();
        commentsMap[id] = CommentMeta(
          id: id,
          author: _attr(c, 'author').isEmpty ? '导师/审稿人' : _attr(c, 'author'),
          date: _attr(c, 'date').isEmpty ? DateTime.now().toIso8601String() : _attr(c, 'date'),
          text: text,
        );
      }
    }

    // 2. Parse footnotes.xml
    final footnotesMap = <String, String>{};
    final footnotesFile = archive.findFile('word/footnotes.xml');
    if (footnotesFile != null) {
      final doc = XmlDocument.parse(
        utf8.decode(footnotesFile.content as List<int>, allowMalformed: true),
      );
      for (final fn in doc.descendants.whereType<XmlElement>().where((e) => e.localName == 'footnote')) {
        final id = _attr(fn, 'id');
        if (id.isEmpty) continue;
        final text = fn.descendants
            .whereType<XmlElement>()
            .where((e) => e.localName == 't')
            .map((e) => e.innerText)
            .join();
        if (text.trim().isNotEmpty) footnotesMap[id] = text.trim();
      }
    }

    // 3. Parse media assets, headers/footers & settings.xml
    final mediaAssets = <String, MediaAsset>{};
    final relTargetMap = <String, String>{};
    final docRelsFile = archive.findFile('word/_rels/document.xml.rels');
    if (docRelsFile != null) {
      try {
        final relDoc = XmlDocument.parse(
          utf8.decode(docRelsFile.content as List<int>, allowMalformed: true),
        );
        for (final rel in relDoc.descendants.whereType<XmlElement>().where((e) => e.localName == 'Relationship')) {
          final id = rel.getAttribute('Id') ?? '';
          final target = rel.getAttribute('Target') ?? '';
          if (id.isNotEmpty && target.isNotEmpty) relTargetMap[id] = target;
        }
      } catch (_) {}
    }

    String extractHeaderFooterText(String xmlStr) {
      try {
        final hDoc = XmlDocument.parse(xmlStr);
        final buf = StringBuffer();
        var inFld = false;
        var inRes = false;
        var instr = StringBuffer();
        for (final el in hDoc.descendants.whereType<XmlElement>()) {
          if (el.localName == 'fldChar') {
            final ft = _attr(el, 'fldCharType');
            if (ft == 'begin') {
              inFld = true;
              inRes = false;
              instr = StringBuffer();
            } else if (ft == 'separate') {
              inRes = true;
            } else if (ft == 'end') {
              final up = instr.toString().toUpperCase();
              if (RegExp(r'\bPAGE\b').hasMatch(up)) {
                buf.write('{PAGE}');
              } else if (RegExp(r'\bNUMPAGES\b').hasMatch(up)) {
                buf.write('{NUMPAGES}');
              }
              inFld = false;
              inRes = false;
            }
          } else if (el.localName == 'instrText' && inFld && !inRes) {
            instr.write(el.innerText);
          } else if (el.localName == 't' && (!inFld || !inRes)) {
            buf.write(el.innerText);
          }
        }
        return buf.toString().trim();
      } catch (_) {
        return '';
      }
    }

    final headerTextByRId = <String, String>{};
    final footerTextByRId = <String, String>{};
    relTargetMap.forEach((rId, target) {
      final zipPath = target.startsWith('word/')
          ? target
          : 'word/${target.replaceFirst(RegExp(r'^/'), '')}';
      final f = archive.findFile(zipPath);
      if (f == null) return;
      if (RegExp(r'header.*\.xml$', caseSensitive: false).hasMatch(zipPath)) {
        headerTextByRId[rId] = extractHeaderFooterText(
          utf8.decode(f.content as List<int>, allowMalformed: true),
        );
      } else if (RegExp(r'footer.*\.xml$', caseSensitive: false).hasMatch(zipPath)) {
        footerTextByRId[rId] = extractHeaderFooterText(
          utf8.decode(f.content as List<int>, allowMalformed: true),
        );
      }
    });
    final settingsFile = archive.findFile('word/settings.xml');
    final settingsXmlStr = settingsFile != null
        ? utf8.decode(settingsFile.content as List<int>, allowMalformed: true)
        : '';
    final evenAndOddHeaders = RegExp(r'<(?:w:)?evenAndOddHeaders\b').hasMatch(settingsXmlStr);

    for (final file in archive.files) {
      if (file.isFile && file.name.startsWith('word/media/')) {
        final name = file.name.split('/').last;
        final b64 = base64Encode(file.content as List<int>);
        final mime = name.toLowerCase().endsWith('.png')
            ? 'image/png'
            : (name.toLowerCase().endsWith('.jpg') || name.toLowerCase().endsWith('.jpeg'))
                ? 'image/jpeg'
                : 'application/octet-stream';
        mediaAssets[name] = MediaAsset(
          id: 'media_$name',
          filename: name,
          mimeType: mime,
          dataUrl: 'data:$mime;base64,$b64',
        );
      }
    }

    // 4. Parse document.xml
    final docFile = archive.findFile('word/document.xml');
    if (docFile == null) {
      throw const FormatException('Invalid .docx: missing word/document.xml');
    }
    final docXmlStr = utf8.decode(docFile.content as List<int>, allowMalformed: true);
    final xmlDoc = XmlDocument.parse(docXmlStr);
    final bodyEl = xmlDoc.descendants.whereType<XmlElement>().where((e) => e.localName == 'body').first;
    final rawBodyChildren = sliceBodyChildXmls(docXmlStr);
    var rawChildCursor = 0;

    String takeVerbatimBodyChildXml(XmlElement el) {
      final ln = el.localName;
      for (var k = rawChildCursor; k < rawBodyChildren.length; k++) {
        if (rawBodyChildren[k].localName == ln) {
          rawChildCursor = k + 1;
          return rawBodyChildren[k].rawXml;
        }
      }
      return el.toXmlString();
    }

    final blocks = <ParsedBlock>[];
    final bodyRawNodes = <BodyRawNode>[];
    final revisionsMap = <String, RevisionMeta>{};
    final citationsSidecar = <CitationSidecarEntry>[];
    var citationCounter = 0;
    var revCounter = 1;

    final activeComments = <String>{};

    const invisibleParagraphNodes = <String>{
      'proofErr',
      'bookmarkStart',
      'bookmarkEnd',
      'permStart',
      'permEnd',
      'moveFromRangeStart',
      'moveFromRangeEnd',
      'moveToRangeStart',
      'moveToRangeEnd',
    };

    _IntermediateBodyItem parseParagraphDraft(
      XmlElement pEl,
      int origIndex,
      String rawChildXml,
    ) {
      final headingLevel = _detectHeadingLevel(pEl, stylesMap);
      final pPrEl = pEl.childElements.where((e) => e.localName == 'pPr').firstOrNull;
      final pPrXml = pPrEl?.toXmlString();
      final pPrRPrEl = pPrEl?.childElements.where((e) => e.localName == 'rPr').firstOrNull;
      final pPrRPrXml = pPrRPrEl?.toXmlString();
      String? pStyleId;
      var hasPageBreakBefore = false;
      String? sectionBreakXml;
      String? sectionBreakType;

      ParaMarkRevision? paraMarkRevision;
      if (pPrRPrEl != null) {
        final pmEl = pPrRPrEl.childElements
            .where((e) => e.localName == 'ins' || e.localName == 'del')
            .firstOrNull;
        if (pmEl != null) {
          paraMarkRevision = ParaMarkRevision(
            kind: pmEl.localName == 'del' ? 'delete' : 'insert',
            author: _attr(pmEl, 'author').isEmpty ? '审稿人' : _attr(pmEl, 'author'),
            date: _attr(pmEl, 'date'),
          );
        }
      }

      if (pPrEl != null) {
        final pStyleEl = pPrEl.childElements.where((e) => e.localName == 'pStyle').firstOrNull;
        if (pStyleEl != null) {
          final val = _attr(pStyleEl, 'val');
          if (val.isNotEmpty) pStyleId = val;
        }
        final pbbEl =
            pPrEl.childElements.where((e) => e.localName == 'pageBreakBefore').firstOrNull;
        if (pbbEl != null) {
          final val = _attr(pbbEl, 'val').toLowerCase();
          if (val != '0' && val != 'false') {
            hasPageBreakBefore = true;
          }
        }
        final sectEl = pPrEl.childElements.where((e) => e.localName == 'sectPr').firstOrNull;
        if (sectEl != null) {
          sectionBreakXml = _extractSectPrFromXml(rawChildXml) ?? sectEl.toXmlString();
          sectionBreakType = extractSectPrBreakType(sectionBreakXml);
        }
      }

      var hasPageBreakAfter = false;
      final tokens = <ParagraphToken>[];
      final fieldStack = <_ComplexFieldFrame>[];
      var fieldBeginCount = 0;
      var fieldEndCount = 0;
      ({int minLevel, int maxLevel, bool showPageNumbers, bool hyperlinks})? detectedTocField;

      void pushToken(
        String kind,
        String text, {
        String? rPrXml,
        bool isProtected = false,
        String? author,
        String? date,
      }) {
        if (text.isEmpty) return;
        tokens.add(ParagraphToken(
          kind: kind,
          text: text,
          commentIds: activeComments.toList(),
          rPrXml: rPrXml,
          isProtected: isProtected,
          author: author,
          date: date,
        ));
      }

      String readPlainRunText(XmlElement el) {
        final buf = StringBuffer();
        void walk(XmlNode n) {
          if (n is! XmlElement) return;
          final ln = n.localName;
          if (ln == 'rPr' || ln == 'pPr' || ln == 'instrText' || ln == 'fldChar') {
            return;
          }
          if (ln == 't' || ln == 'delText') {
            buf.write(n.innerText);
            return;
          }
          if (ln == 'tab') {
            buf.write(' ');
            return;
          }
          if (ln == 'br') {
            if (_attr(n, 'type') == 'page') {
              if (tokens.isEmpty && buf.isEmpty) {
                hasPageBreakBefore = true;
              } else {
                hasPageBreakAfter = true;
              }
            } else {
              buf.write('\n');
            }
            return;
          }
          for (final ch in n.childElements) {
            walk(ch);
          }
        }

        walk(el);
        return buf.toString();
      }

      String readRevisionText(XmlElement el, {required bool isIns}) {
        final buf = StringBuffer();
        void walk(XmlNode n) {
          if (n is! XmlElement) return;
          final ln = n.localName;
          if (ln == 'rPr' || ln == 'pPr' || ln == 'instrText' || ln == 'fldChar') {
            return;
          }
          if (isIns) {
            if (ln == 'del' || ln == 'delText' || ln == 'moveFrom') return;
            if (ln == 't') {
              buf.write(n.innerText);
              return;
            }
          } else {
            if (ln == 'ins' || ln == 'moveTo') return;
            if (ln == 'delText' || ln == 't') {
              buf.write(n.innerText);
              return;
            }
          }
          if (ln == 'tab') {
            buf.write(' ');
            return;
          }
          if (ln == 'br') {
            if (_attr(n, 'type') == 'page') {
              if (tokens.isEmpty && buf.isEmpty) {
                hasPageBreakBefore = true;
              } else {
                hasPageBreakAfter = true;
              }
            } else {
              buf.write('\n');
            }
            return;
          }
          if (ln == 'oMath') {
            final latex = ommlElementToLatex(n).trim();
            if (latex.isNotEmpty) buf.write('\$$latex\$');
            return;
          }
          if (ln == 'oMathPara') {
            final latex = ommlElementToLatex(n).trim();
            if (latex.isNotEmpty) buf.write('\n\$\$\n$latex\n\$\$\n');
            return;
          }
          if (ln == 'footnoteReference' || ln == 'endnoteReference') {
            final fid = _attr(n, 'id');
            if (fid.isNotEmpty) buf.write('[^fn$fid]');
            return;
          }
          if (isIns && ln == 'blip') {
            final rEmbed = _attr(n, 'embed');
            final asset = mediaAssets[rEmbed];
            if (rEmbed.isNotEmpty && asset != null) {
              buf.write('![${asset.filename}](arc-media://$rEmbed)');
            }
            return;
          }
          for (final ch in n.childElements) {
            walk(ch);
          }
        }

        walk(el);
        return buf.toString();
      }

      String? extractRPrXml(XmlElement rEl) {
        return rEl.childElements.where((e) => e.localName == 'rPr').firstOrNull?.toXmlString();
      }

      String? readFirstRunRPr(XmlElement el) {
        if (el.localName == 'r') return extractRPrXml(el);
        final rChild = el.childElements.where((e) => e.localName == 'r').firstOrNull;
        return rChild != null ? extractRPrXml(rChild) : null;
      }

      void processChildren(List<XmlElement> pChildren) {
        for (var ci = 0; ci < pChildren.length; ci++) {
          final node = pChildren[ci];
          final lname = node.localName;

          if (lname == 'pPr' || invisibleParagraphNodes.contains(lname)) continue;
          if (lname == 'commentRangeStart') {
            final cid = _attr(node, 'id');
            if (cid.isNotEmpty) activeComments.add(cid);
            continue;
          }
          if (lname == 'commentRangeEnd') {
            final cid = _attr(node, 'id');
            activeComments.remove(cid);
            continue;
          }

          if (lname == 'oMath') {
            final latex = ommlElementToLatex(node).trim();
            if (latex.isNotEmpty) {
              pushToken('text', '\$$latex\$');
            }
            continue;
          }
          if (lname == 'oMathPara') {
            final latex = ommlElementToLatex(node).trim();
            if (latex.isNotEmpty) {
              pushToken('text', '\$$latex\$', isProtected: true);
            }
            continue;
          }

          if (lname == 'del' || lname == 'moveFrom') {
            final delAuthor = _attr(node, 'author').isEmpty ? '审稿人' : _attr(node, 'author');
            final delDate = _attr(node, 'date');
            final delText = readRevisionText(node, isIns: false);
            if (delText.isNotEmpty) {
              pushToken(
                'del',
                delText,
                rPrXml: readFirstRunRPr(node),
                author: delAuthor,
                date: delDate,
              );
            }
            continue;
          }

          if (lname == 'ins' || lname == 'moveTo') {
            final insAuthor = _attr(node, 'author').isEmpty ? '审稿人' : _attr(node, 'author');
            final insDate = _attr(node, 'date');
            final insText = readRevisionText(node, isIns: true);
            if (insText.isNotEmpty) {
              pushToken(
                'ins',
                insText,
                rPrXml: readFirstRunRPr(node),
                author: insAuthor,
                date: insDate,
              );
            }
            continue;
          }

          if (lname == 'hyperlink' || lname == 'smartTag' || lname == 'customXml') {
            processChildren(node.childElements.toList());
            continue;
          }
          if (lname == 'sdt') {
            final sdtContent = node.childElements.where((e) => e.localName == 'sdtContent').firstOrNull;
            processChildren((sdtContent ?? node).childElements.toList());
            continue;
          }

          if (lname == 'fldSimple') {
            final instr = _attr(node, 'instr');
            if (RegExp(r'^\s*TOC\b', caseSensitive: false).hasMatch(instr)) {
              detectedTocField = _parseTocInstrOptions(instr);
              continue;
            }
            processChildren(node.childElements.toList());
            continue;
          }

          if (lname == 'r') {
            final rPrXml = extractRPrXml(node);
            final fldChar = node.descendants
                .whereType<XmlElement>()
                .where((e) => e.localName == 'fldChar')
                .firstOrNull;
            if (fldChar != null) {
              final ftype = _attr(fldChar, 'fldCharType');
              if (ftype == 'begin') {
                fieldBeginCount++;
                fieldStack.add(_ComplexFieldFrame(initialXml: node.toXmlString()));
                continue;
              } else if (ftype == 'separate') {
                if (fieldStack.isNotEmpty) {
                  final top = fieldStack.last;
                  top.inResult = true;
                  top.nodesXml.add(node.toXmlString());
                }
                continue;
              } else if (ftype == 'end') {
                fieldEndCount++;
                if (fieldStack.isEmpty) {
                  continue;
                }
                final frame = fieldStack.removeLast();
                frame.nodesXml.add(node.toXmlString());
                final instr = frame.instr.toString();
                final upperInstr = instr.toUpperCase();
                if (RegExp(r'^\s*TOC\b', caseSensitive: false).hasMatch(upperInstr)) {
                  detectedTocField = _parseTocInstrOptions(instr);
                } else if (fieldStack.isNotEmpty) {
                  final parent = fieldStack.last;
                  parent.nodesXml.addAll(frame.nodesXml);
                  if (parent.inResult) {
                    parent.resultText.write(frame.resultText.toString());
                  }
                } else if (upperInstr.contains('ZOTERO') || upperInstr.contains('EN.CITE')) {
                  citationCounter++;
                  final provider = upperInstr.contains('EN.CITE') ? 'endnote' : 'zotero';
                  final ph = '[@$provider:${citationCounter.toString().padLeft(3, '0')}]';
                  citationsSidecar.add(CitationSidecarEntry(
                    placeholder: ph,
                    provider: provider,
                    rawXml: frame.nodesXml.join(),
                    displayText: frame.resultText.toString().trim(),
                  ));
                  pushToken('text', ph, rPrXml: rPrXml, isProtected: true);
                } else if (RegExp(r'^\s*(?:REF|NOTEREF)\b', caseSensitive: false).hasMatch(instr)) {
                  citationCounter++;
                  final ph = '[@zotero:${citationCounter.toString().padLeft(3, '0')}]';
                  citationsSidecar.add(CitationSidecarEntry(
                    placeholder: ph,
                    provider: 'word-field',
                    rawXml: frame.nodesXml.join(),
                    displayText: frame.resultText.toString().trim(),
                  ));
                  pushToken('text', ph, rPrXml: rPrXml, isProtected: true);
                } else if (frame.resultText.isNotEmpty) {
                  pushToken('text', frame.resultText.toString(), rPrXml: rPrXml);
                }
                continue;
              }
            }

            if (fieldStack.isNotEmpty) {
              final top = fieldStack.last;
              top.nodesXml.add(node.toXmlString());
              if (!top.inResult) {
                for (final instrEl in node.descendants
                    .whereType<XmlElement>()
                    .where((e) => e.localName == 'instrText')) {
                  top.instr.write(instrEl.innerText);
                }
              } else {
                top.resultText.write(readPlainRunText(node));
              }
              continue;
            }

            final blip = node.descendants
                .whereType<XmlElement>()
                .where((e) => e.localName == 'blip')
                .firstOrNull;
            if (blip != null) {
              final rEmbed = _attr(blip, 'embed');
              final asset = mediaAssets[rEmbed];
              if (rEmbed.isNotEmpty && asset != null) {
                pushToken('text', '![${asset.filename}](arc-media://$rEmbed)',
                    rPrXml: rPrXml, isProtected: true);
                continue;
              }
            }

            // Footnote / endnote reference
            final fnRef = node.descendants
                .whereType<XmlElement>()
                .where((e) => e.localName == 'footnoteReference' || e.localName == 'endnoteReference')
                .firstOrNull;
            if (fnRef != null) {
              final fid = _attr(fnRef, 'id');
              if (fid.isNotEmpty) {
                pushToken('text', '[^fn$fid]', rPrXml: rPrXml, isProtected: true);
              }
            }

            final inlineMath = node.descendants
                .whereType<XmlElement>()
                .where((e) => e.localName == 'oMath')
                .firstOrNull;
            if (inlineMath != null) {
              final latex = ommlElementToLatex(inlineMath).trim();
              if (latex.isNotEmpty) {
                pushToken('text', '\$$latex\$', rPrXml: rPrXml);
              }
            } else {
              pushToken('text', readPlainRunText(node), rPrXml: rPrXml);
            }
          }
        }
      }

      processChildren(pEl.childElements.toList());

      var tocFrameIdx = -1;
      for (var fi = 0; fi < fieldStack.length; fi++) {
        if (RegExp(r'^\s*TOC\b', caseSensitive: false)
            .hasMatch(fieldStack[fi].instr.toString())) {
          tocFrameIdx = fi;
          break;
        }
      }
      final unclosedTocField = tocFrameIdx >= 0
          ? _parseTocInstrOptions(fieldStack[tocFrameIdx].instr.toString())
          : null;
      final unclosedTocDepth =
          tocFrameIdx >= 0 ? (fieldStack.length - tocFrameIdx) : null;

      return _IntermediateBodyItem(
        origIndex: origIndex,
        kind: 'paragraph-draft',
        rawXml: rawChildXml,
        headingLevel: headingLevel,
        pStyleId: pStyleId,
        pPrXml: pPrXml,
        pPrRPrXml: pPrRPrXml,
        hasPageBreakBefore: hasPageBreakBefore,
        hasPageBreakAfter: hasPageBreakAfter,
        sectionBreakXml: sectionBreakXml,
        sectionBreakType: sectionBreakType,
        detectedTocField: detectedTocField,
        unclosedTocField: unclosedTocField,
        unclosedTocDepth: unclosedTocDepth,
        fieldDepthDelta: fieldBeginCount - fieldEndCount,
        paraMarkRevision: paraMarkRevision,
        tokens: tokens,
      );
    }

    ParsedBlock finalizeParagraphDraft(
      _IntermediateBodyItem draft,
      int finalIndex, {
      bool localRevisionsOnly = false,
    }) {
      var localRevCounter = 1;
      final coalesced = coalesceParagraphTokens(
        draft.tokens ?? const [],
        insertionAnchorToken: insertionAnchorToken,
        nextRevId: () =>
            localRevisionsOnly ? 'cell_rev_${localRevCounter++}' : 'rev_${revCounter++}',
      );

      if (!localRevisionsOnly) {
        for (final rev in coalesced.revisions) {
          revisionsMap[rev.id] = RevisionMeta(
            id: rev.id,
            kind: rev.kind,
            author: rev.author,
            date: rev.date,
            originalText: rev.originalText,
            suggestedText: rev.suggestedText,
          );
        }
      }

      final segments = coalesced.segments
          .map((s) => ParsedSegment(
                text: s.text,
                commentIds: s.commentIds,
                revisionId: s.revisionId,
                rPrXml: s.rPrXml,
              ))
          .toList();

      // Compute dominant run style by cumulative text length
      final rPrCounts = <String, int>{};
      for (final seg in segments) {
        if (seg.rPrXml != null && seg.text != insertionAnchorToken) {
          rPrCounts[seg.rPrXml!] = (rPrCounts[seg.rPrXml!] ?? 0) + seg.text.length;
        }
      }
      String? dominantRPrXml;
      var bestRPrCount = -1;
      rPrCounts.forEach((xml, cnt) {
        if (cnt > bestRPrCount) {
          bestRPrCount = cnt;
          dominantRPrXml = xml;
        }
      });
      dominantRPrXml ??= draft.pPrRPrXml;

      final preview = segments.map((s) => s.text).join().trim();
      final isEmpty = preview.isEmpty;
      final isSectionBreakOnly = draft.sectionBreakXml != null && isEmpty;
      final isPageBreakOnly =
          !isSectionBreakOnly && (draft.hasPageBreakAfter || draft.hasPageBreakBefore) && isEmpty;
      final hasExplicitBreakAfter = draft.hasPageBreakAfter || draft.sectionBreakXml != null;

      var bodyRawXml = draft.rawXml ?? '';
      if (!isEmpty) {
        if (draft.sectionBreakXml != null) {
          bodyRawXml = stripSectPrFromXml(bodyRawXml);
        }
        if (draft.hasPageBreakBefore) {
          bodyRawXml = _stripPageBreakBeforeFromXml(bodyRawXml);
        }
        if (draft.hasPageBreakAfter) {
          bodyRawXml = _stripPageBreakRunFromXml(bodyRawXml);
        }
      }

      final kind = draft.detectedTocField != null
          ? 'toc'
          : isSectionBreakOnly
              ? 'section-break'
              : isPageBreakOnly
                  ? 'page-break'
                  : draft.headingLevel != null
                      ? 'heading'
                      : 'paragraph';

      return ParsedBlock(
        index: finalIndex,
        kind: kind,
        headingLevel: draft.headingLevel,
        pStyleId: draft.pStyleId,
        pPrXml: draft.pPrXml,
        dominantRPrXml: dominantRPrXml,
        previewText: draft.detectedTocField != null
            ? '[目录 / Table of Contents]'
            : isSectionBreakOnly
                ? '--- 分节符 (${draft.sectionBreakType}) ---'
                : isPageBreakOnly
                    ? '--- 分页符 (Page Break) ---'
                    : preview,
        rawXml: draft.rawXml ?? '',
        bodyRawXml: bodyRawXml,
        hasExplicitBreakAfter: hasExplicitBreakAfter,
        hasPageBreakBefore: draft.hasPageBreakBefore,
        hasPageBreakAfter: draft.hasPageBreakAfter,
        sectionBreakXml: draft.sectionBreakXml,
        sectionBreakType: draft.sectionBreakType,
        tocMinLevel: draft.detectedTocField?.minLevel,
        tocMaxLevel: draft.detectedTocField?.maxLevel,
        tocShowPageNumbers: draft.detectedTocField?.showPageNumbers,
        tocHyperlinks: draft.detectedTocField?.hyperlinks,
        isCoverSdt: false,
        segments: segments,
      );
    }

    bool isNormalParagraphDraft(_IntermediateBodyItem item) {
      if (item.kind != 'paragraph-draft') return false;
      if (item.detectedTocField != null || item.headingLevel != null) return false;
      final hasTokens = (item.tokens?.isNotEmpty ?? false);
      if (!hasTokens &&
          (item.sectionBreakXml != null || item.hasPageBreakAfter || item.hasPageBreakBefore)) {
        return false;
      }
      return true;
    }

    final intermediateItems = <_IntermediateBodyItem>[];
    var blockIndex = 0;
    var tocFieldDepth = 0;
    var inStaticTocRun = false;

    for (final child in bodyEl.childElements) {
      if (child.localName == 'sectPr') continue;
      final rawChildXml = takeVerbatimBodyChildXml(child);

      if (child.localName == 'tbl') {
        inStaticTocRun = false;
        final rows = <List<String>>[];
        for (final tr in child.childElements.where((e) => e.localName == 'tr')) {
          final cells = <String>[];
          for (final tc in tr.childElements.where((e) => e.localName == 'tc')) {
            final cellTxt = tc.childElements
                .where((e) => e.localName == 'p')
                .map((p) {
                  final cellDraft = parseParagraphDraft(p, -1, '');
                  final parsedCell =
                      finalizeParagraphDraft(cellDraft, -1, localRevisionsOnly: true);
                  return parsedCell.segments.map((s) => s.text).join().trim();
                })
                .join(' ')
                .trim();
            cells.add(cellTxt);
          }
          if (cells.isNotEmpty) rows.add(cells);
        }
        final preview = rows.map((r) => '| ${r.join(' | ')} |').join('\n');
        final idx = blockIndex++;
        intermediateItems.add(_IntermediateBodyItem(
          origIndex: idx,
          kind: 'block',
          block: ParsedBlock(
            index: idx,
            kind: 'table',
            previewText: preview,
            rawXml: rawChildXml,
            hasExplicitBreakAfter: false,
            isCoverSdt: false,
            tableRows: rows,
          ),
        ));
        bodyRawNodes.add(BodyRawNode(localName: child.localName, rawXml: rawChildXml, blockIndex: idx));
        continue;
      }

      if (child.localName == 'sdt') {
        inStaticTocRun = false;
        final galleryEl = child.descendants
            .whereType<XmlElement>()
            .where((e) => e.localName == 'docPartGallery')
            .firstOrNull;
        final galleryVal = _attr(galleryEl, 'val');
        final isCoverSdt = RegExp(r'cover', caseSensitive: false).hasMatch(galleryVal);
        final sdtContent =
            child.childElements.where((e) => e.localName == 'sdtContent').firstOrNull ?? child;

        final tocOpts = _extractTocOptionsFromElement(sdtContent);
        final hasTocStyle = sdtContent.descendants
            .whereType<XmlElement>()
            .where((e) => e.localName == 'pStyle')
            .any((ps) => _isTocParagraphStyle(_attr(ps, 'val'), stylesMap));

        final isTocSdt = !isCoverSdt &&
            (RegExp(r'table of contents|\btoc\b|\u76ee\u5f55', caseSensitive: false)
                    .hasMatch(galleryVal) ||
                tocOpts != null ||
                hasTocStyle);

        if (isTocSdt) {
          final sdtParagraphs =
              sdtContent.childElements.where((e) => e.localName == 'p').toList();
          if (sdtParagraphs.isNotEmpty) {
            final firstP = sdtParagraphs.first;
            final firstPStyleEl = firstP.descendants
                .whereType<XmlElement>()
                .where((e) => e.localName == 'pStyle')
                .firstOrNull;
            final firstPStyle = firstPStyleEl != null ? _attr(firstPStyleEl, 'val') : '';
            final firstText = firstP.descendants
                .whereType<XmlElement>()
                .where((e) => e.localName == 't')
                .map((e) => e.innerText)
                .join()
                .trim();
            final hasTocInstrInFirst = _extractTocOptionsFromElement(firstP) != null;
            if (!hasTocInstrInFirst &&
                !_isTocParagraphStyle(firstPStyle, stylesMap) &&
                firstText.isNotEmpty &&
                (_isTocHeadingStyle(firstPStyle, stylesMap) ||
                    RegExp(r'^(?:\u76ee\s*\u5f55|Contents|Table of Contents)$',
                            caseSensitive: false)
                        .hasMatch(firstText))) {
              final headingIdx = blockIndex++;
              final headingXml = firstP.toXmlString();
              intermediateItems.add(parseParagraphDraft(firstP, headingIdx, headingXml));
              bodyRawNodes.add(BodyRawNode(localName: 'p', rawXml: headingXml, blockIndex: headingIdx));
            }
          }
          final idx = blockIndex++;
          intermediateItems.add(_IntermediateBodyItem(
            origIndex: idx,
            kind: 'block',
            block: ParsedBlock(
              index: idx,
              kind: 'toc',
              previewText: '[目录 / Table of Contents]',
              rawXml: rawChildXml,
              hasExplicitBreakAfter: false,
              isCoverSdt: false,
              tocMinLevel: tocOpts?.minLevel,
              tocMaxLevel: tocOpts?.maxLevel,
              tocShowPageNumbers: tocOpts?.showPageNumbers,
              tocHyperlinks: tocOpts?.hyperlinks,
            ),
          ));
          bodyRawNodes.add(BodyRawNode(localName: child.localName, rawXml: rawChildXml, blockIndex: idx));
          continue;
        }

        final text = child.descendants
            .whereType<XmlElement>()
            .where((e) => e.localName == 't')
            .map((e) => e.innerText)
            .join()
            .trim();
        final idx = blockIndex++;
        intermediateItems.add(_IntermediateBodyItem(
          origIndex: idx,
          kind: 'block',
          block: ParsedBlock(
            index: idx,
            kind: isCoverSdt ? 'sdt-cover' : 'paragraph',
            previewText: text.isEmpty ? '[Cover Page SDT]' : text,
            rawXml: rawChildXml,
            hasExplicitBreakAfter: isCoverSdt,
            isCoverSdt: isCoverSdt,
          ),
        ));
        bodyRawNodes.add(BodyRawNode(localName: child.localName, rawXml: rawChildXml, blockIndex: idx));
        continue;
      }

      if (child.localName == 'p') {
        final idx = blockIndex++;
        final draft = parseParagraphDraft(child, idx, rawChildXml);
        if (tocFieldDepth > 0 && draft.headingLevel == null) {
          tocFieldDepth += draft.fieldDepthDelta;
          if (tocFieldDepth <= 0) {
            tocFieldDepth = 0;
          }
          bodyRawNodes.add(BodyRawNode(localName: child.localName, rawXml: rawChildXml));
          continue;
        }
        tocFieldDepth = 0;
        if (draft.unclosedTocField != null) {
          inStaticTocRun = false;
          draft.detectedTocField = draft.unclosedTocField;
          tocFieldDepth = math.max(1, draft.unclosedTocDepth ?? 1);
        } else if (draft.detectedTocField == null &&
            _isTocParagraphStyle(draft.pStyleId, stylesMap)) {
          final lvl =
              (_parseTocStyleLevel(draft.pStyleId, stylesMap) ?? 3).clamp(1, 6);
          if (inStaticTocRun && intermediateItems.isNotEmpty) {
            final prev = intermediateItems.last;
            final prevToc = prev.detectedTocField;
            if (prevToc != null && lvl > prevToc.maxLevel) {
              prev.detectedTocField = (
                minLevel: prevToc.minLevel,
                maxLevel: lvl,
                showPageNumbers: prevToc.showPageNumbers,
                hyperlinks: prevToc.hyperlinks,
              );
            }
            bodyRawNodes.add(BodyRawNode(localName: child.localName, rawXml: rawChildXml));
            continue;
          }
          inStaticTocRun = true;
          draft.detectedTocField = (
            minLevel: 1,
            maxLevel: math.max(3, lvl),
            showPageNumbers: true,
            hyperlinks: true,
          );
        } else {
          inStaticTocRun = false;
        }
        intermediateItems.add(draft);
        bodyRawNodes.add(BodyRawNode(localName: child.localName, rawXml: rawChildXml, blockIndex: idx));
        continue;
      }

      // Preserve auxiliary direct body children (bookmarkStart/End, customXml, etc.)
      bodyRawNodes.add(BodyRawNode(localName: child.localName, rawXml: rawChildXml));
    }

    final absorbedOrigToTarget = <int, _IntermediateBodyItem>{};
    final stitchedItems = stitchParagraphTokenBlocks(
      intermediateItems,
      StitchableParagraphAccessors<_IntermediateBodyItem>(
        isNormalParagraph: isNormalParagraphDraft,
        getTokens: (it) => it.tokens ?? const [],
        setTokens: (it, tokens) => it.tokens = tokens,
        getParaMarkRevision: (it) => it.paraMarkRevision,
        setParaMarkRevision: (it, rev) => it.paraMarkRevision = rev,
        hasPageBreakBefore: (it) => it.hasPageBreakBefore,
        hasPageBreakAfter: (it) => it.hasPageBreakAfter,
        hasSectionBreak: (it) => it.sectionBreakXml != null,
        copyTrailingBreakProps: (from, to) {
          to.hasPageBreakAfter = from.hasPageBreakAfter;
          to.sectionBreakXml = from.sectionBreakXml;
          to.sectionBreakType = from.sectionBreakType;
        },
        markReviewMarkup: (_) {},
        onMerged: (absorbed, target) {
          absorbedOrigToTarget[absorbed.origIndex] = target;
        },
      ),
    );

    final itemFinalIndexMap = <_IntermediateBodyItem, int>{};
    for (var i = 0; i < stitchedItems.length; i++) {
      final it = stitchedItems[i];
      itemFinalIndexMap[it] = i;
      if (it.kind == 'block' && it.block != null) {
        final blk = it.block!;
        blocks.add(ParsedBlock(
          index: i,
          kind: blk.kind,
          headingLevel: blk.headingLevel,
          pStyleId: blk.pStyleId,
          pPrXml: blk.pPrXml,
          dominantRPrXml: blk.dominantRPrXml,
          previewText: blk.previewText,
          rawXml: blk.rawXml,
          bodyRawXml: blk.bodyRawXml,
          hasExplicitBreakAfter: blk.hasExplicitBreakAfter,
          hasPageBreakBefore: blk.hasPageBreakBefore,
          hasPageBreakAfter: blk.hasPageBreakAfter,
          sectionBreakXml: blk.sectionBreakXml,
          sectionBreakType: blk.sectionBreakType,
          tocMinLevel: blk.tocMinLevel,
          tocMaxLevel: blk.tocMaxLevel,
          tocShowPageNumbers: blk.tocShowPageNumbers,
          tocHyperlinks: blk.tocHyperlinks,
          isCoverSdt: blk.isCoverSdt,
          segments: blk.segments,
          tableRows: blk.tableRows,
        ));
      } else {
        blocks.add(finalizeParagraphDraft(it, i));
      }
    }

    final origIndexToFinalBlockIndex = <int, int>{};
    for (final it in intermediateItems) {
      final finalIdx = itemFinalIndexMap[it];
      if (finalIdx != null) {
        origIndexToFinalBlockIndex[it.origIndex] = finalIdx;
      }
    }
    absorbedOrigToTarget.forEach((absorbedOrig, targetItem) {
      final finalIdx = itemFinalIndexMap[targetItem];
      if (finalIdx != null) {
        origIndexToFinalBlockIndex[absorbedOrig] = finalIdx;
      }
    });
    for (var i = 0; i < bodyRawNodes.length; i++) {
      final rawNode = bodyRawNodes[i];
      if (rawNode.blockIndex != null) {
        final remapped = origIndexToFinalBlockIndex[rawNode.blockIndex!] ?? rawNode.blockIndex;
        bodyRawNodes[i] = BodyRawNode(
          localName: rawNode.localName,
          rawXml: rawNode.rawXml,
          blockIndex: remapped,
        );
      }
    }

    // Smart Cover / Front-Matter Detection:
    // Prefer locating the Chinese Abstract heading line first so all cover & front-matter
    // blocks before the Chinese abstract are preserved losslessly.
    var detectedCoverEnd = 0;
    final scanLimit = blocks.length < 150 ? blocks.length : 150;
    var resolvedInPass1 = false;
    for (var i = 0; i < scanLimit; i++) {
      final b = blocks[i];
      if (b.kind != 'page-break' &&
          b.kind != 'section-break' &&
          b.kind != 'toc' &&
          _isZhAbstractHeadingText(b.previewText)) {
        detectedCoverEnd = i;
        resolvedInPass1 = true;
        break;
      }
    }
    if (!resolvedInPass1) {
      for (var i = 0; i < scanLimit; i++) {
        final b = blocks[i];
        if (b.isCoverSdt) {
          detectedCoverEnd = i + 1;
          continue;
        }
        if (i > 0 && b.hasPageBreakBefore && b.kind != 'page-break' && b.kind != 'section-break') {
          if (_isFrontMatterDeclarationText(b.previewText)) {
            detectedCoverEnd = i;
            continue;
          }
          detectedCoverEnd = i;
          resolvedInPass1 = true;
          break;
        }
        if (b.hasExplicitBreakAfter || b.kind == 'page-break' || b.kind == 'section-break') {
          ParsedBlock? nextNonEmpty;
          for (var j = i + 1; j < scanLimit; j++) {
            final nb = blocks[j];
            if (nb.kind != 'page-break' &&
                nb.kind != 'section-break' &&
                nb.previewText.trim().isNotEmpty) {
              nextNonEmpty = nb;
              break;
            }
          }
          if (nextNonEmpty != null && _isFrontMatterDeclarationText(nextNonEmpty.previewText)) {
            detectedCoverEnd = i + 1;
            continue;
          }
          detectedCoverEnd = i + 1;
          resolvedInPass1 = true;
          break;
        }
        if (b.kind == 'toc' ||
            (_isBodyStartText(b.previewText) &&
                !_isFrontMatterDeclarationText(b.previewText) &&
                !_isCoverLikeText(b.previewText))) {
          detectedCoverEnd = i;
          resolvedInPass1 = true;
          break;
        }
      }
    }
    if (!resolvedInPass1 && detectedCoverEnd == 0) {
      for (var i = 1; i < scanLimit; i++) {
        final b = blocks[i];
        if (b.kind == 'heading' &&
            !(b.pStyleId ?? '').toLowerCase().contains('title') &&
            !_isCoverLikeText(b.previewText) &&
            !_isFrontMatterDeclarationText(b.previewText)) {
          detectedCoverEnd = i;
          break;
        }
      }
    }

    final bodySectPrXml = rawBodyChildren.reversed
            .where((n) => n.localName == 'sectPr')
            .firstOrNull
            ?.rawXml ??
        '<w:sectPr/>';

    return ParsedDocxBundle(
      rawBytes: bytes,
      blocks: blocks,
      bodyRawNodes: bodyRawNodes,
      detectedCoverEndIndex: detectedCoverEnd,
      commentsMap: commentsMap,
      revisionsMap: revisionsMap,
      footnotesMap: footnotesMap,
      citationsSidecar: citationsSidecar,
      mediaAssets: mediaAssets,
      stylesMap: stylesMap,
      docDefaultsPPrXml: docDefaultsPPrXml,
      docDefaultsRPrXml: docDefaultsRPrXml,
      coreProperties: coreProperties,
      headerTextByRId: headerTextByRId,
      footerTextByRId: footerTextByRId,
      evenAndOddHeaders: evenAndOddHeaders,
      bodySectPrXml: bodySectPrXml,
    );
  }

  static ExtractedDocContent extractBodyWithCoverIndex(
    ParsedDocxBundle bundle,
    int coverEndIndex,
    EditorFormat format,
  ) {
    final safeEnd = coverEndIndex.clamp(0, bundle.blocks.length);
    final List<String> coverXmlNodes;
    if (safeEnd == 0) {
      coverXmlNodes = <String>[];
    } else if (bundle.bodyRawNodes.isNotEmpty) {
      final collected = <String>[];
      for (final node in bundle.bodyRawNodes) {
        if (node.blockIndex != null && node.blockIndex! >= safeEnd) {
          break;
        }
        collected.add(node.rawXml);
      }
      coverXmlNodes = collected;
    } else {
      coverXmlNodes = bundle.blocks.sublist(0, safeEnd).map((b) => b.rawXml).toList();
    }
    final bodyBlocks = bundle.blocks.sublist(safeEnd);

    final buf = StringBuffer();
    final annotations = <AnnotationItem>[];
    final commentSpans = <String, ({int start, int end, StringBuffer text})>{};
    final revAnnIndex = <String, int>{};
    final sectionBreaksSidecar = <DocxSectionBreakEntry>[];
    final tocBlocks = <DocumentTocConfig>[];
    var sectionSeq = 1;
    var tocSeq = 1;

    void appendPageBreak(bool hasTrailingGap) {
      buf.write(format == EditorFormat.markdown ? '<!-- arc:page-break -->' : r'\newpage');
      if (hasTrailingGap) buf.write('\n\n');
    }

    void appendTocBlock(ParsedBlock b, bool hasTrailingGap) {
      final tocId = 'toc-${tocSeq++}';
      tocBlocks.add(DocumentTocConfig(
        id: tocId,
        title: '',
        minLevel: b.tocMinLevel ?? 1,
        maxLevel: b.tocMaxLevel ?? 3,
        showPageNumbers: b.tocShowPageNumbers ?? true,
        hyperlinks: b.tocHyperlinks ?? true,
      ));
      buf.write(format == EditorFormat.markdown
          ? '<!-- arc:toc id="$tocId" -->'
          : '% arc:toc id="$tocId"');
      if (hasTrailingGap) buf.write('\n\n');
    }

    void appendSectionBreak(String sectPrXml, String breakType, bool hasTrailingGap) {
      final secId = 'sec-${sectionSeq++}';
      sectionBreaksSidecar.add(DocxSectionBreakEntry(
        id: secId,
        breakType: breakType,
        sectPrXml: sectPrXml,
      ));
      buf.write(format == EditorFormat.markdown
          ? '<!-- arc:section-break id="$secId" type="$breakType" -->'
          : '% arc:section-break id="$secId" type="$breakType"');
      if (hasTrailingGap) buf.write('\n\n');
    }

    for (var bi = 0; bi < bodyBlocks.length; bi++) {
      final b = bodyBlocks[bi];
      final hasNext = bi < bodyBlocks.length - 1;
      if (b.kind == 'page-break') {
        appendPageBreak(hasNext);
        continue;
      }
      if (b.kind == 'section-break') {
        appendSectionBreak(
          b.sectionBreakXml ?? '<w:sectPr/>',
          b.sectionBreakType ?? 'nextPage',
          hasNext,
        );
        continue;
      }

      if (b.hasPageBreakBefore) {
        appendPageBreak(true);
      }

      if (b.kind == 'toc') {
        appendTocBlock(b, hasNext);
        continue;
      }

      if (b.kind == 'table' && b.tableRows != null && b.tableRows!.isNotEmpty) {
        if (format == EditorFormat.markdown) {
          final rows = b.tableRows!;
          buf.writeln('| ${rows.first.join(' | ')} |');
          buf.writeln('| ${rows.first.map((_) => '---').join(' | ')} |');
          for (var ri = 1; ri < rows.length; ri++) {
            buf.write('| ${rows[ri].join(' | ')} |');
            if (ri < rows.length - 1) buf.writeln();
          }
        } else {
          final cols = b.tableRows!.first.length;
          buf.writeln(r'\begin{table}[htbp]');
          buf.writeln(r'\centering');
          buf.writeln('\\begin{tabular}{${'l' * cols}}');
          buf.writeln(r'\hline');
          for (var ri = 0; ri < b.tableRows!.length; ri++) {
            buf.writeln('${b.tableRows![ri].join(' & ')} \\\\');
            if (ri == 0) buf.writeln(r'\hline');
          }
          buf.writeln(r'\hline');
          buf.writeln(r'\end{tabular}');
          buf.write(r'\end{table}');
        }
        if (hasNext) buf.write('\n\n');
        continue;
      }

      if (b.segments.isEmpty) {
        if (b.hasPageBreakAfter) {
          appendPageBreak(hasNext);
        } else if (b.sectionBreakXml != null) {
          appendSectionBreak(
            b.sectionBreakXml!,
            b.sectionBreakType ?? 'nextPage',
            hasNext,
          );
        }
        continue;
      }

      if (b.kind == 'heading') {
        final lvl = (b.headingLevel ?? 1).clamp(1, 4);
        if (format == EditorFormat.markdown) {
          buf.write('${'#' * lvl} ');
        } else {
          final cmd = lvl == 1 ? 'section' : lvl == 2 ? 'subsection' : 'subsubsection';
          buf.write('\\$cmd{');
        }
      }

      for (final seg in b.segments) {
        final segStart = buf.length;
        buf.write(seg.text);
        final segEnd = buf.length;

        for (final cid in seg.commentIds) {
          final entry = commentSpans.putIfAbsent(
            cid,
            () => (start: segStart, end: segEnd, text: StringBuffer()),
          );
          commentSpans[cid] = (
            start: entry.start < segStart ? entry.start : segStart,
            end: segEnd > entry.end ? segEnd : entry.end,
            text: entry.text..write(seg.text),
          );
        }

        if (seg.revisionId != null) {
          final revId = seg.revisionId!;
          final existingIdx = revAnnIndex[revId];
          if (existingIdx != null) {
            annotations[existingIdx] = annotations[existingIdx].copyWith(anchorEnd: segEnd);
          } else {
            final rev = bundle.revisionsMap[revId];
            if (rev != null) {
              revAnnIndex[revId] = annotations.length;
              annotations.add(AnnotationItem(
                id: 'rev_${rev.id}',
                type: AnnotationType.revision,
                revisionKind: RevisionKind.fromWire(rev.kind),
                author: rev.author,
                date: rev.date.isEmpty ? DateTime.now().toIso8601String() : rev.date,
                originalText: rev.originalText.isEmpty ? seg.text : rev.originalText,
                suggestedText: rev.suggestedText,
                anchorStart: segStart,
                anchorEnd: segEnd,
                status: AnnotationStatus.open,
              ));
            }
          }
        }
      }

      if (b.kind == 'heading' && format == EditorFormat.latex) {
        buf.write('}');
      }

      if (b.hasPageBreakAfter || b.sectionBreakXml != null || hasNext) {
        buf.write('\n\n');
      }
      if (b.hasPageBreakAfter) {
        appendPageBreak(b.sectionBreakXml != null || hasNext);
      }
      if (b.sectionBreakXml != null) {
        appendSectionBreak(
          b.sectionBreakXml!,
          b.sectionBreakType ?? 'nextPage',
          hasNext,
        );
      }
    }

    if (bundle.footnotesMap.isNotEmpty) {
      buf.write('\n\n');
      bundle.footnotesMap.forEach((fid, ftext) {
        buf.writeln(format == EditorFormat.markdown
            ? '[^fn$fid]: $ftext'
            : '% [Footnote $fid]: $ftext');
      });
    }

    commentSpans.forEach((cid, span) {
      final meta = bundle.commentsMap[cid];
      annotations.add(AnnotationItem(
        id: 'cmt_$cid',
        type: AnnotationType.comment,
        author: meta?.author ?? '导师/审稿人',
        date: meta?.date ?? DateTime.now().toIso8601String(),
        commentText: meta?.text ?? '',
        originalText: span.text.toString(),
        anchorStart: span.start,
        anchorEnd: span.end,
        status: AnnotationStatus.open,
      ));
    });

    annotations.sort((a, b) => a.anchorStart.compareTo(b.anchorStart));

    final layoutSections = <DocumentSectionConfig>[];
    final firstSectXml = sectionBreaksSidecar.isNotEmpty
        ? sectionBreaksSidecar.first.sectPrXml
        : bundle.bodySectPrXml;
    layoutSections.add(DocumentLayoutEngine.parseSectPrToSectionConfig(
      firstSectXml,
      DocumentLayoutEngine.defaultSectionId,
      headerTextByRId: bundle.headerTextByRId,
      footerTextByRId: bundle.footerTextByRId,
      evenAndOddHeaders: bundle.evenAndOddHeaders,
      isFirstSection: true,
    ));
    for (var i = 0; i < sectionBreaksSidecar.length; i++) {
      final sb = sectionBreaksSidecar[i];
      final targetSectXml = (i + 1 < sectionBreaksSidecar.length)
          ? sectionBreaksSidecar[i + 1].sectPrXml
          : bundle.bodySectPrXml;
      layoutSections.add(
        DocumentLayoutEngine.parseSectPrToSectionConfig(
          targetSectXml,
          sb.id,
          headerTextByRId: bundle.headerTextByRId,
          footerTextByRId: bundle.footerTextByRId,
          evenAndOddHeaders: bundle.evenAndOddHeaders,
          isFirstSection: false,
        ).copyWith(breakType: sb.breakType),
      );
    }

    return ExtractedDocContent(
      format: format,
      text: buf.toString().trimRight(),
      annotations: annotations,
      coverXmlNodes: coverXmlNodes,
      coverBlockCount: safeEnd,
      citationsSidecar: bundle.citationsSidecar,
      sectionBreaksSidecar: sectionBreaksSidecar,
      layoutSidecar: DocumentLayoutSidecar(
        sections: layoutSections,
        tocBlocks: tocBlocks,
      ),
      mediaAssets: bundle.mediaAssets,
      coreProperties: bundle.coreProperties,
    );
  }

  static const String _wNs = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
  static const String _cpNs =
      'http://schemas.openxmlformats.org/package/2006/metadata/core-properties';
  static const String _dcNs = 'http://purl.org/dc/elements/1.1/';
  static const String _dctermsNs = 'http://purl.org/dc/terms/';
  static const String _xsiNs = 'http://www.w3.org/2001/XMLSchema-instance';
  static const String _relsNs = 'http://schemas.openxmlformats.org/package/2006/relationships';
  static const String _numRelType =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering';
  static const String _numContentType =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml';

  static const Map<String, String> _imageContentTypes = {
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'gif': 'image/gif',
    'svg': 'image/svg+xml',
    'bmp': 'image/bmp',
    'tif': 'image/tiff',
    'tiff': 'image/tiff',
    'wmf': 'image/x-wmf',
    'emf': 'image/x-emf',
  };

  static DocxCoreProperties parseCorePropertiesXml(String? coreXmlStr) {
    if (coreXmlStr == null || coreXmlStr.trim().isEmpty) {
      return const DocxCoreProperties();
    }
    try {
      final doc = XmlDocument.parse(coreXmlStr);
      String? title;
      String? subject;
      String? creator;
      String? keywords;
      String? description;
      String? lastModifiedBy;
      String? revision;
      String? category;
      String? created;
      String? modified;
      for (final el in doc.descendants.whereType<XmlElement>()) {
        final val = el.innerText.trim();
        if (val.isEmpty) continue;
        switch (el.localName) {
          case 'title':
            title = val;
          case 'subject':
            subject = val;
          case 'creator':
            creator = val;
          case 'keywords':
            keywords = val;
          case 'description':
            description = val;
          case 'lastModifiedBy':
            lastModifiedBy = val;
          case 'revision':
            revision = val;
          case 'category':
            category = val;
          case 'created':
            created = val;
          case 'modified':
            modified = val;
        }
      }
      return DocxCoreProperties(
        title: title,
        subject: subject,
        creator: creator,
        keywords: keywords,
        description: description,
        lastModifiedBy: lastModifiedBy,
        revision: revision,
        category: category,
        created: created,
        modified: modified,
      );
    } catch (_) {
      return const DocxCoreProperties();
    }
  }

  static String _formatW3cDtf(String? raw) {
    if (raw != null && raw.trim().isNotEmpty) {
      final dt = DateTime.tryParse(raw.trim());
      if (dt != null) {
        return dt.toUtc().toIso8601String().replaceFirst(RegExp(r'\.\d+Z$'), 'Z');
      }
    }
    return DateTime.now().toUtc().toIso8601String().replaceFirst(RegExp(r'\.\d+Z$'), 'Z');
  }

  static void applyCorePropertiesToFileMap(
    Map<String, ArchiveFile> files,
    DocxCoreProperties props,
  ) {
    final existingFile = files['docProps/core.xml'];
    final existingParsed = existingFile != null
        ? parseCorePropertiesXml(
            utf8.decode(existingFile.content as List<int>, allowMalformed: true),
          )
        : const DocxCoreProperties();
    final merged = existingParsed.merge(props);
    final created = _formatW3cDtf(merged.created);
    final modified = _formatW3cDtf(props.modified);

    final buf = StringBuffer();
    if (merged.title != null && merged.title!.isNotEmpty) {
      buf.writeln('  <dc:title>${_escapeXml(merged.title!)}</dc:title>');
    }
    if (merged.subject != null && merged.subject!.isNotEmpty) {
      buf.writeln('  <dc:subject>${_escapeXml(merged.subject!)}</dc:subject>');
    }
    if (merged.creator != null && merged.creator!.isNotEmpty) {
      buf.writeln('  <dc:creator>${_escapeXml(merged.creator!)}</dc:creator>');
    }
    if (merged.keywords != null && merged.keywords!.isNotEmpty) {
      buf.writeln('  <cp:keywords>${_escapeXml(merged.keywords!)}</cp:keywords>');
    }
    if (merged.description != null && merged.description!.isNotEmpty) {
      buf.writeln('  <dc:description>${_escapeXml(merged.description!)}</dc:description>');
    }
    if (merged.lastModifiedBy != null && merged.lastModifiedBy!.isNotEmpty) {
      buf.writeln('  <cp:lastModifiedBy>${_escapeXml(merged.lastModifiedBy!)}</cp:lastModifiedBy>');
    }
    if (merged.revision != null && merged.revision!.isNotEmpty) {
      buf.writeln('  <cp:revision>${_escapeXml(merged.revision!)}</cp:revision>');
    }
    if (merged.category != null && merged.category!.isNotEmpty) {
      buf.writeln('  <cp:category>${_escapeXml(merged.category!)}</cp:category>');
    }
    buf.writeln('  <dcterms:created xsi:type="dcterms:W3CDTF">${_escapeXml(created)}</dcterms:created>');
    buf.writeln('  <dcterms:modified xsi:type="dcterms:W3CDTF">${_escapeXml(modified)}</dcterms:modified>');

    final coreXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="$_cpNs" xmlns:dc="$_dcNs" xmlns:dcterms="$_dctermsNs" xmlns:dcmitype="http://purl.org/dc/dcmitype/" xmlns:xsi="$_xsiNs">
$buf</cp:coreProperties>''';
    final coreBytes = utf8.encode(coreXml);
    files['docProps/core.xml'] = ArchiveFile('docProps/core.xml', coreBytes.length, coreBytes);

    final ctFile = files['[Content_Types].xml'];
    if (ctFile != null) {
      final ctStr = utf8.decode(ctFile.content as List<int>, allowMalformed: true);
      if (!ctStr.contains('/docProps/core.xml') && ctStr.contains('</Types>')) {
        const overrideTag =
            '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>';
        final nextCt = ctStr.replaceFirst('</Types>', '  $overrideTag\n</Types>');
        final nextCtBytes = utf8.encode(nextCt);
        files['[Content_Types].xml'] =
            ArchiveFile('[Content_Types].xml', nextCtBytes.length, nextCtBytes);
      }
    }

    final relsFile = files['_rels/.rels'];
    if (relsFile != null) {
      final relsStr = utf8.decode(relsFile.content as List<int>, allowMalformed: true);
      if (!relsStr.contains('docProps/core.xml') && relsStr.contains('</Relationships>')) {
        final usedIds = <int>{};
        for (final m in RegExp(r'Id="rId(\d+)"').allMatches(relsStr)) {
          usedIds.add(int.tryParse(m.group(1) ?? '') ?? 0);
        }
        var nextNum = 2;
        while (usedIds.contains(nextNum)) {
          nextNum++;
        }
        final relTag =
            '<Relationship Id="rId$nextNum" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>';
        final nextRels = relsStr.replaceFirst('</Relationships>', '  $relTag\n</Relationships>');
        final nextRelsBytes = utf8.encode(nextRels);
        files['_rels/.rels'] = ArchiveFile('_rels/.rels', nextRelsBytes.length, nextRelsBytes);
      }
    }
  }

  static ({
    Map<String, DocxStyleDef> stylesMap,
    String? docDefaultsPPrXml,
    String? docDefaultsRPrXml,
  }) _parseStylesXml(String? stylesXmlStr) {
    final stylesMap = <String, DocxStyleDef>{};
    String? docDefaultsPPrXml;
    String? docDefaultsRPrXml;
    if (stylesXmlStr == null || stylesXmlStr.trim().isEmpty) {
      return (stylesMap: stylesMap, docDefaultsPPrXml: null, docDefaultsRPrXml: null);
    }
    try {
      final doc = XmlDocument.parse(stylesXmlStr);
      for (final el in doc.descendants.whereType<XmlElement>()) {
        if (el.localName == 'docDefaults') {
          final pDef = el.childElements.where((c) => c.localName == 'pPrDefault').firstOrNull;
          final rDef = el.childElements.where((c) => c.localName == 'rPrDefault').firstOrNull;
          docDefaultsPPrXml =
              pDef?.childElements.where((c) => c.localName == 'pPr').firstOrNull?.toXmlString();
          docDefaultsRPrXml =
              rDef?.childElements.where((c) => c.localName == 'rPr').firstOrNull?.toXmlString();
          continue;
        }
        if (el.localName != 'style') continue;
        final styleId = _attr(el, 'styleId');
        if (styleId.isEmpty) continue;
        final rawType = _attr(el, 'type');
        final type = (rawType == 'character' || rawType == 'table' || rawType == 'numbering')
            ? rawType
            : 'paragraph';
        final isDefault = _attr(el, 'default') == '1' || _attr(el, 'default') == 'true';
        final nameEl = el.childElements.where((c) => c.localName == 'name').firstOrNull;
        final basedOnEl = el.childElements.where((c) => c.localName == 'basedOn').firstOrNull;
        final nextEl = el.childElements.where((c) => c.localName == 'next').firstOrNull;
        final pPrEl = el.childElements.where((c) => c.localName == 'pPr').firstOrNull;
        final rPrEl = el.childElements.where((c) => c.localName == 'rPr').firstOrNull;
        final outlineEl =
            pPrEl?.childElements.where((c) => c.localName == 'outlineLvl').firstOrNull;
        final outlineLvl = outlineEl != null ? int.tryParse(_attr(outlineEl, 'val')) : null;
        stylesMap[styleId] = DocxStyleDef(
          styleId: styleId,
          name: _attr(nameEl, 'val').isNotEmpty ? _attr(nameEl, 'val') : styleId,
          type: type,
          basedOn: _attr(basedOnEl, 'val').isNotEmpty ? _attr(basedOnEl, 'val') : null,
          next: _attr(nextEl, 'val').isNotEmpty ? _attr(nextEl, 'val') : null,
          outlineLvl: (outlineLvl != null && outlineLvl >= 0 && outlineLvl <= 9) ? outlineLvl : null,
          isDefault: isDefault,
          pPrXml: pPrEl?.toXmlString(),
          rPrXml: rPrEl?.toXmlString(),
        );
      }
    } catch (_) {
      // ignore malformed styles.xml
    }
    return (
      stylesMap: stylesMap,
      docDefaultsPPrXml: docDefaultsPPrXml,
      docDefaultsRPrXml: docDefaultsRPrXml,
    );
  }

  static String synthesizePPrXml(WordParagraphStyleSpec spec) {
    final buf = StringBuffer();
    if (spec.styleId != null && spec.styleId!.isNotEmpty) {
      buf.write('<w:pStyle w:val="${_escapeXml(spec.styleId!)}"/>');
    }
    if (spec.spaceBeforeTwips != null ||
        spec.spaceAfterTwips != null ||
        spec.lineSpacing != null ||
        spec.lineRule != null) {
      final attrs = <String>[];
      if (spec.spaceBeforeTwips != null) attrs.add('w:before="${spec.spaceBeforeTwips}"');
      if (spec.spaceAfterTwips != null) attrs.add('w:after="${spec.spaceAfterTwips}"');
      if (spec.lineSpacing != null) attrs.add('w:line="${spec.lineSpacing}"');
      if (spec.lineRule != null) attrs.add('w:lineRule="${_escapeXml(spec.lineRule!)}"');
      buf.write('<w:spacing ${attrs.join(' ')}/>');
    }
    if (spec.leftIndentTwips != null ||
        spec.rightIndentTwips != null ||
        spec.hangingIndentTwips != null ||
        spec.firstLineIndentTwips != null ||
        spec.firstLineChars != null) {
      final attrs = <String>[];
      if (spec.leftIndentTwips != null) attrs.add('w:left="${spec.leftIndentTwips}"');
      if (spec.rightIndentTwips != null) attrs.add('w:right="${spec.rightIndentTwips}"');
      if (spec.hangingIndentTwips != null) attrs.add('w:hanging="${spec.hangingIndentTwips}"');
      if (spec.firstLineIndentTwips != null) {
        attrs.add('w:firstLine="${spec.firstLineIndentTwips}"');
      }
      if (spec.firstLineChars != null) attrs.add('w:firstLineChars="${spec.firstLineChars}"');
      buf.write('<w:ind ${attrs.join(' ')}/>');
    }
    if (spec.alignment != null && spec.alignment!.isNotEmpty) {
      buf.write('<w:jc w:val="${_escapeXml(spec.alignment!)}"/>');
    }
    if (spec.outlineLvl != null && spec.outlineLvl! >= 0 && spec.outlineLvl! <= 9) {
      buf.write('<w:outlineLvl w:val="${spec.outlineLvl}"/>');
    }
    return buf.isNotEmpty ? '<w:pPr>$buf</w:pPr>' : '';
  }

  static String synthesizeRPrXml(WordParagraphStyleSpec spec) {
    final buf = StringBuffer();
    if (spec.fontAscii != null ||
        spec.fontEastAsia != null ||
        spec.fontHAnsi != null ||
        spec.fontCs != null) {
      final attrs = <String>[];
      if (spec.fontAscii != null) attrs.add('w:ascii="${_escapeXml(spec.fontAscii!)}"');
      if (spec.fontEastAsia != null) attrs.add('w:eastAsia="${_escapeXml(spec.fontEastAsia!)}"');
      if (spec.fontHAnsi != null || spec.fontAscii != null) {
        attrs.add('w:hAnsi="${_escapeXml(spec.fontHAnsi ?? spec.fontAscii!)}"');
      }
      if (spec.fontCs != null) attrs.add('w:cs="${_escapeXml(spec.fontCs!)}"');
      buf.write('<w:rFonts ${attrs.join(' ')}/>');
    }
    if (spec.bold == true) buf.write('<w:b/>');
    if (spec.italic == true) buf.write('<w:i/>');
    if (spec.colorHex != null && spec.colorHex!.isNotEmpty) {
      buf.write('<w:color w:val="${_escapeXml(spec.colorHex!)}"/>');
    }
    if (spec.fontSizeHalfPt != null && spec.fontSizeHalfPt! > 0) {
      buf.write('<w:sz w:val="${spec.fontSizeHalfPt}"/>');
      buf.write('<w:szCs w:val="${spec.fontSizeHalfPt}"/>');
    }
    return buf.isNotEmpty ? '<w:rPr>$buf</w:rPr>' : '';
  }

  static void _upsertTemplateStylesInFileMap(
    Map<String, ArchiveFile> files,
    WordTemplateConfig wordCfg,
  ) {
    final stylesFile = files['word/styles.xml'];
    final existingStr = stylesFile != null
        ? utf8.decode(stylesFile.content as List<int>, allowMalformed: true)
        : '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="$_wNs">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
</w:styles>''';

    final doc = XmlDocument.parse(existingStr);
    final root = doc.rootElement;
    const defaultIds = {
      'h1': 'Heading1',
      'h2': 'Heading2',
      'h3': 'Heading3',
      'h4': 'Heading4',
      'h5': 'Heading5',
      'body': 'Normal',
      'bodyIndent': 'ArcBodyIndent',
      'longQuote': 'ArcLongQuote',
      'zhAbstractTitle': 'ArcZhAbstractTitle',
      'zhAbstractBody': 'ArcZhAbstractBody',
      'zhAbstractKeywords': 'ArcZhAbstractKeywords',
      'enAbstractTitle': 'ArcEnAbstractTitle',
      'enAbstractBody': 'ArcEnAbstractBody',
      'enAbstractKeywords': 'ArcEnAbstractKeywords',
      'refAckTitle': 'ArcRefAckTitle',
      'refBody': 'ArcRefBody',
    };

    wordCfg.roleStyles.forEach((roleKey, spec) {
      final styleId = spec.styleId ?? defaultIds[roleKey] ?? 'Normal';
      final existingEls = root.childElements
          .where((e) => e.localName == 'style' && _attr(e, 'styleId') == styleId)
          .toList();
      for (final old in existingEls) {
        root.children.remove(old);
      }
      final pPrXml = (spec.rawPPrXml != null && spec.rawPPrXml!.isNotEmpty)
          ? spec.rawPPrXml!
          : synthesizePPrXml(spec);
      final rPrXml = (spec.rawRPrXml != null && spec.rawRPrXml!.isNotEmpty)
          ? spec.rawRPrXml!
          : synthesizeRPrXml(spec);
      final styleName = spec.styleName ?? styleId;
      final basedOnXml =
          spec.basedOn != null ? '<w:basedOn w:val="${_escapeXml(spec.basedOn!)}"/>' : '';
      final nextXml =
          spec.nextStyleId != null ? '<w:next w:val="${_escapeXml(spec.nextStyleId!)}"/>' : '';
      final defAttr = styleId == 'Normal' ? ' w:default="1"' : '';
      final styleFrag = XmlDocument.parse(
        '<w:style xmlns:w="$_wNs" w:type="paragraph"$defAttr w:styleId="${_escapeXml(styleId)}"><w:name w:val="${_escapeXml(styleName)}"/>$basedOnXml$nextXml$pPrXml$rPrXml</w:style>',
      ).rootElement.copy();
      root.children.add(styleFrag);
    });

    final outBytes = utf8.encode(doc.toXmlString());
    files['word/styles.xml'] = ArchiveFile('word/styles.xml', outBytes.length, outBytes);
  }

  static void _ensureExtensionInContentTypes(
    Map<String, ArchiveFile> files,
    String filePath,
  ) {
    final ctFile = files['[Content_Types].xml'];
    if (ctFile == null) return;
    var ctStr = utf8.decode(ctFile.content as List<int>, allowMalformed: true);
    final extM = RegExp(r'\.([a-z0-9]+)$', caseSensitive: false).firstMatch(filePath);
    final ext = extM?.group(1)?.toLowerCase();
    if (ext != null && _imageContentTypes.containsKey(ext)) {
      if (!RegExp('<Default\\b[^>]*Extension="$ext"', caseSensitive: false).hasMatch(ctStr)) {
        ctStr = ctStr.replaceFirst(
          '</Types>',
          '  <Default Extension="$ext" ContentType="${_imageContentTypes[ext]}"/>\n</Types>',
        );
      }
    }
    final norm = filePath.startsWith('/') ? filePath : '/$filePath';
    if (RegExp(r'/(?:arc_cover_.*)?header\d*\.xml$', caseSensitive: false).hasMatch(norm)) {
      if (!ctStr.contains('PartName="$norm"')) {
        ctStr = ctStr.replaceFirst(
          '</Types>',
          '  <Override PartName="$norm" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>\n</Types>',
        );
      }
    } else if (RegExp(r'/(?:arc_cover_.*)?footer\d*\.xml$', caseSensitive: false).hasMatch(norm)) {
      if (!ctStr.contains('PartName="$norm"')) {
        ctStr = ctStr.replaceFirst(
          '</Types>',
          '  <Override PartName="$norm" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>\n</Types>',
        );
      }
    } else if (RegExp(r'/theme\d*\.xml$', caseSensitive: false).hasMatch(norm)) {
      if (!ctStr.contains('PartName="$norm"')) {
        ctStr = ctStr.replaceFirst(
          '</Types>',
          '  <Override PartName="$norm" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>\n</Types>',
        );
      }
    }
    final outBytes = utf8.encode(ctStr);
    files['[Content_Types].xml'] = ArchiveFile('[Content_Types].xml', outBytes.length, outBytes);
  }

  static Set<String> _collectNumIdsFromXmlNodes(List<String> xmlNodes) {
    final ids = <String>{};
    final joined = xmlNodes.join('\n');
    for (final m in RegExp(r'<(?:w:)?numId\b[^>]*\b(?:w:)?val="(\d+)"').allMatches(joined)) {
      if (m.group(1) != '0') ids.add(m.group(1)!);
    }
    return ids;
  }

  static String _replaceNumIdsInXml(String xml, Map<String, String> numIdMap) {
    if (numIdMap.isEmpty) return xml;
    return xml.replaceAllMapped(
      RegExp(r'(<(?:w:)?numId\b[^>]*\b(?:w:)?val=")(\d+)(")'),
      (m) => '${m.group(1)}${numIdMap[m.group(2)] ?? m.group(2)}${m.group(3)}',
    );
  }

  static String _injectDefaultPStyleForBareParagraphs(String xml, String styleId) {
    final escaped = _escapeXml(styleId);
    return xml.replaceAllMapped(
      RegExp(r'<w:p(\b[^>]*)>([\s\S]*?)<\/w:p>'),
      (m) {
        final attrs = m.group(1)!;
        final inner = m.group(2)!;
        final pPrM = RegExp(r'^(\s*<w:pPr\b[^>]*>)([\s\S]*?)(<\/w:pPr>)').firstMatch(inner);
        if (pPrM != null) {
          if (RegExp(r'<(?:w:)?pStyle\b').hasMatch(pPrM.group(2)!)) return m.group(0)!;
          final patchedInner =
              '${pPrM.group(1)}<w:pStyle w:val="$escaped"/>${pPrM.group(2)}${pPrM.group(3)}${inner.substring(pPrM.end)}';
          return '<w:p$attrs>$patchedInner</w:p>';
        }
        if (RegExp(r'^\s*<w:pPr\s*\/>').hasMatch(inner)) {
          final patchedInner = inner.replaceFirst(
            RegExp(r'^\s*<w:pPr\s*\/>'),
            '<w:pPr><w:pStyle w:val="$escaped"/></w:pPr>',
          );
          return '<w:p$attrs>$patchedInner</w:p>';
        }
        return '<w:p$attrs><w:pPr><w:pStyle w:val="$escaped"/></w:pPr>$inner</w:p>';
      },
    );
  }

  static ({
    List<String> coverXmlNodes,
    Map<String, String> extraDocNamespaces,
    String? extraIgnorable,
  }) migrateCoverResourcesAcrossArchives({
    required Archive sourceArchive,
    required Map<String, ArchiveFile> targetFiles,
    required List<String> coverXmlNodes,
  }) {
    final res = migrateXmlNodesAcrossArchives(
      sourceArchive: sourceArchive,
      targetFiles: targetFiles,
      xmlNodes: coverXmlNodes,
      stylePrefix: 'ArcCover_',
      preserveNormalStyle: false,
    );
    return (
      coverXmlNodes: res.xmlNodes,
      extraDocNamespaces: res.extraDocNamespaces,
      extraIgnorable: res.extraIgnorable,
    );
  }

  static ({
    List<String> xmlNodes,
    Map<String, String> extraDocNamespaces,
    String? extraIgnorable,
  }) migrateXmlNodesAcrossArchives({
    required Archive sourceArchive,
    required Map<String, ArchiveFile> targetFiles,
    required List<String> xmlNodes,
    String stylePrefix = 'ArcCover_',
    bool preserveNormalStyle = false,
  }) {
    final srcFiles = <String, ArchiveFile>{
      for (final f in sourceArchive.files)
        if (f.isFile) f.name: f,
    };

    final extraNamespaces = <String, String>{};
    String? extraIgnorable;
    final srcDocFile = srcFiles['word/document.xml'];
    if (srcDocFile != null) {
      final srcDocStr = utf8.decode(srcDocFile.content as List<int>, allowMalformed: true);
      final rootM = RegExp(r'<w:document\b([^>]*)>').firstMatch(srcDocStr);
      if (rootM != null) {
        for (final am
            in RegExp(r'\b(xmlns(?::[A-Za-z0-9_-]+)?|mc:Ignorable)="([^"]*)"')
                .allMatches(rootM.group(1)!)) {
          if (am.group(1) == 'mc:Ignorable') {
            extraIgnorable = am.group(2);
          } else {
            extraNamespaces[am.group(1)!] = am.group(2)!;
          }
        }
      }
    }

    // 1. Remap rIds used in xmlNodes
    final joined = xmlNodes.join('\n');
    final referencedRIds = <String>{};
    for (final m in RegExp(r'\b(?:r:(?:embed|id|link|blip))="(rId\d+)"').allMatches(joined)) {
      referencedRIds.add(m.group(1)!);
    }

    final rIdMap = <String, String>{};
    final srcRelsFile = srcFiles['word/_rels/document.xml.rels'];
    if (srcRelsFile != null && referencedRIds.isNotEmpty) {
      final srcRelsDoc = XmlDocument.parse(
        utf8.decode(srcRelsFile.content as List<int>, allowMalformed: true),
      );
      final tgtRelsFile = targetFiles['word/_rels/document.xml.rels'];
      final tgtRelsStr = tgtRelsFile != null
          ? utf8.decode(tgtRelsFile.content as List<int>, allowMalformed: true)
          : '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="$_relsNs"></Relationships>''';
      final tgtRelsDoc = XmlDocument.parse(tgtRelsStr);
      final tgtRoot = tgtRelsDoc.rootElement;

      var maxTargetId = 0;
      for (final rel in tgtRoot.childElements) {
        final idAttr = rel.getAttribute('Id') ?? '';
        final m = RegExp(r'^rId(\d+)$').firstMatch(idAttr);
        if (m != null) {
          final n = int.tryParse(m.group(1)!) ?? 0;
          if (n > maxTargetId) maxTargetId = n;
        }
      }
      String allocRId() => 'rId${++maxTargetId}';

      final srcRelById = <String, XmlElement>{};
      for (final rel in srcRelsDoc.rootElement.childElements) {
        final id = rel.getAttribute('Id');
        if (id != null && id.isNotEmpty) srcRelById[id] = rel;
      }

      var collisionSeq = 1;
      final copiedPaths = <String, String>{};

      String copyPartWithCollisionAvoidance(String relTarget, [String baseDir = 'word']) {
        final normSrc = relTarget.startsWith('word/')
            ? relTarget
            : '$baseDir/${relTarget.replaceFirst(RegExp(r'^/+'), '')}';
        if (copiedPaths.containsKey(normSrc)) return copiedPaths[normSrc]!;
        final entry = srcFiles[normSrc];
        if (entry == null) return relTarget;

        var destPath = normSrc;
        if (targetFiles.containsKey(destPath)) {
          final slash = normSrc.lastIndexOf('/');
          final dir = slash >= 0 ? normSrc.substring(0, slash + 1) : '';
          final base = slash >= 0 ? normSrc.substring(slash + 1) : normSrc;
          destPath = '${dir}arc_cover_${collisionSeq++}_$base';
          while (targetFiles.containsKey(destPath)) {
            destPath = '${dir}arc_cover_${collisionSeq++}_$base';
          }
        }

        final data = List<int>.from(entry.content as List<int>);
        targetFiles[destPath] = ArchiveFile(destPath, data.length, data);
        _ensureExtensionInContentTypes(targetFiles, destPath);

        final relFromWord = destPath.startsWith('word/') ? destPath.substring(5) : destPath;
        copiedPaths[normSrc] = relFromWord;

        // Migrate nested rels for header/footer parts
        final partSlash = normSrc.lastIndexOf('/');
        final partDir = partSlash >= 0 ? normSrc.substring(0, partSlash) : 'word';
        final partName = partSlash >= 0 ? normSrc.substring(partSlash + 1) : normSrc;
        final partRelsFile = srcFiles['$partDir/_rels/$partName.rels'];
        if (partRelsFile != null) {
          final pRelsDoc = XmlDocument.parse(
            utf8.decode(partRelsFile.content as List<int>, allowMalformed: true),
          );
          for (final pRel in pRelsDoc.rootElement.childElements) {
            if (pRel.getAttribute('TargetMode') == 'External') continue;
            final pt = pRel.getAttribute('Target') ?? '';
            if (pt.isEmpty) continue;
            pRel.setAttribute('Target', copyPartWithCollisionAvoidance(pt, partDir));
          }
          final destSlash = destPath.lastIndexOf('/');
          final destDir = destSlash >= 0 ? destPath.substring(0, destSlash) : 'word';
          final destName = destSlash >= 0 ? destPath.substring(destSlash + 1) : destPath;
          final pBytes = utf8.encode(pRelsDoc.toXmlString());
          targetFiles['$destDir/_rels/$destName.rels'] =
              ArchiveFile('$destDir/_rels/$destName.rels', pBytes.length, pBytes);
        }

        return relFromWord;
      }

      for (final oldRId in referencedRIds) {
        final srcRel = srcRelById[oldRId];
        if (srcRel == null) continue;
        final newRId = allocRId();
        rIdMap[oldRId] = newRId;

        final relType = srcRel.getAttribute('Type') ?? '';
        final relTarget = srcRel.getAttribute('Target') ?? '';
        final targetMode = srcRel.getAttribute('TargetMode') ?? '';
        final finalTarget =
            (targetMode != 'External' && relTarget.isNotEmpty)
                ? copyPartWithCollisionAvoidance(relTarget, 'word')
                : relTarget;

        final attrs = <XmlAttribute>[
          XmlAttribute(XmlName('Id'), newRId),
          XmlAttribute(XmlName('Type'), relType),
          XmlAttribute(XmlName('Target'), finalTarget),
          if (targetMode.isNotEmpty) XmlAttribute(XmlName('TargetMode'), targetMode),
        ];
        tgtRoot.children.add(XmlElement(XmlName('Relationship'), attrs));
      }

      final outRelsBytes = utf8.encode(tgtRelsDoc.toXmlString());
      targetFiles['word/_rels/document.xml.rels'] =
          ArchiveFile('word/_rels/document.xml.rels', outRelsBytes.length, outRelsBytes);
    }

    var migratedNodes = xmlNodes.map((nodeXml) {
      if (rIdMap.isEmpty) return nodeXml;
      return nodeXml.replaceAllMapped(
        RegExp(r'(\b(?:r:(?:embed|id|link|blip))=")(rId\d+)(")'),
        (m) => '${m.group(1)}${rIdMap[m.group(2)] ?? m.group(2)}${m.group(3)}',
      );
    }).toList();

    // 2. Migrate referenced styles and clone colliding styles to <stylePrefix><styleId>
    final srcStylesFile = srcFiles['word/styles.xml'];
    final styleRemap = <String, String>{};
    final addedStyleXmls = <String>[];
    XmlDocument? tgtSDocCached;

    String replaceStyleRefs(String xml) {
      if (styleRemap.isEmpty) return xml;
      return xml.replaceAllMapped(
        RegExp(r'(<(?:w:)?(?:pStyle|rStyle|tblStyle|basedOn|link)\b[^>]*\b(?:w:)?val=")([^"]+)(")'),
        (m) => '${m.group(1)}${styleRemap[m.group(2)] ?? m.group(2)}${m.group(3)}',
      );
    }

    if (srcStylesFile != null) {
      final srcSDoc = XmlDocument.parse(
        utf8.decode(srcStylesFile.content as List<int>, allowMalformed: true),
      );
      final tgtStylesFile = targetFiles['word/styles.xml'];
      final tgtSStr = tgtStylesFile != null
          ? utf8.decode(tgtStylesFile.content as List<int>, allowMalformed: true)
          : '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="$_wNs"></w:styles>''';
      final tgtSDoc = XmlDocument.parse(tgtSStr);
      tgtSDocCached = tgtSDoc;

      final srcStyleEls = <String, XmlElement>{};
      for (final el in srcSDoc.rootElement.childElements) {
        if (el.localName == 'style') {
          final sid = _attr(el, 'styleId');
          if (sid.isNotEmpty) srcStyleEls[sid] = el;
        }
      }
      final tgtStyleIds = <String>{};
      for (final el in tgtSDoc.rootElement.childElements) {
        if (el.localName == 'style') {
          final sid = _attr(el, 'styleId');
          if (sid.isNotEmpty) tgtStyleIds.add(sid);
        }
      }

      final needed = <String>{};
      final queue = <String>[];
      for (final m in RegExp(r'<(?:w:)?(?:pStyle|rStyle|tblStyle)\b[^>]*\b(?:w:)?val="([^"]+)"')
          .allMatches(migratedNodes.join('\n'))) {
        queue.add(m.group(1)!);
      }
      if (preserveNormalStyle && srcStyleEls.containsKey('Normal')) {
        queue.add('Normal');
      }
      while (queue.isNotEmpty) {
        final sid = queue.removeAt(0);
        if (!needed.add(sid)) continue;
        final srcEl = srcStyleEls[sid];
        if (srcEl == null) continue;
        for (final ch in srcEl.childElements) {
          if (ch.localName == 'basedOn' || ch.localName == 'link') {
            final dep = _attr(ch, 'val');
            if (dep.isNotEmpty && !needed.contains(dep)) queue.add(dep);
          }
        }
      }

      for (final sid in needed) {
        if ((sid == 'Normal' && !preserveNormalStyle) || !srcStyleEls.containsKey(sid)) continue;
        if (tgtStyleIds.contains(sid)) {
          var cand = '$stylePrefix$sid';
          var suffix = 2;
          while (tgtStyleIds.contains(cand)) {
            cand = '$stylePrefix${sid}_${suffix++}';
          }
          styleRemap[sid] = cand;
          tgtStyleIds.add(cand);
        }
      }

      for (final sid in needed) {
        final srcEl = srcStyleEls[sid];
        if (srcEl == null) continue;
        final targetId = styleRemap[sid] ?? sid;
        if (!styleRemap.containsKey(sid) && tgtStyleIds.contains(sid)) continue;
        var rawStyle = srcEl.toXmlString();
        if (targetId != sid) {
          rawStyle = rawStyle.replaceFirstMapped(
            RegExp('(\\bw:styleId=")${RegExp.escape(sid)}(")'),
            (m) => '${m.group(1)}$targetId${m.group(2)}',
          );
          if (sid == 'Normal') {
            rawStyle = rawStyle.replaceAll(RegExp(r'\s+\bw:default="[^"]*"'), '');
          }
        }
        rawStyle = replaceStyleRefs(rawStyle);
        addedStyleXmls.add(rawStyle);
      }

      migratedNodes = migratedNodes.map(replaceStyleRefs).toList();
      if (preserveNormalStyle && styleRemap.containsKey('Normal')) {
        final remappedNormal = styleRemap['Normal']!;
        migratedNodes = migratedNodes
            .map((n) => _injectDefaultPStyleForBareParagraphs(n, remappedNormal))
            .toList();
      }
    }

    // 3. Migrate word/numbering.xml definitions & numId references without collisions
    final referencedNumIds = _collectNumIdsFromXmlNodes([
      ...migratedNodes,
      ...addedStyleXmls,
    ]);
    final srcNumFile = srcFiles['word/numbering.xml'];
    if (referencedNumIds.isNotEmpty && srcNumFile != null) {
      final srcNumDoc = XmlDocument.parse(
        utf8.decode(srcNumFile.content as List<int>, allowMalformed: true),
      );
      final tgtNumFile = targetFiles['word/numbering.xml'];
      final tgtNumStr = tgtNumFile != null
          ? utf8.decode(tgtNumFile.content as List<int>, allowMalformed: true)
          : '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:numbering xmlns:w="$_wNs"></w:numbering>''';
      final tgtNumDoc = XmlDocument.parse(tgtNumStr);

      final srcAbsById = <String, XmlElement>{};
      final srcNumById = <String, XmlElement>{};
      for (final el in srcNumDoc.rootElement.childElements) {
        if (el.localName == 'abstractNum') {
          final aid = _attr(el, 'abstractNumId');
          if (aid.isNotEmpty) srcAbsById[aid] = el;
        } else if (el.localName == 'num') {
          final nid = _attr(el, 'numId');
          if (nid.isNotEmpty) srcNumById[nid] = el;
        }
      }

      var maxAbsId = 0;
      var maxNumId = 0;
      for (final el in tgtNumDoc.rootElement.childElements) {
        if (el.localName == 'abstractNum') {
          final v = int.tryParse(_attr(el, 'abstractNumId')) ?? 0;
          if (v > maxAbsId) maxAbsId = v;
        } else if (el.localName == 'num') {
          final v = int.tryParse(_attr(el, 'numId')) ?? 0;
          if (v > maxNumId) maxNumId = v;
        }
      }

      final absRemap = <String, String>{};
      final numIdMap = <String, String>{};
      final newAbsXmls = <String>[];
      final newNumXmls = <String>[];

      for (final srcNumId in referencedNumIds) {
        final srcNumEl = srcNumById[srcNumId];
        if (srcNumEl == null) continue;
        final absRefEl =
            srcNumEl.childElements.where((c) => c.localName == 'abstractNumId').firstOrNull;
        final srcAbsId = absRefEl != null ? _attr(absRefEl, 'val') : '';
        String? nextAbsId;
        if (srcAbsId.isNotEmpty && srcAbsById.containsKey(srcAbsId)) {
          nextAbsId = absRemap[srcAbsId];
          if (nextAbsId == null) {
            nextAbsId = '${++maxAbsId}';
            absRemap[srcAbsId] = nextAbsId;
            var rawAbs = srcAbsById[srcAbsId]!.toXmlString();
            rawAbs = rawAbs.replaceFirstMapped(
              RegExp('(\\bw:abstractNumId=")${RegExp.escape(srcAbsId)}(")'),
              (m) => '${m.group(1)}$nextAbsId${m.group(2)}',
            );
            rawAbs = replaceStyleRefs(rawAbs);
            newAbsXmls.add(rawAbs);
          }
        }

        final nextNumId = '${++maxNumId}';
        numIdMap[srcNumId] = nextNumId;
        var rawNum = srcNumEl.toXmlString();
        rawNum = rawNum.replaceFirstMapped(
          RegExp('(\\bw:numId=")${RegExp.escape(srcNumId)}(")'),
          (m) => '${m.group(1)}$nextNumId${m.group(2)}',
        );
        if (srcAbsId.isNotEmpty && nextAbsId != null) {
          rawNum = rawNum.replaceFirstMapped(
            RegExp('(<(?:w:)?abstractNumId\\b[^>]*\\b(?:w:)?val=")${RegExp.escape(srcAbsId)}(")'),
            (m) => '${m.group(1)}$nextAbsId${m.group(2)}',
          );
        }
        newNumXmls.add(rawNum);
      }

      final rootChildren = tgtNumDoc.rootElement.children;
      var insertIdx = rootChildren.indexWhere(
        (node) => node is XmlElement && node.localName == 'num',
      );
      if (insertIdx < 0) insertIdx = rootChildren.length;
      for (final rawAbs in newAbsXmls) {
        final wrapped = rawAbs.contains('xmlns:w=')
            ? rawAbs
            : rawAbs.replaceFirst(RegExp(r'^<w:abstractNum\b'), '<w:abstractNum xmlns:w="$_wNs"');
        rootChildren.insert(insertIdx++, XmlDocument.parse(wrapped).rootElement.copy());
      }
      for (final rawNum in newNumXmls) {
        final wrapped = rawNum.contains('xmlns:w=')
            ? rawNum
            : rawNum.replaceFirst(RegExp(r'^<w:num\b'), '<w:num xmlns:w="$_wNs"');
        rootChildren.add(XmlDocument.parse(wrapped).rootElement.copy());
      }

      final outNumBytes = utf8.encode(tgtNumDoc.toXmlString());
      targetFiles['word/numbering.xml'] =
          ArchiveFile('word/numbering.xml', outNumBytes.length, outNumBytes);

      final ctFile = targetFiles['[Content_Types].xml'];
      if (ctFile != null) {
        var ctStr = utf8.decode(ctFile.content as List<int>, allowMalformed: true);
        if (!ctStr.contains('PartName="/word/numbering.xml"') && ctStr.contains('</Types>')) {
          ctStr = ctStr.replaceFirst(
            '</Types>',
            '  <Override PartName="/word/numbering.xml" ContentType="$_numContentType"/>\n</Types>',
          );
          final ctBytes = utf8.encode(ctStr);
          targetFiles['[Content_Types].xml'] =
              ArchiveFile('[Content_Types].xml', ctBytes.length, ctBytes);
        }
      }

      final relsFile = targetFiles['word/_rels/document.xml.rels'];
      if (relsFile != null) {
        final relsNow = utf8.decode(relsFile.content as List<int>, allowMalformed: true);
        if (!relsNow.contains('relationships/numbering') && relsNow.contains('</Relationships>')) {
          var maxId = 0;
          for (final m in RegExp(r'\bId="rId(\d+)"').allMatches(relsNow)) {
            final n = int.tryParse(m.group(1)!) ?? 0;
            if (n > maxId) maxId = n;
          }
          final numRel =
              '<Relationship Id="rId${maxId + 1}" Type="$_numRelType" Target="numbering.xml"/>';
          final nextRels = utf8.encode(
            relsNow.replaceFirst('</Relationships>', '  $numRel\n</Relationships>'),
          );
          targetFiles['word/_rels/document.xml.rels'] =
              ArchiveFile('word/_rels/document.xml.rels', nextRels.length, nextRels);
        }
      }

      migratedNodes = migratedNodes.map((n) => _replaceNumIdsInXml(n, numIdMap)).toList();
      for (var i = 0; i < addedStyleXmls.length; i++) {
        addedStyleXmls[i] = _replaceNumIdsInXml(addedStyleXmls[i], numIdMap);
      }
    }

    if (tgtSDocCached != null && addedStyleXmls.isNotEmpty) {
      for (final rawStyle in addedStyleXmls) {
        final wrapped = rawStyle.contains('xmlns:w=')
            ? rawStyle
            : rawStyle.replaceFirst(RegExp(r'^<w:style\b'), '<w:style xmlns:w="$_wNs"');
        tgtSDocCached.rootElement.children.add(XmlDocument.parse(wrapped).rootElement.copy());
      }
      final outStyleBytes = utf8.encode(tgtSDocCached.toXmlString());
      targetFiles['word/styles.xml'] =
          ArchiveFile('word/styles.xml', outStyleBytes.length, outStyleBytes);
    }

    // 4. Copy theme1.xml if target lacks one
    if (!targetFiles.containsKey('word/theme/theme1.xml') &&
        srcFiles.containsKey('word/theme/theme1.xml')) {
      final themeData = List<int>.from(srcFiles['word/theme/theme1.xml']!.content as List<int>);
      targetFiles['word/theme/theme1.xml'] =
          ArchiveFile('word/theme/theme1.xml', themeData.length, themeData);
      _ensureExtensionInContentTypes(targetFiles, 'word/theme/theme1.xml');
      final relsFile = targetFiles['word/_rels/document.xml.rels'];
      if (relsFile != null) {
        final relsNow = utf8.decode(relsFile.content as List<int>, allowMalformed: true);
        if (!relsNow.contains('theme/theme1.xml') && relsNow.contains('</Relationships>')) {
          var maxId = 0;
          for (final m in RegExp(r'Id="rId(\d+)"').allMatches(relsNow)) {
            final n = int.tryParse(m.group(1)!) ?? 0;
            if (n > maxId) maxId = n;
          }
          final themeRel =
              '<Relationship Id="rId${maxId + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>';
          final nextRels = utf8.encode(
            relsNow.replaceFirst('</Relationships>', '  $themeRel\n</Relationships>'),
          );
          targetFiles['word/_rels/document.xml.rels'] =
              ArchiveFile('word/_rels/document.xml.rels', nextRels.length, nextRels);
        }
      }
    }

    return (
      xmlNodes: migratedNodes,
      extraDocNamespaces: extraNamespaces,
      extraIgnorable: extraIgnorable,
    );
  }

  static String _mergeDocumentRootAttrs(
    String docOpenTag,
    Map<String, String> extraNamespaces,
    String? extraIgnorable,
  ) {
    var tag = docOpenTag;
    extraNamespaces.forEach((attr, uri) {
      if (!RegExp('\\b${RegExp.escape(attr)}=').hasMatch(tag)) {
        tag = tag.replaceFirst(RegExp(r'>$'), ' $attr="${_escapeXml(uri)}">');
      }
    });
    if (extraIgnorable != null && extraIgnorable.trim().isNotEmpty) {
      final existM = RegExp(r'\bmc:Ignorable="([^"]*)"').firstMatch(tag);
      if (existM != null) {
        final merged = <String>{
          ...existM.group(1)!.split(RegExp(r'\s+')),
          ...extraIgnorable.split(RegExp(r'\s+')),
        }..removeWhere((e) => e.isEmpty);
        tag = tag.replaceFirst(
          RegExp(r'\bmc:Ignorable="[^"]*"'),
          'mc:Ignorable="${_escapeXml(merged.join(' '))}"',
        );
      } else {
        tag = tag.replaceFirst(RegExp(r'>$'), ' mc:Ignorable="${_escapeXml(extraIgnorable)}">');
      }
    }
    return tag;
  }

  static String? _patchTemplateTableXml(
    String sampleTableXml,
    List<List<String>> editedRows,
    Map<String, CitationSidecarEntry> citationMap, {
    RunTypographyOptions? typographyOpts,
    EditorFormat format = EditorFormat.markdown,
  }) {
    try {
      final wrapped = sampleTableXml.contains('xmlns:w=')
          ? sampleTableXml
          : '<w:document xmlns:w="$_wNs">$sampleTableXml</w:document>';
      final doc = XmlDocument.parse(wrapped);
      final tblEl = doc.rootElement.localName == 'tbl'
          ? doc.rootElement
          : doc.rootElement.childElements.where((e) => e.localName == 'tbl').firstOrNull;
      if (tblEl == null) return null;

      final origTrs = tblEl.childElements.where((e) => e.localName == 'tr').toList();
      if (origTrs.isEmpty) return null;
      final fallbackTr = origTrs.last;

      for (var r = editedRows.length; r < origTrs.length; r++) {
        tblEl.children.remove(origTrs[r]);
      }

      for (var r = 0; r < editedRows.length; r++) {
        final targetCells = editedRows[r];
        XmlElement trEl;
        if (r < origTrs.length) {
          trEl = origTrs[r];
        } else {
          trEl = fallbackTr.copy();
          tblEl.children.add(trEl);
        }
        final origTcs = trEl.childElements.where((e) => e.localName == 'tc').toList();
        if (origTcs.isEmpty) continue;
        final fallbackTc = origTcs.last;

        for (var c = 0; c < targetCells.length; c++) {
          final cellText = targetCells[c];
          XmlElement tcEl;
          if (c < origTcs.length) {
            tcEl = origTcs[c];
          } else {
            tcEl = fallbackTc.copy();
            trEl.children.add(tcEl);
          }
          final pEls = tcEl.childElements.where((e) => e.localName == 'p').toList();
          final firstP = pEls.firstOrNull;
          final pPrXml = firstP?.childElements
                  .where((e) => e.localName == 'pPr')
                  .firstOrNull
                  ?.toXmlString() ??
              '';
          final rPrXml = firstP?.childElements
                  .where((e) => e.localName == 'r')
                  .firstOrNull
                  ?.childElements
                  .where((e) => e.localName == 'rPr')
                  .firstOrNull
                  ?.toXmlString() ??
              '';
          for (final oldP in pEls) {
            tcEl.children.remove(oldP);
          }
          final cit = citationMap[cellText];
          final runXml = cit != null
              ? (typographyOpts != null
                  ? ExportTypography.postProcessOoxmlNodeTypography(
                      cit.rawXml,
                      normalizeQuotes: false,
                      opts: RunTypographyOptions(
                        quoteLang: typographyOpts.quoteLang,
                        quoteWesternFont: typographyOpts.diacriticWesternFont,
                        quoteEastAsiaFont: typographyOpts.quoteEastAsiaFont,
                        diacriticWesternFont: typographyOpts.diacriticWesternFont,
                      ),
                    )
                  : cit.rawXml)
              : (typographyOpts != null
                  ? ExportTypography.emitTypographyRunsXml(
                      typographyOpts.quoteLang != null
                          ? ExportTypography.normalizeSmartQuotes(cellText, format: format)
                          : cellText,
                      rPrXml.isEmpty ? null : rPrXml,
                      typographyOpts,
                    )
                  : '<w:r>$rPrXml<w:t xml:space="preserve">${_escapeXml(cellText)}</w:t></w:r>');
          final newP = XmlDocument.parse('<w:p xmlns:w="$_wNs">$pPrXml$runXml</w:p>').rootElement;
          tcEl.children.add(newP.copy());
        }
      }
      return tblEl.toXmlString();
    } catch (_) {
      return null;
    }
  }

  static Uint8List exportToDocx({
    String? baseDocxBase64,
    required List<String> coverXmlNodes,
    required String bodyText,
    required EditorFormat format,
    required List<CitationSidecarEntry> citationsSidecar,
    List<DocxSectionBreakEntry> sectionBreaksSidecar = const [],
    DocumentLayoutSidecar? layoutSidecar,
    required String mode, // 'clean' | 'redline'
    String? baselineText,
    String author = 'ArcVault',
    String title = 'ArcVault Document',
    ExportTemplate? exportTemplate,
    Uint8List? templateBaseDocxBytes,
    ExportCoverPolicy? coverPolicy,
    DocxCoreProperties? corePropertiesOverride,
    List<TableStylePreset> tableStylePresets = const [],
    Map<String, String> tablePresetOverrides = const {},
    LongQuoteConfig? longQuoteConfig,
    Map<String, String> longQuoteOverrides = const {},
    ExportPaperLanguage paperLanguage = ExportPaperLanguage.auto,
    List<WorkTitleExportDecision> workTitleDecisions = const [],
  }) {
    final wordTpl = exportTemplate?.kind == 'word' ? exportTemplate!.word : null;
    final usingTemplateBase = wordTpl != null && templateBaseDocxBytes != null;
    final targetFiles = <String, ArchiveFile>{};
    String? origDocXml;

    void loadArchiveIntoMap(Archive arch) {
      for (final f in arch.files) {
        if (!f.isFile) continue;
        var data = List<int>.from(f.content as List<int>);
        if (f.name == 'word/document.xml') {
          origDocXml = utf8.decode(data, allowMalformed: true);
          continue;
        }
        if (f.name == '[Content_Types].xml') {
          final ctStr = utf8.decode(data, allowMalformed: true);
          final fixedCt = ctStr
              .replaceAll(
                'http://schemas.openxmlformats.org/package/2006/contenttypes',
                'http://schemas.openxmlformats.org/package/2006/content-types',
              )
              .replaceAll(
                'application/vnd.openxmlformats-officedocument.relationships+xml',
                'application/vnd.openxmlformats-package.relationships+xml',
              );
          if (fixedCt != ctStr) {
            data = utf8.encode(fixedCt);
          }
        }
        targetFiles[f.name] = ArchiveFile(f.name, data.length, data);
      }
    }

    if (usingTemplateBase) {
      loadArchiveIntoMap(ZipDecoder().decodeBytes(templateBaseDocxBytes));
    } else if (baseDocxBase64 != null && baseDocxBase64.isNotEmpty) {
      loadArchiveIntoMap(ZipDecoder().decodeBytes(base64Decode(baseDocxBase64)));
    } else {
      const ct = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>''';
      const rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''';
      const docRels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rIdStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''';
      const styles = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
</w:styles>''';
      void putStr(String name, String s) {
        final b = utf8.encode(s);
        targetFiles[name] = ArchiveFile(name, b.length, b);
      }
      putStr('[Content_Types].xml', ct);
      putStr('_rels/.rels', rels);
      putStr('word/_rels/document.xml.rels', docRels);
      putStr('word/styles.xml', styles);
    }

    if (wordTpl != null && !usingTemplateBase) {
      _upsertTemplateStylesInFileMap(targetFiles, wordTpl);
    }

    final resolvedPaperLang = ExportTypography.resolveEffectivePaperLanguage(
      paperLanguage,
      bodyText,
      format,
    );
    final bodyFonts = ExportTypography.resolveBodyTypographyFonts(targetFiles, wordTpl);

    RunTypographyOptions typographyOptsForBlock(
      String? semanticRole, {
      bool isHeading = false,
      int? headingLevel,
    }) {
      final quoteLang = ExportTypography.resolveBlockQuoteLanguage(
        resolvedPaperLang,
        semanticRole,
      );
      String? headingWesternFont;
      if (isHeading && headingLevel != null && wordTpl != null) {
        final hSpec = wordTpl.roleStyles['h${headingLevel.clamp(1, 5)}'];
        if (hSpec?.fontAscii != null && hSpec!.fontAscii!.isNotEmpty) {
          headingWesternFont = hSpec.fontAscii;
        } else if (hSpec?.fontHAnsi != null && hSpec!.fontHAnsi!.isNotEmpty) {
          headingWesternFont = hSpec.fontHAnsi;
        }
      }
      return RunTypographyOptions(
        quoteLang: quoteLang,
        quoteWesternFont: headingWesternFont ?? bodyFonts.westernFont,
        quoteEastAsiaFont: bodyFonts.eastAsiaFont,
        diacriticWesternFont: isHeading
            ? (headingWesternFont ?? bodyFonts.westernFont)
            : bodyFonts.westernFont,
        preferRunWesternForQuotes: isHeading,
        preferRunWesternForDiacritics: isHeading,
      );
    }

    var docOpenTag = extractDocumentRootTag(origDocXml);
    var bodySectPrXml = extractBodySectPr(origDocXml);

    final effectivePolicy = coverPolicy ??
        (coverXmlNodes.isNotEmpty
            ? ExportCoverPolicy.sourceCover
            : (wordTpl != null && wordTpl.coverXmlNodes.isNotEmpty)
                ? ExportCoverPolicy.templateCover
                : ExportCoverPolicy.none);

    Archive? cachedSourceArchive;
    Uint8List? cachedSourceBytes;
    if (baseDocxBase64 != null && baseDocxBase64.isNotEmpty) {
      try {
        cachedSourceBytes = base64Decode(baseDocxBase64);
        cachedSourceArchive = ZipDecoder().decodeBytes(cachedSourceBytes);
      } catch (_) {}
    }

    var effectiveCoverNodes = <String>[];
    if (effectivePolicy == ExportCoverPolicy.sourceCover) {
      effectiveCoverNodes = List<String>.from(coverXmlNodes);
      if (usingTemplateBase &&
          cachedSourceArchive != null &&
          effectiveCoverNodes.isNotEmpty) {
        final migrated = migrateCoverResourcesAcrossArchives(
          sourceArchive: cachedSourceArchive,
          targetFiles: targetFiles,
          coverXmlNodes: effectiveCoverNodes,
        );
        effectiveCoverNodes = migrated.coverXmlNodes;
        docOpenTag = _mergeDocumentRootAttrs(
          docOpenTag,
          migrated.extraDocNamespaces,
          migrated.extraIgnorable,
        );
      }
    } else if (effectivePolicy == ExportCoverPolicy.templateCover) {
      effectiveCoverNodes = List<String>.from(wordTpl?.coverXmlNodes ?? const []);
    }

    final rawBlocks = TableQuoteEngine.normalizeBodyLines(bodyText);
    final parsedBlocks = <ParsedEditBlock>[];
    for (final raw in rawBlocks) {
      final pb = TableQuoteEngine.classifyEditedBlock(raw, format);
      if (pb != null) parsedBlocks.add(pb);
    }

    final semanticRoles = ExportTemplateEngine.resolveExportSemanticRoles(parsedBlocks);
    final sourceRefByExactText = <String, ParsedBlock>{};
    ParsedBlock? sourceRefTemplate;
    if (cachedSourceBytes != null && semanticRoles.contains('refBody')) {
      try {
        final srcBundle = parseDocxBytes(cachedSourceBytes);
        final bodyBlocks = srcBundle.blocks
            .where((b) => b.index >= srcBundle.detectedCoverEndIndex)
            .toList();
        final srcSemanticRoles = ExportTemplateEngine.resolveExportSemanticRoles(
          bodyBlocks
              .map(
                (b) => ParsedEditBlock(
                  kind: b.kind,
                  raw: b.previewText.trim(),
                  trimmed: b.previewText.trim(),
                  content: b.previewText.trim(),
                  headingLevel: b.headingLevel,
                ),
              )
              .toList(),
        );
        for (var i = 0; i < bodyBlocks.length; i++) {
          if (srcSemanticRoles[i] != 'refBody') continue;
          final b = bodyBlocks[i];
          if (b.kind != 'paragraph') continue;
          final key = b.previewText.trim();
          if (key.isNotEmpty) {
            sourceRefByExactText.putIfAbsent(key, () => b);
          }
          if (sourceRefTemplate == null ||
              RegExp(r'<(?:w:)?numPr\b').hasMatch(b.pPrXml ?? '')) {
            sourceRefTemplate ??= b;
            if (RegExp(r'<(?:w:)?numPr\b').hasMatch(b.pPrXml ?? '')) {
              sourceRefTemplate = b;
            }
          }
        }
      } catch (_) {}
    }

    final citationMap = {for (final c in citationsSidecar) c.placeholder: c};
    final sectionBreaksMap = {for (final sb in sectionBreaksSidecar) sb.id: sb};

    final ensuredLayout = DocumentLayoutEngine.ensureDocumentLayoutSidecar(layoutSidecar, bodyText);
    final useCustomLayoutSections =
        DocumentLayoutEngine.hasCustomizedLayoutSections(ensuredLayout);
    final headingsForToc =
        DocumentLayoutEngine.extractDocumentHeadingsForToc(bodyText, format, minLevel: 1, maxLevel: 6);
    var needsUpdateFields = false;
    var needsEvenAndOdd = false;
    final sectionSectPrByBreakBlockIdx = <int, String>{};
    if (useCustomLayoutSections) {
      final breakBlockIndices = <int>[];
      for (var i = 0; i < parsedBlocks.length; i++) {
        if (parsedBlocks[i].kind == 'section-break') breakBlockIndices.add(i);
      }
      final sectionMap = {for (final s in ensuredLayout.sections) s.id: s};
      final orderedSections = <DocumentSectionConfig>[
        sectionMap[DocumentLayoutEngine.defaultSectionId] ??
            DocumentLayoutEngine.createDefaultSectionConfig(),
      ];
      for (final bi in breakBlockIndices) {
        final sb = parsedBlocks[bi];
        final existing = sb.sectionId != null ? sectionMap[sb.sectionId!] : null;
        if (existing != null) {
          orderedSections.add(
            existing.breakType.isNotEmpty
                ? existing
                : existing.copyWith(breakType: sb.sectionBreakType ?? 'nextPage'),
          );
        } else {
          orderedSections.add(DocumentLayoutEngine.createDefaultSectionConfig(
            id: sb.sectionId ?? 'sec-${orderedSections.length + 1}',
            breakType: sb.sectionBreakType ?? 'nextPage',
          ));
        }
      }
      final builtSectPrs = <String>[];
      for (var m = 0; m < orderedSections.length; m++) {
        final sec = orderedSections[m];
        if (sec.differentOddEven) needsEvenAndOdd = true;
        final regs = DocumentLayoutEngine.registerSectionHeaderFooterPartsInFileMap(
          targetFiles,
          sec,
          m,
          m == 0,
          title: title,
        );
        if (regs.hasPageFields) needsUpdateFields = true;
        builtSectPrs.add(DocumentLayoutEngine.buildSectPrXml(
          sec,
          headerRefs: regs.headerRefs,
          footerRefs: regs.footerRefs,
          includeBreakType: m > 0,
        ));
      }
      for (var k = 0; k < breakBlockIndices.length; k++) {
        sectionSectPrByBreakBlockIdx[breakBlockIndices[k]] = builtSectPrs[k];
      }
      if (builtSectPrs.isNotEmpty) {
        bodySectPrXml = builtSectPrs.last;
      }
    }

    final bodyParts = <String>[];
    for (final cov in effectiveCoverNodes) {
      bodyParts.add(cov);
    }
    if (effectiveCoverNodes.isNotEmpty) {
      final hasBreakAlready = effectiveCoverNodes.any(
        (x) => x.contains('w:type="page"') || x.contains('<w:sectPr') || x.contains(':sectPr'),
      );
      final firstBodyIsBreak = parsedBlocks.isNotEmpty &&
          (parsedBlocks.first.kind == 'page-break' || parsedBlocks.first.kind == 'section-break');
      if (!hasBreakAlready && !firstBodyIsBreak) {
        final firstSection = ensuredLayout.sections
            .where((s) => s.id == DocumentLayoutEngine.defaultSectionId)
            .firstOrNull;
        if (useCustomLayoutSections && (firstSection?.customized ?? false)) {
          bodyParts.add('<w:p><w:pPr><w:sectPr><w:type w:val="nextPage"/></w:sectPr></w:pPr></w:p>');
        } else {
          bodyParts.add('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
        }
      }
    }

    String buildRunsWithDefault(
      String text,
      String defaultRPr, [
      RunTypographyOptions? typoOpts,
    ]) {
      final rawParts = text.split(RegExp(r'(?=\[@(?:zotero|endnote):\d{3}\])|(?<=\])'));
      final segs = <({
        String text,
        bool convertible,
        bool isCitation,
        bool bold,
        bool italic,
        bool strike,
      })>[];
      final inlineRe = format == EditorFormat.markdown
          ? RegExp(
              r'(\$[^$\n]+\$|\[\^fn\d+\]|\*\*\*[^*\n]+\*\*\*|\*\*[^*\n]+\*\*|~~[^~\n]+~~|\*[^*\n]+\*)',
            )
          : RegExp(
              r'(\$[^$\n]+\$|\[\^fn\d+\]|\\textbf\{[^{}]+\}|\\(?:textit|emph)\{[^{}]+\})',
            );

      for (final part in rawParts) {
        if (part.isEmpty) continue;
        if (citationMap.containsKey(part)) {
          segs.add((
            text: part,
            convertible: false,
            isCitation: true,
            bold: false,
            italic: false,
            strike: false,
          ));
          continue;
        }
        var last = 0;
        for (final m in inlineRe.allMatches(part)) {
          if (m.start > last) {
            segs.add((
              text: part.substring(last, m.start),
              convertible: true,
              isCitation: false,
              bold: false,
              italic: false,
              strike: false,
            ));
          }
          final raw = m.group(0)!;
          if (raw.startsWith(r'$') || raw.startsWith('[^fn')) {
            segs.add((
              text: raw,
              convertible: false,
              isCitation: false,
              bold: false,
              italic: false,
              strike: false,
            ));
          } else if (format == EditorFormat.markdown &&
              raw.startsWith('***') &&
              raw.endsWith('***') &&
              raw.length > 6) {
            segs.add((
              text: raw.substring(3, raw.length - 3),
              convertible: true,
              isCitation: false,
              bold: true,
              italic: true,
              strike: false,
            ));
          } else if (format == EditorFormat.markdown &&
              raw.startsWith('**') &&
              raw.endsWith('**') &&
              raw.length > 4) {
            segs.add((
              text: raw.substring(2, raw.length - 2),
              convertible: true,
              isCitation: false,
              bold: true,
              italic: false,
              strike: false,
            ));
          } else if (format == EditorFormat.markdown &&
              raw.startsWith('~~') &&
              raw.endsWith('~~') &&
              raw.length > 4) {
            segs.add((
              text: raw.substring(2, raw.length - 2),
              convertible: true,
              isCitation: false,
              bold: false,
              italic: false,
              strike: true,
            ));
          } else if (format == EditorFormat.markdown &&
              raw.startsWith('*') &&
              raw.endsWith('*') &&
              raw.length > 2) {
            segs.add((
              text: raw.substring(1, raw.length - 1),
              convertible: true,
              isCitation: false,
              bold: false,
              italic: true,
              strike: false,
            ));
          } else if (format == EditorFormat.latex &&
              raw.startsWith(r'\textbf{') &&
              raw.endsWith('}')) {
            segs.add((
              text: raw.substring(8, raw.length - 1),
              convertible: true,
              isCitation: false,
              bold: true,
              italic: false,
              strike: false,
            ));
          } else if (format == EditorFormat.latex &&
              raw.startsWith(r'\textit{') &&
              raw.endsWith('}')) {
            segs.add((
              text: raw.substring(8, raw.length - 1),
              convertible: true,
              isCitation: false,
              bold: false,
              italic: true,
              strike: false,
            ));
          } else if (format == EditorFormat.latex &&
              raw.startsWith(r'\emph{') &&
              raw.endsWith('}')) {
            segs.add((
              text: raw.substring(6, raw.length - 1),
              convertible: true,
              isCitation: false,
              bold: false,
              italic: true,
              strike: false,
            ));
          } else {
            segs.add((
              text: raw,
              convertible: false,
              isCitation: false,
              bold: false,
              italic: false,
              strike: false,
            ));
          }
          last = m.end;
        }
        if (last < part.length) {
          segs.add((
            text: part.substring(last),
            convertible: true,
            isCitation: false,
            bold: false,
            italic: false,
            strike: false,
          ));
        }
      }

      final normalizedTexts = (typoOpts?.quoteLang != null && segs.isNotEmpty)
          ? ExportTypography.normalizeSmartQuotesAcrossSegments(
              segs
                  .map((s) => (text: s.text, convertible: s.convertible))
                  .toList(),
              format: format,
            )
          : [for (final s in segs) s.text];

      final runs = StringBuffer();
      for (var i = 0; i < segs.length; i++) {
        final seg = segs[i];
        final segText = normalizedTexts[i];
        if (seg.isCitation) {
          final cit = citationMap[seg.text]!;
          runs.write(
            typoOpts != null
                ? ExportTypography.postProcessOoxmlNodeTypography(
                    cit.rawXml,
                    normalizeQuotes: false,
                    opts: RunTypographyOptions(
                      quoteLang: typoOpts.quoteLang,
                      quoteWesternFont: typoOpts.diacriticWesternFont,
                      quoteEastAsiaFont: typoOpts.quoteEastAsiaFont,
                      diacriticWesternFont: typoOpts.diacriticWesternFont,
                    ),
                  )
                : cit.rawXml,
          );
        } else if (segText.isNotEmpty) {
          final mergedRPr = ExportTypography.mergeRPrXml(
            defaultRPr.isEmpty ? null : defaultRPr,
            bold: seg.bold,
            italic: seg.italic,
            strike: seg.strike,
          );
          runs.write(
            typoOpts != null
                ? ExportTypography.emitTypographyRunsXml(
                    segText,
                    mergedRPr.isEmpty ? null : mergedRPr,
                    typoOpts,
                  )
                : '<w:r>$mergedRPr<w:t xml:space="preserve">${_escapeXml(segText)}</w:t></w:r>',
          );
        }
      }
      return runs.toString();
    }

    ({String pPr, String rPr}) specXmlForRole(String roleKey) {
      final spec = wordTpl?.roleStyles[roleKey];
      if (spec == null) return (pPr: '', rPr: '');
      final pPr = (spec.rawPPrXml != null && spec.rawPPrXml!.isNotEmpty)
          ? spec.rawPPrXml!
          : synthesizePPrXml(spec);
      final rPr = (spec.rawRPrXml != null && spec.rawRPrXml!.isNotEmpty)
          ? spec.rawRPrXml!
          : synthesizeRPrXml(spec);
      return (pPr: pPr, rPr: rPr);
    }

    ({String pPr, String rPr}) specXmlForRoles(List<String> roleKeys) {
      for (final rk in roleKeys) {
        final resolved = specXmlForRole(rk);
        if (resolved.pPr.isNotEmpty || resolved.rPr.isNotEmpty) {
          return resolved;
        }
      }
      return (pPr: '', rPr: '');
    }

    final allTablePresets = TableQuoteEngine.getAllTableStylePresets(tableStylePresets);
    final tablePresetMap = {for (final p in allTablePresets) p.id: p};
    final usedTablePresets = <String, TableStylePreset>{};

    final effectiveLongQuoteConfig = longQuoteConfig ??
        (longQuoteOverrides.isNotEmpty ? TableQuoteEngine.defaultLongQuoteConfig : null);
    final docxQuoteKeys = (effectiveLongQuoteConfig != null &&
            effectiveLongQuoteConfig.enabled &&
            effectiveLongQuoteConfig.detectDocxQuoteStyle)
        ? TableQuoteEngine.extractDocxQuoteKeysFromBase64(baseDocxBase64)
        : const <String>{};
    final longQuoteAnalysis = (effectiveLongQuoteConfig != null && effectiveLongQuoteConfig.enabled)
        ? TableQuoteEngine.analyzeLongQuotes(
            bodyText: bodyText,
            format: format,
            config: effectiveLongQuoteConfig,
            docxQuoteKeys: docxQuoteKeys,
            overrides: longQuoteOverrides,
          )
        : null;
    var usedCustomLongQuoteStyle = false;
    var tableCounter = 0;
    final preservedRefPartIndices = <int>[];
    final workTitleByBlock = <int, List<WorkTitleExportDecision>>{};
    for (final dec in workTitleDecisions) {
      workTitleByBlock.putIfAbsent(dec.blockIndex, () => []).add(dec);
    }

    if (mode == 'redline' && baselineText != null) {
      final redlineBuf = StringBuffer();
      final redlineTypo = typographyOptsForBlock(null);
      final baseMdRaw = (format == EditorFormat.latex ? latexToMarkdown(baselineText) : baselineText)
          .replaceAll(insertionAnchorToken, '');
      final titledBodyText = workTitleDecisions.isNotEmpty
          ? ExportWorkTitles.applyWorkTitlesToDocumentText(
              bodyText,
              format,
              workTitleDecisions,
            )
          : bodyText;
      final titledNormMd = (format == EditorFormat.latex
              ? latexToMarkdown(titledBodyText)
              : titledBodyText)
          .replaceAll(insertionAnchorToken, '');
      final baseMd = redlineTypo.quoteLang != null
          ? ExportTypography.normalizeSmartQuotes(baseMdRaw, format: format)
          : baseMdRaw;
      final normMd = redlineTypo.quoteLang != null
          ? ExportTypography.normalizeSmartQuotes(titledNormMd, format: format)
          : titledNormMd;
      final dmp = DiffMatchPatch();
      final diffs = dmp.diff(baseMd, normMd);
      dmp.diffCleanupSemantic(diffs);
      final now = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceFirst(RegExp(r'\.\d+Z$'), 'Z');
      var revId = 100;
      redlineBuf.write('<w:p>');
      for (final d in diffs) {
        final rawSeg = d.text.replaceAll('\n', ' ');
        final txt = _escapeXml(rawSeg);
        if (d.operation == DIFF_DELETE) {
          redlineBuf.write(
              '<w:del w:id="${revId++}" w:author="${_escapeXml(author)}" w:date="$now"><w:r><w:delText xml:space="preserve">$txt</w:delText></w:r></w:del>');
        } else if (d.operation == DIFF_INSERT) {
          redlineBuf.write(
              '<w:ins w:id="${revId++}" w:author="${_escapeXml(author)}" w:date="$now">${ExportTypography.emitTypographyRunsXml(rawSeg, null, redlineTypo)}</w:ins>');
        } else {
          redlineBuf.write(ExportTypography.emitTypographyRunsXml(rawSeg, null, redlineTypo));
        }
      }
      redlineBuf.write('</w:p>');
      bodyParts.add(ExportTypography.applyKeywordPrefixBoldToOoxml(redlineBuf.toString()));
    } else {
      final blankBodyResolved = specXmlForRoles(['bodyIndent', 'body']);
      final blankBodyPPr = blankBodyResolved.pPr;
      final blankBodyParagraphXml = '<w:p>$blankBodyPPr</w:p>';

      bool isTocTitleBlock(ParsedEditBlock blk) {
        if (blk.kind != 'heading' && blk.kind != 'paragraph') return false;
        final cleaned = blk.content
            .replaceFirst(RegExp(r'^#{1,6}\s+'), '')
            .replaceFirstMapped(
              RegExp(r'^\\(?:section|subsection|subsubsection)\{([\s\S]+)\}$'),
              (m) => m.group(1) ?? '',
            )
            .replaceAll(RegExp(r'[:：\s]+'), '')
            .trim();
        return RegExp(r'^(?:目录|contents|tableofcontents)$', caseSensitive: false)
            .hasMatch(cleaned);
      }

      bool isStandaloneSectionTitle(ParsedEditBlock blk, String? role) =>
          role == 'zhAbstractTitle' ||
          role == 'enAbstractTitle' ||
          role == 'refAckTitle' ||
          isTocTitleBlock(blk);

      bool isBreakExportBlock(ParsedEditBlock blk) =>
          blk.kind == 'page-break' || blk.kind == 'section-break';

      bool hasTextExportBlock(ParsedEditBlock blk) {
        if (blk.kind == 'table') return true;
        if (blk.kind != 'heading' && blk.kind != 'paragraph' && blk.kind != 'math-block') {
          return false;
        }
        return blk.content.trim().isNotEmpty;
      }

      bool isLongQuoteAt(int blockIdx) {
        if (blockIdx < 0 || blockIdx >= parsedBlocks.length) return false;
        final blk = parsedBlocks[blockIdx];
        return longQuoteAnalysis != null
            ? longQuoteAnalysis.effectiveBlockIndices.contains(blockIdx)
            : (effectiveLongQuoteConfig != null && !effectiveLongQuoteConfig.enabled
                ? false
                : blk.isQuote);
      }

      for (var idx = 0; idx < parsedBlocks.length; idx++) {
        final blk = parsedBlocks[idx];
        final semanticRole = idx < semanticRoles.length ? semanticRoles[idx] : null;
        if (idx > 0) {
          final prev = parsedBlocks[idx - 1];
          final prevRole = (idx - 1) < semanticRoles.length ? semanticRoles[idx - 1] : null;
          final prevLong = isLongQuoteAt(idx - 1);
          final currLong = isLongQuoteAt(idx);
          final needsBlankLine = !isBreakExportBlock(prev) &&
              !isBreakExportBlock(blk) &&
              !isStandaloneSectionTitle(blk, semanticRole) &&
              ((isTocTitleBlock(prev) && blk.kind == 'toc') ||
                  (prevRole == 'refAckTitle' && hasTextExportBlock(blk)) ||
                  (blk.kind == 'heading' &&
                      blk.headingLevel != null &&
                      blk.headingLevel! >= 1 &&
                      blk.headingLevel! <= 5 &&
                      hasTextExportBlock(prev)) ||
                  (prevLong && !currLong && hasTextExportBlock(blk)) ||
                  (currLong && !prevLong && hasTextExportBlock(prev)) ||
                  (prevRole == 'zhAbstractBody' &&
                      semanticRole != 'zhAbstractBody' &&
                      hasTextExportBlock(blk)) ||
                  (semanticRole == 'zhAbstractBody' &&
                      prevRole != 'zhAbstractBody' &&
                      hasTextExportBlock(prev)) ||
                  (prevRole == 'enAbstractBody' &&
                      semanticRole != 'enAbstractBody' &&
                      hasTextExportBlock(blk)) ||
                  (semanticRole == 'enAbstractBody' &&
                      prevRole != 'enAbstractBody' &&
                      hasTextExportBlock(prev)));
          if (needsBlankLine) {
            bodyParts.add(blankBodyParagraphXml);
          }
        }
        if (blk.kind == 'page-break') {
          bodyParts.add('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
          continue;
        }
        if (blk.kind == 'toc') {
          needsUpdateFields = true;
          final tid = blk.tocId ?? 'toc-1';
          final baseToc = ensuredLayout.tocBlocks
                  .where((t) => t.id == tid)
                  .firstOrNull ??
              DocumentLayoutEngine.createDefaultTocConfig(id: tid);
          final effectiveToc = baseToc.copyWith(
            minLevel: blk.tocMinLevel,
            maxLevel: blk.tocMaxLevel,
          );
          bodyParts.add(DocumentLayoutEngine.buildTocFieldXml(effectiveToc, headingsForToc));
          continue;
        }
        if (blk.kind == 'section-break') {
          final overrideSect = sectionSectPrByBreakBlockIdx[idx];
          if (overrideSect != null) {
            bodyParts.add('<w:p><w:pPr>$overrideSect</w:pPr></w:p>');
            continue;
          }
          final secId = blk.sectionId;
          final breakType = blk.sectionBreakType ?? 'nextPage';
          final entry = secId != null ? sectionBreaksMap[secId] : null;
          final sectXml = (entry != null && entry.sectPrXml.isNotEmpty)
              ? entry.sectPrXml
              : _buildFallbackSectPrXml(breakType, bodySectPrXml);
          bodyParts.add('<w:p><w:pPr>$sectXml</w:pPr></w:p>');
          continue;
        }
        if (blk.kind == 'table' && blk.tableRows != null && blk.tableRows!.isNotEmpty) {
          final blockDecs = workTitleByBlock[idx] ?? const <WorkTitleExportDecision>[];
          final tableRows = blockDecs.isNotEmpty
              ? blk.tableRows!
                  .map((r) => r
                      .map((c) => ExportWorkTitles.applyWorkTitlesToBlockText(
                            c,
                            format,
                            blockDecs,
                          ))
                      .toList())
                  .toList()
              : blk.tableRows!;
          final tableKey = 'tbl-${tableCounter++}';
          final overridePresetId = tablePresetOverrides[tableKey];
          final preserveSource = overridePresetId == '__source__';
          final effectivePresetId =
              preserveSource ? null : (overridePresetId ?? wordTpl?.defaultTablePresetId);
          final activePreset =
              effectivePresetId != null ? tablePresetMap[effectivePresetId] : null;

          final tableTypo = typographyOptsForBlock(null);
          if (activePreset != null) {
            usedTablePresets[activePreset.id] = activePreset;
            bodyParts.add(TableQuoteEngine.buildStyledTableXml(
              rows: tableRows,
              preset: activePreset,
              renderCellInline: (cellText, defaultRPr) =>
                  buildRunsWithDefault(cellText, defaultRPr, tableTypo),
            ));
            continue;
          }

          if (!preserveSource &&
              wordTpl?.tableSampleXml != null &&
              wordTpl!.tableSampleXml!.isNotEmpty) {
            final patched = _patchTemplateTableXml(
              wordTpl.tableSampleXml!,
              tableRows,
              citationMap,
              typographyOpts: tableTypo,
              format: format,
            );
            if (patched != null) {
              bodyParts.add(patched);
              continue;
            }
          }
          final colCount = tableRows.map((r) => r.length).fold<int>(1, (a, b) => a > b ? a : b);
          final colW = (9000 ~/ colCount).clamp(800, 9000);
          final tblGrid = '<w:tblGrid>${'<w:gridCol w:w="$colW"/>' * colCount}</w:tblGrid>';
          final tblStyle = wordTpl?.tableStyleId != null
              ? '<w:tblStyle w:val="${_escapeXml(wordTpl!.tableStyleId!)}"/>'
              : '';
          final trs = tableRows
              .map((row) =>
                  '<w:tr>${row.map((c) => '<w:tc><w:p>${buildRunsWithDefault(c, '', tableTypo)}</w:p></w:tc>').join()}</w:tr>')
              .join();
          bodyParts.add(
              '<w:tbl><w:tblPr>$tblStyle<w:tblW w:w="5000" w:type="pct"/></w:tblPr>$tblGrid$trs</w:tbl>');
          continue;
        }

        final blockDecs = workTitleByBlock[idx] ?? const <WorkTitleExportDecision>[];
        final effectiveContent = blockDecs.isNotEmpty
            ? ExportWorkTitles.applyWorkTitlesToBlockText(
                blk.content,
                format,
                blockDecs,
              )
            : blk.content;

        if (blk.kind == 'heading' && blk.headingLevel != null) {
          final lvl = blk.headingLevel!;
          final clampedLvl = lvl.clamp(1, 5);
          final resolved = (semanticRole == 'zhAbstractTitle' ||
                  semanticRole == 'enAbstractTitle' ||
                  semanticRole == 'refAckTitle')
              ? specXmlForRoles([semanticRole!, 'h$clampedLvl'])
              : specXmlForRole('h$clampedLvl');
          final pPr = resolved.pPr.isNotEmpty
              ? resolved.pPr
              : '<w:pPr><w:pStyle w:val="Heading$lvl"/></w:pPr>';
          final hTypo = typographyOptsForBlock(
            semanticRole,
            isHeading: true,
            headingLevel: lvl,
          );
          bodyParts.add('<w:p>$pPr${buildRunsWithDefault(effectiveContent, resolved.rPr, hTypo)}</w:p>');
          continue;
        }

        final isKeywordBlock = blk.kind == 'paragraph' &&
            (semanticRole == 'zhAbstractKeywords' ||
                semanticRole == 'enAbstractKeywords' ||
                ExportTypography.detectKeywordLabelPrefix(
                      effectiveContent,
                      semanticRole: semanticRole,
                    ) !=
                    null);

        String finalizeParaXml(String pXml) => isKeywordBlock
            ? ExportTypography.applyKeywordPrefixBoldToOoxml(
                pXml,
                semanticRole: semanticRole,
              )
            : pXml;

        if (semanticRole == 'refBody' && sourceRefTemplate != null) {
          final refTypo = typographyOptsForBlock('refBody');
          final exact = sourceRefByExactText[blk.content.trim()];
          if (exact != null && exact.rawXml.isNotEmpty) {
            preservedRefPartIndices.add(bodyParts.length);
            final titledExact = blockDecs.isNotEmpty
                ? ExportWorkTitles.applyWorkTitlesToOoxml(exact.rawXml, blockDecs)
                : exact.rawXml;
            bodyParts.add(
              ExportTypography.postProcessOoxmlNodeTypography(
                titledExact,
                normalizeQuotes: false,
                opts: refTypo,
              ),
            );
            continue;
          }
          final refPPr = sourceRefTemplate.pPrXml ?? '';
          final refRPr = sourceRefTemplate.dominantRPrXml ?? '';
          preservedRefPartIndices.add(bodyParts.length);
          bodyParts.add(finalizeParaXml(
              '<w:p>$refPPr${buildRunsWithDefault(effectiveContent, refRPr, refTypo)}</w:p>'));
          continue;
        }

        final paraTypo = typographyOptsForBlock(semanticRole);
        final isEffectiveLongQuote = longQuoteAnalysis != null
            ? longQuoteAnalysis.effectiveBlockIndices.contains(idx)
            : (effectiveLongQuoteConfig != null && !effectiveLongQuoteConfig.enabled
                ? false
                : blk.isQuote);

        if (isEffectiveLongQuote) {
          final preferTpl = effectiveLongQuoteConfig?.preferTemplateStyle ?? true;
          final tplQuote = preferTpl ? specXmlForRole('longQuote') : (pPr: '', rPr: '');
          if (tplQuote.pPr.isNotEmpty || tplQuote.rPr.isNotEmpty) {
            bodyParts.add(finalizeParaXml(
                '<w:p>${tplQuote.pPr}${buildRunsWithDefault(effectiveContent, tplQuote.rPr, paraTypo)}</w:p>'));
          } else if (effectiveLongQuoteConfig != null) {
            usedCustomLongQuoteStyle = true;
            final qPPr = TableQuoteEngine.synthesizeLongQuotePPrXml(
              effectiveLongQuoteConfig.style,
              styleId: 'ArcLongQuote',
            );
            final qRPr =
                TableQuoteEngine.synthesizeLongQuoteRPrXml(effectiveLongQuoteConfig.style);
            bodyParts.add(finalizeParaXml(
                '<w:p>$qPPr${buildRunsWithDefault(effectiveContent, qRPr, paraTypo)}</w:p>'));
          } else {
            final resolved = specXmlForRoles(['bodyIndent', 'body']);
            bodyParts.add(finalizeParaXml(
                '<w:p>${resolved.pPr}${buildRunsWithDefault(effectiveContent, resolved.rPr, paraTypo)}</w:p>'));
          }
          continue;
        }

        if (wordTpl != null && semanticRole != null) {
          final roleChain = switch (semanticRole) {
            'zhAbstractTitle' || 'enAbstractTitle' || 'refAckTitle' => [
                semanticRole,
                'bodyIndent',
                'body',
              ],
            'zhAbstractKeywords' => [
                'zhAbstractKeywords',
                'zhAbstractBody',
                'bodyIndent',
                'body',
              ],
            'enAbstractKeywords' => [
                'enAbstractKeywords',
                'enAbstractBody',
                'bodyIndent',
                'body',
              ],
            'zhAbstractBody' => ['zhAbstractBody', 'bodyIndent', 'body'],
            'enAbstractBody' => ['enAbstractBody', 'bodyIndent', 'body'],
            'refBody' => ['refBody', 'body', 'bodyIndent'],
            _ => ['bodyIndent', 'body'],
          };
          final resolved = specXmlForRoles(roleChain);
          bodyParts.add(finalizeParaXml(
              '<w:p>${resolved.pPr}${buildRunsWithDefault(effectiveContent, resolved.rPr, paraTypo)}</w:p>'));
          continue;
        }

        final resolved = specXmlForRoles(['bodyIndent', 'body']);
        bodyParts.add(finalizeParaXml(
            '<w:p>${resolved.pPr}${buildRunsWithDefault(effectiveContent, resolved.rPr, paraTypo)}</w:p>'));
      }
    }

    if (usingTemplateBase &&
        cachedSourceArchive != null &&
        preservedRefPartIndices.isNotEmpty) {
      final refNodes = [for (final i in preservedRefPartIndices) bodyParts[i]];
      final migratedRefs = migrateXmlNodesAcrossArchives(
        sourceArchive: cachedSourceArchive,
        targetFiles: targetFiles,
        xmlNodes: refNodes,
        stylePrefix: 'ArcRef_',
        preserveNormalStyle: true,
      );
      for (var k = 0; k < preservedRefPartIndices.length; k++) {
        bodyParts[preservedRefPartIndices[k]] = migratedRefs.xmlNodes[k];
      }
      docOpenTag = _mergeDocumentRootAttrs(
        docOpenTag,
        migratedRefs.extraDocNamespaces,
        migratedRefs.extraIgnorable,
      );
    }

    final bodyXmlStr = bodyParts.join('\n    ');

    for (final preset in usedTablePresets.values) {
      TableQuoteEngine.upsertTableStyleInFileMap(targetFiles, preset);
    }
    if (usedCustomLongQuoteStyle && effectiveLongQuoteConfig != null) {
      TableQuoteEngine.upsertLongQuoteStyleInFileMap(
        targetFiles,
        effectiveLongQuoteConfig.style,
        styleId: 'ArcLongQuote',
      );
    }
    if (needsUpdateFields || needsEvenAndOdd) {
      DocumentLayoutEngine.ensureSettingsXmlFlagsInFileMap(
        targetFiles,
        updateFields: needsUpdateFields,
        evenAndOddHeaders: needsEvenAndOdd,
      );
    }

    final newDocumentXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
$docOpenTag
  <w:body>
    $bodyXmlStr
    $bodySectPrXml
  </w:body>
</w:document>''';

    final docBytes = utf8.encode(newDocumentXml);
    targetFiles['word/document.xml'] = ArchiveFile('word/document.xml', docBytes.length, docBytes);

    final mergedProps = DocxCoreProperties(title: title, creator: author)
        .merge(wordTpl?.coreProperties)
        .merge(corePropertiesOverride);
    applyCorePropertiesToFileMap(targetFiles, mergedProps);

    final outArchive = Archive();
    for (final file in targetFiles.values) {
      outArchive.addFile(file);
    }
    return Uint8List.fromList(ZipEncoder().encode(outArchive));
  }

  static Uint8List buildSamplePaperDocx() {
    final archive = Archive();
    void addText(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    addText(
      '[Content_Types].xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  <Override PartName="/word/comments.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"/>
  <Override PartName="/word/footnotes.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footnotes+xml"/>
</Types>''',
    );
    addText(
      '_rels/.rels',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''',
    );
    addText(
      'word/_rels/document.xml.rels',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments" Target="comments.xml"/>
  <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footnotes" Target="footnotes.xml"/>
</Relationships>''',
    );
    addText(
      'word/styles.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
  <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/></w:style>
  <w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/></w:style>
  <w:style w:type="character" w:styleId="FootnoteReference"><w:name w:val="footnote reference"/><w:rPr><w:vertAlign w:val="superscript"/></w:rPr></w:style>
</w:styles>''',
    );
    addText(
      'word/comments.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:comment w:id="1" w:author="李教授（导师）" w:date="2026-11-24T19:20:00Z">
    <w:p><w:r><w:t>摘要中的指标提升需要注明对比基线数据集名称，否则审稿人会质疑实验公平性。</w:t></w:r></w:p>
  </w:comment>
  <w:comment w:id="2" w:author="李教授（导师）" w:date="2026-11-24T19:35:00Z">
    <w:p><w:r><w:t>这里建议补充一段关于时间复杂度与显存开销的定量对比说明。</w:t></w:r></w:p>
  </w:comment>
  <w:comment w:id="3" w:author="张师兄" w:date="2026-11-25T10:15:00Z">
    <w:p><w:r><w:t>引用文献格式与 Zotero 域代码请保持锁定，回写 Word 前核对一下第 3 章标号。</w:t></w:r></w:p>
  </w:comment>
</w:comments>''',
    );
    addText(
      'word/footnotes.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:footnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:footnote w:type="separator" w:id="-1"><w:p><w:r><w:separator/></w:r></w:p></w:footnote>
  <w:footnote w:type="continuationSeparator" w:id="0"><w:p><w:r><w:continuationSeparator/></w:r></w:p></w:footnote>
  <w:footnote w:id="1"><w:p><w:r><w:rPr><w:rStyle w:val="FootnoteReference"/></w:rPr><w:footnoteRef/></w:r><w:r><w:t>实验均在单卡 RTX 4090 (24GB) 环境下重复三次取均值。</w:t></w:r></w:p></w:footnote>
</w:footnotes>''',
    );
    addText(
      'word/document.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <w:body>
    <w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:b/><w:sz w:val="40"/></w:rPr><w:t>某高校硕士学位论文（封面）</w:t></w:r></w:p>
    <w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:t>题目：面向长文档演进的局部语义检索与版本对齐方法研究</w:t></w:r></w:p>
    <w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:t>作者：陈同学   导师：李教授   日期：2026年11月</w:t></w:r></w:p>
    <w:p><w:r><w:br w:type="page"/></w:r></w:p>

    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>摘要</w:t></w:r></w:p>
    <w:p>
      <w:r><w:t>针对多轮论文修改过程中版本混乱与语义漂移难题，本文提出了一种分层内容寻址索引框架。</w:t></w:r>
      <w:commentRangeStart w:id="1"/>
      <w:r><w:t>实验表明，该方法将检索准确率显著提升至 94.2%</w:t></w:r>
      <w:commentRangeEnd w:id="1"/>
      <w:r><w:commentReference w:id="1"/></w:r>
      <w:r><w:t>，同时降低磁盘备份冗余。</w:t></w:r>
    </w:p>

    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 引言</w:t></w:r></w:p>
    <w:p>
      <w:r><w:t>传统基于整文件哈希的网盘同步难以感知段落级局部改动，</w:t></w:r>
      <w:del w:id="10" w:author="李教授（导师）" w:date="2026-11-24T20:00:00Z"><w:r><w:delText>导致研究者往往需要在桌面堆积大量人工命名的副本</w:delText></w:r></w:del>
      <w:ins w:id="11" w:author="李教授（导师）" w:date="2026-11-24T20:00:00Z"><w:r><w:t>迫使研究者长期依赖低效的人工副本命名与逐行人工比对</w:t></w:r></w:ins>
      <w:r><w:t>。此外，现有文献管理工具 </w:t></w:r>
      <w:commentRangeStart w:id="3"/>
      <w:r><w:fldChar w:fldCharType="begin"/></w:r>
      <w:r><w:instrText xml:space="preserve"> ADDIN ZOTERO_ITEM CSL_CITATION {"citationID":"zot01"} </w:instrText></w:r>
      <w:r><w:fldChar w:fldCharType="separate"/></w:r>
      <w:r><w:t>[1, 2]</w:t></w:r>
      <w:r><w:fldChar w:fldCharType="end"/></w:r>
      <w:commentRangeEnd w:id="3"/>
      <w:r><w:commentReference w:id="3"/></w:r>
      <w:r><w:t> 缺乏对 Word 批注锚点的跨格式持久化支持。</w:t></w:r>
    </w:p>

    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>2 核心方法与目标函数</w:t></w:r></w:p>
    <w:p>
      <w:r><w:t>定义版本间的结构化语义距离损失函数如下，并</w:t></w:r>
      <w:commentRangeStart w:id="2"/>
      <w:r><w:t>采用滑窗分块机制加速编码</w:t></w:r>
      <w:commentRangeEnd w:id="2"/>
      <w:r><w:commentReference w:id="2"/></w:r>
      <w:r><w:t>：</w:t></w:r>
      <m:oMath><m:r><m:t>L=</m:t></m:r><m:f><m:num><m:r><m:t>1</m:t></m:r></m:num><m:den><m:r><m:t>N</m:t></m:r></m:den></m:f><m:nary><m:naryPr><m:chr m:val="∑"/></m:naryPr><m:sub><m:r><m:t>i=1</m:t></m:r></m:sub><m:sup><m:r><m:t>N</m:t></m:r></m:sup><m:e><m:sSup><m:e><m:r><m:t>d</m:t></m:r></m:e><m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup></m:e></m:nary></m:oMath>
      <w:r><w:footnoteReference w:id="1"/></w:r>
      <w:r><w:t>。</w:t></w:r>
      <w:ins w:id="12" w:author="李教授（导师）" w:date="2026-11-24T20:10:00Z"><w:r><w:t>此处应补充公式(1)各符号的物理量纲说明。</w:t></w:r></w:ins>
    </w:p>

    <w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr><w:r><w:t>2.1 消融实验对比</w:t></w:r></w:p>
    <w:p>
      <w:del w:id="13" w:author="李教授（导师）" w:date="2026-11-24T20:15:00Z"><w:r><w:delText>这部分冗余描述建议整体删去以控制篇幅，</w:delText></w:r></w:del>
      <w:r><w:t>下表展示了不同分块策略在测试集上的准确率与存储压缩率。</w:t></w:r>
    </w:p>

    <w:tbl>
      <w:tblPr>
        <w:tblW w:w="5000" w:type="pct"/>
        <w:tblBorders>
          <w:top w:val="single" w:sz="4" w:space="0" w:color="auto"/>
          <w:left w:val="single" w:sz="4" w:space="0" w:color="auto"/>
          <w:bottom w:val="single" w:sz="4" w:space="0" w:color="auto"/>
          <w:right w:val="single" w:sz="4" w:space="0" w:color="auto"/>
          <w:insideH w:val="single" w:sz="4" w:space="0" w:color="auto"/>
          <w:insideV w:val="single" w:sz="4" w:space="0" w:color="auto"/>
        </w:tblBorders>
      </w:tblPr>
      <w:tblGrid>
        <w:gridCol w:w="3000"/>
        <w:gridCol w:w="3000"/>
        <w:gridCol w:w="3000"/>
      </w:tblGrid>
      <w:tr>
        <w:tc><w:p><w:r><w:t>方法</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>准确率</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>存储节省</w:t></w:r></w:p></w:tc>
      </w:tr>
      <w:tr>
        <w:tc><w:p><w:r><w:t>基线整文件归档</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>86.5%</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>0%</w:t></w:r></w:p></w:tc>
      </w:tr>
      <w:tr>
        <w:tc><w:p><w:r><w:t>本文 CAS 分层方案</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>94.2%</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>78.4%</w:t></w:r></w:p></w:tc>
      </w:tr>
    </w:tbl>
    <w:sectPr/>
  </w:body>
</w:document>''',
    );

    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static String _attr(XmlElement? el, String name) {
    if (el == null) return '';
    return el.getAttribute('w:$name') ??
        el.getAttribute('m:$name') ??
        el.getAttribute('r:$name') ??
        el.getAttribute(name) ??
        '';
  }

  static int? _matchHeadingNameOrId(String val) {
    final clean = val.trim();
    if (clean.isEmpty) return null;
    final m =
        RegExp(r'^(?:Heading|标题|H)\s*([1-6])$', caseSensitive: false).firstMatch(clean) ??
            RegExp(r'^([1-6])$').firstMatch(clean);
    if (m != null) return int.tryParse(m.group(1)!);
    if (RegExp(r'^Title$', caseSensitive: false).hasMatch(clean)) return 1;
    return null;
  }

  static int? _detectHeadingLevel(
    XmlElement pEl, [
    Map<String, DocxStyleDef> stylesMap = const {},
  ]) {
    final pPr = pEl.childElements.where((e) => e.localName == 'pPr').firstOrNull;
    if (pPr == null) return null;
    final outlineEl = pPr.childElements.where((e) => e.localName == 'outlineLvl').firstOrNull;
    if (outlineEl != null) {
      final rawLvl = int.tryParse(_attr(outlineEl, 'val'));
      if (rawLvl != null && rawLvl >= 0 && rawLvl <= 5) return rawLvl + 1;
    }
    final pStyle = pPr.childElements.where((e) => e.localName == 'pStyle').firstOrNull;
    final styleVal = _attr(pStyle, 'val');
    if (styleVal.isEmpty) return null;
    final direct = _matchHeadingNameOrId(styleVal);
    if (direct != null) return direct;

    var curId = styleVal;
    final visited = <String>{};
    for (var hop = 0; hop < 8 && curId.isNotEmpty && visited.add(curId); hop++) {
      final def = stylesMap[curId];
      if (def == null) break;
      if (def.outlineLvl != null && def.outlineLvl! >= 0 && def.outlineLvl! <= 5) {
        return def.outlineLvl! + 1;
      }
      final byName = _matchHeadingNameOrId(def.name) ?? _matchHeadingNameOrId(def.styleId);
      if (byName != null) return byName;
      curId = def.basedOn ?? '';
    }
    return null;
  }

  static String _escapeXml(String s) => s
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'), '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static ({int minLevel, int maxLevel, bool showPageNumbers, bool hyperlinks}) _parseTocInstrOptions(
    String instr,
  ) {
    final lvlM = RegExp(r'\\o\s+"(\d)-(\d)"', caseSensitive: false).firstMatch(instr);
    final minL = lvlM != null ? int.parse(lvlM.group(1)!).clamp(1, 6) : 1;
    final maxL = lvlM != null ? int.parse(lvlM.group(2)!).clamp(minL, 6) : 3;
    final showPn = !RegExp(r'\\n\b', caseSensitive: false).hasMatch(instr);
    final hyper = RegExp(r'\\h\b', caseSensitive: false).hasMatch(instr);
    return (minLevel: minL, maxLevel: maxL, showPageNumbers: showPn, hyperlinks: hyper);
  }

  static int? _parseTocStyleLevel(
    String? styleId,
    Map<String, DocxStyleDef> stylesMap,
  ) {
    if (styleId == null || styleId.trim().isEmpty) return null;
    final m1 = RegExp(r'^TOC\s*([1-9])$', caseSensitive: false).firstMatch(styleId.trim());
    if (m1 != null) return int.tryParse(m1.group(1)!);
    final sName = stylesMap[styleId]?.name.trim() ?? '';
    final m2 = RegExp(r'^toc\s*([1-9])$', caseSensitive: false).firstMatch(sName);
    return m2 != null ? int.tryParse(m2.group(1)!) : null;
  }

  static bool _isTocParagraphStyle(
    String? styleId,
    Map<String, DocxStyleDef> stylesMap,
  ) =>
      _parseTocStyleLevel(styleId, stylesMap) != null;

  static bool _isTocHeadingStyle(
    String? styleId,
    Map<String, DocxStyleDef> stylesMap,
  ) {
    if (styleId == null || styleId.trim().isEmpty) return false;
    if (RegExp(r'^TOC\s*Heading$', caseSensitive: false).hasMatch(styleId.trim())) {
      return true;
    }
    final sName = stylesMap[styleId]?.name.trim() ?? '';
    return RegExp(r'^toc\s*heading$', caseSensitive: false).hasMatch(sName);
  }

  static ({int minLevel, int maxLevel, bool showPageNumbers, bool hyperlinks})?
      _extractTocOptionsFromElement(XmlElement root) {
    for (final el in root.descendants.whereType<XmlElement>().where((e) => e.localName == 'fldSimple')) {
      final instr = _attr(el, 'instr');
      if (RegExp(r'^\s*TOC\b', caseSensitive: false).hasMatch(instr)) {
        return _parseTocInstrOptions(instr);
      }
    }

    final stack = <({bool inResult, StringBuffer instr})>[];
    for (final r in root.descendants.whereType<XmlElement>().where((e) => e.localName == 'r')) {
      final fldChar = r.descendants
          .whereType<XmlElement>()
          .where((e) => e.localName == 'fldChar')
          .firstOrNull;
      if (fldChar != null) {
        final ftype = _attr(fldChar, 'fldCharType');
        if (ftype == 'begin') {
          stack.add((inResult: false, instr: StringBuffer()));
          continue;
        }
        if (ftype == 'separate') {
          if (stack.isNotEmpty) {
            final last = stack.removeLast();
            stack.add((inResult: true, instr: last.instr));
          }
          continue;
        }
        if (ftype == 'end') {
          if (stack.isNotEmpty) {
            final frame = stack.removeLast();
            final instrStr = frame.instr.toString();
            if (RegExp(r'^\s*TOC\b', caseSensitive: false).hasMatch(instrStr)) {
              return _parseTocInstrOptions(instrStr);
            }
          }
          continue;
        }
      }

      if (stack.isNotEmpty && !stack.last.inResult) {
        for (final instrEl in r.descendants
            .whereType<XmlElement>()
            .where((e) => e.localName == 'instrText')) {
          stack.last.instr.write(instrEl.innerText);
        }
      }
    }

    for (final frame in stack) {
      final instrStr = frame.instr.toString();
      if (RegExp(r'^\s*TOC\b', caseSensitive: false).hasMatch(instrStr)) {
        return _parseTocInstrOptions(instrStr);
      }
    }
    return null;
  }

  static bool _isZhAbstractHeadingText(String text) {
    final compact = text.replaceAll(RegExp(r'[\s\u3000]+'), '').trim();
    if (compact.isEmpty || compact.length > 24) return false;
    return RegExp(r'^[\[\【]?(?:中文|论文|内容)?摘要[\]\】]?[：:]?$').hasMatch(compact);
  }

  static bool _isBodyStartText(String text) {
    final t = text.trim();
    return RegExp(
      r'^(摘要|Abstract|摘\s*要|目\s*录|引言|绪论|第[一二三四五六七八九十1-9]+章|1[\.\s、])',
    ).hasMatch(t);
  }

  static bool _isFrontMatterDeclarationText(String text) {
    final t = text.trim();
    return RegExp(
      r'^(原创性声明|独创性声明|学位论文原创性声明|版权使用授权书|学位论文版权使用授权书|关于论文使用授权|授权声明|版权声明|Statement of Originality|Thesis Declaration)',
      caseSensitive: false,
    ).hasMatch(t);
  }

  static bool _isCoverLikeText(String text) {
    final t = text.trim();
    if (t.isEmpty) return false;
    return RegExp(
      r'(学位论文|毕业论文|毕业设计|硕士|博士|本科|题目|题\s*目|姓名|姓\s*名|学号|学\s*号|学院|院\s*系|专业|专\s*业|指导教师|导\s*师|日期|日\s*期|密级|分类号|学校代码|UDC|University|Thesis|Dissertation)',
      caseSensitive: false,
    ).hasMatch(t);
  }

  static ({int end, bool selfClosing}) _skipXmlQuotedTagEnd(String xml, int start) {
    String? quote;
    final len = xml.length;
    for (var i = start; i < len; i++) {
      final ch = xml[i];
      if (quote != null) {
        if (ch == quote) quote = null;
        continue;
      }
      if (ch == '"' || ch == "'") {
        quote = ch;
        continue;
      }
      if (ch == '>') {
        var j = i - 1;
        while (j >= start && RegExp(r'\s').hasMatch(xml[j])) {
          j--;
        }
        return (end: i, selfClosing: j >= start && xml[j] == '/');
      }
    }
    return (end: len - 1, selfClosing: false);
  }

  static String _readTagNameAt(String xml, int pos) {
    final len = xml.length;
    var end = pos;
    while (end < len && !RegExp(r'[\s/>]').hasMatch(xml[end])) {
      end++;
    }
    return xml.substring(pos, end);
  }

  static List<BodyRawNode> sliceBodyChildXmls(String docXmlStr) {
    final out = <BodyRawNode>[];
    final bodyMatch = RegExp(r'<((?:w:)?body)(?=[\s>])').firstMatch(docXmlStr);
    if (bodyMatch == null) return out;
    final bodyTagName = bodyMatch.group(1)!;
    final openTag = _skipXmlQuotedTagEnd(docXmlStr, bodyMatch.start + 1 + bodyTagName.length);
    if (openTag.selfClosing) return out;

    final len = docXmlStr.length;
    var i = openTag.end + 1;
    while (i < len) {
      if (RegExp(r'\s').hasMatch(docXmlStr[i])) {
        i++;
        continue;
      }
      if (docXmlStr[i] != '<') {
        final nextLt = docXmlStr.indexOf('<', i);
        if (nextLt < 0) break;
        i = nextLt;
        continue;
      }
      if (docXmlStr.startsWith('<!--', i)) {
        final endC = docXmlStr.indexOf('-->', i + 4);
        i = endC < 0 ? len : endC + 3;
        continue;
      }
      if (docXmlStr.startsWith('<![CDATA[', i)) {
        final endCd = docXmlStr.indexOf(']]>', i + 9);
        i = endCd < 0 ? len : endCd + 3;
        continue;
      }
      if (docXmlStr.startsWith('<?', i)) {
        final endPi = docXmlStr.indexOf('?>', i + 2);
        i = endPi < 0 ? len : endPi + 2;
        continue;
      }
      if (docXmlStr.startsWith('</', i)) {
        final closeName = _readTagNameAt(docXmlStr, i + 2);
        final closeTag = _skipXmlQuotedTagEnd(docXmlStr, i + 2 + closeName.length);
        if (closeName == bodyTagName || closeName.replaceFirst(RegExp(r'^.*:'), '') == 'body') {
          break;
        }
        i = closeTag.end + 1;
        continue;
      }

      final elemStart = i;
      final tagName = _readTagNameAt(docXmlStr, i + 1);
      final openInfo = _skipXmlQuotedTagEnd(docXmlStr, i + 1 + tagName.length);
      if (openInfo.selfClosing) {
        out.add(BodyRawNode(
          localName: tagName.replaceFirst(RegExp(r'^.*:'), ''),
          rawXml: docXmlStr.substring(elemStart, openInfo.end + 1),
        ));
        i = openInfo.end + 1;
        continue;
      }

      var depth = 1;
      var cursor = openInfo.end + 1;
      while (cursor < len && depth > 0) {
        final nextLt = docXmlStr.indexOf('<', cursor);
        if (nextLt < 0) {
          cursor = len;
          break;
        }
        if (docXmlStr.startsWith('<!--', nextLt)) {
          final endC = docXmlStr.indexOf('-->', nextLt + 4);
          cursor = endC < 0 ? len : endC + 3;
          continue;
        }
        if (docXmlStr.startsWith('<![CDATA[', nextLt)) {
          final endCd = docXmlStr.indexOf(']]>', nextLt + 9);
          cursor = endCd < 0 ? len : endCd + 3;
          continue;
        }
        if (docXmlStr.startsWith('<?', nextLt)) {
          final endPi = docXmlStr.indexOf('?>', nextLt + 2);
          cursor = endPi < 0 ? len : endPi + 2;
          continue;
        }
        if (docXmlStr.startsWith('</', nextLt)) {
          final cName = _readTagNameAt(docXmlStr, nextLt + 2);
          final cInfo = _skipXmlQuotedTagEnd(docXmlStr, nextLt + 2 + cName.length);
          depth--;
          cursor = cInfo.end + 1;
        } else {
          final oName = _readTagNameAt(docXmlStr, nextLt + 1);
          final oInfo = _skipXmlQuotedTagEnd(docXmlStr, nextLt + 1 + oName.length);
          if (!oInfo.selfClosing) depth++;
          cursor = oInfo.end + 1;
        }
      }

      out.add(BodyRawNode(
        localName: tagName.replaceFirst(RegExp(r'^.*:'), ''),
        rawXml: docXmlStr.substring(elemStart, cursor),
      ));
      i = cursor;
    }

    return out;
  }

  static String extractSectPrBreakType(String sectPrXml) {
    final m = RegExp(r'<(?:w:)?type\b[^>]*\b(?:w:)?val="([^"]+)"').firstMatch(sectPrXml);
    return DocxSectionBreakEntry.normalizeBreakType(m?.group(1));
  }

  static String stripSectPrFromXml(String xml) {
    return xml
        .replaceAll(RegExp(r'<(?:w:)?sectPr\b[^>]*\/>'), '')
        .replaceAll(RegExp(r'<(?:w:)?sectPr\b[^>]*>[\s\S]*?<\/(?:w:)?sectPr>'), '');
  }

  static String? _extractSectPrFromXml(String xml) {
    final selfM = RegExp(r'<(?:w:)?sectPr\b[^>]*\/>').firstMatch(xml);
    if (selfM != null) return selfM.group(0);
    final fullM = RegExp(r'<(?:w:)?sectPr\b[^>]*>[\s\S]*?<\/(?:w:)?sectPr>').firstMatch(xml);
    return fullM?.group(0);
  }

  static String _stripPageBreakBeforeFromXml(String xml) {
    return xml
        .replaceAll(RegExp(r'<(?:w:)?pageBreakBefore\b[^>]*\/>'), '')
        .replaceAll(RegExp(r'<(?:w:)?pageBreakBefore\b[^>]*>[\s\S]*?<\/(?:w:)?pageBreakBefore>'), '');
  }

  static String _stripPageBreakRunFromXml(String xml) {
    return xml
        .replaceAll(RegExp(r'<(?:w:)?br\b[^>]*\b(?:w:)?type="page"[^>]*\/>'), '')
        .replaceAll(
          RegExp(r'<(?:w:)?br\b[^>]*\b(?:w:)?type="page"[^>]*>[\s\S]*?<\/(?:w:)?br>'),
          '',
        );
  }

  static String extractDocumentRootTag(String? origDocXml) {
    const defaultTag =
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">';
    if (origDocXml == null || origDocXml.isEmpty) return defaultTag;
    final m = RegExp(r'<w:document\b[^>]*>').firstMatch(origDocXml);
    if (m == null) return defaultTag;
    var tag = m.group(0)!;
    if (!tag.contains('xmlns:w=')) {
      tag = tag.replaceFirst(
        '>',
        ' xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">',
      );
    }
    if (!tag.contains('xmlns:m=')) {
      tag = tag.replaceFirst(
        '>',
        ' xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math">',
      );
    }
    if (!tag.contains('xmlns:r=')) {
      tag = tag.replaceFirst(
        '>',
        ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
      );
    }
    return tag;
  }

  static String extractBodySectPr(String? origDocXml) {
    if (origDocXml == null || origDocXml.isEmpty) return '<w:sectPr/>';
    final rawChildren = sliceBodyChildXmls(origDocXml);
    for (var i = rawChildren.length - 1; i >= 0; i--) {
      if (rawChildren[i].localName == 'sectPr') {
        return rawChildren[i].rawXml;
      }
    }
    return '<w:sectPr/>';
  }

  static String _buildFallbackSectPrXml(String breakType, String bodySectPrXml) {
    final pgSz = RegExp(r'<(?:w:)?pgSz\b[^>]*\/>').firstMatch(bodySectPrXml)?.group(0) ?? '';
    final pgMar = RegExp(r'<(?:w:)?pgMar\b[^>]*\/>').firstMatch(bodySectPrXml)?.group(0) ?? '';
    final cols = RegExp(r'<(?:w:)?cols\b[^>]*\/>').firstMatch(bodySectPrXml)?.group(0) ?? '';
    final docGrid =
        RegExp(r'<(?:w:)?docGrid\b[^>]*\/>').firstMatch(bodySectPrXml)?.group(0) ?? '';
    return '<w:sectPr><w:type w:val="$breakType"/>$pgSz$pgMar$cols$docGrid</w:sectPr>';
  }
}
