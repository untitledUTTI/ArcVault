import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:arcvault_mobile/core/cas_store.dart';
import 'package:arcvault_mobile/core/export_template_engine.dart';
import 'package:arcvault_mobile/core/export_typography.dart';
import 'package:arcvault_mobile/core/ooxml_engine.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

Uint8List _buildSchoolTemplateDocx({
  bool useThemeFont = false,
  String westernFont = 'Times New Roman',
}) {
  final archive = Archive();
  void addStr(String name, String s) {
    final b = utf8.encode(s);
    archive.addFile(ArchiveFile(name, b.length, b));
  }

  addStr('[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  ${useThemeFont ? '<Override PartName="/word/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>' : ''}
</Types>''');
  addStr('_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''');
  addStr('word/_rels/document.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  ${useThemeFont ? '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>' : ''}
</Relationships>''');

  if (useThemeFont) {
    addStr('word/theme/theme1.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="SchoolTheme">
  <a:themeElements>
    <a:fontScheme name="SchoolFonts">
      <a:majorFont><a:latin typeface="Arial"/><a:ea typeface="黑体"/></a:majorFont>
      <a:minorFont><a:latin typeface="$westernFont"/><a:ea typeface="宋体"/></a:minorFont>
    </a:fontScheme>
  </a:themeElements>
</a:theme>''');
  }

  final rFontsXml = useThemeFont
      ? '<w:rFonts w:asciiTheme="minorHAnsi" w:hAnsiTheme="minorHAnsi" w:eastAsiaTheme="minorEastAsia" w:hint="eastAsia"/>'
      : '<w:rFonts w:ascii="$westernFont" w:hAnsi="$westernFont" w:eastAsia="宋体" w:hint="eastAsia"/>';

  addStr('word/styles.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
    <w:name w:val="Normal"/>
    <w:rPr>$rFontsXml<w:sz w:val="24"/></w:rPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading1">
    <w:name w:val="Heading 1"/>
    <w:pPr><w:outlineLvl w:val="0"/></w:pPr>
    <w:rPr>$rFontsXml<w:b/><w:sz w:val="32"/></w:rPr>
  </w:style>
</w:styles>''');

  addStr('word/document.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 Introduction</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Normal"/></w:pPr><w:r><w:rPr>$rFontsXml</w:rPr><w:t>Template body sample.</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>''');

  return Uint8List.fromList(ZipEncoder().encode(archive));
}

List<({String fullText, List<XmlElement> runs, List<String> instrTexts})>
    _inspectParagraphs(String docXml) {
  final doc = XmlDocument.parse(docXml);
  final out =
      <({String fullText, List<XmlElement> runs, List<String> instrTexts})>[];
  for (final pEl in doc.descendants.whereType<XmlElement>().where((e) => e.localName == 'p')) {
    final runs = <XmlElement>[];
    final instrTexts = <String>[];
    final textBuf = StringBuffer();
    for (final rEl in pEl.descendants.whereType<XmlElement>().where((e) => e.localName == 'r')) {
      for (final inst in rEl.childElements.where((e) => e.localName == 'instrText')) {
        instrTexts.add(inst.innerText);
      }
      final tText = rEl.childElements.where((e) => e.localName == 't').map((e) => e.innerText).join();
      if (tText.isNotEmpty) {
        runs.add(rEl);
        textBuf.write(tText);
      }
    }
    out.add((fullText: textBuf.toString(), runs: runs, instrTexts: instrTexts));
  }
  return out;
}

String _readEntry(Uint8List docxBytes, String name) {
  final arch = ZipDecoder().decodeBytes(docxBytes);
  final f = arch.files.firstWhere((e) => e.name == name);
  return utf8.decode(f.content as List<int>);
}

