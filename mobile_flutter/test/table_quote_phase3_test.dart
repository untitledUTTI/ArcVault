import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arcvault_mobile/core/ooxml_engine.dart';
import 'package:arcvault_mobile/core/table_quote_engine.dart';
import 'package:arcvault_mobile/models/archive_models.dart';

Uint8List _buildRichDocx() {
  final arch = Archive();
  void add(String path, String text) {
    final b = utf8.encode(text);
    arch.addFile(ArchiveFile(path, b.length, b));
  }

  add(
    '[Content_Types].xml',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>''',
  );
  add(
    '_rels/.rels',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''',
  );
  add(
    'word/_rels/document.xml.rels',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''',
  );
  add(
    'word/styles.xml',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
  <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="ThesisQuote">
    <w:name w:val="Block Quotation"/>
    <w:basedOn w:val="Normal"/>
    <w:pPr><w:pBdr><w:left w:val="single" w:sz="16" w:space="8" w:color="3B82F6"/></w:pBdr><w:shd w:val="clear" w:color="auto" w:fill="F1F5F9"/><w:ind w:left="720" w:right="360"/></w:pPr>
    <w:rPr><w:rFonts w:ascii="Georgia" w:eastAsia="仿宋"/><w:i/><w:color w:val="1E293B"/><w:sz w:val="20"/></w:rPr>
  </w:style>
  <w:style w:type="table" w:styleId="SchoolThreeLine">
    <w:name w:val="School Three Line"/>
    <w:tblPr>
      <w:jc w:val="center"/>
      <w:tblBorders>
        <w:top w:val="single" w:sz="12" w:space="0" w:color="000000"/>
        <w:left w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:bottom w:val="single" w:sz="12" w:space="0" w:color="000000"/>
        <w:right w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:insideH w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:insideV w:val="none" w:sz="0" w:space="0" w:color="auto"/>
      </w:tblBorders>
    </w:tblPr>
    <w:tblStylePr w:type="firstRow">
      <w:tcPr><w:tcBorders><w:bottom w:val="single" w:sz="6" w:space="0" w:color="000000"/></w:tcBorders><w:shd w:val="clear" w:color="auto" w:fill="F8FAFC"/></w:tcPr>
      <w:rPr><w:b/><w:color w:val="0F172A"/></w:rPr>
    </w:tblStylePr>
  </w:style>
</w:styles>''',
  );
  add(
    'word/document.xml',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 引言</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="ThesisQuote"/></w:pPr><w:r><w:t>这是来自原文档引文样式的一段重要定义摘录。</w:t></w:r></w:p>
    <w:p><w:r><w:t>这是正文普通段落。</w:t></w:r></w:p>
    <w:tbl>
      <w:tblPr><w:tblStyle w:val="SchoolThreeLine"/><w:tblW w:w="5000" w:type="pct"/></w:tblPr>
      <w:tblGrid><w:gridCol w:w="4500"/><w:gridCol w:w="4500"/></w:tblGrid>
      <w:tr><w:tc><w:p><w:r><w:t>模型</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>指标</w:t></w:r></w:p></w:tc></w:tr>
      <w:tr><w:tc><w:p><w:r><w:t>ArcVault</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>94.2%</w:t></w:r></w:p></w:tc></w:tr>
    </w:tbl>
    <w:sectPr/>
  </w:body>
</w:document>''',
  );
  return Uint8List.fromList(ZipEncoder().encode(arch));
}

void main() {
  test('extracts Word table style and long quote style from .docx', () {
    final bytes = _buildRichDocx();
    final presets = TableQuoteEngine.extractTablePresetsFromDocx(bytes, sourceFileName: 'school.docx');
    final threeLine = presets.where((p) => p.extractedStyleId == 'SchoolThreeLine').firstOrNull;
    expect(threeLine, isNotNull);
    expect(threeLine!.borderTop.sizeEighthPt, 12);
    expect(threeLine.headerBottomBorder?.sizeEighthPt, 6);
    expect(threeLine.headerFillHex, 'F8FAFC');

    final quoteStyle = TableQuoteEngine.extractLongQuoteStyleFromDocx(bytes);
    expect(quoteStyle, isNotNull);
    expect(quoteStyle!.fontEastAsia, '仿宋');
    expect(quoteStyle.italic, true);
    expect(quoteStyle.leftBorderColorHex, '3B82F6');
  });

  test('exports per-table preset overrides and template defaultTablePresetId', () {
    final bytes = _buildRichDocx();
    final presets = TableQuoteEngine.extractTablePresetsFromDocx(bytes, sourceFileName: 'school.docx');
    final schoolPreset = presets.firstWhere((p) => p.extractedStyleId == 'SchoolThreeLine');

    const bodyMd = '''# 实验对比

| 方法 | 准确率 |
| --- | --- |
| Baseline | 85% |

| 样本 | 耗时 |
| --- | --- |
| Doc-A | 12ms |''';

    final tables = TableQuoteEngine.extractDocumentTables(bodyMd, EditorFormat.markdown);
    expect(tables.length, 2);

    const tpl = ExportTemplate(
      id: 'tpl_w_1',
      name: 'Test Tpl',
      kind: 'word',
      createdAt: '2026-01-01T00:00:00.000Z',
      updatedAt: '2026-01-01T00:00:00.000Z',
      word: WordTemplateConfig(
        defaultTablePresetId: 'builtin_table_standard_grid',
      ),
    );

    final outBytes = OoxmlEngine.exportToDocx(
      coverXmlNodes: const [],
      bodyText: bodyMd,
      format: EditorFormat.markdown,
      citationsSidecar: const [],
      mode: 'clean',
      exportTemplate: tpl,
      tableStylePresets: [schoolPreset],
      tablePresetOverrides: {'tbl-0': schoolPreset.id},
    );

    final outArch = ZipDecoder().decodeBytes(outBytes);
    final docXml = utf8.decode(outArch.findFile('word/document.xml')!.content as List<int>);
    final stylesXml = utf8.decode(outArch.findFile('word/styles.xml')!.content as List<int>);
    expect(stylesXml, contains('w:styleId="SchoolThreeLine"'));

    final tblBlocks = RegExp(r'<w:tbl>[\s\S]*?<\/w:tbl>').allMatches(docXml).map((m) => m.group(0)!).toList();
    expect(tblBlocks.length, 2);
    expect(tblBlocks[0], contains('<w:tblStyle w:val="SchoolThreeLine"/>'));
    expect(tblBlocks[0], contains('<w:tblHeader/>'));
    expect(tblBlocks[0], contains('<w:tcBorders><w:bottom'));
    expect(tblBlocks[1], contains('<w:insideV w:val="single" w:sz="4"'));
    expect(tblBlocks[1], contains('w:fill="F3F4F6"'));
  });

  test('detects long quotes across explicit, docx style, and heuristic layers + exports Word & LaTeX', () {
    final bytes = _buildRichDocx();
    final docxB64 = base64Encode(bytes);
    final docxKeys = TableQuoteEngine.extractDocxQuoteKeysFromBase64(docxB64);
    expect(docxKeys.isNotEmpty, true);

    const longQuotedCandidate =
        '“在数字化科研协作场景下，跨格式文档的块级语义对齐不仅需要保留公式与批注锚点，还应当确保表格与引文结构在往返迁移中保持完整一致。”';
    const explicitPara = '这是用 Markdown 引号语法明确标注的引文段落。';
    const normalPara = '这是正文普通段落。';
    const bodyMd = '''这是来自原文档引文样式的一段重要定义摘录。

> $explicitPara

$longQuotedCandidate

$normalPara''';

    // FNV-1a key matches TS algorithm
    expect(
      TableQuoteEngine.computeLongQuoteParagraphKey(explicitPara, 0),
      TableQuoteEngine.computeLongQuoteParagraphKey('  $explicitPara  ', 0),
    );

    final analysis1 = TableQuoteEngine.analyzeLongQuotes(
      bodyText: bodyMd,
      format: EditorFormat.markdown,
      config: TableQuoteEngine.defaultLongQuoteConfig,
      docxQuoteKeys: docxKeys,
    );
    expect(analysis1.matchedItems.length, 2);
    expect(analysis1.suspectedItems.length, 1);

    final explicitItem = analysis1.matchedItems.firstWhere((i) => i.plainText == explicitPara);
    final suspectedItem = analysis1.suspectedItems.first;
    final overrides = {
      explicitItem.key: 'exclude',
      suspectedItem.key: 'include',
    };

    const customCfg = LongQuoteConfig(
      preferTemplateStyle: false,
      style: LongQuoteStyleSpec(
        fontEastAsia: '仿宋',
        leftBorderColorHex: '2563EB',
        shadingFillHex: 'EFF6FF',
      ),
    );

    final outBytes = OoxmlEngine.exportToDocx(
      baseDocxBase64: docxB64,
      coverXmlNodes: const [],
      bodyText: bodyMd,
      format: EditorFormat.markdown,
      citationsSidecar: const [],
      mode: 'clean',
      longQuoteConfig: customCfg,
      longQuoteOverrides: overrides,
    );
    final outArch = ZipDecoder().decodeBytes(outBytes);
    final outDocXml = utf8.decode(outArch.findFile('word/document.xml')!.content as List<int>);
    final outStylesXml = utf8.decode(outArch.findFile('word/styles.xml')!.content as List<int>);
    expect(outDocXml, contains('ArcLongQuote'));
    expect(outStylesXml, contains('w:styleId="ArcLongQuote"'));
    expect(outStylesXml, contains('w:eastAsia="仿宋"'));

    final tex = OoxmlEngine.markdownToLatex('> $explicitPara\n\n$longQuotedCandidate');
    expect(tex, contains(r'\begin{quote}'));
    expect(OoxmlEngine.latexToMarkdown(tex), contains('> $explicitPara'));

    final texAnalysis = TableQuoteEngine.analyzeLongQuotes(
      bodyText: tex,
      format: EditorFormat.latex,
      overrides: overrides,
    );
    final finalTex = TableQuoteEngine.applyLongQuotesToLatex(tex, texAnalysis);
    expect(finalTex.contains('\\begin{quote}\n$explicitPara'), false);
    expect(finalTex, contains('\\begin{quote}\n$longQuotedCandidate\n\\end{quote}'));
  });

  test('PersistedWorkspaceState round-trips Phase 3 presets, config, and overrides', () {
    final doc = ArchiveDocument(
      id: 'd1',
      spaceId: 'sp_paper',
      title: 'T',
      sourceExt: '.md',
      sourceFileName: 't.md',
      backupFormat: BackupFormat.both,
      activeFormat: EditorFormat.markdown,
      markdownText: '# Hi',
      latexText: r'\section{Hi}',
      coverRule: const CoverRule(
        documentId: 'd1',
        coverEndBlockIndex: 0,
        remember: false,
        coverBlockCount: 0,
      ),
      tablePresetOverrides: const {'tbl-0': 'builtin_table_three_line'},
      longQuoteOverrides: const {'lq_00000001_0': 'include'},
      updatedAt: '2026-01-01T00:00:00.000Z',
      createdAt: '2026-01-01T00:00:00.000Z',
      currentBranchId: 'b1',
    );
    final state = PersistedWorkspaceState(
      savedAt: '2026-01-01T00:00:00.000Z',
      activeSpaceId: 'sp_paper',
      activeDocId: 'd1',
      documents: [doc],
      branches: const [],
      snapshots: const [],
      darlings: const [],
      motivations: const [],
      linkedAssets: const [],
      writingActivity: const [],
      casObjects: const {},
      tableStylePresets: [
        TableQuoteEngine.builtinTableStylePresets.first.copyWith(
          id: 'custom_tbl_1',
          isBuiltin: false,
          source: 'custom',
        ),
      ],
      longQuoteConfig: const LongQuoteConfig(heuristicMinChars: 55),
    );
    final parsed = PersistedWorkspaceState.tryParse(state.toRawJson());
    expect(parsed, isNotNull);
    expect(parsed!.tableStylePresets.length, 1);
    expect(parsed.tableStylePresets.first.id, 'custom_tbl_1');
    expect(parsed.longQuoteConfig?.heuristicMinChars, 55);
    expect(parsed.documents.first.tablePresetOverrides['tbl-0'], 'builtin_table_three_line');
    expect(parsed.documents.first.longQuoteOverrides['lq_00000001_0'], 'include');
  });
}
