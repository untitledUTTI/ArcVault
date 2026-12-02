import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/archive_models.dart';
import 'export_template_engine.dart';
import 'table_quote_engine.dart';

const String _wNs =
    'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const String _mNs =
    'http://schemas.openxmlformats.org/officeDocument/2006/math';
const String _rNs =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const String _wpNs =
    'http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing';
const String _aNs = 'http://schemas.openxmlformats.org/drawingml/2006/main';
const String _picNs =
    'http://schemas.openxmlformats.org/drawingml/2006/picture';
const String _vNs = 'urn:schemas-microsoft-com:vml';
const String _mcNs =
    'http://schemas.openxmlformats.org/markup-compatibility/2006';
const String _w14Ns =
    'http://schemas.microsoft.com/office/word/2010/wordml';

// ECMA-376 CT_RPr child element sequence
const List<String> rPrChildOrder = [
  'rStyle',
  'rFonts',
  'b',
  'bCs',
  'i',
  'iCs',
  'caps',
  'smallCaps',
  'strike',
  'dstrike',
  'outline',
  'shadow',
  'emboss',
  'imprint',
  'noProof',
  'snapToGrid',
  'vanish',
  'webHidden',
  'color',
  'spacing',
  'w',
  'kern',
  'position',
  'sz',
  'szCs',
  'highlight',
  'u',
  'effect',
  'bdr',
  'shd',
  'fitText',
  'vertAlign',
  'rtl',
  'cs',
  'em',
  'lang',
];

const Set<String> _excludedMainBodyRoles = {
  'zhAbstractTitle',
  'zhAbstractBody',
  'zhAbstractKeywords',
  'enAbstractTitle',
  'enAbstractBody',
  'enAbstractKeywords',
  'refAckTitle',
  'refBody',
};

const Set<String> _skipXmlContainerNames = {
  'oMath',
  'oMathPara',
  'drawing',
  'pict',
  'del',
  'instrText',
  'delInstrText',
};

final RegExp _diacriticLatinClusterRe = RegExp(
  r'[A-Za-z\u00C0-\u00D6\u00D8-\u00F6\u00F8-\u024F\u1E00-\u1EFF][\u0300-\u036F]+|[\u00C0-\u00D6\u00D8-\u00F6\u00F8-\u024F\u1E00-\u1EFF]',
);
final RegExp _curlyQuoteCharRe = RegExp(r'[‘’“”]');
final RegExp _anyQuoteTestRe = RegExp(r'''['"‘’“”＇＂]''');

final RegExp _openPrevCharsRe = RegExp(
  r'''[\s(\[{\u3008\u300A\u300C\u300E\u3010\uFF08\u2014\u2013\-/‘'“"]''',
);
final RegExp _singleOpenPrevCharsRe = RegExp(
  r'[\s(\[{\u201C\u2014\u2013\-/“\u3008\u300A\u300C\u300E\u3010\uFF08]',
);
final RegExp _closeNextCharsRe = RegExp(
  r'[\s.,;:!?)\]}\u3001\u3002\uFF0C\uFF0E\uFF1B\uFF1A\uFF01\uFF1F\u3009\u300B\u300D\u300F\u3011\uFF09”’]',
);
final RegExp _latinOrDigitRe = RegExp(r'[A-Za-z\u00C0-\u024F\u1E00-\u1EFF0-9]');
final RegExp _latinLetterRe = RegExp(r'[A-Za-z\u00C0-\u024F\u1E00-\u1EFF]');

class RunTypographyOptions {
  const RunTypographyOptions({
    this.quoteLang,
    required this.quoteWesternFont,
    this.quoteEastAsiaFont,
    required this.diacriticWesternFont,
    this.preferRunWesternForQuotes = false,
    this.preferRunWesternForDiacritics = false,
  });

  final String? quoteLang; // 'zh' | 'en' | null
  final String quoteWesternFont;
  final String? quoteEastAsiaFont;
  final String diacriticWesternFont;
  final bool preferRunWesternForQuotes;
  final bool preferRunWesternForDiacritics;
}

class _ThemeFontMap {
  const _ThemeFontMap({
    this.majorLatin,
    this.minorLatin,
    this.majorEa,
    this.minorEa,
  });

  final String? majorLatin;
  final String? minorLatin;
  final String? majorEa;
  final String? minorEa;
}

class _SubSpan {
  _SubSpan({
    required this.segIdx,
    required this.text,
    required this.active,
  });

  final int segIdx;
  String text;
  final bool active;
}

class _TextCluster {
  const _TextCluster({required this.text, required this.kind});
  final String text;
  final String kind; // 'normal' | 'quote' | 'diacritic'
}

class VisibleTextSlot {
  const VisibleTextSlot({
    required this.runEl,
    required this.textEl,
    required this.rawText,
  });

  final XmlElement runEl;
  final XmlElement textEl;
  final String rawText;
}

class KeywordLabelMatch {
  const KeywordLabelMatch({
    required this.prefixStart,
    required this.prefixEnd,
    required this.labelCore,
    required this.trailingSpace,
  });

  final int prefixStart;
  final int prefixEnd;
  final String labelCore;
  final String trailingSpace;
}

class ExportTypography {
  ExportTypography._();

