import JSZip from 'jszip';
import { DOMParser } from '@xmldom/xmldom';
import { describe, expect, it } from 'vitest';
import { exportToDocx } from '../ooxml/docxExporter';
import { extractBodyWithCoverIndex, parseDocxBytes } from '../ooxml/docxParser';
import {
  analyzeWorkTitles,
  applyWorkTitlesToBlockText,
  applyWorkTitlesToDocumentText,
  applyWorkTitlesToOoxml,
  parseAiWorkTitleResponse,
} from '../ooxml/exportWorkTitles';
import { classifyEditedBlock } from '../ooxml/tableQuoteEngine';

function toBase64(bytes: Uint8Array): string {
  let bin = '';
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin);
}

function inspectParagraphs(docXml: string): Array<{
  fullText: string;
  runs: Array<{ text: string; italic: boolean; bold: boolean }>;
}> {
  const parser = new DOMParser();
  const dom = parser.parseFromString(docXml, 'application/xml');
  const pEls = dom.getElementsByTagName('w:p');
  const out: Array<{
    fullText: string;
    runs: Array<{ text: string; italic: boolean; bold: boolean }>;
  }> = [];

  for (let i = 0; i < pEls.length; i++) {
    const pEl = pEls[i];
    const rEls = pEl.getElementsByTagName('w:r');
    const runs: Array<{ text: string; italic: boolean; bold: boolean }> = [];
    for (let j = 0; j < rEls.length; j++) {
      const rEl = rEls[j];
      const tEls = rEl.getElementsByTagName('w:t');
      let txt = '';
      for (let k = 0; k < tEls.length; k++) txt += tEls[k].textContent ?? '';
      if (!txt) continue;
      const rPr = rEl.getElementsByTagName('w:rPr')[0];
      const iEl = rPr?.getElementsByTagName('w:i')[0];
      const bEl = rPr?.getElementsByTagName('w:b')[0];
      const iVal = iEl ? (iEl.getAttribute('w:val') || iEl.getAttribute('val') || '').toLowerCase() : '';
      const bVal = bEl ? (bEl.getAttribute('w:val') || bEl.getAttribute('val') || '').toLowerCase() : '';
      runs.push({
        text: txt,
        italic: Boolean(iEl) && iVal !== '0' && iVal !== 'false',
        bold: Boolean(bEl) && bVal !== '0' && bVal !== 'false',
      });
    }
    out.push({ fullText: runs.map((r) => r.text).join(''), runs });
  }
  return out;
}

