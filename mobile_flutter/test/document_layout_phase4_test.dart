import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:arcvault_mobile/core/document_layout_engine.dart';
import 'package:arcvault_mobile/core/export_template_engine.dart';
import 'package:arcvault_mobile/core/ooxml_engine.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:flutter_test/flutter_test.dart';

void _assertEcmaSectPrChildOrder(String sectPrXml) {
  const orderedTags = [
    'w:headerReference',
    'w:footerReference',
    'w:type',
    'w:pgSz',
    'w:pgMar',
    'w:pgNumType',
    'w:cols',
    'w:titlePg',
    'w:docGrid',
  ];
  var lastIndex = -1;
  for (final tag in orderedTags) {
    final idx = sectPrXml.indexOf('<$tag');
    if (idx != -1) {
      expect(idx, greaterThan(lastIndex));
      lastIndex = idx;
    }
  }
}

DocumentLayoutSidecar _buildSampleSidecar() {
  final sec0 = DocumentLayoutEngine.createDefaultSectionConfig(
    id: DocumentLayoutEngine.defaultSectionId,
  ).copyWith(
    orientation: 'portrait',
    paperSize: 'A4',
    headerDefault: const HeaderFooterSlotConfig(
      center: '{TITLE}',
      showRule: true,
    ),
    footerDefault: const HeaderFooterSlotConfig(
      center: '{PAGE}',
      showRule: false,
    ),
    pageNumber: const PageNumberConfig(
      enabled: true,
      format: 'lowerRoman',
      restartNumbering: true,
      startAt: 1,
      position: 'footer-center',
      template: '{PAGE}',
    ),
    customized: true,
  );

  final sec1 = DocumentLayoutEngine.createDefaultSectionConfig(
    id: 'sec-landscape',
    breakType: 'nextPage',
  ).copyWith(
    orientation: 'landscape',
    paperSize: 'A4',
    marginsMm: const PageMarginsMm(
      top: 20,
      bottom: 20,
      left: 25,
      right: 25,
      header: 12,
      footer: 14,
    ),
    linkToPrevious: false,
    differentFirstPage: true,
    differentOddEven: true,
    headerDefault: const HeaderFooterSlotConfig(
      left: 'Chapter Header',
      right: 'Page {PAGE} / {NUMPAGES}',
      showRule: true,
    ),
    headerFirst: const HeaderFooterSlotConfig(showRule: false),
    headerEven: const HeaderFooterSlotConfig(
      left: 'Even Side',
      center: '{TITLE}',
      showRule: true,
    ),
    footerDefault: const HeaderFooterSlotConfig(
      center: '- {PAGE} -',
      showRule: true,
    ),
    footerFirst: const HeaderFooterSlotConfig(
      center: 'First {PAGE}',
      showRule: false,
    ),
    footerEven: const HeaderFooterSlotConfig(
      left: 'Even Footer {PAGE}',
      showRule: false,
    ),
    pageNumber: const PageNumberConfig(
      enabled: true,
      format: 'decimal',
      restartNumbering: true,
      startAt: 1,
      position: 'footer-center',
      template: '- {PAGE} -',
    ),
    customized: true,
  );

  final sec2 = DocumentLayoutEngine.createDefaultSectionConfig(
    id: 'sec-linked',
    breakType: 'continuous',
  ).copyWith(
    linkToPrevious: true,
    orientation: 'portrait',
    paperSize: 'A4',
    customized: true,
  );

  final toc = DocumentLayoutEngine.createDefaultTocConfig(
    id: 'toc-1',
    isZh: true,
  ).copyWith(
    title: '目录',
    minLevel: 1,
    maxLevel: 3,
    showPageNumbers: true,
    hyperlinks: true,
  );

  return DocumentLayoutSidecar(
    sections: [sec0, sec1, sec2],
    tocBlocks: [toc],
  );
}

