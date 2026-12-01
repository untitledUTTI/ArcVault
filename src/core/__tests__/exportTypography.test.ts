import JSZip from 'jszip';
import { DOMParser } from '@xmldom/xmldom';
import { describe, expect, it } from 'vitest';
import { CasObjectStore } from '../casStore';
import { exportToDocx } from '../ooxml/docxExporter';
import { extractBodyWithCoverIndex, parseDocxBytes } from '../ooxml/docxParser';
import {
  detectPaperLanguage,
  normalizeSmartQuotes,
  normalizeSmartQuotesAcrossSegments,
} from '../ooxml/exportTypography';
import { buildWordTemplateFromInspection, inspectDocxForTemplate } from '../ooxml/templateEngine';

function toBase64(bytes: Uint8Array): string {
  let bin = '';
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin);
}

interface ParsedRunInfo {
  text: string;
  ascii?: string;
  hAnsi?: string;
  eastAsia?: string;
  cs?: string;
  hint?: string;
  langVal?: string;
  langEa?: string;
  italic?: boolean;
}

interface ParsedParagraphInfo {
  fullText: string;
  runs: ParsedRunInfo[];
  instrTexts: string[];
}

function inspectDocumentParagraphs(docXml: string): ParsedParagraphInfo[] {
  const parser = new DOMParser();
  const dom = parser.parseFromString(docXml, 'application/xml');
  const pEls = dom.getElementsByTagName('w:p');
  const out: ParsedParagraphInfo[] = [];

  for (let i = 0; i < pEls.length; i++) {
    const pEl = pEls[i];
    const runs: ParsedRunInfo[] = [];
    const instrTexts: string[] = [];
    const rEls = pEl.getElementsByTagName('w:r');
    for (let j = 0; j < rEls.length; j++) {
      const rEl = rEls[j];
      const instrEls = rEl.getElementsByTagName('w:instrText');
      for (let k = 0; k < instrEls.length; k++) {
        instrTexts.push(instrEls[k].textContent ?? '');
      }
      const tEls = rEl.getElementsByTagName('w:t');
      let text = '';
      for (let k = 0; k < tEls.length; k++) {
        text += tEls[k].textContent ?? '';
      }
      if (!text) continue;
      const rPrEl = rEl.getElementsByTagName('w:rPr')[0];
      const rFontsEl = rPrEl?.getElementsByTagName('w:rFonts')[0];
      const langEl = rPrEl?.getElementsByTagName('w:lang')[0];
      const iEl = rPrEl?.getElementsByTagName('w:i')[0];
      runs.push({
        text,
        ascii: rFontsEl?.getAttribute('w:ascii') || undefined,
        hAnsi: rFontsEl?.getAttribute('w:hAnsi') || undefined,
        eastAsia: rFontsEl?.getAttribute('w:eastAsia') || undefined,
        cs: rFontsEl?.getAttribute('w:cs') || undefined,
        hint: rFontsEl?.getAttribute('w:hint') || undefined,
        langVal: langEl?.getAttribute('w:val') || undefined,
        langEa: langEl?.getAttribute('w:eastAsia') || undefined,
        italic: Boolean(iEl),
      });
    }
    out.push({
      fullText: runs.map((r) => r.text).join(''),
      runs,
      instrTexts,
    });
  }
  return out;
}

