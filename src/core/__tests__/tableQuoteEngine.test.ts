import JSZip from 'jszip';
import { describe, expect, it } from 'vitest';
import { exportToDocx } from '../ooxml/docxExporter';
import { parseDocxBytes, extractBodyWithCoverIndex } from '../ooxml/docxParser';
import { latexToMarkdown, markdownToLatex } from '../ooxml/formatConverter';
import {
  analyzeLongQuotes,
  applyLongQuotesToLatex,
  BUILTIN_TABLE_STYLE_PRESETS,
  computeLongQuoteParagraphKey,
  DEFAULT_LONG_QUOTE_CONFIG,
  extractDocumentTables,
  extractLongQuoteStyleFromDocx,
  extractLongQuoteStyleFromTemplate,
  extractTablePresetsFromDocx,
  getAllTableStylePresets,
} from '../ooxml/tableQuoteEngine';
import type { ExportTemplate, LongQuoteConfig, TableStylePreset } from '../../types/archive';

async function buildRichTableAndQuoteDocx(): Promise<Uint8Array> {
  const zip = new JSZip();
  zip.file(
    '[Content_Types].xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>`,
  );
  zip.file(
    '_rels/.rels',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>`,
  );
  zip.file(
    'word/_rels/document.xml.rels',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>`,
  );
  zip.file(
    'word/styles.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
  <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="ThesisQuote">
    <w:name w:val="Block Quotation"/>
    <w:basedOn w:val="Normal"/>
    <w:pPr><w:pBdr><w:left w:val="single" w:sz="16" w:space="8" w:color="3B82F6"/></w:pBdr><w:shd w:val="clear" w:color="auto" w:fill="F1F5F9"/><w:spacing w:before="140" w:after="140" w:line="300" w:lineRule="auto"/><w:ind w:left="720" w:right="360"/></w:pPr>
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
</w:styles>`,
  );
  zip.file(
    'word/document.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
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
</w:document>`,
  );
  return zip.generateAsync({ type: 'uint8array' });
}

