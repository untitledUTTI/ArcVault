import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:arcvault_mobile/core/ooxml_engine.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _buildZipBytes(Map<String, String> files, {Map<String, List<int>> binaryFiles = const {}}) {
  final archive = Archive();
  files.forEach((name, content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  binaryFiles.forEach((name, bytes) {
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('Phase 1 OOXML Verbatim Cover & Page/Section Breaks', () {
    test('preserves complex Word cover verbatim including root namespaces, media, cover table, and trailing sectPr', () {
      const logoPara =
          '<w:p><w:r><w:drawing><wp:inline><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic><pic:blipFill><a:blip r:embed="rIdLogo"/></pic:blipFill></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>';
      const titlePara =
          '<w:p><w:pPr><w:pStyle w:val="Title"/><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:rFonts w:eastAsia="黑体"/><w:sz w:val="44"/></w:rPr><w:t>某高校学位论文</w:t></w:r></w:p>';
      const coverTbl =
          '<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/></w:tblPr><w:tblGrid><w:gridCol w:w="3000"/><w:gridCol w:w="5000"/></w:tblGrid><w:tr><w:tc><w:p><w:r><w:t>作者：</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>李同学</w:t></w:r></w:p></w:tc></w:tr></w:tbl>';
      const coverEndPara =
          '<w:p><w:pPr><w:sectPr><w:type w:val="nextPage"/><w:titlePg/></w:sectPr></w:pPr><w:r><mc:AlternateContent><mc:Choice Requires="wps"><w:drawing><wp:anchor/></w:drawing></mc:Choice><mc:Fallback><w:pict><v:shape id="C1"><v:textbox><w:txbxContent><w:p><w:r><w:t>2026</w:t></w:r></w:p></w:txbxContent></v:textbox></v:shape></w:pict></mc:Fallback></mc:AlternateContent></w:r></w:p>';
      const trailingSectPr = '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr>';

      final bytes = _buildZipBytes(
        {
          '[Content_Types].xml':
              '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>',
          '_rels/.rels':
              '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>',
          'word/_rels/document.xml.rels':
              '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rIdLogo" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/logo.png"/></Relationships>',
          'word/document.xml': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" xmlns:v="urn:schemas-microsoft-com:vml" xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" mc:Ignorable="wps">
  <w:body>
    $logoPara
    $titlePara
    $coverTbl
    $coverEndPara
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>摘要</w:t></w:r></w:p>
    <w:p><w:r><w:t>正文第一段。</w:t></w:r></w:p>
    $trailingSectPr
  </w:body>
</w:document>''',
        },
        binaryFiles: {
          'word/media/logo.png': [137, 80, 78, 71, 13, 10, 26, 10],
        },
      );

      final bundle = OoxmlEngine.parseDocxBytes(bytes);
      expect(bundle.detectedCoverEndIndex, 4);

      final extracted = OoxmlEngine.extractBodyWithCoverIndex(
        bundle,
        bundle.detectedCoverEndIndex,
        EditorFormat.markdown,
      );
      expect(extracted.coverXmlNodes, [logoPara, titlePara, coverTbl, coverEndPara]);
      expect(extracted.text, isNot(contains('某高校学位论文')));

      final exported = OoxmlEngine.exportToDocx(
        baseDocxBase64: base64Encode(bytes),
        coverXmlNodes: extracted.coverXmlNodes,
        bodyText: extracted.text.replaceFirst('正文第一段。', '修订后正文第一段。'),
        format: EditorFormat.markdown,
        citationsSidecar: extracted.citationsSidecar,
        sectionBreaksSidecar: extracted.sectionBreaksSidecar,
        mode: 'clean',
      );

      final outArchive = ZipDecoder().decodeBytes(exported);
      expect(outArchive.findFile('word/media/logo.png'), isNotNull);
      final outDocXml = utf8.decode(outArchive.findFile('word/document.xml')!.content as List<int>);
      expect(outDocXml, contains('xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"'));
      expect(outDocXml, contains('xmlns:v="urn:schemas-microsoft-com:vml"'));
      expect(outDocXml, contains('mc:Ignorable="wps"'));
      expect(outDocXml, contains(logoPara));
      expect(outDocXml, contains(titlePara));
      expect(outDocXml, contains(coverTbl));
      expect(outDocXml, contains(coverEndPara));
      expect(outDocXml, contains(trailingSectPr));
      expect(outDocXml, contains('修订后正文第一段。'));
    });

    test('round-trips page breaks & section breaks across import, Markdown<->LaTeX, and export', () {
      const landscapeSectPr =
          '<w:sectPr><w:type w:val="nextPage"/><w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/></w:sectPr>';
      final bytes = _buildZipBytes({
        '[Content_Types].xml':
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>',
        '_rels/.rels':
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>',
        'word/document.xml': '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>节一内容</w:t></w:r></w:p>
    <w:p><w:r><w:br w:type="page"/></w:r></w:p>
    <w:p><w:pPr><w:pageBreakBefore/></w:pPr><w:r><w:t>分页前段落</w:t></w:r></w:p>
    <w:p><w:pPr><w:sectPr><w:type w:val="continuous"/></w:sectPr></w:pPr></w:p>
    <w:p><w:pPr>$landscapeSectPr</w:pPr><w:r><w:t>横版节段落</w:t></w:r></w:p>
    <w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr>
  </w:body>
</w:document>''',
      });

      final bundle = OoxmlEngine.parseDocxBytes(bytes);
      final extracted = OoxmlEngine.extractBodyWithCoverIndex(bundle, 0, EditorFormat.markdown);
      expect(extracted.text, contains('<!-- arc:page-break -->'));
      expect(extracted.text, contains('<!-- arc:section-break id="sec-1" type="continuous" -->'));
      expect(extracted.text, contains('<!-- arc:section-break id="sec-2" type="nextPage" -->'));
      expect(extracted.sectionBreaksSidecar.length, 2);

      final asTex = OoxmlEngine.markdownToLatex(extracted.text);
      expect(asTex, contains(r'\newpage'));
      expect(asTex, contains('% arc:section-break id="sec-1" type="continuous"'));
      final backToMd = OoxmlEngine.latexToMarkdown(asTex);
      expect(backToMd, contains('<!-- arc:page-break -->'));
      expect(backToMd, contains('<!-- arc:section-break id="sec-2" type="nextPage" -->'));

      final exported = OoxmlEngine.exportToDocx(
        baseDocxBase64: base64Encode(bytes),
        coverXmlNodes: const [],
        bodyText: '${extracted.text}\n\n<!-- arc:section-break type="evenPage" -->\n\n末段',
        format: EditorFormat.markdown,
        citationsSidecar: extracted.citationsSidecar,
        sectionBreaksSidecar: extracted.sectionBreaksSidecar,
        mode: 'clean',
      );
      final outArchive = ZipDecoder().decodeBytes(exported);
      final outDocXml = utf8.decode(outArchive.findFile('word/document.xml')!.content as List<int>);
      expect(RegExp('w:orient="landscape"').allMatches(outDocXml).length, 1);
      expect(outDocXml, contains('<w:type w:val="continuous"/>'));
      expect(outDocXml, contains('<w:type w:val="evenPage"/>'));
      expect(RegExp(r'<w:br w:type="page"/>').allMatches(outDocXml).length, 2);
    });

    test('ArchiveDocument & AppSettingsModel serialize sectionBreaksSidecar and lastExportDir cleanly', () {
      const doc = ArchiveDocument(
        id: 'd1',
        spaceId: 'sp_paper',
        title: 'Thesis',
        sourceExt: '.docx',
        sourceFileName: 'thesis.docx',
        backupFormat: BackupFormat.both,
        activeFormat: EditorFormat.markdown,
        markdownText: 'hello',
        latexText: 'hello',
        coverRule: CoverRule(documentId: 'd1', coverEndBlockIndex: 2, remember: true, coverBlockCount: 2),
        sectionBreaksSidecar: [
          DocxSectionBreakEntry(id: 'sec-1', breakType: 'continuous', sectPrXml: '<w:sectPr><w:type w:val="continuous"/></w:sectPr>'),
        ],
        updatedAt: '2026-12-01T00:00:00Z',
        createdAt: '2026-12-01T00:00:00Z',
        currentBranchId: 'br_1',
      );
      final restoredDoc = ArchiveDocument.fromJson(doc.toJson());
      expect(restoredDoc.sectionBreaksSidecar.length, 1);
      expect(restoredDoc.sectionBreaksSidecar.first.breakType, 'continuous');

      const settings = AppSettingsModel(lastExportDir: '/tmp/exports');
      final restoredSettings = AppSettingsModel.fromJson(settings.toJson());
      expect(restoredSettings.lastExportDir, '/tmp/exports');
      expect(restoredSettings.copyWith(clearLastExportDir: true).lastExportDir, isNull);
    });
  });
}
