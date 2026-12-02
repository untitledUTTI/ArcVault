import JSZip from 'jszip';
import { describe, expect, it } from 'vitest';

import type { ArchiveDocument, DocumentLayoutSidecar } from '../../types/archive';
import {
  DEFAULT_SECTION_ID,
  applyDocumentLayoutToLatex,
  createDefaultSectionConfig,
  createDefaultTocConfig,
  ensureDocumentLayoutSidecar,
  parseStructureAnchorLine,
  removeAnchorFromText,
  scanDocumentStructureAnchors,
  updateSectionBreakAnchorType,
} from '../ooxml/documentLayoutEngine';
import { exportToDocx } from '../ooxml/docxExporter';
import { extractBodyWithCoverIndex, parseDocxBytes } from '../ooxml/docxParser';
import { latexToMarkdown, markdownToLatex } from '../ooxml/formatConverter';
import { exportLatexZipBundle, renderLatexWithSingleTemplate } from '../ooxml/templateEngine';
import { parseWorkspaceState, serializeWorkspaceState } from '../workspaceBackup';

function assertEcmaSectPrChildOrder(sectPrXml: string): void {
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
  let lastIndex = -1;
  for (const tag of orderedTags) {
    const idx = sectPrXml.indexOf(`<${tag}`);
    if (idx !== -1) {
      expect(idx).toBeGreaterThan(lastIndex);
      lastIndex = idx;
    }
  }
}

function createSampleLayoutSidecar(): DocumentLayoutSidecar {
  const sec0 = createDefaultSectionConfig(DEFAULT_SECTION_ID, {
    orientation: 'portrait',
    paperSize: 'A4',
    headerDefault: {
      left: '',
      center: '{TITLE}',
      right: '',
      showRule: true,
    },
    footerDefault: {
      left: '',
      center: '{PAGE}',
      right: '',
      showRule: false,
    },
    pageNumber: {
      enabled: true,
      format: 'lowerRoman',
      restartNumbering: true,
      startAt: 1,
      position: 'footer-center',
      template: '{PAGE}',
    },
    customized: true,
  });

  const sec1 = createDefaultSectionConfig('sec-landscape', {
    breakType: 'nextPage',
    orientation: 'landscape',
    paperSize: 'A4',
    marginsMm: {
      top: 20,
      bottom: 20,
      left: 25,
      right: 25,
      header: 12,
      footer: 14,
    },
    linkToPrevious: false,
    differentFirstPage: true,
    differentOddEven: true,
    headerDefault: {
      left: 'Chapter Header',
      center: '',
      right: 'Page {PAGE} / {NUMPAGES}',
      showRule: true,
    },
    headerFirst: {
      left: '',
      center: '',
      right: '',
      showRule: false,
    },
    headerEven: {
      left: 'Even Side',
      center: '{TITLE}',
      right: '',
      showRule: true,
    },
    footerDefault: {
      left: '',
      center: '- {PAGE} -',
      right: '',
      showRule: true,
    },
    footerFirst: {
      left: '',
      center: 'First {PAGE}',
      right: '',
      showRule: false,
    },
    footerEven: {
      left: 'Even Footer {PAGE}',
      center: '',
      right: '',
      showRule: false,
    },
    pageNumber: {
      enabled: true,
      format: 'decimal',
      restartNumbering: true,
      startAt: 1,
      position: 'footer-center',
      template: '- {PAGE} -',
    },
    customized: true,
  });

  const sec2 = createDefaultSectionConfig('sec-linked', {
    breakType: 'continuous',
    linkToPrevious: true,
    orientation: 'portrait',
    paperSize: 'A4',
    customized: true,
  });

  const toc = {
    ...createDefaultTocConfig('toc-1', true),
    title: '目录',
    minLevel: 1,
    maxLevel: 3,
    showPageNumbers: true,
    hyperlinks: true,
  };

  return {
    sections: [sec0, sec1, sec2],
    tocBlocks: [toc],
  };
}