describe('Phase 3: Table Style Presets & Long Quote Engine', () => {
  it('extracts <w:style w:type="table"> and quote style from .docx', async () => {
    const docxBytes = await buildRichTableAndQuoteDocx();
    const presets = await extractTablePresetsFromDocx(docxBytes, 'school.docx');
    expect(presets.length).toBeGreaterThanOrEqual(1);
    const threeLine = presets.find((p) => p.extractedStyleId === 'SchoolThreeLine');
    expect(threeLine).toBeDefined();
    expect(threeLine?.borderTop.sizeEighthPt).toBe(12);
    expect(threeLine?.borderInsideV.style).toBe('none');
    expect(threeLine?.headerBottomBorder?.sizeEighthPt).toBe(6);
    expect(threeLine?.headerFillHex).toBe('F8FAFC');
    expect(threeLine?.rawTableStyleXml).toContain('SchoolThreeLine');

    const extractedQuote = await extractLongQuoteStyleFromDocx(docxBytes);
    expect(extractedQuote).not.toBeNull();
    expect(extractedQuote?.fontEastAsia).toBe('仿宋');
    expect(extractedQuote?.fontAscii).toBe('Georgia');
    expect(extractedQuote?.italic).toBe(true);
    expect(extractedQuote?.leftBorderColorHex).toBe('3B82F6');
    expect(extractedQuote?.shadingFillHex).toBe('F1F5F9');
  });

  it('applies per-table preset overrides and template defaultTablePresetId in exportToDocx', async () => {
    const docxBytes = await buildRichTableAndQuoteDocx();
    const extracted = await extractTablePresetsFromDocx(docxBytes, 'school.docx');
    const schoolPreset = extracted.find((p) => p.extractedStyleId === 'SchoolThreeLine')!;

    const bodyMd = [
      '# 实验对比',
      '',
      '| 方法 | 准确率 |',
      '| --- | --- |',
      '| Baseline | 85% |',
      '',
      '| 样本 | 耗时 |',
      '| --- | --- |',
      '| Doc-A | 12ms |',
    ].join('\n');

    const tables = extractDocumentTables(bodyMd, 'markdown');
    expect(tables).toHaveLength(2);
    expect(tables[0].key).toBe('tbl-0');
    expect(tables[1].key).toBe('tbl-1');

    const tpl: ExportTemplate = {
      id: 'tpl_w_1',
      name: 'Test Word Tpl',
      kind: 'word',
      createdAt: '2026-01-01T00:00:00.000Z',
      updatedAt: '2026-01-01T00:00:00.000Z',
      word: {
        coverXmlNodes: [],
        coverEndBlockIndex: 0,
        roleStyles: {},
        defaultTablePresetId: 'builtin_table_standard_grid',
        coreProperties: {},
      },
    };

    const outBytes = await exportToDocx({
      coverXmlNodes: [],
      bodyText: bodyMd,
      format: 'markdown',
      citationsSidecar: [],
      mode: 'clean',
      exportTemplate: tpl,
      tableStylePresets: [schoolPreset],
      // tbl-0 overrides to extracted SchoolThreeLine; tbl-1 falls back to template default (standard_grid)
      tablePresetOverrides: { 'tbl-0': schoolPreset.id },
    });

    const outZip = await JSZip.loadAsync(outBytes);
    const outDocXml = await outZip.file('word/document.xml')!.async('string');
    const outStylesXml = await outZip.file('word/styles.xml')!.async('string');

    expect(outStylesXml).toContain('w:styleId="SchoolThreeLine"');
    const tblBlocks = outDocXml.match(/<w:tbl>[\s\S]*?<\/w:tbl>/g) ?? [];
    expect(tblBlocks).toHaveLength(2);
    // tbl-0: SchoolThreeLine (12 eighth-pt top border, tblHeader, cantSplit, row-0 tcBorders bottom)
    expect(tblBlocks[0]).toContain('<w:tblStyle w:val="SchoolThreeLine"/>');
    expect(tblBlocks[0]).toContain('<w:tblHeader/>');
    expect(tblBlocks[0]).toContain('<w:cantSplit/>');
    expect(tblBlocks[0]).toContain('<w:tcBorders><w:bottom');
    // tbl-1: Standard Grid (all borders single sz="4", header fill F3F4F6)
    expect(tblBlocks[1]).toContain('<w:insideV w:val="single" w:sz="4"');
    expect(tblBlocks[1]).toContain('w:fill="F3F4F6"');
  });

  it('runs 3-layer long-quote detection, confirmation overrides, and Word/LaTeX export', async () => {
    const docxBytes = await buildRichTableAndQuoteDocx();
    const bundle = await parseDocxBytes(docxBytes);
    const extracted = extractBodyWithCoverIndex(bundle, 0, 'markdown');

    const longQuotedCandidate =
      '“在数字化科研协作场景下，跨格式文档的块级语义对齐不仅需要保留公式与批注锚点，还应当确保表格与引文结构在往返迁移中保持完整一致。”';
    const normalPara = '这是一段普通正文描述，不带引号也不超过三行。';
    const explicitPara = '这是用 Markdown 引号语法明确标注的引文段落。';

    const bodyMd = [
      extracted.text,
      '',
      `> ${explicitPara}`,
      '',
      longQuotedCandidate,
      '',
      normalPara,
    ].join('\n');

    const analysis1 = analyzeLongQuotes({
      bodyText: bodyMd,
      format: 'markdown',
      config: DEFAULT_LONG_QUOTE_CONFIG,
      styleSidecar: extracted.styleSidecar,
    });

    // Matched should include: original .docx ThesisQuote paragraph + Markdown > paragraph
    expect(analysis1.matchedItems.length).toBe(2);
    // Suspected should include: quotation-wrapped >= 40 chars paragraph
    expect(analysis1.suspectedItems.length).toBe(1);
    expect(analysis1.suspectedItems[0].plainText).toBe(longQuotedCandidate);
    // Normal short paragraph stays in otherItems
    expect(analysis1.otherItems.some((i) => i.plainText === normalPara)).toBe(true);

    // Verify FNV-1a key stability
    expect(computeLongQuoteParagraphKey(explicitPara, 0)).toBe(
      computeLongQuoteParagraphKey(`  ${explicitPara}  `, 0),
    );

    // Exclude the explicit Markdown quote & include the suspected candidate
    const explicitItem = analysis1.matchedItems.find((i) => i.plainText === explicitPara)!;
    const suspectedItem = analysis1.suspectedItems[0];
    const overrides = {
      [explicitItem.key]: 'exclude' as const,
      [suspectedItem.key]: 'include' as const,
    };

    const customConfig: LongQuoteConfig = {
      ...DEFAULT_LONG_QUOTE_CONFIG,
      preferTemplateStyle: false,
      style: {
        ...DEFAULT_LONG_QUOTE_CONFIG.style,
        fontEastAsia: '仿宋',
        leftBorderColorHex: '2563EB',
        shadingFillHex: 'EFF6FF',
      },
    };

    const outDocx = await exportToDocx({
      baseDocxBase64: undefined,
      coverXmlNodes: [],
      bodyText: bodyMd,
      format: 'markdown',
      citationsSidecar: [],
      styleSidecar: extracted.styleSidecar,
      mode: 'clean',
      longQuoteConfig: customConfig,
      longQuoteOverrides: overrides,
    });

    const outZip = await JSZip.loadAsync(outDocx);
    const outDocXml = await outZip.file('word/document.xml')!.async('string');
    const outStylesXml = await outZip.file('word/styles.xml')!.async('string');

    expect(outStylesXml).toContain('w:styleId="ArcLongQuote"');
    expect(outStylesXml).toContain('w:eastAsia="仿宋"');
    expect(outDocXml).toContain('w:pStyle w:val="ArcLongQuote"');
    // Excluded explicit quote paragraph should NOT carry ArcLongQuote
    const pMatches = outDocXml.match(/<w:p>[\s\S]*?<\/w:p>/g) ?? [];
    const excludedP = pMatches.find((p) => p.includes(explicitPara));
    const includedP = pMatches.find((p) => p.includes('在数字化科研协作场景下'));
    expect(excludedP).toBeDefined();
    expect(excludedP).not.toContain('ArcLongQuote');
    expect(includedP).toContain('ArcLongQuote');

    // LaTeX conversion & applyLongQuotesToLatex
    const tex = markdownToLatex(`> ${explicitPara}\n\n${longQuotedCandidate}`);
    expect(tex).toContain('\\begin{quote}');
    expect(latexToMarkdown(tex)).toContain(`> ${explicitPara}`);

    const texAnalysis = analyzeLongQuotes({
      bodyText: tex,
      format: 'latex',
      config: DEFAULT_LONG_QUOTE_CONFIG,
      overrides,
    });
    const finalTex = applyLongQuotesToLatex(tex, texAnalysis);
    expect(finalTex).not.toContain(`\\begin{quote}\n${explicitPara}`);
    expect(finalTex).toContain(`\\begin{quote}\n${longQuotedCandidate}\n\\end{quote}`);
  });

  it('extracts quote style from Word ExportTemplate & merges custom/builtin table presets', () => {
    const tpl: ExportTemplate = {
      id: 'tpl_q',
      name: 'Quote Tpl',
      kind: 'word',
      createdAt: '2026-01-01T00:00:00.000Z',
      updatedAt: '2026-01-01T00:00:00.000Z',
      word: {
        coverXmlNodes: [],
        coverEndBlockIndex: 0,
        roleStyles: {
          longQuote: {
            fontEastAsia: '楷体',
            fontAscii: 'Times New Roman',
            fontSizeHalfPt: 22,
            italic: true,
            leftIndentTwips: 840,
          },
        },
        coreProperties: {},
      },
    };
    const extracted = extractLongQuoteStyleFromTemplate(tpl);
    expect(extracted?.fontEastAsia).toBe('楷体');
    expect(extracted?.italic).toBe(true);
    expect(extracted?.leftIndentTwips).toBe(840);

    const customPreset: TableStylePreset = {
      ...BUILTIN_TABLE_STYLE_PRESETS[0],
      id: 'custom_1',
      name: 'Custom',
      isBuiltin: false,
      source: 'custom',
    };
    const all = getAllTableStylePresets([customPreset]);
    expect(all.length).toBe(BUILTIN_TABLE_STYLE_PRESETS.length + 1);
    expect(all[0].id).toBe('custom_1');
  });
});
