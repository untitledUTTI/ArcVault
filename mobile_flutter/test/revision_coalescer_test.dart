import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:arcvault_mobile/core/ooxml_engine.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _buildDocx(String bodyInnerXml, {String? footnotesXml}) {
  final archive = Archive();
  void addStr(String name, String text) {
    final b = utf8.encode(text);
    archive.addFile(ArchiveFile(name, b.length, b));
  }

  addStr(
    '[Content_Types].xml',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  ${footnotesXml != null ? '<Override PartName="/word/footnotes.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footnotes+xml"/>' : ''}
</Types>''',
  );
  addStr(
    '_rels/.rels',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''',
  );
  addStr(
    'word/_rels/document.xml.rels',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  ${footnotesXml != null ? '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footnotes" Target="footnotes.xml"/>' : ''}
</Relationships>''',
  );
  addStr(
    'word/styles.xml',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
</w:styles>''',
  );
  if (footnotesXml != null) {
    addStr('word/footnotes.xml', footnotesXml);
  }
  addStr(
    'word/document.xml',
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <w:body>
    $bodyInnerXml
    <w:sectPr/>
  </w:body>
</w:document>''',
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void _assertAnchorInvariants(ExtractedDocContent extracted) {
  for (final ann in extracted.annotations) {
    if (ann.type != AnnotationType.revision) continue;
    final slice = extracted.text.substring(ann.anchorStart, ann.anchorEnd);
    if (ann.revisionKind == RevisionKind.insert) {
      expect(slice, OoxmlEngine.insertionAnchorToken);
    } else {
      expect(slice, ann.originalText);
    }
  }
}

void main() {
  group('Revision Coalescing (anti-shredding)', () {
    test('merges consecutive w:ins runs, invisible XML gaps, and reverse w:ins+w:del', () {
      final bytes = _buildDocx('''
        <w:p>
          <w:r><w:t>引言：</w:t></w:r>
          <w:ins w:id="1" w:author="李导师" w:date="2026-12-01T10:00:00Z"><w:r><w:t>第一段新增</w:t></w:r></w:ins>
          <w:proofErr w:type="spellStart"/>
          <w:bookmarkStart w:id="0" w:name="_GoBack"/>
          <w:bookmarkEnd w:id="0"/>
          <w:ins w:id="2" w:author="李导师" w:date="2026-12-01T10:00:01Z"><w:r><w:t>与第二段新增</w:t></w:r></w:ins>
          <w:r><w:t>，另外</w:t></w:r>
          <w:ins w:id="3" w:author="李导师" w:date="2026-12-01T10:01:00Z"><w:r><w:t>新表达</w:t></w:r></w:ins>
          <w:del w:id="4" w:author="李导师" w:date="2026-12-01T10:01:01Z"><w:r><w:delText>旧表达</w:delText></w:r></w:del>
          <w:r><w:t>。</w:t></w:r>
        </w:p>
      ''');

      final bundle = OoxmlEngine.parseDocxBytes(bytes);
      final extracted = OoxmlEngine.extractBodyWithCoverIndex(bundle, 0, EditorFormat.markdown);
      final revs = extracted.annotations.where((a) => a.type == AnnotationType.revision).toList();

      expect(revs.length, 2);
      expect(revs[0].revisionKind, RevisionKind.insert);
      expect(revs[0].suggestedText, '第一段新增与第二段新增');
      expect(revs[1].revisionKind, RevisionKind.replace);
      expect(revs[1].originalText, '旧表达');
      expect(revs[1].suggestedText, '新表达');
      _assertAnchorInvariants(extracted);
    });

    test('coalesces dense Chinese sentence rewrite into one replace revision', () {
      final bytes = _buildDocx('''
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
      ''');

      final bundle = OoxmlEngine.parseDocxBytes(bytes);
      final extracted = OoxmlEngine.extractBodyWithCoverIndex(bundle, 0, EditorFormat.markdown);
      final revs = extracted.annotations.where((a) => a.type == AnnotationType.revision).toList();

      expect(revs.length, 1);
      expect(revs[0].revisionKind, RevisionKind.replace);
      expect(revs[0].originalText, '我们设计了一种简单高效的算法，能够有效处理在复杂环境下场景');
      expect(revs[0].suggestedText, '本文提出了一种自适应分层算法框架，以鲁棒地应对在复杂多模态噪声干扰场景下的对齐漂移问题');
      _assertAnchorInvariants(extracted);
    });

    test('stitches multi-paragraph insertion and deletion and isolates different authors', () {
      final bytes = _buildDocx('''
        <w:p>
          <w:pPr><w:rPr><w:ins w:id="10" w:author="导师A" w:date="2026-12-01T13:00:00Z"/></w:rPr></w:pPr>
          <w:ins w:id="11" w:author="导师A" w:date="2026-12-01T13:00:00Z"><w:r><w:t>新增第一段。</w:t></w:r></w:ins>
        </w:p>
        <w:p>
          <w:ins w:id="12" w:author="导师A" w:date="2026-12-01T13:00:01Z"><w:r><w:t>新增第二段。</w:t></w:r></w:ins>
        </w:p>
        <w:p>
          <w:pPr><w:rPr><w:del w:id="20" w:author="导师B" w:date="2026-12-01T14:00:00Z"/></w:rPr></w:pPr>
          <w:del w:id="21" w:author="导师B" w:date="2026-12-01T14:00:00Z"><w:r><w:delText>待删第一段</w:delText></w:r></w:del>
        </w:p>
        <w:p>
          <w:del w:id="22" w:author="导师B" w:date="2026-12-01T14:00:01Z"><w:r><w:delText>待删第二段</w:delText></w:r></w:del>
        </w:p>
      ''');

      final bundle = OoxmlEngine.parseDocxBytes(bytes);
      final extracted = OoxmlEngine.extractBodyWithCoverIndex(bundle, 0, EditorFormat.markdown);
      final revs = extracted.annotations.where((a) => a.type == AnnotationType.revision).toList();

      expect(revs.length, 2);
      expect(revs[0].revisionKind, RevisionKind.insert);
      expect(revs[0].author, '导师A');
      expect(revs[0].suggestedText, '新增第一段。\n\n新增第二段。');
      expect(revs[1].revisionKind, RevisionKind.delete);
      expect(revs[1].author, '导师B');
      expect(revs[1].originalText, '待删第一段\n\n待删第二段');
      _assertAnchorInvariants(extracted);
    });
  });
}
