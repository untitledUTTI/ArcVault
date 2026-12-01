import JSZip from 'jszip';
import { describe, expect, it } from 'vitest';
import { CasObjectStore } from '../casStore';
import { parseDocxBytes, extractBodyWithCoverIndex } from '../ooxml/docxParser';
import { exportToDocx } from '../ooxml/docxExporter';
import {
  BUILTIN_LATEX_TEMPLATES,
  buildLatexZipTemplateFromInspection,
  buildWordTemplateFromInspection,
  exportLatexZipBundle,
  inspectDocxForTemplate,
  inspectLatexZipTemplate,
  renderLatexWithSingleTemplate,
} from '../ooxml/templateEngine';
import { parseWorkspaceState, serializeWorkspaceState, WORKSPACE_BACKUP_VERSION } from '../workspaceBackup';
import type { ArchiveDocument } from '../../types/archive';

function toBase64(bytes: Uint8Array): string {
  let bin = '';
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin);
}

async function buildSchoolTemplateDocx(): Promise<Uint8Array> {
  const zip = new JSZip();
  zip.file(
    '[Content_Types].xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="png" ContentType="image/png"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  <Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>
  <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
</Types>`,
  );
  zip.file(
    '_rels/.rels',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>
</Relationships>`,
  );
  zip.file(
    'docProps/core.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <dc:title>某高校硕士学位论文模板</dc:title>
  <dc:creator>研究生院模板组</dc:creator>
  <cp:lastModifiedBy>教务处</cp:lastModifiedBy>
  <cp:revision>7</cp:revision>
  <dc:subject>硕士学位论文</dc:subject>
  <cp:keywords>论文,模板</cp:keywords>
</cp:coreProperties>`,
  );
  zip.file(
    'word/_rels/document.xml.rels',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/logo.png"/>
  <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>
</Relationships>`,
  );
  zip.file('word/media/logo.png', new Uint8Array([1, 2, 3, 4]));
  zip.file(
    'word/header1.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:p><w:r><w:t>某高校硕士学位论文页眉</w:t></w:r></w:p></w:hdr>`,
  );
  zip.file(
    'word/styles.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:docDefaults>
    <w:rPrDefault><w:rPr><w:rFonts w:ascii="Times New Roman" w:eastAsia="宋体"/><w:sz w:val="24"/></w:rPr></w:rPrDefault>
    <w:pPrDefault><w:pPr><w:spacing w:line="360" w:lineRule="auto"/></w:pPr></w:pPrDefault>
  </w:docDefaults>
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
    <w:name w:val="Normal"/>
    <w:next w:val="Normal"/>
    <w:pPr><w:ind w:firstLine="480"/></w:pPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Title">
    <w:name w:val="Title"/>
    <w:rPr><w:rFonts w:eastAsia="黑体"/><w:sz w:val="44"/></w:rPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="SchoolH1">
    <w:name w:val="Heading 1"/>
    <w:basedOn w:val="Normal"/>
    <w:next w:val="Normal"/>
    <w:pPr><w:jc w:val="center"/><w:outlineLvl w:val="0"/></w:pPr>
    <w:rPr><w:rFonts w:eastAsia="黑体"/><w:b/><w:sz w:val="32"/></w:rPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="QuoteStyle">
    <w:name w:val="Quote"/>
    <w:basedOn w:val="Normal"/>
    <w:pPr><w:ind w:left="720" w:firstLine="0"/></w:pPr>
    <w:rPr><w:rFonts w:eastAsia="楷体"/><w:i/></w:rPr>
  </w:style>
  <w:style w:type="table" w:styleId="ThreeLineTable">
    <w:name w:val="ThreeLineTable"/>
  </w:style>
</w:styles>`,
  );
  zip.file(
    'word/document.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Title"/></w:pPr><w:r><w:t>模板自带封面标题</w:t></w:r></w:p>
    <w:p><w:r><w:br w:type="page"/></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="SchoolH1"/></w:pPr><w:r><w:t>第一章 绪论</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Normal"/></w:pPr><w:r><w:t>这是模板正文首行缩进范例段落。</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="QuoteStyle"/></w:pPr><w:r><w:t>这是一段模板长引用范例。</w:t></w:r></w:p>
    <w:tbl><w:tblPr><w:tblStyle w:val="ThreeLineTable"/><w:tblW w:w="5000" w:type="pct"/></w:tblPr><w:tblGrid><w:gridCol w:w="4500"/><w:gridCol w:w="4500"/></w:tblGrid><w:tr><w:tc><w:p><w:r><w:t>指标</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>数值</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
    <w:sectPr><w:headerReference w:type="default" r:id="rId3"/><w:pgSz w:w="11906" w:h="16838"/></w:sectPr>
  </w:body>
</w:document>`,
  );
  return zip.generateAsync({ type: 'uint8array' });
}