describe('Intelligent work-title detection & export formatting', () => {
  it('detects Chinese book cues and canonical classics while skipping 《》, GB/T 7714 refs, and protected spans', () => {
    const md = [
      '# 1 引言',
      '作者在资本论一书中深入剖析了价值形式，并参考了《道德经》的思想。',
      '费孝通著有“乡土中国”，而《红楼梦》与史记在文学史中同样重要。',
      '学者提出了“数字人文导论”这一概念，并访问 https://example.com/资本论。',
      '[1] 马克思. 资本论[M]. 北京: 人民出版社, 2004.',
    ].join('\n\n');

    const analysis = analyzeWorkTitles({
      bodyText: md,
      format: 'markdown',
      paperLanguage: 'zh',
    });

    const recTexts = analysis.recommendedItems.map((i) => i.text);
    expect(recTexts).toContain('资本论');
    expect(recTexts).toContain('乡土中国');
    expect(recTexts).toContain('史记');
    // Already wrapped in 《...》 should NOT be duplicated
    expect(recTexts).not.toContain('道德经');
    expect(recTexts).not.toContain('红楼梦');
    // GB/T 7714 [M] reference entry (blockIndex 4) must NOT trigger Chinese 《》
    expect(analysis.recommendedItems.some((i) => i.blockIndex === 4)).toBe(false);
    // URL occurrence must NOT be matched
    expect(
      analysis.recommendedItems.some((i) => i.blockIndex === 3 && i.text === '资本论'),
    ).toBe(false);

    // Quoted CJK title in block 3 should be classified as suspected (not active by default)
    const suspect = analysis.suspectedItems.find((i) => i.text === '数字人文导论');
    expect(suspect).toBeDefined();
    expect(suspect!.suggestedStyle).toBe('guillemet');
    expect(suspect!.wrappedInQuotes).toBe(true);
  });

  it('detects English contextual book titles & APA reference book titles, skips org/tech stopwords, and flags Latin expressions as suspected', () => {
    const md = [
      '# 1 Literature Review',
      'As Kuhn argued in his book The Structure of Scientific Revolutions, paradigms shift over time.',
      'We also build on On the Origin of Species (1859) and in vitro experiments at Stanford University using Deep Neural Network.',
      'Meanwhile, *Thinking, Fast and Slow* is already italicized and $The Wealth of Nations$ is math.',
      '# References',
      'Smith, J. (2021). Modern Statistical Methods. Cambridge University Press.',
    ].join('\n\n');

    const analysis = analyzeWorkTitles({
      bodyText: md,
      format: 'markdown',
      paperLanguage: 'en',
    });

    const recTexts = analysis.recommendedItems.map((i) => i.text);
    expect(recTexts).toContain('The Structure of Scientific Revolutions');
    expect(recTexts).toContain('On the Origin of Species');
    expect(recTexts).toContain('Modern Statistical Methods');
    expect(recTexts).not.toContain('Stanford University');
    expect(recTexts).not.toContain('Deep Neural Network');
    expect(recTexts).not.toContain('Thinking, Fast and Slow');
    expect(recTexts).not.toContain('The Wealth of Nations');

    const latinSuspect = analysis.suspectedItems.find((i) => i.text === 'in vitro');
    expect(latinSuspect).toBeDefined();
    expect(latinSuspect!.suggestedStyle).toBe('italic');
  });

  it('supports user overrides (italic / guillemet / ignore), custom terms, and applies cleanly to Markdown and LaTeX', () => {
    const md = [
      '本文分析了存在与时间和“数字人文导论”以及 [@zotero:001] 的关系。',
      'See also The Structure of Scientific Revolutions (1962) and Custom Monograph.',
    ].join('\n\n');

    const initial = analyzeWorkTitles({
      bodyText: md,
      format: 'markdown',
      paperLanguage: 'zh',
      customTerms: [{ text: 'Custom Monograph', style: 'italic' }],
    });

    const beiIdx = initial.recommendedItems.find((i) => i.text === '存在与时间')!;
    const sus = initial.suspectedItems.find((i) => i.text === '数字人文导论')!;
    const kuhn = initial.recommendedItems.find(
      (i) => i.text === 'The Structure of Scientific Revolutions',
    )!;
    const custom = initial.recommendedItems.find((i) => i.text === 'Custom Monograph')!;

    expect(beiIdx).toBeDefined();
    expect(custom.source).toBe('manual');

    // User confirms suspect as guillemet, switches kuhn to ignore, leaves 存在与时间 as guillemet
    const confirmed = analyzeWorkTitles({
      bodyText: md,
      format: 'markdown',
      paperLanguage: 'zh',
      customTerms: [{ text: 'Custom Monograph', style: 'italic' }],
      overrides: {
        [sus.key]: 'guillemet',
        [kuhn.key]: 'ignore',
      },
    });

    const mdOut = applyWorkTitlesToDocumentText(md, 'markdown', confirmed.effectiveDecisions);
    expect(mdOut).toContain('《存在与时间》');
    expect(mdOut).toContain('《数字人文导论》');
    expect(mdOut).not.toContain('“《数字人文导论》”');
    expect(mdOut).toContain('[@zotero:001]');
    expect(mdOut).toContain('*Custom Monograph*');
    expect(mdOut).not.toContain('*The Structure of Scientific Revolutions*');

    const texBlock = applyWorkTitlesToBlockText(
      'See Custom Monograph and “数字人文导论”.',
      'latex',
      [
        { blockIndex: 0, text: 'Custom Monograph', style: 'italic' },
        {
          blockIndex: 0,
          text: '数字人文导论',
          style: 'guillemet',
          replaceSurroundingQuotes: true,
        },
      ],
    );
    expect(texBlock).toBe('See \\textit{Custom Monograph} and 《数字人文导论》.');
  });

  it('excludes cover nodes and applies both italic and guillemet formatting in verbatim lossless Word .docx export', async () => {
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
</w:styles>`,
    );
    srcZip.file(
      'word/document.xml',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>Cover Thesis on The Origin of Species and 资本论</w:t></w:r></w:p>
    <w:p><w:r><w:t>摘要</w:t></w:r></w:p>
    <w:p><w:r><w:t>关键词：科学哲学；范式转移</w:t></w:r></w:p>
    <w:p><w:r><w:t>In his book The Structure of Scientific Revolutions, Kuhn cites 资本论一书.</w:t></w:r></w:p>
    <w:sectPr/>
  </w:body>
</w:document>`,
    );

    const srcBytes = await srcZip.generateAsync({ type: 'uint8array' });
    const srcBundle = await parseDocxBytes(srcBytes);
    const extracted = extractBodyWithCoverIndex(srcBundle, 1, 'markdown');

    const analysis = analyzeWorkTitles({
      bodyText: extracted.text,
      format: 'markdown',
      paperLanguage: 'zh',
      styleSidecar: extracted.styleSidecar,
    });

    expect(analysis.effectiveDecisions.some((d) => d.text === 'The Structure of Scientific Revolutions')).toBe(true);
    expect(analysis.effectiveDecisions.some((d) => d.text === '资本论')).toBe(true);

    const outBytes = await exportToDocx({
      baseDocxBase64: toBase64(srcBytes),
      coverXmlNodes: extracted.coverXmlNodes,
      bodyText: extracted.text,
      format: 'markdown',
      citationsSidecar: extracted.citationsSidecar,
      sectionBreaksSidecar: extracted.sectionBreaksSidecar,
      styleSidecar: extracted.styleSidecar,
      mode: 'clean',
      paperLanguage: 'zh',
      workTitleDecisions: analysis.effectiveDecisions,
    });

    const outZip = await JSZip.loadAsync(outBytes);
    const outDocXml = await outZip.file('word/document.xml')!.async('string');
    const paras = inspectParagraphs(outDocXml);

    // 1. Cover untouched (neither italic nor 《》 added)
    const coverPara = paras.find((p) => p.fullText.includes('Cover Thesis'));
    expect(coverPara).toBeDefined();
    expect(coverPara!.fullText).toBe('Cover Thesis on The Origin of Species and 资本论');
    expect(coverPara!.runs.every((r) => !r.italic)).toBe(true);

    // 2. Keyword prefix bolded
    const kwPara = paras.find((p) => p.fullText.includes('科学哲学'));
    expect(kwPara).toBeDefined();
    expect(kwPara!.runs[0].text).toBe('关键词：');
    expect(kwPara!.runs[0].bold).toBe(true);

    // 3. Body paragraph formatted with italic English title + 《资本论》
    const bodyPara = paras.find((p) => p.fullText.includes('Kuhn cites'));
    expect(bodyPara).toBeDefined();
    expect(bodyPara!.fullText).toContain('《资本论》一书');
    const italicRun = bodyPara!.runs.find((r) => r.text === 'The Structure of Scientific Revolutions');
    expect(italicRun).toBeDefined();
    expect(italicRun!.italic).toBe(true);
    const nonItalicRun = bodyPara!.runs.find((r) => r.text.includes('Kuhn cites'));
    expect(nonItalicRun?.italic).toBe(false);
  });

  it('applyWorkTitlesToOoxml strips surrounding quotes when replacing quoted titles', () => {
    const rawP = '<w:p><w:r><w:t>作者著有“乡土中国”一书。</w:t></w:r></w:p>';
    const out = applyWorkTitlesToOoxml(rawP, [
      { blockIndex: 0, text: '乡土中国', style: 'guillemet', replaceSurroundingQuotes: true },
    ]);
    const paras = inspectParagraphs(
      `<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>${out}</w:body></w:document>`,
    );
    expect(paras[0].fullText).toBe('作者著有《乡土中国》一书。');
  });

  it('parseAiWorkTitleResponse strips <think> tags and rejects hallucinated titles not in the block', () => {
    const blocks = [classifyEditedBlock('We read The Myth of Sisyphus carefully.', 'markdown')!];
    const rawResp = `<think>Reasoning about titles...</think>
    [
      {"blockIndex": 0, "text": "The Myth of Sisyphus", "style": "italic", "reason": "Book"},
      {"blockIndex": 0, "text": "Hallucinated Book Name", "style": "italic", "reason": "Fake"},
      {"blockIndex": 99, "text": "Out Of Range", "style": "italic"}
    ]`;
    const parsed = parseAiWorkTitleResponse(rawResp, blocks);
    expect(parsed).toHaveLength(1);
    expect(parsed[0].text).toBe('The Myth of Sisyphus');
    expect(parsed[0].style).toBe('italic');
  });
});