async function buildSchoolTemplateWithEastAsiaBody(options?: {
  useThemeFont?: boolean;
  westernFont?: string;
}): Promise<Uint8Array> {
  const westernFont = options?.westernFont ?? 'Times New Roman';
  const useTheme = Boolean(options?.useThemeFont);
  const zip = new JSZip();

  zip.file(
    '[Content_Types].xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  ${useTheme ? '<Override PartName="/word/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>' : ''}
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
  ${useTheme ? '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>' : ''}
</Relationships>`,
  );

  if (useTheme) {
    zip.file(
      'word/theme/theme1.xml',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="SchoolTheme">
  <a:themeElements>
    <a:fontScheme name="SchoolFonts">
      <a:majorFont><a:latin typeface="Arial"/><a:ea typeface="黑体"/></a:majorFont>
      <a:minorFont><a:latin typeface="${westernFont}"/><a:ea typeface="宋体"/></a:minorFont>
    </a:fontScheme>
  </a:themeElements>
</a:theme>`,
    );
  }

  const rFontsXml = useTheme
    ? '<w:rFonts w:asciiTheme="minorHAnsi" w:hAnsiTheme="minorHAnsi" w:eastAsiaTheme="minorEastAsia" w:hint="eastAsia"/>'
    : `<w:rFonts w:ascii="${westernFont}" w:hAnsi="${westernFont}" w:eastAsia="宋体" w:hint="eastAsia"/>`;

  zip.file(
    'word/styles.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
    <w:name w:val="Normal"/>
    <w:rPr>${rFontsXml}<w:sz w:val="24"/></w:rPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading1">
    <w:name w:val="Heading 1"/>
    <w:pPr><w:outlineLvl w:val="0"/></w:pPr>
    <w:rPr>${rFontsXml}<w:b/><w:sz w:val="32"/></w:rPr>
  </w:style>
</w:styles>`,
  );

  zip.file(
    'word/document.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 Introduction</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Normal"/></w:pPr><w:r><w:rPr>${rFontsXml}</w:rPr><w:t>Template body sample.</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>`,
  );

  return zip.generateAsync({ type: 'uint8array' });
}