async function buildSourceDocWithCollidingCover(): Promise<Uint8Array> {
  const zip = new JSZip();
  zip.file(
    '[Content_Types].xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="png" ContentType="image/png"/>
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
  // Colliding rId2 and colliding filename media/logo.png!
  zip.file(
    'word/_rels/document.xml.rels',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/logo.png"/>
</Relationships>`,
  );
  zip.file('word/media/logo.png', new Uint8Array([137, 80, 78, 71, 9, 9, 9]));
  zip.file(
    'word/styles.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
  <w:style w:type="paragraph" w:styleId="Title">
    <w:name w:val="Source Cover Title"/>
    <w:rPr><w:color w:val="AA1122"/><w:sz w:val="52"/></w:rPr>
  </w:style>
</w:styles>`,
  );
  zip.file(
    'word/document.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Title"/></w:pPr><w:r><w:drawing><wp:inline><a:graphic><a:graphicData><pic:pic><pic:blipFill><a:blip r:embed="rId2"/></pic:blipFill></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing><w:t>原文档校徽封面</w:t></w:r></w:p>
    <w:p><w:r><w:br w:type="page"/></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>摘要</w:t></w:r></w:p>
    <w:p><w:r><w:t>这是原文档正文第一段。</w:t></w:r></w:p>
    <w:sectPr><w:pgSz w:w="12240" w:h="15840"/></w:sectPr>
  </w:body>
</w:document>`,
  );
  return zip.generateAsync({ type: 'uint8array' });
}

describe('Phase 2 Template Engine & Cross-Package Migration', () => {
  it('inspects .docx exemplars, resolves docDefaults + basedOn inheritance, parses core.xml, and builds CAS-backed Word template', async () => {
    const tplBytes = await buildSchoolTemplateDocx();
    const inspection = await inspectDocxForTemplate(tplBytes, 'school_template.docx');

    expect(inspection.coreProperties.title).toBe('某高校硕士学位论文模板');
    expect(inspection.coreProperties.creator).toBe('研究生院模板组');
    expect(inspection.coreProperties.revision).toBe('7');
    expect(inspection.initialAssignments.h1).toBeDefined();
    expect(inspection.initialAssignments.bodyIndent).toBeDefined();
    expect(inspection.initialAssignments.longQuote).toBeDefined();
    expect(inspection.initialAssignments.table).toBeDefined();

    const h1Cand = inspection.candidates[inspection.initialAssignments.h1!];
    expect(h1Cand.resolvedSpec?.fontEastAsia).toBe('黑体');
    expect(h1Cand.resolvedSpec?.fontAscii).toBe('Times New Roman');
    expect(h1Cand.resolvedSpec?.bold).toBe(true);
    expect(h1Cand.resolvedSpec?.alignment).toBe('center');
    expect(h1Cand.resolvedSpec?.nextStyleId).toBe('Normal');
    expect(h1Cand.resolvedSpec?.basedOn).toBe('Normal');

    const cas = new CasObjectStore();
    const tpl = await buildWordTemplateFromInspection({
      inspection,
      cas,
      name: '学校论文模板',
      coverEndBlockIndex: inspection.detectedCoverEndIndex,
      assignments: inspection.initialAssignments,
    });

    expect(tpl.kind).toBe('word');
    expect(tpl.word?.baseDocxCasHash).toBeTruthy();
    expect(cas.has(tpl.word!.baseDocxCasHash!)).toBe(true);
    expect(tpl.word?.tableStyleId).toBe('ThreeLineTable');
    expect(tpl.word?.roleStyles.longQuote?.fontEastAsia).toBe('楷体');
  });

  it('migrates source cover across packages without rId/media/style collisions while applying target template styles, headers, and core.xml overrides', async () => {
    const tplBytes = await buildSchoolTemplateDocx();
    const srcBytes = await buildSourceDocWithCollidingCover();

    const cas = new CasObjectStore();
    const inspection = await inspectDocxForTemplate(tplBytes, 'school_template.docx');
    const tpl = await buildWordTemplateFromInspection({
      inspection,
      cas,
      name: '目标模板',
      coverEndBlockIndex: inspection.detectedCoverEndIndex,
      assignments: inspection.initialAssignments,
    });

    const srcBundle = await parseDocxBytes(srcBytes);
    const extracted = extractBodyWithCoverIndex(srcBundle, srcBundle.detectedCoverEndIndex, 'markdown');
    const tplB64 = cas.getText(tpl.word!.baseDocxCasHash!)!;

    const exportedBytes = await exportToDocx({
      baseDocxBase64: toBase64(srcBytes),
      coverXmlNodes: extracted.coverXmlNodes,
      bodyText: `${extracted.text}\n\n> 这是一段引文测试内容\n\n| 列1 | 列2 |\n| --- | --- |\n| A | B |`,
      format: 'markdown',
      citationsSidecar: extracted.citationsSidecar,
      sectionBreaksSidecar: extracted.sectionBreaksSidecar,
      styleSidecar: extracted.styleSidecar,
      mode: 'clean',
      title: '我的论文',
      exportTemplate: tpl,
      templateBaseDocxBase64: tplB64,
      coverPolicy: 'source-cover',
      corePropertiesOverride: {
        creator: '张同学',
        revision: '12',
      },
    });

    const outZip = await JSZip.loadAsync(exportedBytes);
    const outDocXml = await outZip.file('word/document.xml')!.async('string');
    const outRelsXml = await outZip.file('word/_rels/document.xml.rels')!.async('string');
    const outStylesXml = await outZip.file('word/styles.xml')!.async('string');
    const outCoreXml = await outZip.file('docProps/core.xml')!.async('string');

    // Original source cover text preserved, template cover NOT used
    expect(outDocXml).toContain('原文档校徽封面');
    expect(outDocXml).not.toContain('模板自带封面标题');
    // Colliding rId2 remapped cleanly to rId4 & colliding logo.png copied to arc_cover_*
    expect(outDocXml).toContain('r:embed="rId4"');
    expect(outRelsXml).toContain('Id="rId4"');
    expect(outRelsXml).toContain('arc_cover_');
    expect(outZip.file('word/media/logo.png')).not.toBeNull();
    // Colliding Title style cloned as ArcCover_Title
    expect(outDocXml).toContain('w:val="ArcCover_Title"');
    expect(outStylesXml).toContain('w:styleId="ArcCover_Title"');
    // Body uses target template styles (SchoolH1, QuoteStyle, ThreeLineTable) and preserves template header
    expect(outDocXml).toContain('w:val="SchoolH1"');
    expect(outDocXml).toContain('w:val="QuoteStyle"');
    expect(outDocXml).toContain('w:tblStyle w:val="ThreeLineTable"');
    expect(outZip.file('word/header1.xml')).not.toBeNull();
    // core.xml respects override > template
    expect(outCoreXml).toContain('<dc:creator>张同学</dc:creator>');
    expect(outCoreXml).toContain('<cp:revision>12</cp:revision>');
    expect(outCoreXml).toContain('<dc:subject>硕士学位论文</dc:subject>');

    // Also test template-cover and none policies
    const tplCoverOut = await exportToDocx({
      baseDocxBase64: toBase64(srcBytes),
      coverXmlNodes: extracted.coverXmlNodes,
      bodyText: extracted.text,
      format: 'markdown',
      citationsSidecar: [],
      mode: 'clean',
      exportTemplate: tpl,
      templateBaseDocxBase64: tplB64,
      coverPolicy: 'template-cover',
    });
    const tplCoverDocXml = await (await JSZip.loadAsync(tplCoverOut)).file('word/document.xml')!.async('string');
    expect(tplCoverDocXml).toContain('模板自带封面标题');
    expect(tplCoverDocXml).not.toContain('原文档校徽封面');

    const noCoverOut = await exportToDocx({
      baseDocxBase64: toBase64(srcBytes),
      coverXmlNodes: extracted.coverXmlNodes,
      bodyText: extracted.text,
      format: 'markdown',
      citationsSidecar: [],
      mode: 'clean',
      exportTemplate: tpl,
      templateBaseDocxBase64: tplB64,
      coverPolicy: 'none',
    });
    const noCoverDocXml = await (await JSZip.loadAsync(noCoverOut)).file('word/document.xml')!.async('string');
    expect(noCoverDocXml).not.toContain('原文档校徽封面');
    expect(noCoverDocXml).not.toContain('模板自带封面标题');
  });

  it('renders single-file LaTeX templates and exports .zip/.cls LaTeX bundles intact', async () => {
    const builtin = BUILTIN_LATEX_TEMPLATES[0];
    const rendered = renderLatexWithSingleTemplate(
      builtin.latex!.preambleTex,
      '\\section{引言}\n\n测试正文 $E=mc^2$。',
      { title: '测试论文', author: '李四', date: '2026-12-01' },
    );
    expect(rendered).toContain('\\documentclass[12pt,a4paper]{ctexart}');
    expect(rendered).toContain('\\title{测试论文}');
    expect(rendered).toContain('\\section{引言}');

    const autoInjected = renderLatexWithSingleTemplate(
      '\\documentclass{article}\n\\begin{document}\n\\end{document}',
      '\\section{Auto}',
    );
    expect(autoInjected).toContain('\\section{Auto}\n\n\\end{document}');

    // Build a .zip bundle with custom .cls & figure
    const zip = new JSZip();
    zip.file('thesis.cls', '\\NeedsTeXFormat{LaTeX2e}\\ProvidesClass{thesis}');
    zip.file('figures/arch.png', new Uint8Array([1, 2, 3]));
    zip.file(
      'main.tex',
      '\\documentclass{thesis}\n\\begin{document}\n{{BODY}}\n\\end{document}',
    );
    const zipBytes = await zip.generateAsync({ type: 'uint8array' });

    const inspection = await inspectLatexZipTemplate(zipBytes, 'thesis_tpl.zip');
    expect(inspection.entryTexPath).toBe('main.tex');
    expect(inspection.clsFiles).toEqual(['thesis.cls']);

    const cas = new CasObjectStore();
    const tpl = await buildLatexZipTemplateFromInspection({
      inspection,
      cas,
      name: '学校 LaTeX 整包',
      entryTexPath: inspection.entryTexPath,
      preambleTex: inspection.entryTexContent,
    });
    const storedZip = cas.getBytes(tpl.latex!.bundleZipCasHash!)!;
    const outZipBytes = await exportLatexZipBundle({
      zipBytes: storedZip,
      entryTexPath: tpl.latex!.entryTexPath!,
      bodyTex: '\\section{第一章}\n\n研究内容。',
    });

    const outZip = await JSZip.loadAsync(outZipBytes);
    expect(await outZip.file('thesis.cls')!.async('string')).toContain('ProvidesClass{thesis}');
    expect(outZip.file('figures/arch.png')).not.toBeNull();
    expect(await outZip.file('main.tex')!.async('string')).toContain('\\section{第一章}');
  });

  it('deduplicates template binaries in CAS and round-trips v2 self-contained backup', async () => {
    const tplBytes = await buildSchoolTemplateDocx();
    const cas = new CasObjectStore();
    const p1 = await cas.putBytes(tplBytes);
    const p2 = await cas.putBytes(tplBytes);
    expect(p1.hash).toBe(p2.hash);
    expect(p2.deduplicated).toBe(true);

    const inspection = await inspectDocxForTemplate(tplBytes, 'school.docx');
    const tpl = await buildWordTemplateFromInspection({
      inspection,
      cas,
      name: '校模板',
      coverEndBlockIndex: inspection.detectedCoverEndIndex,
      assignments: inspection.initialAssignments,
    });

    const doc: ArchiveDocument = {
      id: 'd1',
      spaceId: 'sp_paper',
      title: 'Doc 1',
      sourceExt: '.md',
      sourceFileName: 'd1.md',
      backupFormat: 'both',
      activeFormat: 'markdown',
      markdownText: '# Hi',
      latexText: '\\section{Hi}',
      annotations: [],
      coverXmlNodes: [],
      coverRule: { documentId: 'd1', coverEndBlockIndex: 0, remember: false, coverBlockCount: 0 },
      citationsSidecar: [],
      mediaAssets: {},
      isSealed: false,
      createdAt: '2026-12-01T00:00:00.000Z',
      updatedAt: '2026-12-01T00:00:00.000Z',
      currentBranchId: 'br1',
      tags: [],
    };

    const raw = serializeWorkspaceState({
      activeSpaceId: 'sp_paper',
      activeDocId: 'd1',
      documents: [doc],
      branches: [],
      snapshots: [],
      darlings: [],
      motivations: [],
      linkedAssets: [],
      writingActivity: [],
      casObjects: cas.exportAll(),
      exportTemplates: [tpl],
    });

    const restored = parseWorkspaceState(raw);
    expect(restored?.version).toBe(WORKSPACE_BACKUP_VERSION);
    expect(restored?.exportTemplates).toHaveLength(1);
    const restoredCas = new CasObjectStore(restored?.casObjects);
    const restoredTpl = restored!.exportTemplates![0];
    expect(restoredCas.getBytes(restoredTpl.word!.baseDocxCasHash!)?.byteLength).toBe(
      tplBytes.byteLength,
    );
  });
});
