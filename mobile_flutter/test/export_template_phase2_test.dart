import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:arcvault_mobile/core/cas_store.dart';
import 'package:arcvault_mobile/core/export_template_engine.dart';
import 'package:arcvault_mobile/core/ooxml_engine.dart';
import 'package:arcvault_mobile/core/table_quote_engine.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

Uint8List _buildSchoolTemplateDocx() {
  final archive = Archive();
  void addStr(String name, String s) {
    final b = utf8.encode(s);
    archive.addFile(ArchiveFile(name, b.length, b));
  }

  addStr('[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="png" ContentType="image/png"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
</Types>''');
  addStr('_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>
</Relationships>''');
  addStr('docProps/core.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <dc:title>学校模板</dc:title>
  <dc:creator>研究生院</dc:creator>
  <cp:revision>5</cp:revision>
  <dc:subject>学位论文</dc:subject>
</cp:coreProperties>''');
  addStr('word/_rels/document.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/logo.png"/>
</Relationships>''');
  archive.addFile(ArchiveFile('word/media/logo.png', 4, [1, 2, 3, 4]));
  addStr('word/styles.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:docDefaults>
    <w:rPrDefault><w:rPr><w:rFonts w:ascii="Times New Roman" w:eastAsia="宋体"/><w:sz w:val="24"/></w:rPr></w:rPrDefault>
  </w:docDefaults>
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:pPr><w:ind w:firstLine="480"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/></w:style>
  <w:style w:type="paragraph" w:styleId="SchoolH1"><w:name w:val="Heading 1"/><w:basedOn w:val="Normal"/><w:pPr><w:jc w:val="center"/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:rFonts w:eastAsia="黑体"/><w:b/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="QuoteStyle"><w:name w:val="Quote"/><w:basedOn w:val="Normal"/><w:pPr><w:ind w:left="720" w:firstLine="0"/></w:pPr></w:style>
</w:styles>''');
  addStr('word/document.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Title"/></w:pPr><w:r><w:t>模板自带封面</w:t></w:r></w:p>
    <w:p><w:r><w:br w:type="page"/></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="SchoolH1"/></w:pPr><w:r><w:t>第一章 绪论</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Normal"/></w:pPr><w:r><w:t>模板正文段落。</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="QuoteStyle"/></w:pPr><w:r><w:t>模板引文段落。</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>''');
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Uint8List _buildSourceDocxWithCollidingCover() {
  final archive = Archive();
  void addStr(String name, String s) {
    final b = utf8.encode(s);
    archive.addFile(ArchiveFile(name, b.length, b));
  }

  addStr('[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="png" ContentType="image/png"/>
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
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/logo.png"/>
</Relationships>''');
  archive.addFile(ArchiveFile('word/media/logo.png', 5, [9, 8, 7, 6, 5]));
  addStr('word/styles.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
  <w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Source Cover Title"/><w:rPr><w:color w:val="FF0000"/></w:rPr></w:style>
</w:styles>''');
  addStr('word/document.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Title"/></w:pPr><w:r><a:blip r:embed="rId2"/><w:t>原文档校徽封面</w:t></w:r></w:p>
    <w:p><w:r><w:br w:type="page"/></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>摘要</w:t></w:r></w:p>
    <w:p><w:r><w:t>正文第一段。</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>''');
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  test('inspects .docx template, migrates colliding source cover across packages, and applies core.xml', () {
    final tplBytes = _buildSchoolTemplateDocx();
    final srcBytes = _buildSourceDocxWithCollidingCover();

    final inspection = ExportTemplateEngine.inspectDocxForTemplate(tplBytes, sourceFileName: 'school.docx');
    expect(inspection.coreProperties.title, '学校模板');
    expect(inspection.coreProperties.creator, '研究生院');
    expect(inspection.initialAssignments['h1'], isNotNull);
    expect(inspection.initialAssignments['longQuote'], isNotNull);

    final cas = CasObjectStore();
    final tpl = ExportTemplateEngine.buildWordTemplateFromInspection(
      inspection: inspection,
      cas: cas,
      name: '校模板',
      coverEndBlockIndex: inspection.detectedCoverEndIndex,
      assignments: inspection.initialAssignments,
    );

    final srcBundle = OoxmlEngine.parseDocxBytes(srcBytes);
    final extracted = OoxmlEngine.extractBodyWithCoverIndex(
      srcBundle,
      srcBundle.detectedCoverEndIndex,
      EditorFormat.markdown,
    );

    final outBytes = OoxmlEngine.exportToDocx(
      baseDocxBase64: base64Encode(srcBytes),
      coverXmlNodes: extracted.coverXmlNodes,
      bodyText: '${extracted.text}\n\n> 这是一段长引用。',
      format: EditorFormat.markdown,
      citationsSidecar: extracted.citationsSidecar,
      mode: 'clean',
      title: '我的论文',
      exportTemplate: tpl,
      templateBaseDocxBytes: cas.getBytes(tpl.word!.baseDocxCasHash!),
      coverPolicy: ExportCoverPolicy.sourceCover,
      corePropertiesOverride: const DocxCoreProperties(creator: '李同学', revision: '9'),
    );

    final outArch = ZipDecoder().decodeBytes(outBytes);
    final docXml = utf8.decode(outArch.findFile('word/document.xml')!.content as List<int>);
    final relsXml = utf8.decode(outArch.findFile('word/_rels/document.xml.rels')!.content as List<int>);
    final stylesXml = utf8.decode(outArch.findFile('word/styles.xml')!.content as List<int>);
    final coreXml = utf8.decode(outArch.findFile('docProps/core.xml')!.content as List<int>);

    expect(docXml, contains('原文档校徽封面'));
    expect(docXml, isNot(contains('模板自带封面')));
    expect(docXml, contains('r:embed="rId3"'));
    expect(relsXml, contains('arc_cover_'));
    expect(docXml, contains('ArcCover_Title'));
    expect(stylesXml, contains('w:styleId="ArcCover_Title"'));
    expect(docXml, contains('w:val="SchoolH1"'));
    expect(docXml, contains('w:val="QuoteStyle"'));
    expect(coreXml, contains('<dc:creator>李同学</dc:creator>'));
    expect(coreXml, contains('<cp:revision>9</cp:revision>'));
    expect(coreXml, contains('<dc:subject>学位论文</dc:subject>'));
  });

  test('renders LaTeX single & .zip/.cls bundle and round-trips v2 CAS backup with TS wire compatibility', () {
    final zipArch = Archive();
    final clsBytes = utf8.encode(r'\ProvidesClass{thesis}');
    final mainBytes = utf8.encode('\\documentclass{thesis}\n\\begin{document}\n{{BODY}}\n\\end{document}');
    zipArch.addFile(ArchiveFile('thesis.cls', clsBytes.length, clsBytes));
    zipArch.addFile(ArchiveFile('main.tex', mainBytes.length, mainBytes));
    final zipBytes = Uint8List.fromList(ZipEncoder().encode(zipArch));

    final insp = ExportTemplateEngine.inspectLatexZipTemplate(zipBytes, sourceFileName: 'tpl.zip');
    expect(insp.entryTexPath, 'main.tex');
    expect(insp.clsFiles, ['thesis.cls']);

    final cas = CasObjectStore();
    final tpl = ExportTemplateEngine.buildLatexZipTemplateFromInspection(
      inspection: insp,
      cas: cas,
      name: 'LaTeX整包',
      entryTexPath: insp.entryTexPath,
      preambleTex: insp.entryTexContent,
    );

    final outZip = ExportTemplateEngine.exportLatexZipBundle(
      zipBytes: cas.getBytes(tpl.latex!.bundleZipCasHash!)!,
      entryTexPath: 'main.tex',
      bodyTex: r'\section{实验}',
    );
    final decoded = ZipDecoder().decodeBytes(outZip);
    expect(decoded.findFile('thesis.cls'), isNotNull);
    final outMain = utf8.decode(decoded.findFile('main.tex')!.content as List<int>);
    expect(outMain, contains(r'\section{实验}'));

    final state = PersistedWorkspaceState(
      savedAt: '2026-12-01T12:00:00.000Z',
      activeSpaceId: 'sp_paper',
      activeDocId: 'd1',
      documents: const [
        ArchiveDocument(
          id: 'd1',
          spaceId: 'sp_paper',
          title: 'Doc 1',
          sourceExt: '.md',
          sourceFileName: 'd1.md',
          backupFormat: BackupFormat.both,
          activeFormat: EditorFormat.markdown,
          markdownText: '# Hi',
          latexText: r'\section{Hi}',
          coverRule: CoverRule(documentId: 'd1', coverEndBlockIndex: 0, remember: false, coverBlockCount: 0),
          updatedAt: '2026-12-01T12:00:00.000Z',
          createdAt: '2026-12-01T12:00:00.000Z',
          currentBranchId: 'br1',
        ),
      ],
      branches: const [],
      snapshots: const [],
      darlings: const [],
      motivations: const [],
      linkedAssets: const [],
      writingActivity: const [],
      casObjects: cas.exportAll(),
      exportTemplates: [tpl],
    );

    final restored = PersistedWorkspaceState.tryParse(state.toRawJson());
    expect(restored, isNotNull);
    expect(restored!.version, 2);
    expect(restored.exportTemplates.length, 1);
    final restoredCas = CasObjectStore(restored.casObjects);
    expect(restoredCas.getBytes(restored.exportTemplates.first.latex!.bundleZipCasHash!)?.length, zipBytes.length);
  });

  test('auto-detects and applies zh/en abstract, keywords, and ref/ack roles without h6', () {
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
  <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="Heading 1"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="Heading6"><w:name w:val="Heading 6"/><w:pPr><w:outlineLvl w:val="5"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="ZhAbsTitleStyle"><w:name w:val="ZH Abstract Title"/><w:pPr><w:jc w:val="center"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="ZhAbsBodyStyle"><w:name w:val="ZH Abstract Body"/><w:pPr><w:ind w:firstLine="420"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="ZhAbsKwStyle"><w:name w:val="ZH Abstract Keywords"/><w:rPr><w:b/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="EnAbsTitleStyle"><w:name w:val="EN Abstract Title"/><w:pPr><w:jc w:val="center"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="EnAbsBodyStyle"><w:name w:val="EN Abstract Body"/></w:style>
  <w:style w:type="paragraph" w:styleId="EnAbsKwStyle"><w:name w:val="EN Abstract Keywords"/><w:rPr><w:b/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="RefAckTitleStyle"><w:name w:val="Ref Ack Title"/><w:pPr><w:jc w:val="center"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="RefBodyStyle"><w:name w:val="Reference Body"/><w:pPr><w:ind w:hanging="420"/></w:pPr></w:style>
</w:styles>''');
    addStr('word/document.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="ZhAbsTitleStyle"/></w:pPr><w:r><w:t>摘要</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="ZhAbsBodyStyle"/></w:pPr><w:r><w:t>中文摘要正文示例内容。</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="ZhAbsKwStyle"/></w:pPr><w:r><w:t>关键词：知识库；版本控制</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="EnAbsTitleStyle"/></w:pPr><w:r><w:t>Abstract</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="EnAbsBodyStyle"/></w:pPr><w:r><w:t>English abstract exemplar paragraph.</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="EnAbsKwStyle"/></w:pPr><w:r><w:t>Keywords: Archive; Versioning</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 引言</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Heading6"/></w:pPr><w:r><w:t>六级小节</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Normal"/></w:pPr><w:r><w:t>正文段落。</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="RefAckTitleStyle"/></w:pPr><w:r><w:t>参考文献</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="RefBodyStyle"/></w:pPr><w:r><w:t>[1] Author A. Title. 2026.</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>''');

    final tplBytes = Uint8List.fromList(ZipEncoder().encode(archive));
    final inspection = ExportTemplateEngine.inspectDocxForTemplate(tplBytes, sourceFileName: 'academic.docx');

    expect(inspection.initialAssignments['zhAbstractTitle'], isNotNull);
    expect(inspection.initialAssignments['zhAbstractBody'], isNotNull);
    expect(inspection.initialAssignments['zhAbstractKeywords'], isNotNull);
    expect(inspection.initialAssignments['enAbstractTitle'], isNotNull);
    expect(inspection.initialAssignments['enAbstractBody'], isNotNull);
    expect(inspection.initialAssignments['enAbstractKeywords'], isNotNull);
    expect(inspection.initialAssignments['refAckTitle'], isNotNull);
    expect(inspection.initialAssignments['refBody'], isNotNull);
    expect(inspection.initialAssignments['h1'], isNotNull);
    expect(inspection.initialAssignments.containsKey('h6'), isFalse);

    final cas = CasObjectStore();
    final tpl = ExportTemplateEngine.buildWordTemplateFromInspection(
      inspection: inspection,
      cas: cas,
      name: '学位论文模板',
      coverEndBlockIndex: inspection.detectedCoverEndIndex,
      assignments: inspection.initialAssignments,
    );
    expect(tpl.word!.roleStyles.containsKey('h6'), isFalse);

    final exported = OoxmlEngine.exportToDocx(
      coverXmlNodes: const [],
      bodyText: [
        '# 摘要',
        '',
        '本文设计并实现了局部无损学术写作系统。',
        '',
        '关键词：ArcVault；学术写作',
        '',
        '# Abstract',
        '',
        'This paper presents a localized lossless academic writing workbench.',
        '',
        'Keywords: ArcVault; Academic Writing',
        '',
        '# 第一章 绪论',
        '',
        '引言正文内容。',
        '',
        '# 参考文献',
        '',
        '[1] Knuth D E. TeXbook. 1984.',
        '',
        '# 致谢',
        '',
        '感谢所有审稿人。',
      ].join('\n'),
      format: EditorFormat.markdown,
      citationsSidecar: const [],
      mode: 'clean',
      exportTemplate: tpl,
      templateBaseDocxBytes: cas.getBytes(tpl.word!.baseDocxCasHash!),
    );

    final outArch = ZipDecoder().decodeBytes(exported);
    final outDocXml = utf8.decode(outArch.findFile('word/document.xml')!.content as List<int>);
    final outStylesXml = utf8.decode(outArch.findFile('word/styles.xml')!.content as List<int>);

    for (final styleId in const [
      'ZhAbsTitleStyle',
      'ZhAbsBodyStyle',
      'ZhAbsKwStyle',
      'EnAbsTitleStyle',
      'EnAbsBodyStyle',
      'EnAbsKwStyle',
      'RefAckTitleStyle',
      'RefBodyStyle',
    ]) {
      expect(outDocXml, contains('w:val="$styleId"'));
      expect(outStylesXml, contains('w:styleId="$styleId"'));
    }
    expect(outDocXml.contains('Heading6'), isFalse);
  });

  test('preserves reference automatic numbering and original styles on direct and templated export', () {
    Uint8List buildZip(Map<String, String> entries) {
      final arch = Archive();
      entries.forEach((k, v) {
        final bytes = utf8.encode(v);
        arch.addFile(ArchiveFile(k, bytes.length, bytes));
      });
      return Uint8List.fromList(ZipEncoder().encode(arch));
    }

    final srcBytes = buildZip({
      '[Content_Types].xml': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  <Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/>
</Types>''',
      '_rels/.rels': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''',
      'word/_rels/document.xml.rels': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/>
</Relationships>''',
      'word/styles.xml': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
  <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="Heading 1"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="SourceRefStyle">
    <w:name w:val="Source Ref Style"/>
    <w:pPr><w:ind w:left="420" w:hanging="420"/><w:numPr><w:ilvl w:val="0"/><w:numId w:val="7"/></w:numPr></w:pPr>
    <w:rPr><w:rFonts w:eastAsia="宋体" w:ascii="Times New Roman"/><w:sz w:val="21"/></w:rPr>
  </w:style>
</w:styles>''',
      'word/numbering.xml': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:abstractNum w:abstractNumId="0">
    <w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="[%1]"/></w:lvl>
  </w:abstractNum>
  <w:num w:numId="7"><w:abstractNumId w:val="0"/></w:num>
</w:numbering>''',
      'word/document.xml': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 正文</w:t></w:r></w:p>
    <w:p><w:r><w:t>正文段落。</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>参考文献</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="SourceRefStyle"/><w:numPr><w:ilvl w:val="0"/><w:numId w:val="7"/></w:numPr></w:pPr><w:r><w:t>Alice. </w:t></w:r><w:r><w:rPr><w:i/></w:rPr><w:t>SourceBook</w:t></w:r><w:r><w:t>. 2024.</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="SourceRefStyle"/><w:numPr><w:ilvl w:val="0"/><w:numId w:val="7"/></w:numPr></w:pPr><w:r><w:t>Bob. Original Second Entry. 2025.</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>''',
    });

    final srcBundle = OoxmlEngine.parseDocxBytes(srcBytes);
    final extracted = OoxmlEngine.extractBodyWithCoverIndex(
      srcBundle,
      srcBundle.detectedCoverEndIndex,
      EditorFormat.markdown,
    );
    final editedBody =
        '${extracted.text.replaceFirst('Bob. Original Second Entry. 2025.', 'Bob. Edited Second Entry. 2025.')}\n\nCarol. Newly Added Entry. 2026.';

    // 1. Direct export without template
    final directBytes = OoxmlEngine.exportToDocx(
      baseDocxBase64: base64Encode(srcBytes),
      coverXmlNodes: extracted.coverXmlNodes,
      bodyText: editedBody,
      format: EditorFormat.markdown,
      citationsSidecar: extracted.citationsSidecar,
      sectionBreaksSidecar: extracted.sectionBreaksSidecar,
      mode: 'clean',
    );
    final directArch = ZipDecoder().decodeBytes(directBytes);
    final directDocXml = utf8.decode(directArch.findFile('word/document.xml')!.content as List<int>);
    final directNumXml = utf8.decode(directArch.findFile('word/numbering.xml')!.content as List<int>);
    expect(directNumXml, contains('w:lvlText w:val="[%1]"'));
    expect(directDocXml, contains('w:val="SourceRefStyle"'));
    expect(directDocXml, contains('<w:i/>'));
    expect(RegExp(r'<w:numId w:val="7"\s*/>').allMatches(directDocXml).length, greaterThanOrEqualTo(3));

    // 2. Templated export where template also has numId=7 and TemplateRefBody
    final tplBytes = buildZip({
      '[Content_Types].xml': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  <Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/>
</Types>''',
      '_rels/.rels': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''',
      'word/_rels/document.xml.rels': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/>
</Relationships>''',
      'word/styles.xml': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
  <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="Heading 1"/></w:style>
  <w:style w:type="paragraph" w:styleId="TemplateRefBody"><w:name w:val="Reference Body"/><w:pPr><w:ind w:left="120"/></w:pPr></w:style>
</w:styles>''',
      'word/numbering.xml': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:abstractNum w:abstractNumId="0">
    <w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/><w:lvlText w:val="•"/></w:lvl>
  </w:abstractNum>
  <w:num w:numId="7"><w:abstractNumId w:val="0"/></w:num>
</w:numbering>''',
      'word/document.xml': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>参考文献</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="TemplateRefBody"/></w:pPr><w:r><w:t>Template Reference Sample</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>''',
    });

    final cas = CasObjectStore();
    final insp = ExportTemplateEngine.inspectDocxForTemplate(tplBytes, sourceFileName: 'tpl_num.docx');
    final tpl = ExportTemplateEngine.buildWordTemplateFromInspection(
      inspection: insp,
      cas: cas,
      name: '带冲突编号模板',
      coverEndBlockIndex: insp.detectedCoverEndIndex,
      assignments: insp.initialAssignments,
    );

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
    );
    final outArch = ZipDecoder().decodeBytes(outBytes);
    final outDocXml = utf8.decode(outArch.findFile('word/document.xml')!.content as List<int>);
    final outStylesXml = utf8.decode(outArch.findFile('word/styles.xml')!.content as List<int>);
    final outNumXml = utf8.decode(outArch.findFile('word/numbering.xml')!.content as List<int>);

    expect(outDocXml, contains('w:val="SourceRefStyle"'));
    expect(outStylesXml, contains('w:styleId="SourceRefStyle"'));
    expect(outDocXml, contains('<w:i/>'));
    expect(outDocXml.contains('w:val="TemplateRefBody"'), isFalse);
    expect(outNumXml, contains('w:lvlText w:val="[%1]"'));
    expect(outNumXml, contains('w:numId="8"'));
    expect(outNumXml.lastIndexOf('<w:abstractNum '), lessThan(outNumXml.indexOf('<w:num ')));
    expect(RegExp(r'<w:numId w:val="8"\s*/>').allMatches(outDocXml).length, greaterThanOrEqualTo(3));
  });

  test('serializes and parses self-contained template backup files including CAS blobs', () {
    final zipBytes = Uint8List.fromList([1, 2, 3, 4]);
    final cas = CasObjectStore();
    final put = cas.putBytes(zipBytes);
    const now = '2026-12-02T00:00:00.000Z';
    final tpl = ExportTemplate(
      id: 'tpl_share_1',
      name: '可分享 LaTeX 模板',
      kind: 'latex',
      createdAt: now,
      updatedAt: now,
      latex: LatexTemplateConfig(
        mode: 'zip-bundle',
        preambleTex: r'\documentclass{article}\begin{document}{{BODY}}\end{document}',
        entryTexPath: 'main.tex',
        bundleZipCasHash: put.hash,
      ),
    );

    final raw = ExportTemplateEngine.serializeTemplateBackup([tpl], cas);
    final parsed = ExportTemplateEngine.parseTemplateBackup(raw);
    expect(parsed, isNotNull);
    expect(parsed!.templates.length, 1);
    expect(parsed.templates.first.name, '可分享 LaTeX 模板');
    expect(parsed.templates.first.isBuiltin, isFalse);
    expect(parsed.casObjects[put.hash], cas.get(put.hash));

    expect(ExportTemplateEngine.parseTemplateBackup('invalid'), isNull);
    expect(ExportTemplateEngine.parseTemplateBackup('{"foo":"bar"}'), isNull);
  });

  test('does not insert extra blank paragraphs before Contents, Abstract, Bibliography, or Acknowledgements on export and maps Contents/目录 to refAckTitle', () {
    const md = '''# 摘要

中文摘要正文。

# Abstract

English abstract body.

# Contents

<!-- arc:toc id="toc-1" -->

# 1 Introduction

Main body text.

# Bibliography

[1] Author A. Paper. 2025.

# Acknowledgements

Thanks to all.''';

    final roles = ExportTemplateEngine.resolveExportSemanticRoles(const [
      ParsedEditBlock(kind: 'heading', raw: '# Contents', trimmed: '# Contents', content: 'Contents', headingLevel: 1),
      ParsedEditBlock(kind: 'toc', raw: '<!-- arc:toc id="toc-1" -->', trimmed: '<!-- arc:toc id="toc-1" -->', content: ''),
      ParsedEditBlock(kind: 'heading', raw: '# Bibliography', trimmed: '# Bibliography', content: 'Bibliography', headingLevel: 1),
      ParsedEditBlock(kind: 'paragraph', raw: 'Ref entry', trimmed: 'Ref entry', content: 'Ref entry'),
      ParsedEditBlock(kind: 'heading', raw: '# Acknowledgements', trimmed: '# Acknowledgements', content: 'Acknowledgements', headingLevel: 1),
      ParsedEditBlock(kind: 'paragraph', raw: 'Thanks', trimmed: 'Thanks', content: 'Thanks'),
    ]);
    expect(roles[0], 'refAckTitle');
    expect(roles[2], 'refAckTitle');
    expect(roles[4], 'refAckTitle');

    final exported = OoxmlEngine.exportToDocx(
      coverXmlNodes: const [],
      bodyText: md,
      format: EditorFormat.markdown,
      citationsSidecar: const [],
      mode: 'clean',
      title: 'No Blank Before Titles',
      author: 'ArcVault',
    );
    final outArch = ZipDecoder().decodeBytes(exported);
    final outDocXml = utf8.decode(outArch.findFile('word/document.xml')!.content as List<int>);
    final doc = XmlDocument.parse(outDocXml);
    final body = doc.descendants.whereType<XmlElement>().firstWhere((e) => e.localName == 'body');
    final texts = body.childElements
        .where((e) => e.localName == 'p')
        .map((p) => p.descendants
            .whereType<XmlElement>()
            .where((e) => e.localName == 't')
            .map((e) => e.innerText)
            .join()
            .trim())
        .toList();

    for (final title in ['Abstract', 'Contents', 'Bibliography', 'Acknowledgements']) {
      final idx = texts.indexOf(title);
      expect(idx, greaterThan(0));
      expect(texts[idx - 1], isNotEmpty);
    }
  });
}
