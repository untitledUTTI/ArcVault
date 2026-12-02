import JSZip from 'jszip';
import { describe, expect, it } from 'vitest';
import {
  extractBodyWithCoverIndex,
  INSERTION_ANCHOR_TOKEN,
  parseDocxBytes,
} from '../ooxml/docxParser';
import { applyAnnotationTextReplacement } from '../commandHistory';

async function buildCustomDocx(bodyInnerXml: string, opts?: { footnotesXml?: string }): Promise<Uint8Array> {
  const zip = new JSZip();
  zip.file(
    '[Content_Types].xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  ${opts?.footnotesXml ? '<Override PartName="/word/footnotes.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footnotes+xml"/>' : ''}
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
  ${opts?.footnotesXml ? '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footnotes" Target="footnotes.xml"/>' : ''}
</Relationships>`,
  );
  zip.file(
    'word/styles.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
  <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/></w:style>
</w:styles>`,
  );
  if (opts?.footnotesXml) {
    zip.file('word/footnotes.xml', opts.footnotesXml);
  }
  zip.file(
    'word/document.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <w:body>
    ${bodyInnerXml}
    <w:sectPr/>
  </w:body>
</w:document>`,
  );
  return zip.generateAsync({ type: 'uint8array' });
}

function assertAnchorInvariants(text: string, annotations: ReturnType<typeof extractBodyWithCoverIndex>['annotations']) {
  for (const ann of annotations) {
    if (ann.type !== 'revision') continue;
    const slice = text.slice(ann.anchorStart, ann.anchorEnd);
    if (ann.revisionKind === 'insert') {
      expect(slice).toBe(INSERTION_ANCHOR_TOKEN);
    } else {
      expect(slice).toBe(ann.originalText);
    }
  }
}

describe('Revision Coalescing (anti-shredding)', () => {
  it('merges consecutive w:ins runs and consecutive w:del runs by the same author', async () => {
    const bytes = await buildCustomDocx(`
      <w:p>
        <w:r><w:t>本文提出</w:t></w:r>
        <w:ins w:id="1" w:author="李导师" w:date="2026-12-01T10:00:00Z"><w:r><w:t>一种基于分层索引的</w:t></w:r></w:ins>
        <w:ins w:id="2" w:author="李导师" w:date="2026-12-01T10:00:01Z"><w:r><w:t>自适应局部检索</w:t></w:r></w:ins>
        <w:ins w:id="3" w:author="李导师" w:date="2026-12-01T10:00:02Z"><w:r><w:t>与动态对齐框架，能够显著提升长文档召回精度</w:t></w:r></w:ins>
        <w:r><w:t>，并</w:t></w:r>
        <w:del w:id="4" w:author="李导师" w:date="2026-12-01T10:01:00Z"><w:r><w:delText>大幅</w:delText></w:r></w:del>
        <w:del w:id="5" w:author="李导师" w:date="2026-12-01T10:01:01Z"><w:r><w:delText>降低不必要的计算</w:delText></w:r></w:del>
        <w:r><w:t>降低系统延迟。</w:t></w:r>
      </w:p>
    `);

    const bundle = await parseDocxBytes(bytes);
    const extracted = extractBodyWithCoverIndex(bundle, 0, 'markdown');
    const revs = extracted.annotations.filter((a) => a.type === 'revision');

    expect(revs).toHaveLength(2);
    expect(revs[0].revisionKind).toBe('insert');
    expect(revs[0].suggestedText).toBe('一种基于分层索引的自适应局部检索与动态对齐框架，能够显著提升长文档召回精度');
    expect(revs[1].revisionKind).toBe('delete');
    expect(revs[1].originalText).toBe('大幅降低不必要的计算');
    expect(extracted.text.split(INSERTION_ANCHOR_TOKEN).length - 1).toBe(1);
    assertAnchorInvariants(extracted.text, extracted.annotations);
  });

  it('ignores invisible Word XML nodes (proofErr, bookmarkStart/End, empty runs) and merges reverse ins+del & alternating chains', async () => {
    const bytes = await buildCustomDocx(`
      <w:p>
        <w:r><w:t>前缀：</w:t></w:r>
        <w:del w:id="1" w:author="王导师" w:date="2026-12-01T10:00:00Z"><w:r><w:delText>旧方案</w:delText></w:r></w:del>
        <w:proofErr w:type="spellStart"/>
        <w:bookmarkStart w:id="0" w:name="_GoBack"/>
        <w:bookmarkEnd w:id="0"/>
        <w:r><w:lastRenderedPageBreak/></w:r>
        <w:ins w:id="2" w:author="王导师" w:date="2026-12-01T10:00:01Z"><w:r><w:t>新方案</w:t></w:r></w:ins>
        <w:del w:id="3" w:author="王导师" w:date="2026-12-01T10:00:02Z"><w:r><w:delText>效果差</w:delText></w:r></w:del>
        <w:ins w:id="4" w:author="王导师" w:date="2026-12-01T10:00:03Z"><w:r><w:t>鲁棒性强</w:t></w:r></w:ins>
        <w:r><w:t>。另外，</w:t></w:r>
        <w:ins w:id="5" w:author="王导师" w:date="2026-12-01T10:02:00Z"><w:r><w:t>逆序新词</w:t></w:r></w:ins>
        <w:del w:id="6" w:author="王导师" w:date="2026-12-01T10:02:01Z"><w:r><w:delText>逆序旧词</w:delText></w:r></w:del>
        <w:r><w:t>。</w:t></w:r>
      </w:p>
    `);

    const bundle = await parseDocxBytes(bytes);
    const extracted = extractBodyWithCoverIndex(bundle, 0, 'markdown');
    const revs = extracted.annotations.filter((a) => a.type === 'revision');

    expect(revs).toHaveLength(2);
    expect(revs[0].revisionKind).toBe('replace');
    expect(revs[0].originalText).toBe('旧方案效果差');
    expect(revs[0].suggestedText).toBe('新方案鲁棒性强');
    expect(revs[1].revisionKind).toBe('replace');
    expect(revs[1].originalText).toBe('逆序旧词');
    expect(revs[1].suggestedText).toBe('逆序新词');
    assertAnchorInvariants(extracted.text, extracted.annotations);
  });

  it('excludes nested w:del inside w:ins and handles w:moveFrom / w:moveTo and w:hyperlink revisions', async () => {
    const bytes = await buildCustomDocx(`
      <w:p>
        <w:ins w:id="1" w:author="张导师" w:date="2026-12-01T11:00:00Z">
          <w:r><w:t>保留新增A</w:t></w:r>
          <w:del w:id="2" w:author="张导师" w:date="2026-12-01T11:01:00Z"><w:r><w:delText>被撤回的草稿</w:delText></w:r></w:del>
          <w:r><w:t>与保留新增B</w:t></w:r>
        </w:ins>
        <w:r><w:t>；参考以下网页地址中的详细参数配置</w:t></w:r>
        <w:hyperlink r:id="rId99">
          <w:del w:id="3" w:author="张导师" w:date="2026-12-01T11:02:00Z"><w:r><w:delText>旧链接文本</w:delText></w:r></w:del>
          <w:ins w:id="4" w:author="张导师" w:date="2026-12-01T11:02:01Z"><w:r><w:t>新链接文本</w:t></w:r></w:ins>
        </w:hyperlink>
        <w:r><w:t>，以及后续章节调整后的实验对比分析</w:t></w:r>
        <w:moveFrom w:id="5" w:author="张导师" w:date="2026-12-01T11:03:00Z"><w:r><w:delText>移动前段落</w:delText></w:r></w:moveFrom>
        <w:moveTo w:id="6" w:author="张导师" w:date="2026-12-01T11:03:01Z"><w:r><w:t>移动后段落</w:t></w:r></w:moveTo>
      </w:p>
    `);

    const bundle = await parseDocxBytes(bytes);
    const extracted = extractBodyWithCoverIndex(bundle, 0, 'markdown');
    const revs = extracted.annotations.filter((a) => a.type === 'revision');

    expect(revs).toHaveLength(3);
    expect(revs[0].revisionKind).toBe('insert');
    expect(revs[0].suggestedText).toBe('保留新增A与保留新增B');
    expect(revs[0].suggestedText).not.toContain('被撤回的草稿');
    expect(revs[1].revisionKind).toBe('replace');
    expect(revs[1].originalText).toBe('旧链接文本');
    expect(revs[1].suggestedText).toBe('新链接文本');
    expect(revs[2].revisionKind).toBe('replace');
    expect(revs[2].originalText).toBe('移动前段落');
    expect(revs[2].suggestedText).toBe('移动后段落');
    assertAnchorInvariants(extracted.text, extracted.annotations);
  });

  it('coalesces dense Chinese sentence rewrite into a single replace revision with exact Accept/Reject output', async () => {
    const bytes = await buildCustomDocx(`
      <w:p>
        <w:r><w:t>针对上述问题，</w:t></w:r>
        <w:del w:id="1" w:author="李教授" w:date="2026-12-01T12:00:00Z"><w:r><w:delText>我们设计</w:delText></w:r></w:del>
        <w:ins w:id="2" w:author="李教授" w:date="2026-12-01T12:00:01Z"><w:r><w:t>本文提出</w:t></w:r></w:ins>
        <w:r><w:t>了一种</w:t></w:r>
        <w:del w:id="3" w:author="李教授" w:date="2026-12-01T12:00:02Z"><w:r><w:delText>简单高效的</w:delText></w:r></w:del>
        <w:ins w:id="4" w:author="李教授" w:date="2026-12-01T12:00:03Z"><w:r><w:t>自适应分层</w:t></w:r></w:ins>
        <w:r><w:t>算法</w:t></w:r>
        <w:ins w:id="5" w:author="李教授" w:date="2026-12-01T12:00:04Z"><w:r><w:t>框架</w:t></w:r></w:ins>
        <w:r><w:t>，</w:t></w:r>
        <w:del w:id="6" w:author="李教授" w:date="2026-12-01T12:00:05Z"><w:r><w:delText>能够有效处理</w:delText></w:r></w:del>
        <w:ins w:id="7" w:author="李教授" w:date="2026-12-01T12:00:06Z"><w:r><w:t>以鲁棒地应对</w:t></w:r></w:ins>
        <w:r><w:t>在复杂</w:t></w:r>
        <w:del w:id="8" w:author="李教授" w:date="2026-12-01T12:00:07Z"><w:r><w:delText>环境下</w:delText></w:r></w:del>
        <w:ins w:id="9" w:author="李教授" w:date="2026-12-01T12:00:08Z"><w:r><w:t>多模态噪声干扰</w:t></w:r></w:ins>
        <w:r><w:t>场景</w:t></w:r>
        <w:ins w:id="10" w:author="李教授" w:date="2026-12-01T12:00:09Z"><w:r><w:t>下的对齐漂移问题</w:t></w:r></w:ins>
        <w:r><w:t>。</w:t></w:r>
      </w:p>
    `);

    const bundle = await parseDocxBytes(bytes);
    const extracted = extractBodyWithCoverIndex(bundle, 0, 'markdown');
    const revs = extracted.annotations.filter((a) => a.type === 'revision');

    expect(extracted.text).toBe('针对上述问题，我们设计了一种简单高效的算法，能够有效处理在复杂环境下场景。');
    expect(revs).toHaveLength(1);
    expect(revs[0].revisionKind).toBe('replace');
    expect(revs[0].originalText).toBe('我们设计了一种简单高效的算法，能够有效处理在复杂环境下场景');
    expect(revs[0].suggestedText).toBe('本文提出了一种自适应分层算法框架，以鲁棒地应对在复杂多模态噪声干扰场景下的对齐漂移问题');
    assertAnchorInvariants(extracted.text, extracted.annotations);

    const accepted = applyAnnotationTextReplacement({
      text: extracted.text,
      annotations: extracted.annotations,
      targetId: revs[0].id,
      replacementText: revs[0].suggestedText ?? '',
      newStatus: 'accepted',
    });
    expect(accepted.text).toBe(
      '针对上述问题，本文提出了一种自适应分层算法框架，以鲁棒地应对在复杂多模态噪声干扰场景下的对齐漂移问题。',
    );
  });

  it('coalesces dense English sentence rewrite into a single replace revision', async () => {
    const bytes = await buildCustomDocx(`
      <w:p>
        <w:r><w:t>Introduction: </w:t></w:r>
        <w:del w:id="1" w:author="Advisor" w:date="2026-12-01T12:00:00Z"><w:r><w:delText>We build</w:delText></w:r></w:del>
        <w:ins w:id="2" w:author="Advisor" w:date="2026-12-01T12:00:01Z"><w:r><w:t>We propose</w:t></w:r></w:ins>
        <w:r><w:t> a </w:t></w:r>
        <w:del w:id="3" w:author="Advisor" w:date="2026-12-01T12:00:02Z"><w:r><w:delText>fast</w:delText></w:r></w:del>
        <w:ins w:id="4" w:author="Advisor" w:date="2026-12-01T12:00:03Z"><w:r><w:t>scalable hierarchical</w:t></w:r></w:ins>
        <w:r><w:t> method </w:t></w:r>
        <w:del w:id="5" w:author="Advisor" w:date="2026-12-01T12:00:04Z"><w:r><w:delText>for</w:delText></w:r></w:del>
        <w:ins w:id="6" w:author="Advisor" w:date="2026-12-01T12:00:05Z"><w:r><w:t>to address</w:t></w:r></w:ins>
        <w:r><w:t> long-document retrieval.</w:t></w:r>
      </w:p>
    `);

    const bundle = await parseDocxBytes(bytes);
    const extracted = extractBodyWithCoverIndex(bundle, 0, 'markdown');
    const revs = extracted.annotations.filter((a) => a.type === 'revision');

    expect(revs).toHaveLength(1);
    expect(revs[0].revisionKind).toBe('replace');
    expect(revs[0].originalText).toBe('We build a fast method for');
    expect(revs[0].suggestedText).toBe('We propose a scalable hierarchical method to address');
    assertAnchorInvariants(extracted.text, extracted.annotations);
  });

  it('stitches multi-paragraph insertions (with and without pPr/rPr/ins) and multi-paragraph deletions', async () => {
    const bytesWithParaMarks = await buildCustomDocx(`
      <w:p><w:r><w:t>引言第一段。</w:t></w:r></w:p>
      <w:p>
        <w:pPr><w:rPr><w:ins w:id="10" w:author="李教授" w:date="2026-12-01T13:00:00Z"/></w:rPr></w:pPr>
        <w:ins w:id="11" w:author="李教授" w:date="2026-12-01T13:00:00Z"><w:r><w:t>补充说明第一段。</w:t></w:r></w:ins>
      </w:p>
      <w:p>
        <w:pPr><w:rPr><w:ins w:id="12" w:author="李教授" w:date="2026-12-01T13:00:01Z"/></w:rPr></w:pPr>
        <w:ins w:id="13" w:author="李教授" w:date="2026-12-01T13:00:01Z"><w:r><w:t>补充说明第二段。</w:t></w:r></w:ins>
      </w:p>
      <w:p>
        <w:pPr><w:rPr><w:ins w:id="14" w:author="李教授" w:date="2026-12-01T13:00:02Z"/></w:rPr></w:pPr>
      </w:p>
      <w:p>
        <w:ins w:id="15" w:author="李教授" w:date="2026-12-01T13:00:03Z"><w:r><w:t>补充说明第三段。</w:t></w:r></w:ins>
      </w:p>
      <w:p><w:r><w:t>后续原有正文。</w:t></w:r></w:p>
    `);

    const bundle1 = await parseDocxBytes(bytesWithParaMarks);
    const extracted1 = extractBodyWithCoverIndex(bundle1, 0, 'markdown');
    const revs1 = extracted1.annotations.filter((a) => a.type === 'revision');

    expect(revs1).toHaveLength(1);
    expect(revs1[0].revisionKind).toBe('insert');
    expect(revs1[0].suggestedText).toBe('补充说明第一段。\n\n补充说明第二段。\n\n补充说明第三段。');
    expect(extracted1.text.split(INSERTION_ANCHOR_TOKEN).length - 1).toBe(1);
    assertAnchorInvariants(extracted1.text, extracted1.annotations);

    // Mid-paragraph Enter split + multi-paragraph deletion
    const bytesMidSplitAndDel = await buildCustomDocx(`
      <w:p>
        <w:pPr><w:rPr><w:ins w:id="20" w:author="李教授" w:date="2026-12-01T14:00:00Z"/></w:rPr></w:pPr>
        <w:r><w:t>原句前半</w:t></w:r>
        <w:ins w:id="21" w:author="李教授" w:date="2026-12-01T14:00:00Z"><w:r><w:t>插入段A</w:t></w:r></w:ins>
      </w:p>
      <w:p>
        <w:ins w:id="22" w:author="李教授" w:date="2026-12-01T14:00:01Z"><w:r><w:t>插入段B</w:t></w:r></w:ins>
        <w:r><w:t>原句后半</w:t></w:r>
      </w:p>
      <w:p>
        <w:pPr><w:rPr><w:del w:id="30" w:author="李教授" w:date="2026-12-01T15:00:00Z"/></w:rPr></w:pPr>
        <w:del w:id="31" w:author="李教授" w:date="2026-12-01T15:00:00Z"><w:r><w:delText>待删第一段</w:delText></w:r></w:del>
      </w:p>
      <w:p>
        <w:del w:id="32" w:author="李教授" w:date="2026-12-01T15:00:01Z"><w:r><w:delText>待删第二段</w:delText></w:r></w:del>
      </w:p>
    `);

    const bundle2 = await parseDocxBytes(bytesMidSplitAndDel);
    const extracted2 = extractBodyWithCoverIndex(bundle2, 0, 'markdown');
    const revs2 = extracted2.annotations.filter((a) => a.type === 'revision');

    expect(revs2).toHaveLength(2);
    expect(revs2[0].revisionKind).toBe('insert');
    expect(revs2[0].suggestedText).toBe('插入段A\n\n插入段B');
    expect(revs2[1].revisionKind).toBe('delete');
    expect(revs2[1].originalText).toBe('待删第一段\n\n待删第二段');
    assertAnchorInvariants(extracted2.text, extracted2.annotations);

    // WPS-style consecutive pure-insert paragraphs without pPr/rPr/ins
    const bytesWpsFallback = await buildCustomDocx(`
      <w:p><w:ins w:id="40" w:author="WPS导师" w:date="2026-12-01T16:00:00Z"><w:r><w:t>第一段新增内容。</w:t></w:r></w:ins></w:p>
      <w:p><w:ins w:id="41" w:author="WPS导师" w:date="2026-12-01T16:00:01Z"><w:r><w:t>第二段新增内容。</w:t></w:r></w:ins></w:p>
    `);
    const bundle3 = await parseDocxBytes(bytesWpsFallback);
    const extracted3 = extractBodyWithCoverIndex(bundle3, 0, 'markdown');
    const revs3 = extracted3.annotations.filter((a) => a.type === 'revision');
    expect(revs3).toHaveLength(1);
    expect(revs3[0].suggestedText).toBe('第一段新增内容。\n\n第二段新增内容。');
    assertAnchorInvariants(extracted3.text, extracted3.annotations);
  });

  it('never merges different authors, protected citation/footnote anchors, or distant edits in the same paragraph', async () => {
    const bytes = await buildCustomDocx(
      `
      <w:p>
        <w:ins w:id="1" w:author="导师A" w:date="2026-12-01T10:00:00Z"><w:r><w:t>导师A的建议</w:t></w:r></w:ins>
        <w:ins w:id="2" w:author="导师B" w:date="2026-12-01T10:01:00Z"><w:r><w:t>导师B的建议</w:t></w:r></w:ins>
        <w:r><w:t>这一段后面还有很长的未修改学术讨论内容用来隔开两处独立修订，确保不会跨长文本错误合并。</w:t></w:r>
        <w:del w:id="3" w:author="导师A" w:date="2026-12-01T10:02:00Z"><w:r><w:delText>旧词甲</w:delText></w:r></w:del>
        <w:r><w:footnoteReference w:id="1"/></w:r>
        <w:ins w:id="4" w:author="导师A" w:date="2026-12-01T10:02:01Z"><w:r><w:t>新词乙</w:t></w:r></w:ins>
        <w:r><w:t>以及</w:t></w:r>
        <w:del w:id="5" w:author="导师A" w:date="2026-12-01T10:03:00Z"><w:r><w:delText>旧词丙</w:delText></w:r></w:del>
        <w:r><w:fldChar w:fldCharType="begin"/></w:r>
        <w:r><w:instrText xml:space="preserve"> ADDIN ZOTERO_ITEM CSL_CITATION {"id":"z1"} </w:instrText></w:r>
        <w:r><w:fldChar w:fldCharType="separate"/></w:r>
        <w:r><w:t>[1]</w:t></w:r>
        <w:r><w:fldChar w:fldCharType="end"/></w:r>
        <w:ins w:id="6" w:author="导师A" w:date="2026-12-01T10:03:01Z"><w:r><w:t>新词丁</w:t></w:r></w:ins>
      </w:p>
    `,
      {
        footnotesXml: `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:footnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:footnote w:id="1"><w:p><w:r><w:t>脚注说明</w:t></w:r></w:p></w:footnote>
</w:footnotes>`,
      },
    );

    const bundle = await parseDocxBytes(bytes);
    const extracted = extractBodyWithCoverIndex(bundle, 0, 'markdown');
    const revs = extracted.annotations.filter((a) => a.type === 'revision');

    // Should remain 6 distinct revisions (author split + long gap + footnote shield + Zotero shield)
    expect(revs).toHaveLength(6);
    expect(revs[0].author).toBe('导师A');
    expect(revs[1].author).toBe('导师B');
    expect(extracted.text).toContain('[^fn1]');
    expect(extracted.text).toContain('[@zotero:001]');
    assertAnchorInvariants(extracted.text, extracted.annotations);
  });
});