describe('Export Paper Language & Typography Engine', () => {
  it('detects English papers even with Chinese abstract/keywords and Chinese papers with English abstract/references', () => {
    const enPaper = [
      '# 摘要',
      '这是一段很长的中文摘要，用来满足学校学位论文对中文摘要的要求，包含大量中文字符。',
      '关键词：深度学习；自然语言处理；学术写作',
      '# Abstract',
      'This dissertation investigates neural alignment in academic writing.',
      '# 1 Introduction',
      'In this chapter, we examine how researchers organize arguments across empirical sections.',
      '# References',
      '[1] García, M. 2024. Academic Style.',
    ].join('\n\n');

    expect(detectPaperLanguage(enPaper, 'markdown')).toBe('en');

    const zhPaper = [
      '# Abstract',
      'This paper explores institutional adaptation in urban governance with extensive English prose and terminology.',
      'Keywords: governance; institutions; reform',
      '# 1 引言',
      '本文探讨城市治理中的制度适应过程，并结合多案例比较研究方法进行分析。',
      '# 参考文献',
      '[1] López, J. 2023. Urban Governance.',
      '[2] Müller, K. 2022. Institutional Design.',
    ].join('\n\n');

    expect(detectPaperLanguage(zhPaper, 'markdown')).toBe('zh');
    expect(detectPaperLanguage('Hello world.', 'markdown')).toBe('en');
    expect(detectPaperLanguage('这是一篇中文短文。', 'markdown')).toBe('zh');
  });

  it('normalizes straight and fullwidth quotes into typographic curly quotes while preserving contractions, inline code, and math', () => {
    expect(normalizeSmartQuotes(`He said "hello" and 'world'.`, 'markdown')).toBe(
      'He said “hello” and ‘world’.',
    );
    expect(
      normalizeSmartQuotes(`It's O'Brien's view on authors' rights in the '90s and 1990's.`, 'markdown'),
    ).toBe('It’s O’Brien’s view on authors’ rights in the ’90s and 1990’s.');

    expect(normalizeSmartQuotes(`他说"你好"和'世界'然后离开。`, 'markdown')).toBe(
      '他说“你好”和‘世界’然后离开。',
    );
    expect(normalizeSmartQuotes(`他说＂你好＂和＇世界＇。`, 'markdown')).toBe(
      '他说“你好”和‘世界’。',
    );

    // Inline code and math remain untouched
    expect(
      normalizeSmartQuotes('Run `cmd "arg"` and $f\'(x) = "a"$ before "done".', 'markdown'),
    ).toBe('Run `cmd "arg"` and $f\'(x) = "a"$ before “done”.');

    // Cross-boundary inline formatting
    const cross = normalizeSmartQuotesAcrossSegments(
      [
        { text: 'He said ', convertible: true },
        { text: '"hello"', convertible: true },
        { text: ' and ', convertible: true },
        { text: 'Smith', convertible: true },
        { text: "'s work.", convertible: true },
      ],
      'markdown',
    );
    expect(cross.join('')).toBe('He said “hello” and Smith’s work.');
  });

  it('exports English paper with Chinese school template locking body quotes to half-width Western font while keeping Chinese abstract quotes EastAsia', async () => {
    const tplBytes = await buildSchoolTemplateWithEastAsiaBody({ westernFont: 'Times New Roman' });
    const cas = new CasObjectStore();
    const inspection = await inspectDocxForTemplate(tplBytes, 'school.docx');
    const tpl = await buildWordTemplateFromInspection({
      inspection,
      cas,
      name: '高校中文模板',
      coverEndBlockIndex: inspection.detectedCoverEndIndex,
      assignments: inspection.initialAssignments,
    });

    const bodyText = [
      '# 摘要',
      '本文探讨"语言规范"与\'符号排版\'问题。',
      '# 1 Introduction',
      `The author said "hello" and 'world', noting it's O'Brien's finding.`,
      'Math $f\'(x)$ and `code "raw"` stay intact.',
    ].join('\n\n');

    const outBytes = await exportToDocx({
      coverXmlNodes: [],
      bodyText,
      format: 'markdown',
      citationsSidecar: [],
      mode: 'clean',
      exportTemplate: tpl,
      templateBaseDocxBase64: cas.getText(tpl.word!.baseDocxCasHash!),
      paperLanguage: 'auto',
    });

    const outZip = await JSZip.loadAsync(outBytes);
    const docXml = await outZip.file('word/document.xml')!.async('string');
    const paras = inspectDocumentParagraphs(docXml);

    const zhAbsPara = paras.find((p) => p.fullText.includes('语言规范'));
    expect(zhAbsPara).toBeDefined();
    expect(zhAbsPara!.fullText).toBe('本文探讨“语言规范”与‘符号排版’问题。');
    const zhOpenQuoteRun = zhAbsPara!.runs.find((r) => r.text === '“');
    expect(zhOpenQuoteRun?.hint).toBe('eastAsia');
    expect(zhOpenQuoteRun?.langEa).toBe('zh-CN');

    const enBodyPara = paras.find((p) => p.fullText.includes('The author said'));
    expect(enBodyPara).toBeDefined();
    expect(enBodyPara!.fullText).toBe(
      'The author said “hello” and ‘world’, noting it’s O’Brien’s finding.',
    );
    expect(enBodyPara!.fullText).not.toContain('"');
    expect(enBodyPara!.fullText).not.toContain("'");

    const enQuoteRuns = enBodyPara!.runs.filter((r) => /[‘’“”]/.test(r.text));
    expect(enQuoteRuns.length).toBeGreaterThanOrEqual(4);
    for (const qr of enQuoteRuns) {
      expect(qr.ascii).toBe('Times New Roman');
      expect(qr.hAnsi).toBe('Times New Roman');
      expect(qr.eastAsia).toBe('Times New Roman');
      expect(qr.cs).toBe('Times New Roman');
      expect(qr.hint).toBe('default');
      expect(qr.langVal).toBe('en-US');
      expect(qr.langEa).toBe('en-US');
    }
  });

  it('exports Chinese paper converting straight quotes to hand-typed Chinese curly quotes with EastAsia hint', async () => {
    const tplBytes = await buildSchoolTemplateWithEastAsiaBody({ westernFont: 'Times New Roman' });
    const cas = new CasObjectStore();
    const inspection = await inspectDocxForTemplate(tplBytes, 'school_zh.docx');
    const tpl = await buildWordTemplateFromInspection({
      inspection,
      cas,
      name: '中文论文模板',
      coverEndBlockIndex: inspection.detectedCoverEndIndex,
      assignments: inspection.initialAssignments,
    });

    const bodyText = [
      '# 1 引言',
      `学者指出"语义边界"与'语用上下文'至关重要。`,
    ].join('\n\n');

    const outBytes = await exportToDocx({
      coverXmlNodes: [],
      bodyText,
      format: 'markdown',
      citationsSidecar: [],
      mode: 'clean',
      exportTemplate: tpl,
      templateBaseDocxBase64: cas.getText(tpl.word!.baseDocxCasHash!),
      paperLanguage: 'zh',
    });

    const outZip = await JSZip.loadAsync(outBytes);
    const docXml = await outZip.file('word/document.xml')!.async('string');
    const paras = inspectDocumentParagraphs(docXml);
    const p = paras.find((item) => item.fullText.includes('语义边界'));
    expect(p).toBeDefined();
    expect(p!.fullText).toBe('学者指出“语义边界”与‘语用上下文’至关重要。');
    const quoteRuns = p!.runs.filter((r) => /[‘’“”]/.test(r.text));
    expect(quoteRuns.length).toBe(4);
    for (const qr of quoteRuns) {
      expect(qr.hint).toBe('eastAsia');
      expect(qr.langEa).toBe('zh-CN');
    }
  });

  it('resolves theme-based body Western font (Georgia) and locks reference diacritics in verbatim, edited, and citation runs', async () => {
    const tplBytes = await buildSchoolTemplateWithEastAsiaBody({
      useThemeFont: true,
      westernFont: 'Georgia',
    });
    const cas = new CasObjectStore();
    const inspection = await inspectDocxForTemplate(tplBytes, 'theme_tpl.docx');
    const tpl = await buildWordTemplateFromInspection({
      inspection,
      cas,
      name: 'Theme Georgia Template',
      coverEndBlockIndex: inspection.detectedCoverEndIndex,
      assignments: inspection.initialAssignments,
    });

    // Source docx with verbatim reference entry (including italic book title and accented author), plus Zotero citation
    const srcZip = new JSZip();
    srcZip.file(
      '[Content_Types].xml',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>`,
    );
    srcZip.file(
      '_rels/.rels',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>`,
    );
    srcZip.file(
      'word/_rels/document.xml.rels',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>`,
    );
    srcZip.file(
      'word/styles.xml',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
  <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="Heading 1"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style>
  <w:style w:type="paragraph" w:styleId="SourceRefStyle">
    <w:name w:val="Source Ref Style"/>
    <w:rPr><w:rFonts w:eastAsia="宋体" w:ascii="SimSun" w:hint="eastAsia"/></w:rPr>
  </w:style>
</w:styles>`,
    );
    srcZip.file(
      'word/document.xml',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>1 Introduction</w:t></w:r></w:p>
    <w:p><w:r><w:t>Prior research </w:t></w:r><w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> ADDIN ZOTERO_ITEM CSL_CITATION {"citationID":"c1"} </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:rPr><w:rFonts w:eastAsia="宋体" w:hint="eastAsia"/></w:rPr><w:t>(García &amp; López, 2020)</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r><w:r><w:t> used "quotes".</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>References</w:t></w:r></w:p>
    <w:p><w:pPr><w:pStyle w:val="SourceRefStyle"/></w:pPr><w:r><w:rPr><w:rFonts w:eastAsia="宋体" w:hint="eastAsia"/><w:i/></w:rPr><w:t>García, M., &amp; López, J. 2020. Source Title.</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>`,
    );

    const srcBytes = await srcZip.generateAsync({ type: 'uint8array' });
    const srcBundle = await parseDocxBytes(srcBytes);
    const extracted = extractBodyWithCoverIndex(srcBundle, 0, 'markdown');
    const editedBody =
      extracted.text + '\n\nMüller, K., & Žižek, S. (NFD a\u0301). 2024. New Ref.';

    const outBytes = await exportToDocx({
      baseDocxBase64: toBase64(srcBytes),
      coverXmlNodes: extracted.coverXmlNodes,
      bodyText: editedBody,
      format: 'markdown',
      citationsSidecar: extracted.citationsSidecar,
      sectionBreaksSidecar: extracted.sectionBreaksSidecar,
      styleSidecar: extracted.styleSidecar,
      mode: 'clean',
      exportTemplate: tpl,
      templateBaseDocxBase64: cas.getText(tpl.word!.baseDocxCasHash!),
      paperLanguage: 'en',
    });

    const outZip = await JSZip.loadAsync(outBytes);
    const docXml = await outZip.file('word/document.xml')!.async('string');
    const paras = inspectDocumentParagraphs(docXml);

    // 1. Body citation & quotes
    const introPara = paras.find((p) => p.fullText.includes('Prior research'));
    expect(introPara).toBeDefined();
    expect(introPara!.instrTexts.join('')).toContain('ADDIN ZOTERO_ITEM');
    expect(introPara!.fullText).toContain('“quotes”');

    const citDiaRuns = introPara!.runs.filter((r) => /[íó]/.test(r.text));
    expect(citDiaRuns.length).toBe(2);
    for (const dr of citDiaRuns) {
      expect(dr.ascii).toBe('Georgia');
      expect(dr.hAnsi).toBe('Georgia');
      expect(dr.eastAsia).toBe('Georgia');
      expect(dr.cs).toBe('Georgia');
      expect(dr.hint).toBe('default');
      expect(dr.langVal).toBe('en-US');
      expect(dr.langEa).toBe('en-US');
    }

    // 2. Preserved verbatim reference entry keeps <w:i/> AND locks í, ó to Georgia
    const verbatimRef = paras.find((p) => p.fullText.includes('Source Title'));
    expect(verbatimRef).toBeDefined();
    const verbDiaRuns = verbatimRef!.runs.filter((r) => /[íó]/.test(r.text));
    expect(verbDiaRuns.length).toBe(2);
    for (const dr of verbDiaRuns) {
      expect(dr.ascii).toBe('Georgia');
      expect(dr.eastAsia).toBe('Georgia');
      expect(dr.hint).toBe('default');
      expect(dr.italic).toBe(true);
    }

    // 3. Newly added reference locks ü, Ž, ž, and atomic NFD a\u0301 to Georgia
    const newRef = paras.find((p) => p.fullText.includes('New Ref.'));
    expect(newRef).toBeDefined();
    const nfdRun = newRef!.runs.find((r) => r.text.includes('a\u0301'));
    expect(nfdRun).toBeDefined();
    expect(nfdRun!.text).toBe('a\u0301');
    expect(nfdRun!.ascii).toBe('Georgia');
    expect(nfdRun!.eastAsia).toBe('Georgia');
    expect(nfdRun!.hint).toBe('default');

    const diaRuns = newRef!.runs.filter((r) => /[üŽž]/.test(r.text));
    expect(diaRuns.length).toBeGreaterThanOrEqual(2);
    for (const dr of diaRuns) {
      expect(dr.ascii).toBe('Georgia');
      expect(dr.hAnsi).toBe('Georgia');
      expect(dr.eastAsia).toBe('Georgia');
      expect(dr.cs).toBe('Georgia');
      expect(dr.hint).toBe('default');
      expect(dr.langVal).toBe('en-US');
      expect(dr.langEa).toBe('en-US');
    }
  });
});
