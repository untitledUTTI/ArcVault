import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:arcvault_mobile/core/cas_store.dart';
import 'package:arcvault_mobile/core/export_template_engine.dart';
import 'package:arcvault_mobile/core/ooxml_engine.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