void main() {
  test('detects paper language accurately across bilingual sections', () {
    const enPaper = '''
# 摘要

这是一段很长的中文摘要，用来满足学校学位论文对中文摘要的要求，包含大量中文字符。

关键词：深度学习；自然语言处理；学术写作

# Abstract

This dissertation investigates neural alignment in academic writing.

# 1 Introduction

In this chapter, we examine how researchers organize arguments across empirical sections.

# References

[1] García, M. 2024. Academic Style.
''';
    expect(
      ExportTypography.detectPaperLanguage(enPaper, EditorFormat.markdown),
      'en',
    );

    const zhPaper = '''
# Abstract

This paper explores institutional adaptation in urban governance with extensive English prose and terminology.

# 1 引言

本文探讨城市治理中的制度适应过程，并结合多案例比较研究方法进行分析。

# 参考文献

[1] López, J. 2023. Urban Governance.

[2] Müller, K. 2022. Institutional Design.
''';
    expect(
      ExportTypography.detectPaperLanguage(zhPaper, EditorFormat.markdown),
      'zh',
    );
  });

  test('normalizes straight and fullwidth quotes while preserving contractions, code, and math', () {
    expect(
      ExportTypography.normalizeSmartQuotes(
        'He said "hello" and \'world\'.',
        format: EditorFormat.markdown,
      ),
      'He said “hello” and ‘world’.',
    );
    expect(
      ExportTypography.normalizeSmartQuotes(
        "It's O'Brien's view on authors' rights in the '90s and 1990's.",
        format: EditorFormat.markdown,
      ),
      'It’s O’Brien’s view on authors’ rights in the ’90s and 1990’s.',
    );
    expect(
      ExportTypography.normalizeSmartQuotes(
        '他说"你好"和\'世界\'以及＂全角＂和＇单＇。',
        format: EditorFormat.markdown,
      ),
      '他说“你好”和‘世界’以及“全角”和‘单’。',
    );
    expect(
      ExportTypography.normalizeSmartQuotes(
        'Run `cmd "arg"` and \$f\'(x) = "a"\$ before "done".',
        format: EditorFormat.markdown,
      ),
      'Run `cmd "arg"` and \$f\'(x) = "a"\$ before “done”.',
    );
  });

  test('locks English body quotes to Western half-width font while keeping Chinese abstract quotes EastAsia', () {
    final tplBytes = _buildSchoolTemplateDocx(westernFont: 'Times New Roman');
    final cas = CasObjectStore();
    final inspection = ExportTemplateEngine.inspectDocxForTemplate(tplBytes, sourceFileName: 'school.docx');
    final tpl = ExportTemplateEngine.buildWordTemplateFromInspection(
      inspection: inspection,
      cas: cas,
      name: 'School Template',
      coverEndBlockIndex: inspection.detectedCoverEndIndex,
      assignments: inspection.initialAssignments,
    );

    const bodyText = '''
# 摘要

本文探讨"语言规范"与'符号排版'问题。

# 1 Introduction

The author said "hello" and 'world', noting it's O'Brien's finding.
''';

    final outBytes = OoxmlEngine.exportToDocx(
      coverXmlNodes: const [],
      bodyText: bodyText,
      format: EditorFormat.markdown,
      citationsSidecar: const [],
      mode: 'clean',
      exportTemplate: tpl,
      templateBaseDocxBytes: cas.getBytes(tpl.word!.baseDocxCasHash!),
      paperLanguage: ExportPaperLanguage.auto,
    );

    final docXml = _readEntry(outBytes, 'word/document.xml');
    final paras = _inspectParagraphs(docXml);

    final zhPara = paras.firstWhere((p) => p.fullText.contains('语言规范'));
    expect(zhPara.fullText, '本文探讨“语言规范”与‘符号排版’问题。');
    final zhOpenRun = zhPara.runs.firstWhere(
      (r) => r.childElements.any((e) => e.localName == 't' && e.innerText == '“'),
    );
    final zhFonts = zhOpenRun.descendants.whereType<XmlElement>().where((e) => e.localName == 'rFonts').first;
    expect(zhFonts.getAttribute('w:hint'), 'eastAsia');

    final enPara = paras.firstWhere((p) => p.fullText.contains('The author said'));
    expect(enPara.fullText, 'The author said “hello” and ‘world’, noting it’s O’Brien’s finding.');
    final enQuoteRuns = enPara.runs.where((r) =>
        RegExp(r'[‘’“”]').hasMatch(r.childElements.where((e) => e.localName == 't').map((e) => e.innerText).join()));
    expect(enQuoteRuns.length, greaterThanOrEqualTo(4));
    for (final qr in enQuoteRuns) {
      final rf = qr.descendants.whereType<XmlElement>().where((e) => e.localName == 'rFonts').first;
      final lang = qr.descendants.whereType<XmlElement>().where((e) => e.localName == 'lang').first;
      expect(rf.getAttribute('w:ascii'), 'Times New Roman');
      expect(rf.getAttribute('w:hAnsi'), 'Times New Roman');
      expect(rf.getAttribute('w:eastAsia'), 'Times New Roman');
      expect(rf.getAttribute('w:cs'), 'Times New Roman');
      expect(rf.getAttribute('w:hint'), 'default');
      expect(lang.getAttribute('w:val'), 'en-US');
      expect(lang.getAttribute('w:eastAsia'), 'en-US');
    }
  });

  test('resolves theme font Georgia and locks reference diacritics in verbatim, new, and citation runs', () {
    final tplBytes = _buildSchoolTemplateDocx(useThemeFont: true, westernFont: 'Georgia');
    final cas = CasObjectStore();
    final inspection = ExportTemplateEngine.inspectDocxForTemplate(tplBytes, sourceFileName: 'theme.docx');
    final tpl = ExportTemplateEngine.buildWordTemplateFromInspection(
      inspection: inspection,
      cas: cas,
      name: 'Theme Georgia',
      coverEndBlockIndex: inspection.detectedCoverEndIndex,
      assignments: inspection.initialAssignments,
    );

    final srcArchive = Archive();
    void addSrc(String name, String s) {
      final b = utf8.encode(s);
      srcArchive.addFile(ArchiveFile(name, b.length, b));
    }
    addSrc('[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>''');
    addSrc('_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''');
    addSrc('word/_rels/document.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''');
    addSrc('word/styles.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
  <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="Heading 1"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="SourceRefStyle">
    <w:name w:val="Source Ref Style"/>
    <w:rPr><w:rFonts w:eastAsia="宋体" w:ascii="SimSun" w:hint="eastAsia"/></w:rPr>
  </w:style>
</w:styles>''');
    addSrc('word/document.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 Introduction</w:t></w:r></w:p>
    <w:p><w:r><w:t>Prior research </w:t></w:r><w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> ADDIN ZOTERO_ITEM CSL_CITATION {"citationID":"c1"} </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:rPr><w:rFonts w:eastAsia="宋体" w:hint="eastAsia"/></w:rPr><w:t>(García &amp; López, 2020)</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r><w:r><w:t> used "quotes".</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>References</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="SourceRefStyle"/></w:pPr><w:r><w:rPr><w:rFonts w:eastAsia="宋体" w:hint="eastAsia"/><w:i/></w:rPr><w:t>García, M., &amp; López, J. 2020. Source Title.</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>''');

    final srcBytes = Uint8List.fromList(ZipEncoder().encode(srcArchive));
    final srcBundle = OoxmlEngine.parseDocxBytes(srcBytes);
    final extracted = OoxmlEngine.extractBodyWithCoverIndex(
      srcBundle,
      0,
      EditorFormat.markdown,
    );
    final editedBody =
        '${extracted.text}\n\nMüller, K., & Žižek, S. (NFD a\u0301). 2024. New Ref.';

    final outBytes = OoxmlEngine.exportToDocx(
      baseDocxBase64: base64Encode(srcBytes),
      coverXmlNodes: extracted.coverXmlNodes,
      bodyText: editedBody,
      format: EditorFormat.markdown,
      citationsSidecar: extracted.citationsSidecar,
      sectionBreaksSidecar: extracted.sectionBreaksSidecar,
      mode: 'clean',
      exportTemplate: tpl,
      templateBaseDocxBytes: cas.getBytes(tpl.word!.baseDocxCasHash!),
      paperLanguage: ExportPaperLanguage.en,
    );

    final docXml = _readEntry(outBytes, 'word/document.xml');
    final paras = _inspectParagraphs(docXml);

    final introPara = paras.firstWhere((p) => p.fullText.contains('Prior research'));
    expect(introPara.instrTexts.join(), contains('ADDIN ZOTERO_ITEM'));
    expect(introPara.fullText, contains('“quotes”'));
    final citDiaRuns = introPara.runs.where((r) =>
        RegExp(r'[íó]').hasMatch(r.childElements.where((e) => e.localName == 't').map((e) => e.innerText).join())).toList();
    expect(citDiaRuns.length, 2);
    for (final dr in citDiaRuns) {
      final rf = dr.descendants.whereType<XmlElement>().where((e) => e.localName == 'rFonts').first;
      expect(rf.getAttribute('w:ascii'), 'Georgia');
      expect(rf.getAttribute('w:eastAsia'), 'Georgia');
      expect(rf.getAttribute('w:hint'), 'default');
    }

    final verbatimRef = paras.firstWhere((p) => p.fullText.contains('Source Title'));
    final verbDiaRuns = verbatimRef.runs.where((r) =>
        RegExp(r'[íó]').hasMatch(r.childElements.where((e) => e.localName == 't').map((e) => e.innerText).join())).toList();
    expect(verbDiaRuns.length, 2);
    for (final dr in verbDiaRuns) {
      final rf = dr.descendants.whereType<XmlElement>().where((e) => e.localName == 'rFonts').first;
      final italic = dr.descendants.whereType<XmlElement>().any((e) => e.localName == 'i');
      expect(rf.getAttribute('w:ascii'), 'Georgia');
      expect(rf.getAttribute('w:eastAsia'), 'Georgia');
      expect(rf.getAttribute('w:hint'), 'default');
      expect(italic, isTrue);
    }

    final newRef = paras.firstWhere((p) => p.fullText.contains('New Ref.'));
    final nfdRun = newRef.runs.firstWhere(
      (r) => r.childElements.where((e) => e.localName == 't').map((e) => e.innerText).join().contains('a\u0301'),
    );
    expect(
      nfdRun.childElements.where((e) => e.localName == 't').map((e) => e.innerText).join(),
      'a\u0301',
    );
    final nfdRf = nfdRun.descendants.whereType<XmlElement>().where((e) => e.localName == 'rFonts').first;
    expect(nfdRf.getAttribute('w:ascii'), 'Georgia');
    expect(nfdRf.getAttribute('w:eastAsia'), 'Georgia');
    expect(nfdRf.getAttribute('w:hint'), 'default');
  });

  test('bolds "关键词：" and "Keywords: " across zh/en papers, Markdown, LaTeX, and Word', () {
    expect(
      ExportTypography.detectKeywordLabelPrefix('关键词：深度学习；知识图谱')?.labelCore,
      '关键词：',
    );
    expect(
      ExportTypography.detectKeywordLabelPrefix('Keywords: deep learning, NLP')?.prefixEnd,
      10,
    );
    expect(
      ExportTypography.detectKeywordLabelPrefix('Keywords are crucial in retrieval.'),
      isNull,
    );

    final flipped = ExportTypography.mergeRPrXml(
      '<w:rPr><w:rFonts w:ascii="Times New Roman"/><w:b w:val="0"/></w:rPr>',
      bold: true,
    );
    expect(flipped, contains('<w:b/>'));
    expect(flipped, isNot(contains('w:val="0"')));

    final mdDoc = [
      '# 摘要',
      '本文探讨语言模型。',
      '关键词：大语言模型；学术排版',
      '# Abstract',
      'This paper studies layout.',
      'Keywords: large language models; typography',
      'Keywords are often selected manually.',
    ].join('\n\n');

    final mdOut = ExportTypography.applyKeywordPrefixBoldToDocumentText(
      mdDoc,
      EditorFormat.markdown,
    );
    expect(mdOut, contains('**关键词：**大语言模型；学术排版'));
    expect(mdOut, contains('**Keywords:** large language models; typography'));
    expect(mdOut, contains('Keywords are often selected manually.'));
    expect(
      ExportTypography.applyKeywordPrefixBoldToDocumentText(mdOut, EditorFormat.markdown),
      mdOut,
    );

    final texOut = ExportTypography.applyKeywordPrefixBoldToDocumentText(
      mdDoc,
      EditorFormat.latex,
    );
    expect(texOut, contains(r'\textbf{关键词：}大语言模型；学术排版'));
    expect(texOut, contains(r'\textbf{Keywords: }large language models; typography'));

    final splitXml = ExportTypography.applyKeywordPrefixBoldToOoxml(
      '<w:p><w:r><w:t xml:space="preserve">Keywords: deep learning</w:t></w:r></w:p>',
    );
    final splitParas = _inspectParagraphs(
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>$splitXml</w:body></w:document>',
    );
    expect(splitParas.first.runs.length, 2);
    expect(
      splitParas.first.runs.first.childElements
          .where((e) => e.localName == 't')
          .map((e) => e.innerText)
          .join(),
      'Keywords: ',
    );
    expect(
      splitParas.first.runs.first.descendants
          .whereType<XmlElement>()
          .any((e) => e.localName == 'b'),
      isTrue,
    );
    expect(ExportTypography.applyKeywordPrefixBoldToOoxml(splitXml), splitXml);

    // End-to-end Word export in Flutter OoxmlEngine
    final tplBytes = _buildSchoolTemplateDocx(westernFont: 'Georgia');
    final body = [
      '摘要',
      '关键词：知识图谱；语义检索',
      'Abstract',
      'Keywords: knowledge graph; retrieval',
      'Keywords are discussed in Section 2.',
    ].join('\n\n');

    final outBytes = OoxmlEngine.exportToDocx(
      baseDocxBase64: base64Encode(tplBytes),
      coverXmlNodes: const ['<w:p><w:r><w:t>Cover Keywords: untouched</w:t></w:r></w:p>'],
      bodyText: body,
      format: EditorFormat.markdown,
      citationsSidecar: const [],
      mode: 'clean',
      paperLanguage: ExportPaperLanguage.en,
    );

    final outDocXml = _readEntry(outBytes, 'word/document.xml');
    final paras = _inspectParagraphs(outDocXml);

    bool isBoldRun(XmlElement run) {
      final bEl = run.descendants
          .whereType<XmlElement>()
          .where((e) => e.localName == 'b')
          .firstOrNull;
      if (bEl == null) return false;
      final val = (bEl.getAttribute('w:val') ?? bEl.getAttribute('val') ?? '').toLowerCase();
      return val != '0' && val != 'false';
    }

    String runText(XmlElement run) => run.childElements
        .where((e) => e.localName == 't')
        .map((e) => e.innerText)
        .join();

    final coverPara = paras.firstWhere((p) => p.fullText.contains('Cover Keywords:'));
    expect(coverPara.runs.every((r) => !isBoldRun(r)), isTrue);

    final zhKw = paras.firstWhere((p) => p.fullText.contains('知识图谱'));
    expect(runText(zhKw.runs.first), '关键词：');
    expect(isBoldRun(zhKw.runs.first), isTrue);
    expect(isBoldRun(zhKw.runs[1]), isFalse);

    final enKw = paras.firstWhere((p) => p.fullText.contains('knowledge graph'));
    expect(runText(enKw.runs.first), 'Keywords: ');
    expect(isBoldRun(enKw.runs.first), isTrue);
    expect(isBoldRun(enKw.runs[1]), isFalse);

    final prose = paras.firstWhere((p) => p.fullText.contains('Keywords are discussed'));
    expect(prose.runs.every((r) => !isBoldRun(r)), isTrue);
  });
}