  static String _escapeXml(String s) => s
      .replaceAll(
        RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]'),
        '',
      )
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _getWAttr(XmlElement? el, String name) {
    if (el == null) return '';
    return el.getAttribute('w:$name') ?? el.getAttribute(name) ?? '';
  }

  static void _removeAttrVariants(XmlElement el, List<String> names) {
    for (final name in names) {
      if (el.getAttribute('w:$name') != null) el.removeAttribute('w:$name');
      if (el.getAttribute(name) != null) el.removeAttribute(name);
    }
  }

  static void _setWAttr(XmlElement el, String name, String value) {
    if (el.getAttribute(name) != null && el.getAttribute('w:$name') == null) {
      el.removeAttribute(name);
    }
    el.setAttribute('w:$name', value);
  }

  static String _stripMarkupForLangDetection(String raw, EditorFormat format) {
    var s = raw
        .replaceAll(RegExp(r'\$\$[\s\S]*?\$\$'), ' ')
        .replaceAll(RegExp(r'\$[^$\n]+\$'), ' ')
        .replaceAll(RegExp(r'\[@(?:zotero|endnote):\d{3}\]'), ' ')
        .replaceAll(RegExp(r'\[\^fn\d+\]'), ' ')
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ');
    if (format == EditorFormat.latex) {
      s = s.replaceAll(RegExp(r'\\[a-zA-Z]+\*?'), ' ');
    }
    return s.replaceAll(RegExp(r'[`#*~>|]'), ' ');
  }

  static String detectPaperLanguage(String bodyText, EditorFormat format) {
    final rawBlocks = TableQuoteEngine.normalizeBodyLines(bodyText);
    final parsedBlocks = <ParsedEditBlock>[];
    for (final raw in rawBlocks) {
      final pb = TableQuoteEngine.classifyEditedBlock(raw, format);
      if (pb != null) parsedBlocks.add(pb);
    }

    var sampleText = '';
    if (parsedBlocks.isNotEmpty) {
      final roles = ExportTemplateEngine.resolveExportSemanticRoles(parsedBlocks);
      final mainBodyParts = <String>[];
      final nonRefParts = <String>[];
      for (var i = 0; i < parsedBlocks.length; i++) {
        final blk = parsedBlocks[i];
        if (blk.kind != 'paragraph' &&
            blk.kind != 'heading' &&
            blk.kind != 'table') {
          continue;
        }
        final role = i < roles.length ? roles[i] : null;
        if (role != 'refBody') nonRefParts.add(blk.content);
        if (role == null || !_excludedMainBodyRoles.contains(role)) {
          mainBodyParts.add(blk.content);
        }
      }
      final mainStr = mainBodyParts.join('\n').trim();
      final nonRefStr = nonRefParts.join('\n').trim();
      sampleText = mainStr.isNotEmpty
          ? mainStr
          : (nonRefStr.isNotEmpty ? nonRefStr : bodyText);
    } else {
      sampleText = bodyText;
    }

    final cleaned = _stripMarkupForLangDetection(sampleText, format);
    final cjkChars = RegExp(r'[\u3400-\u4DBF\u4E00-\u9FFF]')
        .allMatches(cleaned)
        .length;
    final latinWords = RegExp(r'[A-Za-z\u00C0-\u024F\u1E00-\u1EFF]+')
        .allMatches(cleaned)
        .length;

    if (latinWords == 0 && cjkChars == 0) return 'zh';
    return cjkChars >= latinWords ? 'zh' : 'en';
  }

  static String resolveEffectivePaperLanguage(
    ExportPaperLanguage pref,
    String bodyText,
    EditorFormat format,
  ) {
    if (pref == ExportPaperLanguage.zh) return 'zh';
    if (pref == ExportPaperLanguage.en) return 'en';
    return detectPaperLanguage(bodyText, format);
  }

  static String? resolveBlockQuoteLanguage(
    String paperLang,
    String? semanticRole,
  ) {
    if (semanticRole == 'zhAbstractTitle' ||
        semanticRole == 'zhAbstractBody' ||
        semanticRole == 'zhAbstractKeywords') {
      return 'zh';
    }
    if (semanticRole == 'enAbstractTitle' ||
        semanticRole == 'enAbstractBody' ||
        semanticRole == 'enAbstractKeywords') {
      return 'en';
    }
    if (semanticRole == 'refBody') return null;
    return paperLang;
  }

  static String _preprocessLatexTexQuotes(String text) {
    final buf = StringBuffer();
    var i = 0;
    final asciiLetter = RegExp(r'[a-zA-Z]');
    while (i < text.length) {
      if (text[i] == r'\' &&
          i + 1 < text.length &&
          asciiLetter.hasMatch(text[i + 1])) {
        var j = i + 1;
        while (j < text.length && asciiLetter.hasMatch(text[j])) {
          j++;
        }
        buf.write(text.substring(i, j));
        i = j;
        continue;
      }
      if (text[i] == '`' && i + 1 < text.length && text[i + 1] == '`') {
        buf.write('“');
        i += 2;
        continue;
      }
      if (text[i] == "'" && i + 1 < text.length && text[i + 1] == "'") {
        buf.write('”');
        i += 2;
        continue;
      }
      buf.write(text[i]);
      i += 1;
    }
    return buf.toString();
  }

  static List<String> normalizeSmartQuotesAcrossSegments(
    List<({String text, bool convertible})> segments, {
    EditorFormat? format,
  }) {
    final spans = <_SubSpan>[];
    for (var segIdx = 0; segIdx < segments.length; segIdx++) {
      final seg = segments[segIdx];
      if (!seg.convertible) {
        spans.add(_SubSpan(segIdx: segIdx, text: seg.text, active: false));
        continue;
      }
      final protectedRe = format == EditorFormat.markdown
          ? RegExp(
              r'(`[^`\n]+`|\$\$[\s\S]*?\$\$|\$[^$\n]+\$|\[@(?:zotero|endnote):\d{3}\]|\[\^fn\d+\])',
            )
          : RegExp(
              r'(\$\$[\s\S]*?\$\$|\$[^$\n]+\$|\[@(?:zotero|endnote):\d{3}\]|\[\^fn\d+\])',
            );
      var last = 0;
      for (final m in protectedRe.allMatches(seg.text)) {
        if (m.start > last) {
          final rawSlice = seg.text.substring(last, m.start);
          spans.add(_SubSpan(
            segIdx: segIdx,
            text: format == EditorFormat.latex
                ? _preprocessLatexTexQuotes(rawSlice)
                : rawSlice,
            active: true,
          ));
        }
        spans.add(_SubSpan(
          segIdx: segIdx,
          text: m.group(0)!,
          active: false,
        ));
        last = m.end;
      }
      if (last < seg.text.length) {
        final rawSlice = seg.text.substring(last);
        spans.add(_SubSpan(
          segIdx: segIdx,
          text: format == EditorFormat.latex
              ? _preprocessLatexTexQuotes(rawSlice)
              : rawSlice,
          active: true,
        ));
      }
    }

    final activeIndices = <int>[];
    final flatBuf = StringBuffer();
    final spanOffsets = <({int start, int end})>[];
    var offset = 0;
    for (var s = 0; s < spans.length; s++) {
      if (!spans[s].active) continue;
      final start = offset;
      flatBuf.write(spans[s].text);
      offset += spans[s].text.length;
      activeIndices.add(s);
      spanOffsets.add((start: start, end: offset));
    }

    final flat = flatBuf.toString();
    if (flat.isNotEmpty && _anyQuoteTestRe.hasMatch(flat)) {
      var doubleOpen = false;
      var singleOpen = false;
      final outChars = List<String>.filled(flat.length, '');
      final wsRe = RegExp(r'\s');
      final decadeRe = RegExp(r'^\d{2}s?\b');

      for (var i = 0; i < flat.length; i++) {
        final ch = flat[i];
        final prev = i > 0 ? flat[i - 1] : '';
        final next = i + 1 < flat.length ? flat[i + 1] : '';

        if (ch == '“') {
          doubleOpen = true;
          outChars[i] = ch;
          continue;
        }
        if (ch == '”') {
          doubleOpen = false;
          outChars[i] = ch;
          continue;
        }
        if (ch == '‘') {
          singleOpen = true;
          outChars[i] = ch;
          continue;
        }
        if (ch == '’') {
          final isMidWordApostrophe =
              _latinOrDigitRe.hasMatch(prev) && _latinLetterRe.hasMatch(next);
          if (!isMidWordApostrophe) {
            singleOpen = false;
          }
          outChars[i] = ch;
          continue;
        }

        if (ch == '"' || ch == '＂') {
          final atStartOrOpenPrev = i == 0 || _openPrevCharsRe.hasMatch(prev);
          final nextIsWsOrEnd = i + 1 >= flat.length || wsRe.hasMatch(next);
          final nextIsClose =
              i + 1 >= flat.length || _closeNextCharsRe.hasMatch(next);

          if (atStartOrOpenPrev && !nextIsWsOrEnd) {
            doubleOpen = true;
            outChars[i] = '“';
          } else if (nextIsClose) {
            doubleOpen = false;
            outChars[i] = '”';
          } else {
            doubleOpen = !doubleOpen;
            outChars[i] = doubleOpen ? '“' : '”';
          }
          continue;
        }

        if (ch == "'" || ch == '＇') {
          if (_latinOrDigitRe.hasMatch(prev) && _latinLetterRe.hasMatch(next)) {
            outChars[i] = '’';
            continue;
          }
          if (decadeRe.hasMatch(flat.substring(i + 1)) &&
              (i == 0 || wsRe.hasMatch(prev))) {
            outChars[i] = '’';
            continue;
          }
          final nextIsWsOrEnd = i + 1 >= flat.length || wsRe.hasMatch(next);
          final nextIsClose =
              i + 1 >= flat.length || _closeNextCharsRe.hasMatch(next);

          if (_latinOrDigitRe.hasMatch(prev) && nextIsClose) {
            singleOpen = false;
            outChars[i] = '’';
            continue;
          }
          if ((i == 0 || _singleOpenPrevCharsRe.hasMatch(prev)) &&
              !nextIsWsOrEnd) {
            singleOpen = true;
            outChars[i] = '‘';
          } else if (nextIsClose) {
            singleOpen = false;
            outChars[i] = '’';
          } else {
            singleOpen = !singleOpen;
            outChars[i] = singleOpen ? '‘' : '’';
          }
          continue;
        }

        outChars[i] = ch;
      }

      final normalizedFlat = outChars.join();
      for (var k = 0; k < activeIndices.length; k++) {
        final spanIdx = activeIndices[k];
        final off = spanOffsets[k];
        spans[spanIdx].text = normalizedFlat.substring(off.start, off.end);
      }
    }

    final results = List<StringBuffer>.generate(
      segments.length,
      (_) => StringBuffer(),
    );
    for (final sp in spans) {
      results[sp.segIdx].write(sp.text);
    }
    return [for (final b in results) b.toString()];
  }

  static String normalizeSmartQuotes(String text, {EditorFormat? format}) {
    final res = normalizeSmartQuotesAcrossSegments(
      [(text: text, convertible: true)],
      format: format,
    );
    return res.isNotEmpty ? res.first : text;
  }

  static ({String? latin, String? ea}) _extractFontFromThemeGroup(
    XmlElement? groupEl,
  ) {
    if (groupEl == null) return (latin: null, ea: null);
    String? latin;
    String? ea;
    String? hansFallback;
    for (final ch in groupEl.childElements) {
      final ln = ch.localName;
      final tf = ch.getAttribute('typeface') ?? '';
      if (tf.isEmpty) continue;
      if (ln == 'latin' && latin == null) {
        latin = tf;
      } else if (ln == 'ea' && ea == null) {
        ea = tf;
      } else if (ln == 'font' &&
          ch.getAttribute('script') == 'Hans' &&
          hansFallback == null) {
        hansFallback = tf;
      }
    }
    return (latin: latin, ea: ea ?? hansFallback);
  }

  static _ThemeFontMap _parseThemeFonts(String? themeXml) {
    if (themeXml == null || themeXml.isEmpty) return const _ThemeFontMap();
    try {
      final doc = XmlDocument.parse(themeXml);
      XmlElement? majorEl;
      XmlElement? minorEl;
      for (final el in doc.descendants.whereType<XmlElement>()) {
        if (el.localName == 'majorFont' && majorEl == null) {
          majorEl = el;
        } else if (el.localName == 'minorFont' && minorEl == null) {
          minorEl = el;
        }
      }
      final major = _extractFontFromThemeGroup(majorEl);
      final minor = _extractFontFromThemeGroup(minorEl);
      return _ThemeFontMap(
        majorLatin: major.latin,
        majorEa: major.ea,
        minorLatin: minor.latin,
        minorEa: minor.ea,
      );
    } catch (_) {
      return const _ThemeFontMap();
    }
  }

  static String? _resolveThemeFontRef(String themeRef, _ThemeFontMap theme) {
    if (themeRef.isEmpty) return null;
    if (themeRef == 'majorHAnsi' || themeRef == 'majorAscii') {
      return theme.majorLatin;
    }
    if (themeRef == 'minorHAnsi' || themeRef == 'minorAscii') {
      return theme.minorLatin;
    }
    if (themeRef == 'majorEastAsia') return theme.majorEa;
    if (themeRef == 'minorEastAsia') return theme.minorEa;
    return null;
  }

  static ({String? western, String? eastAsia}) _extractFontsFromRPrElement(
    XmlElement? rPrEl,
    _ThemeFontMap theme,
  ) {
    if (rPrEl == null) return (western: null, eastAsia: null);
    final rFonts =
        rPrEl.childElements.where((c) => c.localName == 'rFonts').firstOrNull;
    if (rFonts == null) return (western: null, eastAsia: null);

    final ascii = _getWAttr(rFonts, 'ascii');
    final hAnsi = _getWAttr(rFonts, 'hAnsi');
    final asciiTheme = _getWAttr(rFonts, 'asciiTheme');
    final hAnsiTheme = _getWAttr(rFonts, 'hAnsiTheme');
    final eastAsia = _getWAttr(rFonts, 'eastAsia');
    final eastAsiaTheme = _getWAttr(rFonts, 'eastAsiaTheme');

    final western = ascii.isNotEmpty
        ? ascii
        : (hAnsi.isNotEmpty
            ? hAnsi
            : (_resolveThemeFontRef(asciiTheme, theme) ??
                _resolveThemeFontRef(hAnsiTheme, theme)));
    final ea = eastAsia.isNotEmpty
        ? eastAsia
        : _resolveThemeFontRef(eastAsiaTheme, theme);
    return (western: western, eastAsia: ea);
  }

  static ({String? western, String? eastAsia}) _extractFontsFromRPrXml(
    String? rPrXml,
    _ThemeFontMap theme,
  ) {
    if (rPrXml == null || rPrXml.isEmpty) {
      return (western: null, eastAsia: null);
    }
    try {
      final wrapped = rPrXml.contains('xmlns:w=')
          ? rPrXml
          : rPrXml.replaceFirst(RegExp(r'^<w:rPr\b'), '<w:rPr xmlns:w="$_wNs"');
      final doc = XmlDocument.parse(wrapped);
      return _extractFontsFromRPrElement(doc.rootElement, theme);
    } catch (_) {
      return (western: null, eastAsia: null);
    }
  }

  static ({String westernFont, String? eastAsiaFont}) resolveBodyTypographyFonts(
    Map<String, ArchiveFile> targetFiles,
    WordTemplateConfig? wordTpl,
  ) {
    final stylesFile = targetFiles['word/styles.xml'];
    final themeFile = targetFiles['word/theme/theme1.xml'];
    final stylesXml = stylesFile != null
        ? utf8.decode(stylesFile.content as List<int>, allowMalformed: true)
        : null;
    final themeXml = themeFile != null
        ? utf8.decode(themeFile.content as List<int>, allowMalformed: true)
        : null;
    final theme = _parseThemeFonts(themeXml);

    String? westernFont;
    String? eastAsiaFont;

    final bodySpec =
        wordTpl?.roleStyles['bodyIndent'] ?? wordTpl?.roleStyles['body'];
    if (bodySpec != null) {
      westernFont = (bodySpec.fontAscii != null && bodySpec.fontAscii!.isNotEmpty)
          ? bodySpec.fontAscii
          : (bodySpec.fontHAnsi != null && bodySpec.fontHAnsi!.isNotEmpty
              ? bodySpec.fontHAnsi
              : null);
      if (bodySpec.fontEastAsia != null && bodySpec.fontEastAsia!.isNotEmpty) {
        eastAsiaFont = bodySpec.fontEastAsia;
      }
      if ((westernFont == null || eastAsiaFont == null) &&
          bodySpec.rawRPrXml != null) {
        final fromRaw = _extractFontsFromRPrXml(bodySpec.rawRPrXml, theme);
        westernFont ??= fromRaw.western;
        eastAsiaFont ??= fromRaw.eastAsia;
      }
    }

    if ((westernFont == null || eastAsiaFont == null) && stylesXml != null) {
      try {
        final sDoc = XmlDocument.parse(stylesXml);
        final styleById = <String, XmlElement>{};
        String? defaultParaStyleId;
        XmlElement? docDefaultsRPrEl;

        for (final ch in sDoc.rootElement.childElements) {
          if (ch.localName == 'docDefaults') {
            final rPrDef = ch.childElements
                .where((c) => c.localName == 'rPrDefault')
                .firstOrNull;
            docDefaultsRPrEl = rPrDef?.childElements
                .where((c) => c.localName == 'rPr')
                .firstOrNull;
          } else if (ch.localName == 'style') {
            final sid = _getWAttr(ch, 'styleId');
            if (sid.isEmpty) continue;
            styleById[sid] = ch;
            final stype = _getWAttr(ch, 'type');
            final isDef = _getWAttr(ch, 'default');
            if ((stype.isEmpty || stype == 'paragraph') &&
                (isDef == '1' || isDef == 'true')) {
              defaultParaStyleId = sid;
            }
          }
        }

        void walkStyleChain(String? startId) {
          var cur = startId;
          final visited = <String>{};
          for (var hop = 0;
              hop < 12 && cur != null && cur.isNotEmpty && !visited.contains(cur);
              hop++) {
            visited.add(cur);
            final stEl = styleById[cur];
            if (stEl == null) break;
            final rPrEl = stEl.childElements
                .where((c) => c.localName == 'rPr')
                .firstOrNull;
            final found = _extractFontsFromRPrElement(rPrEl, theme);
            westernFont ??= found.western;
            eastAsiaFont ??= found.eastAsia;
            if (westernFont != null && eastAsiaFont != null) return;
            final basedOnEl = stEl.childElements
                .where((c) => c.localName == 'basedOn')
                .firstOrNull;
            final next = _getWAttr(basedOnEl, 'val');
            cur = next.isNotEmpty ? next : null;
          }
        }

        if (bodySpec?.styleId != null && bodySpec!.styleId!.isNotEmpty) {
          walkStyleChain(bodySpec.styleId);
        }
        if (westernFont == null || eastAsiaFont == null) {
          walkStyleChain('Normal');
        }
        if ((westernFont == null || eastAsiaFont == null) &&
            defaultParaStyleId != null) {
          walkStyleChain(defaultParaStyleId);
        }
        if ((westernFont == null || eastAsiaFont == null) &&
            docDefaultsRPrEl != null) {
          final found = _extractFontsFromRPrElement(docDefaultsRPrEl, theme);
          westernFont ??= found.western;
          eastAsiaFont ??= found.eastAsia;
        }
      } catch (_) {}
    }

    westernFont ??= theme.minorLatin;
    final resolvedWestern = westernFont;
    final resolvedEastAsia = eastAsiaFont;

    return (
      westernFont: (resolvedWestern != null && resolvedWestern.isNotEmpty)
          ? resolvedWestern
          : 'Times New Roman',
      eastAsiaFont: (resolvedEastAsia != null && resolvedEastAsia.isNotEmpty)
          ? resolvedEastAsia
          : null,
    );
  }

  static String? extractRunWesternFont(String? rPrXml) {
    if (rPrXml == null || rPrXml.isEmpty) return null;
    try {
      final wrapped = rPrXml.contains('xmlns:w=')
          ? rPrXml
          : rPrXml.replaceFirst(RegExp(r'^<w:rPr\b'), '<w:rPr xmlns:w="$_wNs"');
      final doc = XmlDocument.parse(wrapped);
      final rFonts = doc.rootElement.childElements
          .where((c) => c.localName == 'rFonts')
          .firstOrNull;
      if (rFonts == null) return null;
      final ascii = _getWAttr(rFonts, 'ascii');
      if (ascii.isNotEmpty) return ascii;
      final hAnsi = _getWAttr(rFonts, 'hAnsi');
      return hAnsi.isNotEmpty ? hAnsi : null;
    } catch (_) {
      return null;
    }
  }

  static String _mutateAndSortRPrXml(
    String? baseRPrXml,
    void Function(List<XmlElement> children) mutator,
  ) {
    var inner = '';
    if (baseRPrXml != null && baseRPrXml.isNotEmpty) {
      final m = RegExp(r'^<w:rPr(?:\s[^>]*)?>([\s\S]*)</w:rPr>$')
          .firstMatch(baseRPrXml);
      if (m != null) inner = m.group(1)!;
    }
    final doc = XmlDocument.parse('<w:rPr xmlns:w="$_wNs">$inner</w:rPr>');
    final children = doc.rootElement.childElements.toList();
    mutator(children);

    final indexed = <({XmlElement el, int origIdx, int orderIdx})>[];
    for (var i = 0; i < children.length; i++) {
      final el = children[i];
      final orderIdx = rPrChildOrder.indexOf(el.localName);
      indexed.add((
        el: el,
        origIdx: i,
        orderIdx: orderIdx == -1 ? rPrChildOrder.length : orderIdx,
      ));
    }
    indexed.sort((a, b) => a.orderIdx != b.orderIdx
        ? a.orderIdx.compareTo(b.orderIdx)
        : a.origIdx.compareTo(b.origIdx));

    final sortedInner = indexed
        .map((item) => item.el.toXmlString().replaceAll(
              RegExp(
                r'\s+xmlns:w="http://schemas\.openxmlformats\.org/wordprocessingml/2006/main"',
              ),
              '',
            ))
        .join();
    return sortedInner.isNotEmpty ? '<w:rPr>$sortedInner</w:rPr>' : '';
  }

  static String applyWesternFontLockToRPr(
    String? baseRPrXml,
    String westernFont,
  ) {
    try {
      return _mutateAndSortRPrXml(baseRPrXml, (children) {
        var rFontsEl =
            children.where((c) => c.localName == 'rFonts').firstOrNull;
        if (rFontsEl == null) {
          rFontsEl = XmlElement(XmlName('rFonts', 'w'));
          children.add(rFontsEl);
        }
        _removeAttrVariants(rFontsEl, [
          'asciiTheme',
          'hAnsiTheme',
          'eastAsiaTheme',
          'cstheme',
          'csTheme',
        ]);
        _setWAttr(rFontsEl, 'ascii', westernFont);
        _setWAttr(rFontsEl, 'hAnsi', westernFont);
        _setWAttr(rFontsEl, 'eastAsia', westernFont);
        _setWAttr(rFontsEl, 'cs', westernFont);
        _setWAttr(rFontsEl, 'hint', 'default');

        var langEl = children.where((c) => c.localName == 'lang').firstOrNull;
        if (langEl == null) {
          langEl = XmlElement(XmlName('lang', 'w'));
          children.add(langEl);
        }
        _setWAttr(langEl, 'val', 'en-US');
        _setWAttr(langEl, 'eastAsia', 'en-US');
      });
    } catch (_) {
      final safeFont = _escapeXml(westernFont);
      return '<w:rPr><w:rFonts w:ascii="$safeFont" w:hAnsi="$safeFont" w:eastAsia="$safeFont" w:cs="$safeFont" w:hint="default"/><w:lang w:val="en-US" w:eastAsia="en-US"/></w:rPr>';
    }
  }

  static String applyEastAsiaQuoteHintToRPr(
    String? baseRPrXml, [
    String? eastAsiaFont,
  ]) {
    try {
      return _mutateAndSortRPrXml(baseRPrXml, (children) {
        var rFontsEl =
            children.where((c) => c.localName == 'rFonts').firstOrNull;
        if (rFontsEl == null) {
          rFontsEl = XmlElement(XmlName('rFonts', 'w'));
          children.add(rFontsEl);
        }
        _setWAttr(rFontsEl, 'hint', 'eastAsia');
        if (eastAsiaFont != null &&
            eastAsiaFont.isNotEmpty &&
            _getWAttr(rFontsEl, 'eastAsia').isEmpty) {
          _removeAttrVariants(rFontsEl, ['eastAsiaTheme']);
          _setWAttr(rFontsEl, 'eastAsia', eastAsiaFont);
        }

        var langEl = children.where((c) => c.localName == 'lang').firstOrNull;
        if (langEl == null) {
          langEl = XmlElement(XmlName('lang', 'w'));
          children.add(langEl);
        }
        if (_getWAttr(langEl, 'val').isEmpty) {
          _setWAttr(langEl, 'val', 'en-US');
        }
        _setWAttr(langEl, 'eastAsia', 'zh-CN');
      });
    } catch (_) {
      final eaAttr = (eastAsiaFont != null && eastAsiaFont.isNotEmpty)
          ? ' w:eastAsia="${_escapeXml(eastAsiaFont)}"'
          : '';
      return '<w:rPr><w:rFonts w:hint="eastAsia"$eaAttr/><w:lang w:val="en-US" w:eastAsia="zh-CN"/></w:rPr>';
    }
  }

  static List<_TextCluster> _splitTypographyClusters(String text) {
    final clusters = <_TextCluster>[];
    var idx = 0;
    while (idx < text.length) {
      final ch = text[idx];
      if (_curlyQuoteCharRe.hasMatch(ch)) {
        clusters.add(_TextCluster(text: ch, kind: 'quote'));
        idx += 1;
        continue;
      }

      final m = _diacriticLatinClusterRe.matchAsPrefix(text, idx);
      if (m != null) {
        clusters.add(_TextCluster(text: m.group(0)!, kind: 'diacritic'));
        idx = m.end;
        continue;
      }

      var nextSpecial = text.length;
      final qm = _curlyQuoteCharRe.firstMatch(text.substring(idx + 1));
      if (qm != null) {
        nextSpecial = idx + 1 + qm.start;
      }
      final dm = _diacriticLatinClusterRe.firstMatch(text.substring(idx + 1));
      if (dm != null && idx + 1 + dm.start < nextSpecial) {
        nextSpecial = idx + 1 + dm.start;
      }

      clusters.add(
        _TextCluster(text: text.substring(idx, nextSpecial), kind: 'normal'),
      );
      idx = nextSpecial;
    }
    return clusters;
  }

  static String emitTypographyRunsXml(
    String text,
    String? baseRPrXml,
    RunTypographyOptions opts,
  ) {
    final baseRPr = baseRPrXml ?? '';
    if (text.isEmpty) {
      return '<w:r>$baseRPr<w:t xml:space="preserve"></w:t></w:r>';
    }

    final needsQuoteCheck =
        opts.quoteLang != null && _curlyQuoteCharRe.hasMatch(text);
    final needsDiacriticCheck = _diacriticLatinClusterRe.hasMatch(text);
    if (!needsQuoteCheck && !needsDiacriticCheck) {
      return '<w:r>$baseRPr<w:t xml:space="preserve">${_escapeXml(text)}</w:t></w:r>';
    }

    final clusters = _splitTypographyClusters(text);
    final runWestern = extractRunWesternFont(baseRPrXml);
    final quoteWestern =
        (opts.preferRunWesternForQuotes && runWestern != null)
            ? runWestern
            : opts.quoteWesternFont;
    final diaWestern =
        (opts.preferRunWesternForDiacritics && runWestern != null)
            ? runWestern
            : opts.diacriticWesternFont;

    String? quoteLockedRPr;
    String? diaLockedRPr;

    String resolveRPrForKind(String kind) {
      if (kind == 'quote' && opts.quoteLang != null) {
        quoteLockedRPr ??= opts.quoteLang == 'en'
            ? applyWesternFontLockToRPr(baseRPrXml, quoteWestern)
            : applyEastAsiaQuoteHintToRPr(baseRPrXml, opts.quoteEastAsiaFont);
        return quoteLockedRPr!;
      }
      if (kind == 'diacritic') {
        diaLockedRPr ??= applyWesternFontLockToRPr(baseRPrXml, diaWestern);
        return diaLockedRPr!;
      }
      return baseRPr;
    }

    final out = StringBuffer();
    String? curRPr;
    final buf = StringBuffer();

    for (final cl in clusters) {
      final rPr = resolveRPrForKind(cl.kind);
      if (curRPr == null) {
        curRPr = rPr;
        buf.write(cl.text);
      } else if (rPr == curRPr) {
        buf.write(cl.text);
      } else {
        out.write(
          '<w:r>$curRPr<w:t xml:space="preserve">${_escapeXml(buf.toString())}</w:t></w:r>',
        );
        curRPr = rPr;
        buf
          ..clear()
          ..write(cl.text);
      }
    }
    if (curRPr != null) {
      out.write(
        '<w:r>$curRPr<w:t xml:space="preserve">${_escapeXml(buf.toString())}</w:t></w:r>',
      );
    }
    return out.toString();
  }

  static String wrapXmlFragment(String rawXml) =>
      '<w:document xmlns:w="$_wNs" xmlns:m="$_mNs" xmlns:r="$_rNs" xmlns:wp="$_wpNs" xmlns:a="$_aNs" xmlns:pic="$_picNs" xmlns:v="$_vNs" xmlns:mc="$_mcNs" xmlns:w14="$_w14Ns">$rawXml</w:document>';

  static String unwrapSerializedFragment(String serializedRoot) {
    final m = RegExp(r'^<w:document\b[^>]*>([\s\S]*)</w:document>$')
        .firstMatch(serializedRoot);
    return m != null ? m.group(1)! : serializedRoot;
  }

  static ({List<VisibleTextSlot> slots, Set<XmlElement> runsWithVisibleText})
      collectVisibleRunsInContainer(XmlElement container) {
    final slots = <VisibleTextSlot>[];
    final runsWithVisibleText = <XmlElement>{};
    final inInstrMode = <bool>[];

    void walk(XmlElement node) {
      for (final ch in node.childElements) {
        final ln = ch.localName;
        if (_skipXmlContainerNames.contains(ln)) continue;

        if (ln == 'r') {
          final rChildren = ch.childElements.toList();
          var hasInstrText = false;
          for (final rc in rChildren) {
            final rcn = rc.localName;
            if (rcn == 'instrText' || rcn == 'delInstrText') {
              hasInstrText = true;
            } else if (rcn == 'fldChar') {
              final ft = _getWAttr(rc, 'fldCharType');
              if (ft == 'begin') {
                inInstrMode.add(true);
              } else if (ft == 'separate') {
                if (inInstrMode.isNotEmpty) {
                  inInstrMode[inInstrMode.length - 1] = false;
                }
              } else if (ft == 'end') {
                if (inInstrMode.isNotEmpty) inInstrMode.removeLast();
              }
            }
          }
          final currentlyInFieldCode = inInstrMode.any((v) => v);
          if (!hasInstrText && !currentlyInFieldCode) {
            for (final rc in rChildren) {
              if (rc.localName == 't') {
                slots.add(VisibleTextSlot(
                  runEl: ch,
                  textEl: rc,
                  rawText: rc.innerText,
                ));
                runsWithVisibleText.add(ch);
              }
            }
          }
          continue;
        }

        if (ln == 'fldSimple' ||
            ln == 'ins' ||
            ln == 'hyperlink' ||
            ln == 'smartTag' ||
            ln == 'sdt' ||
            ln == 'sdtContent') {
          walk(ch);
        }
      }
    }

    walk(container);
    return (slots: slots, runsWithVisibleText: runsWithVisibleText);
  }

  static void _replaceRunWithExpandedRuns(
    XmlElement runEl,
    Map<XmlElement, String> newTextsByNode,
    RunTypographyOptions opts,
    bool normalizeQuotes,
  ) {
    final parent = runEl.parent;
    if (parent == null) return;

    final rChildren = runEl.childElements.toList();
    final rPrEl = rChildren.where((c) => c.localName == 'rPr').firstOrNull;
    final baseRPrXml = rPrEl?.toXmlString().replaceAll(
          RegExp(
            r'\s+xmlns:w="http://schemas\.openxmlformats\.org/wordprocessingml/2006/main"',
          ),
          '',
        );

    var needsSplit = false;
    for (final rc in rChildren) {
      if (rc.localName != 't') continue;
      final nextTxt = newTextsByNode[rc] ?? rc.innerText;
      if ((normalizeQuotes &&
              opts.quoteLang != null &&
              _curlyQuoteCharRe.hasMatch(nextTxt)) ||
          _diacriticLatinClusterRe.hasMatch(nextTxt)) {
        needsSplit = true;
        break;
      }
    }

    if (!needsSplit) {
      for (final rc in rChildren) {
        if (rc.localName == 't' && newTextsByNode.containsKey(rc)) {
          final nextTxt = newTextsByNode[rc]!;
          if (nextTxt != rc.innerText) {
            rc.children
              ..clear()
              ..add(XmlText(nextTxt));
            rc.setAttribute('xml:space', 'preserve');
          }
        }
      }
      return;
    }

    final fragments = StringBuffer();
    for (final rc in rChildren) {
      if (rc.localName == 'rPr') continue;
      if (rc.localName == 't') {
        final txt = newTextsByNode[rc] ?? rc.innerText;
        fragments.write(emitTypographyRunsXml(txt, baseRPrXml, opts));
      } else {
        final serialized = rc.toXmlString().replaceAll(
              RegExp(
                r'\s+xmlns:w="http://schemas\.openxmlformats\.org/wordprocessingml/2006/main"',
              ),
              '',
            );
        fragments.write('<w:r>${baseRPrXml ?? ''}$serialized</w:r>');
      }
    }

    final parsedFrag = XmlDocument.parse(wrapXmlFragment(fragments.toString()));
    final newRuns =
        parsedFrag.rootElement.childElements.map((e) => e.copy()).toList();
    final idx = parent.children.indexOf(runEl);
    if (idx < 0) return;
    parent.children.removeAt(idx);
    parent.children.insertAll(idx, newRuns);
  }

  static String postProcessOoxmlNodeTypography(
    String rawXml, {
    required bool normalizeQuotes,
    required RunTypographyOptions opts,
  }) {
    if (rawXml.isEmpty) return rawXml;
    final mightNeedQuotes = normalizeQuotes && _anyQuoteTestRe.hasMatch(rawXml);
    final mightNeedDiacritics = _diacriticLatinClusterRe.hasMatch(rawXml);
    if (!mightNeedQuotes && !mightNeedDiacritics) {
      return rawXml;
    }

    try {
      final dom = XmlDocument.parse(wrapXmlFragment(rawXml));
      final root = dom.rootElement;
      final paragraphs =
          root.descendants.whereType<XmlElement>().where((e) => e.localName == 'p').toList();
      final containers = paragraphs.isNotEmpty ? paragraphs : [root];

      var anyModified = false;
      for (final container in containers) {
        final collected = collectVisibleRunsInContainer(container);
        if (collected.slots.isEmpty) continue;

        final newTextsByNode = <XmlElement, String>{};
        if (normalizeQuotes) {
          final normalized = normalizeSmartQuotesAcrossSegments(
            collected.slots
                .map((s) => (text: s.rawText, convertible: true))
                .toList(),
          );
          for (var i = 0; i < collected.slots.length; i++) {
            newTextsByNode[collected.slots[i].textEl] = normalized[i];
            if (normalized[i] != collected.slots[i].rawText) {
              anyModified = true;
            }
          }
        } else {
          for (final s in collected.slots) {
            newTextsByNode[s.textEl] = s.rawText;
          }
        }

        for (final runEl in collected.runsWithVisibleText) {
          final tNodes =
              runEl.childElements.where((c) => c.localName == 't');
          final hasTargetChars = tNodes.any((tn) {
            final txt = newTextsByNode[tn] ?? tn.innerText;
            return (normalizeQuotes &&
                    opts.quoteLang != null &&
                    _curlyQuoteCharRe.hasMatch(txt)) ||
                _diacriticLatinClusterRe.hasMatch(txt) ||
                txt != tn.innerText;
          });
          if (!hasTargetChars) continue;
          anyModified = true;
          _replaceRunWithExpandedRuns(
            runEl,
            newTextsByNode,
            opts,
            normalizeQuotes,
          );
        }
      }

      if (!anyModified) return rawXml;
      return unwrapSerializedFragment(root.toXmlString());
    } catch (_) {
      return rawXml;
    }
  }

  static bool _isRPrBoolFlagEnabled(XmlElement? rPrEl, String tagName) {
    if (rPrEl == null) return false;
    final el = rPrEl.childElements.where((c) => c.localName == tagName).firstOrNull;
    if (el == null) return false;
    final val = _getWAttr(el, 'val').toLowerCase();
    return val != '0' && val != 'false';
  }

  static void _enableBoolTagInRPr(
    List<XmlElement> children,
    String tagName, [
    String? csTagName,
  ]) {
    final el = children.where((c) => c.localName == tagName).firstOrNull;
    if (el != null) {
      _removeAttrVariants(el, ['val']);
    } else {
      children.add(XmlElement(XmlName(tagName, 'w')));
    }
    if (csTagName != null) {
      final csEl = children.where((c) => c.localName == csTagName).firstOrNull;
      if (csEl != null) {
        final val = _getWAttr(csEl, 'val').toLowerCase();
        if (val == '0' || val == 'false') {
          _removeAttrVariants(csEl, ['val']);
        }
      }
    }
  }

  static String mergeRPrXml(
    String? baseRPrXml, {
    bool bold = false,
    bool italic = false,
    bool strike = false,
  }) {
    if (!bold && !italic && !strike) {
      return baseRPrXml ?? '';
    }
    try {
      return _mutateAndSortRPrXml(baseRPrXml, (children) {
        if (bold) _enableBoolTagInRPr(children, 'b', 'bCs');
        if (italic) _enableBoolTagInRPr(children, 'i', 'iCs');
        if (strike) _enableBoolTagInRPr(children, 'strike');
      });
    } catch (_) {
      var inner = '';
      if (baseRPrXml != null && baseRPrXml.isNotEmpty) {
        final m = RegExp(r'^<w:rPr(?:\s[^>]*)?>([\s\S]*)</w:rPr>$')
            .firstMatch(baseRPrXml);
        if (m != null) inner = m.group(1)!;
      }
      if (bold && !RegExp(r'<w:b(?:\s|/|>)', caseSensitive: false).hasMatch(inner)) {
        inner += '<w:b/>';
      }
      if (italic && !RegExp(r'<w:i(?:\s|/|>)', caseSensitive: false).hasMatch(inner)) {
        inner += '<w:i/>';
      }
      if (strike && !RegExp(r'<w:strike(?:\s|/|>)', caseSensitive: false).hasMatch(inner)) {
        inner += '<w:strike/>';
      }
      return inner.isNotEmpty ? '<w:rPr>$inner</w:rPr>' : '';
    }
  }

  static final RegExp _zhKwWithColonRe = RegExp(
    r'^(\s*)((?:[\[【]\s*)?关\s*键\s*词(?:\s*[\]】])?\s*[:：])([ \t]?)',
  );
  static final RegExp _zhKwInCtxRe = RegExp(
    r'^(\s*)((?:[\[【]\s*)?关\s*键\s*词(?:\s*[\]】])?)(?=\s+\S)([ \t]?)',
  );
  static final RegExp _enKwWithColonRe = RegExp(
    r'^(\s*)((?:[\[【]\s*)?key\s*words?(?:\s*[\]】])?\s*[:：])([ \t]?)',
    caseSensitive: false,
  );
  static final RegExp _enKwInCtxRe = RegExp(
    r'^(\s*)((?:[\[【]\s*)?key\s*words?(?:\s*[\]】])?)(?=\s+(?!(?:are|is|were|was|have|has|had|can|could|will|would|may|might|should|must|do|did|does)\b)\S)([ \t]?)',
    caseSensitive: false,
  );

  static KeywordLabelMatch? detectKeywordLabelPrefix(
    String plainText, {
    String? semanticRole,
  }) {
    if (plainText.isEmpty) return null;
    final inZhKw = semanticRole == 'zhAbstractKeywords';
    final inEnKw = semanticRole == 'enAbstractKeywords';

    final m = _zhKwWithColonRe.firstMatch(plainText) ??
        _enKwWithColonRe.firstMatch(plainText) ??
        (inZhKw ? _zhKwInCtxRe.firstMatch(plainText) : null) ??
        (inEnKw ? _enKwInCtxRe.firstMatch(plainText) : null);
    if (m == null) return null;

    final leading = m.group(1) ?? '';
    final labelCore = m.group(2) ?? '';
    final trailingSpace = m.group(3) ?? '';
    final prefixStart = leading.length;
    final prefixEnd = prefixStart + labelCore.length + trailingSpace.length;
    return KeywordLabelMatch(
      prefixStart: prefixStart,
      prefixEnd: prefixEnd,
      labelCore: labelCore,
      trailingSpace: trailingSpace,
    );
  }

  static String? _serializeRPrClean(XmlElement? rPrEl) {
    if (rPrEl == null) return null;
    return rPrEl.toXmlString().replaceAll(
          RegExp(
            r'\s+xmlns:w="http://schemas\.openxmlformats\.org/wordprocessingml/2006/main"',
          ),
          '',
        );
  }

  static String applyKeywordPrefixBoldToOoxml(
    String rawParagraphXml, {
    String? semanticRole,
  }) {
    if (rawParagraphXml.isEmpty) return rawParagraphXml;
    if (semanticRole != 'zhAbstractKeywords' &&
        semanticRole != 'enAbstractKeywords' &&
        !RegExp(r'(?:关\s*键\s*词|key\s*words?)', caseSensitive: false)
            .hasMatch(rawParagraphXml)) {
      return rawParagraphXml;
    }

    try {
      final dom = XmlDocument.parse(wrapXmlFragment(rawParagraphXml));
      final root = dom.rootElement;
      final paragraphs =
          root.descendants.whereType<XmlElement>().where((e) => e.localName == 'p').toList();
      final container = paragraphs.isNotEmpty ? paragraphs.first : root;
      final collected = collectVisibleRunsInContainer(container);
      if (collected.slots.isEmpty) return rawParagraphXml;

      final plainText = collected.slots.map((s) => s.rawText).join();
      final kwMatch = detectKeywordLabelPrefix(plainText, semanticRole: semanticRole);
      if (kwMatch == null) return rawParagraphXml;

      final prefixStart = kwMatch.prefixStart;
      final prefixEnd = kwMatch.prefixEnd;
      if (prefixEnd <= prefixStart) return rawParagraphXml;

      final runSpans =
          <XmlElement, List<({VisibleTextSlot slot, int start, int end})>>{};
      final orderedRuns = <XmlElement>[];
      var offset = 0;
      for (final slot in collected.slots) {
        final start = offset;
        final end = start + slot.rawText.length;
        offset = end;
        if (end <= prefixStart || start >= prefixEnd) continue;
        if (!runSpans.containsKey(slot.runEl)) {
          runSpans[slot.runEl] = [];
          orderedRuns.add(slot.runEl);
        }
        runSpans[slot.runEl]!.add((slot: slot, start: start, end: end));
      }

      if (orderedRuns.isEmpty) return rawParagraphXml;

      var modified = false;
      for (final runEl in orderedRuns) {
        final parent = runEl.parent;
        if (parent == null) continue;
        final spans = runSpans[runEl]!;
        final rChildren = runEl.childElements.toList();
        final rPrEl = rChildren.where((c) => c.localName == 'rPr').firstOrNull;
        if (_isRPrBoolFlagEnabled(rPrEl, 'b')) continue;

        final baseRPrXml = _serializeRPrClean(rPrEl);
        final boldRPrXml = mergeRPrXml(baseRPrXml, bold: true);
        final spanByText = {for (final sp in spans) sp.slot.textEl: sp};
        final tChildren = rChildren.where((c) => c.localName == 't').toList();
        final allCovered = tChildren.every((tEl) {
          final sp = spanByText[tEl];
          return sp != null && sp.start >= prefixStart && sp.end <= prefixEnd;
        });

        if (allCovered) {
          final parsedRPr = XmlDocument.parse(wrapXmlFragment(boldRPrXml));
          final newRPrEl = parsedRPr.rootElement.childElements.firstOrNull?.copy();
          if (newRPrEl != null) {
            if (rPrEl != null) {
              final rIdx = runEl.children.indexOf(rPrEl);
              if (rIdx >= 0) runEl.children[rIdx] = newRPrEl;
            } else {
              runEl.children.insert(0, newRPrEl);
            }
            modified = true;
          }
          continue;
        }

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
          final sp = spanByText[rc];
          final txt = rc.innerText;
          if (sp == null || sp.end <= prefixStart || sp.start >= prefixEnd) {
            fragments.write(
              '<w:r>$baseRPrOut<w:t xml:space="preserve">${_escapeXml(txt)}</w:t></w:r>',
            );
            continue;
          }
          final localStart = (prefixStart - sp.start).clamp(0, txt.length);
          final localEnd = (prefixEnd - sp.start).clamp(0, txt.length);
          if (localStart > 0) {
            fragments.write(
              '<w:r>$baseRPrOut<w:t xml:space="preserve">${_escapeXml(txt.substring(0, localStart))}</w:t></w:r>',
            );
          }
          if (localEnd > localStart) {
            fragments.write(
              '<w:r>$boldRPrXml<w:t xml:space="preserve">${_escapeXml(txt.substring(localStart, localEnd))}</w:t></w:r>',
            );
          }
          if (localEnd < txt.length) {
            fragments.write(
              '<w:r>$baseRPrOut<w:t xml:space="preserve">${_escapeXml(txt.substring(localEnd))}</w:t></w:r>',
            );
          }
        }

        final parsedFrag = XmlDocument.parse(wrapXmlFragment(fragments.toString()));
        final newRuns =
            parsedFrag.rootElement.childElements.map((e) => e.copy()).toList();
        final pIdx = parent.children.indexOf(runEl);
        if (pIdx >= 0) {
          parent.children.removeAt(pIdx);
          parent.children.insertAll(pIdx, newRuns);
          modified = true;
        }
      }

      if (!modified) return rawParagraphXml;
      return unwrapSerializedFragment(root.toXmlString());
    } catch (_) {
      return rawParagraphXml;
    }
  }

  static String applyKeywordPrefixBoldToBlockText(
    String content,
    EditorFormat format, {
    String? semanticRole,
  }) {
    if (content.isEmpty) return content;

    if (format == EditorFormat.markdown) {
      final alreadyBold = RegExp(
        r'^(\s*)\*\*((?:[\[【]\s*)?(?:关\s*键\s*词|key\s*words?)(?:\s*[\]】])?(?:\s*[:：])?)\*\*([ \t]*)',
        caseSensitive: false,
      ).firstMatch(content);
      if (alreadyBold != null) {
        final after = content.substring(alreadyBold.end);
        final outsideColon = RegExp(r'^([:：])([ \t]*)').firstMatch(after);
        if (outsideColon != null &&
            !RegExp(r'[:：]$').hasMatch(alreadyBold.group(2)!)) {
          final rest = after.substring(outsideColon.end);
          final space = (outsideColon.group(2) ?? '').isNotEmpty
              ? outsideColon.group(2)!
              : (alreadyBold.group(3) ?? '');
          return '${alreadyBold.group(1)}**${alreadyBold.group(2)}${outsideColon.group(1)}**$space$rest';
        }
        return content;
      }

      final kw = detectKeywordLabelPrefix(content, semanticRole: semanticRole);
      if (kw == null) return content;
      final leading = content.substring(0, kw.prefixStart);
      final rest = content.substring(kw.prefixEnd);
      final trimmedLabel = kw.labelCore.trimRight();
      final lastChar = trimmedLabel.isNotEmpty
          ? trimmedLabel.substring(trimmedLabel.length - 1)
          : '';
      final spaceAfter = kw.trailingSpace.isNotEmpty
          ? kw.trailingSpace
          : (rest.isNotEmpty &&
                  !RegExp(r'^\s').hasMatch(rest) &&
                  RegExp(r'[A-Za-z0-9]').hasMatch(lastChar)
              ? ' '
              : '');
      return '$leading**$trimmedLabel**$spaceAfter$rest';
    }

    // LaTeX
    final alreadyTexBold = RegExp(
      r'^(\s*)\\textbf\{((?:[\[【]\s*)?(?:关\s*键\s*词|key\s*words?)(?:\s*[\]】])?(?:\s*[:：])?[ \t]*)\}',
      caseSensitive: false,
    ).firstMatch(content);
    if (alreadyTexBold != null) {
      final after = content.substring(alreadyTexBold.end);
      final outsideColon = RegExp(r'^([:：][ \t]*)').firstMatch(after);
      if (outsideColon != null &&
          !RegExp(r'[:：][ \t]*$').hasMatch(alreadyTexBold.group(2)!)) {
        final rest = after.substring(outsideColon.end);
        return '${alreadyTexBold.group(1)}\\textbf{${alreadyTexBold.group(2)}${outsideColon.group(1)}}$rest';
      }
      return content;
    }

    final kw = detectKeywordLabelPrefix(content, semanticRole: semanticRole);
    if (kw == null) return content;
    final leading = content.substring(0, kw.prefixStart);
    final rest = content.substring(kw.prefixEnd);
    return '$leading\\textbf{${kw.labelCore}${kw.trailingSpace}}$rest';
  }

  static String applyKeywordPrefixBoldToDocumentText(
    String bodyText,
    EditorFormat format,
  ) {
    final rawBlocks = TableQuoteEngine.normalizeBodyLines(bodyText);
    if (rawBlocks.isEmpty) return bodyText;

    final parsedEntries = <({int rawIdx, ParsedEditBlock block})>[];
    for (var i = 0; i < rawBlocks.length; i++) {
      final blk = TableQuoteEngine.classifyEditedBlock(rawBlocks[i], format);
      if (blk != null) {
        parsedEntries.add((rawIdx: i, block: blk));
      }
    }
    final roles = ExportTemplateEngine.resolveExportSemanticRoles(
      parsedEntries.map((e) => e.block).toList(),
    );

    var changed = false;
    final out = List<String>.from(rawBlocks);
    for (var k = 0; k < parsedEntries.length; k++) {
      final entry = parsedEntries[k];
      if (entry.block.kind != 'paragraph') continue;
      final role = roles[k];
      final nextContent = applyKeywordPrefixBoldToBlockText(
        entry.block.content,
        format,
        semanticRole: role,
      );
      if (nextContent != entry.block.content) {
        changed = true;
        if (entry.block.isQuote) {
          out[entry.rawIdx] = format == EditorFormat.markdown
              ? nextContent.split('\n').map((l) => '> $l').join('\n')
              : '\\begin{quote}\n$nextContent\n\\end{quote}';
        } else {
          out[entry.rawIdx] = nextContent;
        }
      }
    }

    return changed ? out.join('\n\n') : bodyText;
  }
}
