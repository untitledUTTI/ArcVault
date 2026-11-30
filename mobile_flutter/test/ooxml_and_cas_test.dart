import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arcvault_mobile/core/cas_store.dart';
import 'package:arcvault_mobile/core/diff_engine.dart';
import 'package:arcvault_mobile/core/ooxml_engine.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:xml/xml.dart';

void main() {
  group('OOXML & CAS Engine', () {
    test('builds sample docx, strips cover, extracts annotations, and exports back', () {
      final bytes = OoxmlEngine.buildSamplePaperDocx();
      final bundle = OoxmlEngine.parseDocxBytes(bytes);

      expect(bundle.detectedCoverEndIndex, greaterThan(0));
      expect(bundle.commentsMap.length, 3);
      expect(bundle.revisionsMap.length, 3);
      expect(bundle.citationsSidecar.length, 1);

      final extracted = OoxmlEngine.extractBodyWithCoverIndex(
        bundle,
        bundle.detectedCoverEndIndex,
        EditorFormat.markdown,
      );
      expect(extracted.coverXmlNodes.length, bundle.detectedCoverEndIndex);
      expect(extracted.annotations.length, 6);

      final exportedBytes = OoxmlEngine.exportToDocx(
        baseDocxBase64: base64Encode(bytes),
        coverXmlNodes: extracted.coverXmlNodes,
        bodyText: extracted.text,
        format: EditorFormat.markdown,
        citationsSidecar: extracted.citationsSidecar,
        mode: 'clean',
      );
      expect(exportedBytes.isNotEmpty, true);

      void assertDocxCompliant(List<int> docxBytes) {
        final archive = ZipDecoder().decodeBytes(docxBytes);
        final ctFile = archive.findFile('[Content_Types].xml');
        expect(ctFile, isNotNull);
        final ctXml = utf8.decode(ctFile!.content as List<int>);
        expect(ctXml, contains('xmlns="http://schemas.openxmlformats.org/package/2006/content-types"'));
        expect(ctXml, isNot(contains('package/2006/contenttypes"')));

        for (final f in archive.files) {
          if (f.isFile && (f.name.endsWith('.xml') || f.name.endsWith('.rels'))) {
            XmlDocument.parse(utf8.decode(f.content as List<int>));
          }
        }
        final docFile = archive.findFile('word/document.xml')!;
        final docXml = XmlDocument.parse(utf8.decode(docFile.content as List<int>));
        for (final tbl in docXml.descendants.whereType<XmlElement>().where((e) => e.localName == 'tbl')) {
          final childNames = tbl.childElements.map((e) => e.localName).toList();
          final tblPrIdx = childNames.indexOf('tblPr');
          final tblGridIdx = childNames.indexOf('tblGrid');
          final trIdx = childNames.indexOf('tr');
          expect(tblPrIdx, greaterThanOrEqualTo(0));
          expect(tblGridIdx, greaterThan(tblPrIdx));
          expect(trIdx, greaterThan(tblGridIdx));
        }
      }

      assertDocxCompliant(bytes);
      assertDocxCompliant(exportedBytes);

      final redlineBytes = OoxmlEngine.exportToDocx(
        baseDocxBase64: base64Encode(bytes),
        coverXmlNodes: extracted.coverXmlNodes,
        bodyText: extracted.text.replaceFirst('94.2%', '96.8%'),
        format: EditorFormat.markdown,
        citationsSidecar: extracted.citationsSidecar,
        mode: 'redline',
        baselineText: extracted.text,
      );
      assertDocxCompliant(redlineBytes);
      final redlineArchive = ZipDecoder().decodeBytes(redlineBytes);
      final redlineDocXml = utf8.decode(redlineArchive.findFile('word/document.xml')!.content as List<int>);
      expect(redlineDocXml, isNot(contains(OoxmlEngine.insertionAnchorToken)));

      // Verify legacy base docx with contenttypes typo gets auto-healed on export
      final legacyArchive = Archive();
      void addStr(String name, String text) {
        final b = utf8.encode(text);
        legacyArchive.addFile(ArchiveFile(name, b.length, b));
      }
      addStr(
        '[Content_Types].xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/contenttypes"><Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>',
      );
      addStr(
        '_rels/.rels',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>',
      );
      addStr(
        'word/document.xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>Hello</w:t></w:r></w:p><w:sectPr/></w:body></w:document>',
      );
      final legacyBytes = ZipEncoder().encode(legacyArchive);
      final healedBytes = OoxmlEngine.exportToDocx(
        baseDocxBase64: base64Encode(legacyBytes),
        coverXmlNodes: const [],
        bodyText: 'Updated text',
        format: EditorFormat.markdown,
        citationsSidecar: const [],
        mode: 'clean',
      );
      final healedCt = utf8.decode(ZipDecoder().decodeBytes(healedBytes).findFile('[Content_Types].xml')!.content as List<int>);
      expect(healedCt, contains('xmlns="http://schemas.openxmlformats.org/package/2006/content-types"'));
      expect(healedCt, contains('application/vnd.openxmlformats-package.relationships+xml'));
    });

    test('CAS deduplicates identical snapshots and extracts deleted darlings', () {
      final cas = CasObjectStore();
      const doc = ArchiveDocument(
        id: 'd1',
        spaceId: 'sp_paper',
        title: 'Test',
        sourceExt: '.md',
        sourceFileName: 'test.md',
        backupFormat: BackupFormat.both,
        activeFormat: EditorFormat.markdown,
        markdownText: '旧段落中有一段较长的废稿文字用于测试废稿墓地自动捕获能力。',
        latexText: '',
        coverRule: CoverRule(
          documentId: 'd1',
          coverEndBlockIndex: 0,
          remember: false,
          coverBlockCount: 0,
        ),
        updatedAt: '2026-11-26T00:00:00Z',
        createdAt: '2026-11-26T00:00:00Z',
        currentBranchId: 'b1',
      );
      final s1 = createDocumentSnapshot(
        cas: cas,
        doc: doc,
        label: 'v1',
        isMilestone: true,
        aiSummary: 'init',
      );
      expect(s1.snapshot, isNotNull);

      final dup = createDocumentSnapshot(
        cas: cas,
        doc: doc,
        latestSnapshot: s1.snapshot,
        label: 'v2',
        isMilestone: false,
        aiSummary: 'dup',
      );
      expect(dup.deduplicated, true);
      expect(dup.snapshot, isNull);

      final darlings = extractDeletedDarlings(
        documentId: 'd1',
        snapshotId: s1.snapshot!.id,
        oldText: doc.markdownText,
        newText: '精简后的新正文。',
      );
      expect(darlings.length, 1);
    });
  });
}
