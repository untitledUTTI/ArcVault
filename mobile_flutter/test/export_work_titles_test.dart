import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:arcvault_mobile/core/export_work_titles.dart';
import 'package:arcvault_mobile/core/ooxml_engine.dart';
import 'package:arcvault_mobile/core/table_quote_engine.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

Uint8List _buildMinimalBaseDocx() {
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
</Types>''');
  addStr('_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''');
  addStr('word/_rels/document.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''');
  addStr('word/styles.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
</w:styles>''');
  addStr('word/document.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body><w:p><w:r><w:t>Placeholder</w:t></w:r></w:p><w:sectPr/></w:body>
</w:document>''');
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

List<({String fullText, List<XmlElement> runs})> _inspectParagraphs(Uint8List docxBytes) {
  final arch = ZipDecoder().decodeBytes(docxBytes);
  final docXml = utf8.decode(
    arch.files.firstWhere((f) => f.name == 'word/document.xml').content as List<int>,
  );
  final dom = XmlDocument.parse(docXml);
  return dom.descendants.whereType<XmlElement>().where((e) => e.localName == 'p').map((p) {
    final runs = p.descendants.whereType<XmlElement>().where((e) => e.localName == 'r').toList();
    final fullText = runs
        .expand((r) => r.childElements.where((c) => c.localName == 't'))
        .map((t) => t.innerText)
        .join();
    return (fullText: fullText, runs: runs);
  }).toList();
}

void main() {
  test('detects Chinese/English book titles, respects GB/T 7714 & protected spans, and flags suspected items', () {
    final md = [
      '# 1 引言',
      '作者在资本论一书中剖析了价值形式，并参考了《道德经》和史记。',
      'As Kuhn argued in his book The Structure of Scientific Revolutions, paradigms shift.',
      'We used in vitro tests at Stanford University and “数字人文导论”.',
      '[1] 马克思. 资本论[M]. 北京: 人民出版社, 2004.',
    ].join('\n\n');

    final analysis = ExportWorkTitles.analyzeWorkTitles(
      bodyText: md,
      format: EditorFormat.markdown,
      paperLanguage: 'zh',
    );

    final recTexts = analysis.recommendedItems.map((e) => e.text).toList();
    expect(recTexts, contains('资本论'));
    expect(recTexts, contains('史记'));
    expect(recTexts, contains('The Structure of Scientific Revolutions'));
    expect(recTexts, isNot(contains('道德经')));
    expect(recTexts, isNot(contains('Stanford University')));
    expect(analysis.recommendedItems.any((e) => e.blockIndex == 4), isFalse);

    expect(
      analysis.suspectedItems.any((e) => e.text == '数字人文导论'),
      isTrue,
    );
    expect(
      analysis.suspectedItems.any((e) => e.text == 'in vitro'),
      isTrue,
    );
  });

  test('applies overrides, custom terms, cover exclusion, and inline italic/guillemet in Word/LaTeX/Markdown', () {
    final body = [
      '摘要',
      '关键词：科学哲学；社会学',
      'In his book The Structure of Scientific Revolutions, Kuhn cites 资本论一书 and Custom Treatise.',
    ].join('\n\n');

    final analysis = ExportWorkTitles.analyzeWorkTitles(
      bodyText: body,
      format: EditorFormat.markdown,
      paperLanguage: 'zh',
      customTerms: const [
        CustomWorkTitleTerm(text: 'Custom Treatise', style: 'italic'),
      ],
    );

    final mdOut = ExportWorkTitles.applyWorkTitlesToDocumentText(
      body,
      EditorFormat.markdown,
      analysis.effectiveDecisions,
    );
    expect(mdOut, contains('*The Structure of Scientific Revolutions*'));
    expect(mdOut, contains('《资本论》一书'));
    expect(mdOut, contains('*Custom Treatise*'));

    final texBlock = ExportWorkTitles.applyWorkTitlesToBlockText(
      'See Custom Treatise and “数字人文导论”.',
      EditorFormat.latex,
      const [
        WorkTitleExportDecision(
          blockIndex: 0,
          text: 'Custom Treatise',
          style: 'italic',
        ),
        WorkTitleExportDecision(
          blockIndex: 0,
          text: '数字人文导论',
          style: 'guillemet',
          replaceSurroundingQuotes: true,
        ),
      ],
    );
    expect(texBlock, r'See \textit{Custom Treatise} and 《数字人文导论》.');

    final baseBytes = _buildMinimalBaseDocx();
    final outBytes = OoxmlEngine.exportToDocx(
      baseDocxBase64: base64Encode(baseBytes),
      coverXmlNodes: const [
        '<w:p><w:r><w:t>Cover Title The Origin of Species 资本论</w:t></w:r></w:p>',
      ],
      bodyText: body,
      format: EditorFormat.markdown,
      citationsSidecar: const [],
      mode: 'clean',
      paperLanguage: ExportPaperLanguage.zh,
      workTitleDecisions: analysis.effectiveDecisions,
    );

    final paras = _inspectParagraphs(outBytes);
    bool isItalicRun(XmlElement run) => run.descendants
        .whereType<XmlElement>()
        .any((e) => e.localName == 'i' && (e.getAttribute('w:val') ?? '') != '0');
    bool isBoldRun(XmlElement run) => run.descendants
        .whereType<XmlElement>()
        .any((e) => e.localName == 'b' && (e.getAttribute('w:val') ?? '') != '0');
    String runText(XmlElement run) => run.childElements
        .where((e) => e.localName == 't')
        .map((e) => e.innerText)
        .join();

    final cover = paras.firstWhere((p) => p.fullText.contains('Cover Title'));
    expect(cover.fullText, 'Cover Title The Origin of Species 资本论');
    expect(cover.runs.every((r) => !isItalicRun(r)), isTrue);

    final kw = paras.firstWhere((p) => p.fullText.contains('科学哲学'));
    expect(runText(kw.runs.first), '关键词：');
    expect(isBoldRun(kw.runs.first), isTrue);

    final bodyPara = paras.firstWhere((p) => p.fullText.contains('Kuhn cites'));
    expect(bodyPara.fullText, contains('《资本论》一书'));
    final kuhnRun = bodyPara.runs.firstWhere(
      (r) => runText(r) == 'The Structure of Scientific Revolutions',
    );
    expect(isItalicRun(kuhnRun), isTrue);
    final customRun = bodyPara.runs.firstWhere(
      (r) => runText(r) == 'Custom Treatise',
    );
    expect(isItalicRun(customRun), isTrue);
  });

  test('parseAiWorkTitleResponse strips <think> tags and filters hallucinations', () {
    final blocks = [
      TableQuoteEngine.classifyEditedBlock(
        'We read The Myth of Sisyphus carefully.',
        EditorFormat.markdown,
      )!,
    ];
    final parsed = ExportWorkTitles.parseAiWorkTitleResponse(
      '''<think>internal</think>
      [
        {"blockIndex": 0, "text": "The Myth of Sisyphus", "style": "italic", "reason": "Book"},
        {"blockIndex": 0, "text": "Fake Title", "style": "italic"},
        {"blockIndex": 5, "text": "Out Of Range", "style": "italic"}
      ]''',
      blocks,
    );
    expect(parsed.length, 1);
    expect(parsed.first.text, 'The Myth of Sisyphus');
    expect(parsed.first.style, 'italic');
  });
}