void main() {
  test('anchor parsing, scanning, mutation, and Markdown <-> LaTeX round-trip', () {
    const md = '''<!-- arc:toc id="toc-1" -->

# 第一章 绪论

正文前段。

<!-- arc:page-break -->

分页后正文。

<!-- arc:section-break id="sec-landscape" type="nextPage" -->

## 宽表附录''';

    final anchors = DocumentLayoutEngine.scanDocumentStructureAnchors(md);
    expect(anchors.map((a) => a.kind).toList(), ['toc', 'page-break', 'section-break']);
    expect(anchors[0].id, 'toc-1');
    expect(anchors[2].id, 'sec-landscape');
    expect(anchors[2].breakType, 'nextPage');

    final tex = OoxmlEngine.markdownToLatex(md);
    expect(tex, contains('% arc:toc id="toc-1"'));
    expect(tex, contains(r'\newpage'));
    expect(tex, contains('% arc:section-break id="sec-landscape" type="nextPage"'));

    final backMd = OoxmlEngine.latexToMarkdown(tex);
    expect(backMd, contains('<!-- arc:toc id="toc-1" -->'));
    expect(backMd, contains('<!-- arc:page-break -->'));
    expect(backMd, contains('<!-- arc:section-break id="sec-landscape" type="nextPage" -->'));

    final updated = DocumentLayoutEngine.updateSectionBreakAnchorType(
      md,
      'sec-landscape',
      'oddPage',
      EditorFormat.markdown,
    );
    expect(updated, contains('<!-- arc:section-break id="sec-landscape" type="oddPage" -->'));

    final removed = DocumentLayoutEngine.removeAnchorFromText(
      md,
      anchors[1].fromOffset,
      anchors[1].toOffset,
    );
    expect(removed.contains('arc:page-break'), isFalse);

    final ensured = DocumentLayoutEngine.ensureDocumentLayoutSidecar(null, md, isZh: true);
    expect(
      ensured.sections.map((s) => s.id).toList(),
      [DocumentLayoutEngine.defaultSectionId, 'sec-landscape'],
    );
    expect(ensured.tocBlocks.map((t) => t.id).toList(), ['toc-1']);
  });

  test('exports multi-section DOCX with cover isolation, custom headers/footers, fields, TOC, settings.xml and round-trips', () {
    const bodyMd = '''<!-- arc:toc id="toc-1" -->

# 第一章 引言

第一部分正文内容。

<!-- arc:page-break -->

翻页后的正文内容。

<!-- arc:section-break id="sec-landscape" type="nextPage" -->

## 横向附表章节

横向页面正文内容。

<!-- arc:section-break id="sec-linked" type="continuous" -->

连续分节继承页眉页脚正文。''';

    final sidecar = _buildSampleSidecar();
    final bytes = OoxmlEngine.exportToDocx(
      coverXmlNodes: const [
        '<w:p><w:r><w:t>ArcVault Research Cover</w:t></w:r></w:p>',
      ],
      bodyText: bodyMd,
      format: EditorFormat.markdown,
      citationsSidecar: const [],
      layoutSidecar: sidecar,
      mode: 'clean',
      title: 'Graduation Thesis',
      author: 'ArcVault',
    );

    final archive = ZipDecoder().decodeBytes(bytes);
    String readZipText(String name) {
      final f = archive.findFile(name);
      expect(f, isNotNull, reason: 'Missing $name');
      return utf8.decode(f!.content as List<int>);
    }

    final docXml = readZipText('word/document.xml');
    final settingsXml = readZipText('word/settings.xml');
    final relsXml = readZipText('word/_rels/document.xml.rels');
    final contentTypesXml = readZipText('[Content_Types].xml');

    expect(settingsXml, contains('<w:updateFields w:val="true"/>'));
    expect(settingsXml, contains('<w:evenAndOddHeaders/>'));

    expect(docXml, contains('TOC \\o &quot;1-3&quot; \\h \\z \\u'));
    expect(docXml, contains('<w:br w:type="page"/>'));

    final sectMatches = RegExp(r'<w:sectPr\b[^>]*>[\s\S]*?</w:sectPr>')
        .allMatches(docXml)
        .map((m) => m.group(0)!)
        .toList();
    expect(sectMatches.length, 4);
    for (final sp in sectMatches) {
      _assertEcmaSectPrChildOrder(sp);
    }

    expect(sectMatches[1], contains('w:fmt="lowerRoman"'));
    expect(sectMatches[2], contains('w:orient="landscape"'));
    expect(sectMatches[2], contains('<w:titlePg/>'));
    expect(sectMatches[2], contains('w:fmt="decimal"'));
    expect(sectMatches[2], contains('w:start="1"'));
    expect(sectMatches[2], contains('w:type="first"'));
    expect(sectMatches[2], contains('w:type="even"'));

    expect(sectMatches[3].contains('<w:headerReference'), isFalse);
    expect(sectMatches[3].contains('<w:footerReference'), isFalse);
    expect(sectMatches[3], contains('<w:type w:val="continuous"/>'));

    final hdrFtrXml = archive.files
        .where((f) => RegExp(r'^word/arc_(?:header|footer)_\d+_(?:default|first|even)\.xml$').hasMatch(f.name))
        .map((f) => utf8.decode(f.content as List<int>))
        .join('\n');
    expect(hdrFtrXml, contains('<w:instrText xml:space="preserve"> PAGE </w:instrText>'));
    expect(hdrFtrXml, contains('<w:instrText xml:space="preserve"> NUMPAGES </w:instrText>'));
    expect(hdrFtrXml, contains('Graduation Thesis'));
    expect(relsXml, contains('relationships/header'));
    expect(relsXml, contains('relationships/footer'));
    expect(contentTypesXml, contains('wordprocessingml.header+xml'));
    expect(contentTypesXml, contains('wordprocessingml.footer+xml'));

    final bundle = OoxmlEngine.parseDocxBytes(bytes);
    expect(bundle.detectedCoverEndIndex, 2);
    final extracted = OoxmlEngine.extractBodyWithCoverIndex(
      bundle,
      bundle.detectedCoverEndIndex,
      EditorFormat.markdown,
    );
    expect(extracted.text, contains('<!-- arc:toc id="toc-1"'));
    expect(extracted.text, contains('<!-- arc:page-break -->'));
    expect(extracted.layoutSidecar, isNotNull);
    final reSections = extracted.layoutSidecar!.sections;
    expect(reSections.length, greaterThanOrEqualTo(2));
    expect(reSections.any((s) => s.orientation == 'landscape'), isTrue);
    expect(reSections.any((s) => s.differentFirstPage && s.differentOddEven), isTrue);
    expect(reSections.first.headerDefault.center, contains('Graduation Thesis'));
    expect(reSections.any((s) => s.footerDefault.center.contains('{PAGE}')), isTrue);
  });

  test('applies LaTeX layout commands and auto-injects required packages in single-file & zip exports', () {
    const bodyTex = '''% arc:toc id="toc-1"

\\section{Introduction}
\\newpage
% arc:section-break id="sec-landscape" type="nextPage"
\\section{Wide Table}''';

    final sidecar = _buildSampleSidecar();
    final layoutRes = DocumentLayoutEngine.applyDocumentLayoutToLatex(
      bodyTex,
      sidecar,
      title: 'My Paper',
    );

    expect(layoutRes.bodyTex, contains(r'\tableofcontents'));
    expect(layoutRes.bodyTex, contains(r'\newpage'));
    expect(layoutRes.bodyTex, contains(r'\newgeometry{'));
    expect(layoutRes.bodyTex, contains(r'\fancyhead'));
    expect(layoutRes.bodyTex, contains(r'\begin{landscape}'));
    expect(layoutRes.bodyTex, contains(r'\end{landscape}'));
    expect(layoutRes.requiredPackages, containsAll(['geometry', 'fancyhdr', 'pdflscape', 'lastpage']));

    const tpl = '\\documentclass{article}\n\\title{{{TITLE}}}\n\\begin{document}\n{{BODY}}\n\\end{document}\n';
    final rendered = ExportTemplateEngine.renderLatexWithSingleTemplate(
      tpl,
      layoutRes.bodyTex,
      title: 'My Paper',
      requiredPackages: layoutRes.requiredPackages,
    );
    expect(rendered, contains(r'\usepackage{geometry}'));
    expect(rendered, contains(r'\usepackage{fancyhdr}'));
    expect(rendered, contains(r'\usepackage{pdflscape}'));
    expect(rendered, contains(r'\usepackage{lastpage}'));

    final srcArchive = Archive();
    final tplBytes = utf8.encode(tpl);
    srcArchive.addFile(ArchiveFile('main.tex', tplBytes.length, tplBytes));
    final zipBytes = Uint8List.fromList(ZipEncoder().encode(srcArchive));
    final outZipBytes = ExportTemplateEngine.exportLatexZipBundle(
      zipBytes: zipBytes,
      entryTexPath: 'main.tex',
      bodyTex: layoutRes.bodyTex,
      title: 'My Paper',
      requiredPackages: layoutRes.requiredPackages,
    );
    final outArchive = ZipDecoder().decodeBytes(outZipBytes);
    final entryFile = outArchive.findFile('main.tex')!;
    final entryText = utf8.decode(entryFile.content as List<int>);
    expect(entryText, contains(r'\usepackage{pdflscape}'));
    expect(entryText, contains(r'\tableofcontents'));
  });

  test('round-trips DocumentLayoutSidecar in ArchiveDocument and PersistedWorkspaceState JSON', () {
    final sidecar = _buildSampleSidecar();
    final doc = ArchiveDocument(
      id: 'doc-p4',
      spaceId: 'space-paper',
      title: 'Layout Persistence Doc',
      sourceExt: '.md',
      sourceFileName: 'layout.md',
      backupFormat: BackupFormat.both,
      activeFormat: EditorFormat.markdown,
      markdownText: '<!-- arc:toc id="toc-1" -->\n\n# Intro',
      latexText: '% arc:toc id="toc-1"\n\n\\section{Intro}',
      coverRule: const CoverRule(
        documentId: 'doc-p4',
        coverEndBlockIndex: 0,
        remember: false,
        coverBlockCount: 0,
      ),
      layoutSidecar: sidecar,
      updatedAt: '2026-12-01T10:00:00.000Z',
      createdAt: '2026-12-01T10:00:00.000Z',
      currentBranchId: 'branch-main',
    );

    final state = PersistedWorkspaceState(
      savedAt: '2026-12-01T10:00:00.000Z',
      activeSpaceId: 'space-paper',
      activeDocId: 'doc-p4',
      documents: [doc],
      branches: const [],
      snapshots: const [],
      darlings: const [],
      motivations: const [],
      linkedAssets: const [],
      writingActivity: const [],
      casObjects: const {},
    );

    final restored = PersistedWorkspaceState.tryParse(state.toRawJson());
    expect(restored, isNotNull);
    final restoredLayout = restored!.documents.first.layoutSidecar;
    expect(restoredLayout?.sections.length, 3);
    expect(restoredLayout?.sections[1].orientation, 'landscape');
    expect(restoredLayout?.sections[1].differentFirstPage, isTrue);
    expect(restoredLayout?.tocBlocks.first.title, '目录');
  });

  test('detects Chinese Abstract heading as cover split boundary and preserves multi-paragraph auto TOC without adding title', () {
    final arch = Archive();
    const ct =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="xml" ContentType="application/xml"/><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>';
    const rels =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>';
    const docXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>某某大学硕士学位论文</w:t></w:r></w:p>
    <w:p><w:r><w:br w:type="page"/></w:r></w:p>
    <w:p><w:r><w:t>原创性声明</w:t></w:r></w:p>
    <w:p><w:r><w:br w:type="page"/></w:r></w:p>
    <w:p><w:r><w:t>摘 要</w:t></w:r></w:p>
    <w:p><w:r><w:t>本文研究了多模态检索。</w:t></w:r></w:p>
    <w:p><w:r><w:t>目录</w:t></w:r></w:p>
    <w:p>
      <w:r><w:fldChar w:fldCharType="begin"/></w:r>
      <w:r><w:instrText xml:space="preserve"> TOC \\o "1-3" \\h \\z \\u </w:instrText></w:r>
      <w:r><w:fldChar w:fldCharType="separate"/></w:r>
      <w:r><w:t>1 引言 1</w:t></w:r>
    </w:p>
    <w:p><w:pPr><w:pStyle w:val="TOC1"/></w:pPr><w:r><w:t>2 相关工作 3</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 引言</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>''';
    arch.addFile(ArchiveFile('[Content_Types].xml', utf8.encode(ct).length, utf8.encode(ct)));
    arch.addFile(ArchiveFile('_rels/.rels', utf8.encode(rels).length, utf8.encode(rels)));
    arch.addFile(ArchiveFile('word/document.xml', utf8.encode(docXml).length, utf8.encode(docXml)));
    final bytes = Uint8List.fromList(ZipEncoder().encode(arch));

    final bundle = OoxmlEngine.parseDocxBytes(bytes);
    expect(bundle.detectedCoverEndIndex, 4);

    final extracted = OoxmlEngine.extractBodyWithCoverIndex(
      bundle,
      bundle.detectedCoverEndIndex,
      EditorFormat.markdown,
    );
    expect(extracted.text, contains('摘 要'));
    expect(extracted.text, contains('<!-- arc:toc id="toc-1" -->'));
    expect(extracted.text, isNot(contains('2 相关工作 3')));
    expect(extracted.layoutSidecar?.tocBlocks.length, 1);
    expect(extracted.layoutSidecar?.tocBlocks.first.title, '');

    final exported = OoxmlEngine.exportToDocx(
      coverXmlNodes: extracted.coverXmlNodes,
      bodyText: extracted.text,
      format: EditorFormat.markdown,
      citationsSidecar: const [],
      layoutSidecar: extracted.layoutSidecar,
      mode: 'clean',
      title: 'TOC',
      author: 'ArcVault',
    );
    final outArch = ZipDecoder().decodeBytes(exported);
    final outDocXml = utf8.decode(outArch.findFile('word/document.xml')!.content as List<int>);
    expect(outDocXml, contains('TOC \\o &quot;1-3&quot;'));
    expect(outDocXml, isNot(contains('<w:pStyle w:val="TOCHeading"/>')));
  });

  test('imports Word/WPS nested PAGEREF/HYPERLINK multi-paragraph TOCs and static TOC1..9 blocks as automatic TOC without leaking entry text', () {
    const ct = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>''';
    const rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''';
    const docXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>目录</w:t></w:r></w:p>
    <w:p>
      <w:pPr><w:pStyle w:val="TOC1"/></w:pPr>
      <w:r><w:fldChar w:fldCharType="begin"/></w:r>
      <w:r><w:instrText xml:space="preserve"> TOC </w:instrText></w:r>
      <w:r><w:instrText xml:space="preserve">\\o "1-3" \\h \\z \\u </w:instrText></w:r>
      <w:r><w:fldChar w:fldCharType="separate"/></w:r>
      <w:hyperlink w:anchor="_Toc101">
        <w:r><w:t>1 引言</w:t></w:r>
        <w:r><w:tab/></w:r>
        <w:r><w:fldChar w:fldCharType="begin"/></w:r>
        <w:r><w:instrText xml:space="preserve"> PAGEREF _Toc101 \\h </w:instrText></w:r>
        <w:r><w:fldChar w:fldCharType="separate"/></w:r>
        <w:r><w:t>1</w:t></w:r>
        <w:r><w:fldChar w:fldCharType="end"/></w:r>
      </w:hyperlink>
    </w:p>
    <w:p>
      <w:pPr><w:pStyle w:val="TOC2"/></w:pPr>
      <w:hyperlink w:anchor="_Toc102">
        <w:r><w:t>1.1 研究背景</w:t></w:r>
        <w:r><w:tab/></w:r>
        <w:r><w:fldChar w:fldCharType="begin"/></w:r>
        <w:r><w:instrText xml:space="preserve"> PAGEREF _Toc102 \\h </w:instrText></w:r>
        <w:r><w:fldChar w:fldCharType="separate"/></w:r>
        <w:r><w:t>2</w:t></w:r>
        <w:r><w:fldChar w:fldCharType="end"/></w:r>
      </w:hyperlink>
      <w:r><w:fldChar w:fldCharType="end"/></w:r>
    </w:p>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 引言</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr><w:r><w:t>1.1 研究背景</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>''';

    final arch = Archive()
      ..addFile(ArchiveFile('[Content_Types].xml', utf8.encode(ct).length, utf8.encode(ct)))
      ..addFile(ArchiveFile('_rels/.rels', utf8.encode(rels).length, utf8.encode(rels)))
      ..addFile(ArchiveFile('word/document.xml', utf8.encode(docXml).length, utf8.encode(docXml)));
    final bytes = Uint8List.fromList(ZipEncoder().encode(arch));

    final bundle = OoxmlEngine.parseDocxBytes(bytes);
    final extracted = OoxmlEngine.extractBodyWithCoverIndex(
      bundle,
      bundle.detectedCoverEndIndex,
      EditorFormat.markdown,
    );
    expect(extracted.text, contains('<!-- arc:toc id="toc-1" -->'));
    expect(extracted.text, contains('# 1 引言'));
    expect(extracted.text, contains('## 1.1 研究背景'));
    expect(extracted.text, isNot(contains('PAGEREF')));
    expect(extracted.text, isNot(contains('1.1 研究背景\t2')));
    expect(extracted.citationsSidecar, isEmpty);
    expect(extracted.layoutSidecar?.tocBlocks.length, 1);
    final toc = extracted.layoutSidecar!.tocBlocks.first;
    expect(toc.id, 'toc-1');
    expect(toc.minLevel, 1);
    expect(toc.maxLevel, 3);
    expect(toc.showPageNumbers, isTrue);
    expect(toc.hyperlinks, isTrue);

    // Static TOC1/TOC2 paragraphs without TOC field code
    const staticDocXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="TOC1"/></w:pPr><w:r><w:t>1 引言\t1</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="TOC2"/></w:pPr><w:r><w:t>1.1 背景\t2</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 引言</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>''';
    final staticArch = Archive()
      ..addFile(ArchiveFile('[Content_Types].xml', utf8.encode(ct).length, utf8.encode(ct)))
      ..addFile(ArchiveFile('_rels/.rels', utf8.encode(rels).length, utf8.encode(rels)))
      ..addFile(ArchiveFile('word/document.xml', utf8.encode(staticDocXml).length, utf8.encode(staticDocXml)));
    final staticBundle = OoxmlEngine.parseDocxBytes(Uint8List.fromList(ZipEncoder().encode(staticArch)));
    final staticExtracted = OoxmlEngine.extractBodyWithCoverIndex(
      staticBundle,
      staticBundle.detectedCoverEndIndex,
      EditorFormat.markdown,
    );
    expect(staticExtracted.text, contains('<!-- arc:toc id="toc-1" -->'));
    expect(staticExtracted.text, isNot(contains('1.1 背景')));
    expect(staticExtracted.layoutSidecar?.tocBlocks.length, 1);
  });
}