describe('Phase 4: DocumentLayoutEngine & multi-section/TOC export', () => {
  it('parses, scans, mutates, and round-trips Markdown <-> LaTeX structure anchors', () => {
    const md = [
      '<!-- arc:toc id="toc-1" -->',
      '',
      '# 第一章 绪论',
      '',
      '正文前段。',
      '',
      '<!-- arc:page-break -->',
      '',
      '分页后正文。',
      '',
      '<!-- arc:section-break id="sec-landscape" type="nextPage" -->',
      '',
      '## 宽表附录',
    ].join('\n');

    const anchors = scanDocumentStructureAnchors(md);
    expect(anchors.map((a) => a.kind)).toEqual(['toc', 'page-break', 'section-break']);
    expect(anchors[0].id).toBe('toc-1');
    expect(anchors[2].id).toBe('sec-landscape');
    expect(anchors[2].breakType).toBe('nextPage');

    const tex = markdownToLatex(md);
    expect(tex).toContain('% arc:toc id="toc-1"');
    expect(tex).toContain('\\newpage');
    expect(tex).toContain('% arc:section-break id="sec-landscape" type="nextPage"');

    const roundTrippedMd = latexToMarkdown(tex);
    expect(roundTrippedMd).toContain('<!-- arc:toc id="toc-1" -->');
    expect(roundTrippedMd).toContain('<!-- arc:page-break -->');
    expect(roundTrippedMd).toContain('<!-- arc:section-break id="sec-landscape" type="nextPage" -->');

    const updatedType = updateSectionBreakAnchorType(md, 'sec-landscape', 'oddPage', 'markdown');
    expect(updatedType).toContain('<!-- arc:section-break id="sec-landscape" type="oddPage" -->');
    expect(parseStructureAnchorLine(updatedType.split('\n')[10])?.breakType).toBe('oddPage');

    const removed = removeAnchorFromText(md, anchors[1].fromOffset, anchors[1].toOffset);
    expect(removed).not.toContain('arc:page-break');

    const ensured = ensureDocumentLayoutSidecar(undefined, md, true);
    expect(ensured.sections.map((s) => s.id)).toEqual([DEFAULT_SECTION_ID, 'sec-landscape']);
    expect(ensured.tocBlocks.map((t) => t.id)).toEqual(['toc-1']);
  });

  it('exports multi-section DOCX with cover isolation, custom headers/footers, PAGE/NUMPAGES fields, TOC, settings.xml flags, and round-trips cleanly', async () => {
    const bodyMd = [
      '<!-- arc:toc id="toc-1" -->',
      '',
      '# 第一章 引言',
      '',
      '第一部分正文内容。',
      '',
      '<!-- arc:page-break -->',
      '',
      '翻页后的正文内容。',
      '',
      '<!-- arc:section-break id="sec-landscape" type="nextPage" -->',
      '',
      '## 横向附表章节',
      '',
      '横向页面正文内容。',
      '',
      '<!-- arc:section-break id="sec-linked" type="continuous" -->',
      '',
      '连续分节继承页眉页脚正文。',
    ].join('\n');

    const sidecar = createSampleLayoutSidecar();
    const coverNodes = [
      '<w:p><w:r><w:t>ArcVault Research Cover</w:t></w:r></w:p>',
    ];

    const bytes = await exportToDocx({
      coverXmlNodes: coverNodes,
      bodyText: bodyMd,
      format: 'markdown',
      citationsSidecar: [],
      layoutSidecar: sidecar,
      mode: 'clean',
      title: 'Graduation Thesis',
      author: 'ArcVault',
    });

    const zip = await JSZip.loadAsync(bytes);
    const docXml = await zip.file('word/document.xml')!.async('string');
    const settingsXml = await zip.file('word/settings.xml')!.async('string');
    const relsXml = await zip.file('word/_rels/document.xml.rels')!.async('string');
    const contentTypesXml = await zip.file('[Content_Types].xml')!.async('string');

    // Settings flags
    expect(settingsXml).toContain('<w:updateFields w:val="true"/>');
    expect(settingsXml).toContain('<w:evenAndOddHeaders/>');

    // TOC complex field & explicit page break
    expect(docXml).toContain('TOC \\o &quot;1-3&quot; \\h \\z \\u');
    expect(docXml).toContain('<w:br w:type="page"/>');

    // Collect every <w:sectPr>...</w:sectPr>: cover + sec0 + sec1 + final sec2 = 4 sectPrs
    const sectMatches = docXml.match(/<w:sectPr\b[^>]*>[\s\S]*?<\/w:sectPr>/g) ?? [];
    expect(sectMatches.length).toBe(4);
    for (const sp of sectMatches) {
      assertEcmaSectPrChildOrder(sp);
    }

    // Cover isolation sectPr + section 0 portrait/Roman + section 1 landscape/first/even + section 2 linked
    expect(sectMatches[1]).toContain('w:fmt="lowerRoman"');
    expect(sectMatches[2]).toContain('w:orient="landscape"');
    expect(sectMatches[2]).toContain('<w:titlePg/>');
    expect(sectMatches[2]).toContain('w:fmt="decimal"');
    expect(sectMatches[2]).toContain('w:start="1"');
    expect(sectMatches[2]).toContain('w:type="first"');
    expect(sectMatches[2]).toContain('w:type="even"');

    // Section 2 (final sectPr) has linkToPrevious: true -> must NOT emit headerReference/footerReference
    expect(sectMatches[3]).not.toContain('<w:headerReference');
    expect(sectMatches[3]).not.toContain('<w:footerReference');
    expect(sectMatches[3]).toContain('<w:type w:val="continuous"/>');

    // Native PAGE / NUMPAGES fields in header/footer XML parts + Content_Types + rels
    const headerFiles = Object.keys(zip.files).filter((k) =>
      /^word\/arc_header_\d+_(?:default|first|even)\.xml$/.test(k),
    );
    const footerFiles = Object.keys(zip.files).filter((k) =>
      /^word\/arc_footer_\d+_(?:default|first|even)\.xml$/.test(k),
    );
    expect(headerFiles.length).toBeGreaterThanOrEqual(2);
    expect(footerFiles.length).toBeGreaterThanOrEqual(2);
    const allHdrFtrXml = (
      await Promise.all([...headerFiles, ...footerFiles].map((f) => zip.file(f)!.async('string')))
    ).join('\n');
    expect(allHdrFtrXml).toContain('<w:instrText xml:space="preserve"> PAGE </w:instrText>');
    expect(allHdrFtrXml).toContain('<w:instrText xml:space="preserve"> NUMPAGES </w:instrText>');
    expect(allHdrFtrXml).toContain('Graduation Thesis');
    expect(relsXml).toContain('relationships/header');
    expect(relsXml).toContain('relationships/footer');
    expect(contentTypesXml).toContain('wordprocessingml.header+xml');
    expect(contentTypesXml).toContain('wordprocessingml.footer+xml');

    // Re-import round-trip
    const bundle = await parseDocxBytes(bytes);
    expect(bundle.detectedCoverEndIndex).toBe(2);
    const extracted = extractBodyWithCoverIndex(bundle, bundle.detectedCoverEndIndex, 'markdown');
    expect(extracted.text).toContain('<!-- arc:toc id="toc-1"');
    expect(extracted.text).toContain('<!-- arc:page-break -->');
    expect(extracted.layoutSidecar).toBeDefined();
    const reSections = extracted.layoutSidecar!.sections;
    expect(reSections.length).toBeGreaterThanOrEqual(2);
    expect(reSections.some((s) => s.orientation === 'landscape')).toBe(true);
    expect(reSections.some((s) => s.differentFirstPage && s.differentOddEven)).toBe(true);
    expect(reSections[0].headerDefault.center).toContain('Graduation Thesis');
    expect(reSections.some((s) => s.footerDefault.center.includes('{PAGE}'))).toBe(true);
  });

  it('emits LaTeX geometry/fancyhdr/landscape/tableofcontents and injects missing packages in single-file & zip exports', async () => {
    const bodyTex = [
      '% arc:toc id="toc-1"',
      '',
      '\\section{Introduction}',
      '\\newpage',
      '% arc:section-break id="sec-landscape" type="nextPage"',
      '\\section{Wide Table}',
    ].join('\n');
    const sidecar = createSampleLayoutSidecar();
    const { bodyTex: renderedBody, requiredPackages } = applyDocumentLayoutToLatex(
      bodyTex,
      sidecar,
      { title: 'My Paper' },
    );

    expect(renderedBody).toContain('\\tableofcontents');
    expect(renderedBody).toContain('\\newpage');
    expect(renderedBody).toContain('\\newgeometry{');
    expect(renderedBody).toContain('\\fancyhead');
    expect(renderedBody).toContain('\\begin{landscape}');
    expect(renderedBody).toContain('\\end{landscape}');
    expect(requiredPackages).toEqual(
      expect.arrayContaining(['geometry', 'fancyhdr', 'pdflscape', 'lastpage']),
    );

    const templateTex = '\\documentclass{article}\n\\title{{{TITLE}}}\n\\begin{document}\n{{BODY}}\n\\end{document}\n';
    const singleOut = renderLatexWithSingleTemplate(
      templateTex,
      renderedBody,
      { title: 'My Paper' },
      '{{BODY}}',
      requiredPackages,
    );
    expect(singleOut).toContain('\\usepackage{geometry}');
    expect(singleOut).toContain('\\usepackage{fancyhdr}');
    expect(singleOut).toContain('\\usepackage{pdflscape}');
    expect(singleOut).toContain('\\usepackage{lastpage}');

    const srcZip = new JSZip();
    srcZip.file('main.tex', templateTex);
    const srcBytes = await srcZip.generateAsync({ type: 'uint8array' });
    const outZipBytes = await exportLatexZipBundle({
      zipBytes: srcBytes,
      entryTexPath: 'main.tex',
      bodyTex: renderedBody,
      meta: { title: 'My Paper' },
      requiredPackages,
    });
    const outZip = await JSZip.loadAsync(outZipBytes);
    const entryOut = await outZip.file('main.tex')!.async('string');
    expect(entryOut).toContain('\\usepackage{pdflscape}');
    expect(entryOut).toContain('\\tableofcontents');
  });

  it('round-trips DocumentLayoutSidecar through workspace backup serialization', () => {
    const sidecar = createSampleLayoutSidecar();
    const doc: ArchiveDocument = {
      id: 'doc-p4',
      spaceId: 'space-paper',
      title: 'Layout Persistence Doc',
      sourceExt: '.md',
      sourceFileName: 'layout.md',
      backupFormat: 'both',
      activeFormat: 'markdown',
      markdownText: '<!-- arc:toc id="toc-1" -->\n\n# Intro',
      latexText: '% arc:toc id="toc-1"\n\n\\section{Intro}',
      annotations: [],
      coverXmlNodes: [],
      coverRule: {
        documentId: 'doc-p4',
        coverEndBlockIndex: 0,
        remember: false,
        coverBlockCount: 0,
      },
      citationsSidecar: [],
      layoutSidecar: sidecar,
      mediaAssets: {},
      currentBranchId: 'branch-main',
      isSealed: false,
      createdAt: '2026-12-01T10:00:00.000Z',
      updatedAt: '2026-12-01T10:00:00.000Z',
      tags: [],
    };

    const raw = serializeWorkspaceState({
      activeSpaceId: 'space-paper',
      activeDocId: 'doc-p4',
      documents: [doc],
      branches: [],
      snapshots: [],
      darlings: [],
      motivations: [],
      linkedAssets: [],
      writingActivity: [],
      casObjects: {},
      savedAt: '2026-12-01T10:00:00.000Z',
    });

    const parsed = parseWorkspaceState(raw);
    expect(parsed).not.toBeNull();
    const restored = parsed!.documents[0].layoutSidecar;
    expect(restored?.sections).toHaveLength(3);
    expect(restored?.sections[1].orientation).toBe('landscape');
    expect(restored?.sections[1].differentFirstPage).toBe(true);
    expect(restored?.tocBlocks[0].title).toBe('目录');
  });

  it('detects Chinese Abstract heading as cover split boundary and preserves multi-paragraph/SDT auto TOC without adding title', async () => {
    const zip = new JSZip();
    zip.file(
      '[Content_Types].xml',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
      <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="xml" ContentType="application/xml"/>
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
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
      'word/document.xml',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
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
      </w:document>`,
    );

    const bytes = await zip.generateAsync({ type: 'uint8array' });
    const bundle = await parseDocxBytes(bytes);
    // Cover(0), PageBreak(1), Declaration(2), PageBreak(3) => 4 blocks before "摘 要"(4)
    expect(bundle.detectedCoverEndIndex).toBe(4);

    const extracted = extractBodyWithCoverIndex(bundle, bundle.detectedCoverEndIndex, 'markdown');
    expect(extracted.text).toContain('摘 要');
    expect(extracted.text).toContain('<!-- arc:toc id="toc-1" -->');
    expect(extracted.text).not.toContain('2 相关工作 3');
    expect(extracted.layoutSidecar?.tocBlocks).toHaveLength(1);
    expect(extracted.layoutSidecar?.tocBlocks[0].title).toBe('');

    const exported = await exportToDocx({
      coverXmlNodes: extracted.coverXmlNodes,
      bodyText: extracted.text,
      format: 'markdown',
      citationsSidecar: [],
      layoutSidecar: extracted.layoutSidecar,
      mode: 'clean',
      title: 'TOC',
      author: 'ArcVault',
    });
    const outZip = await JSZip.loadAsync(exported);
    const outDocXml = (await outZip.file('word/document.xml')?.async('string')) ?? '';
    expect(outDocXml).toContain('TOC \\o &quot;1-3&quot;');
    expect(outDocXml).not.toContain('<w:pStyle w:val="TOCHeading"/>');
  });

  it('imports Word/WPS nested PAGEREF/HYPERLINK multi-paragraph TOCs and static TOC1..9 blocks as automatic TOC without leaking entry text', async () => {
    const zip = new JSZip();
    zip.file(
      '[Content_Types].xml',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
      <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="xml" ContentType="application/xml"/>
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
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
      'word/document.xml',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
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
      </w:document>`,
    );

    const bytes = await zip.generateAsync({ type: 'uint8array' });
    const bundle = await parseDocxBytes(bytes);
    const extracted = extractBodyWithCoverIndex(bundle, bundle.detectedCoverEndIndex, 'markdown');
    expect(extracted.text).toContain('<!-- arc:toc id="toc-1" -->');
    expect(extracted.text).toContain('# 1 引言');
    expect(extracted.text).toContain('## 1.1 研究背景');
    expect(extracted.text).not.toContain('PAGEREF');
    expect(extracted.text).not.toContain('1.1 研究背景\t2');
    expect(extracted.citationsSidecar).toHaveLength(0);
    expect(extracted.layoutSidecar?.tocBlocks).toHaveLength(1);
    expect(extracted.layoutSidecar?.tocBlocks[0]).toMatchObject({
      id: 'toc-1',
      minLevel: 1,
      maxLevel: 3,
      showPageNumbers: true,
      hyperlinks: true,
    });

    // Also verify static TOC1/TOC2 paragraphs without TOC field code
    const staticZip = new JSZip();
    staticZip.file('[Content_Types].xml', await zip.file('[Content_Types].xml')!.async('string'));
    staticZip.file('_rels/.rels', await zip.file('_rels/.rels')!.async('string'));
    staticZip.file(
      'word/document.xml',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
      <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
        <w:body>
          <w:p><w:pPr><w:pStyle w:val="TOC1"/></w:pPr><w:r><w:t>1 引言\t1</w:t></w:r></w:p>
          <w:p><w:pPr><w:pStyle w:val="TOC2"/></w:pPr><w:r><w:t>1.1 背景\t2</w:t></w:r></w:p>
          <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 引言</w:t></w:r></w:p>
          <w:sectPr/>
        </w:body>
      </w:document>`,
    );
    const staticBundle = await parseDocxBytes(await staticZip.generateAsync({ type: 'uint8array' }));
    const staticExtracted = extractBodyWithCoverIndex(
      staticBundle,
      staticBundle.detectedCoverEndIndex,
      'markdown',
    );
    expect(staticExtracted.text).toContain('<!-- arc:toc id="toc-1" -->');
    expect(staticExtracted.text).not.toContain('1.1 背景');
    expect(staticExtracted.layoutSidecar?.tocBlocks).toHaveLength(1);
  });
});
