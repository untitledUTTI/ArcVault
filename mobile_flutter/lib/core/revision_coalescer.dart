class ParagraphToken {
  const ParagraphToken({
    required this.kind, // 'text' | 'del' | 'ins'
    required this.text,
    this.commentIds = const [],
    this.rPrXml,
    this.isProtected = false,
    this.author,
    this.date,
  });

  final String kind;
  final String text;
  final List<String> commentIds;
  final String? rPrXml;
  final bool isProtected;
  final String? author;
  final String? date;
}

class ParaMarkRevision {
  const ParaMarkRevision({
    required this.kind, // 'insert' | 'delete'
    required this.author,
    required this.date,
  });

  final String kind;
  final String author;
  final String date;
}

class CoalescedSegment {
  const CoalescedSegment({
    required this.text,
    this.commentIds = const [],
    this.revisionId,
    this.rPrXml,
  });

  final String text;
  final List<String> commentIds;
  final String? revisionId;
  final String? rPrXml;
}

class CoalescedRevisionMeta {
  const CoalescedRevisionMeta({
    required this.id,
    required this.kind, // 'delete' | 'insert' | 'replace'
    required this.author,
    required this.date,
    required this.originalText,
    required this.suggestedText,
  });

  final String id;
  final String kind;
  final String author;
  final String date;
  final String originalText;
  final String suggestedText;
}

class _TextPart {
  _TextPart({
    required this.text,
    required this.commentIds,
    this.rPrXml,
  });

  String text;
  final List<String> commentIds;
  final String? rPrXml;
}

sealed class _CoalesceNode {}

class _TextNode extends _CoalesceNode {
  _TextNode({
    required this.parts,
    required this.text,
    required this.isProtected,
  });

  final List<_TextPart> parts;
  String text;
  final bool isProtected;
}

class _RevGroup extends _CoalesceNode {
  _RevGroup({
    required this.author,
    required this.date,
    required this.originalParts,
    required this.originalText,
    required this.suggestedText,
    required this.hasDel,
    required this.hasIns,
    required this.changedChars,
    required this.bridgedGapChars,
    required this.editOpCount,
    this.firstInsRPrXml,
    required this.insertCommentIds,
  });

  final String author;
  String date;
  final List<_TextPart> originalParts;
  String originalText;
  String suggestedText;
  bool hasDel;
  bool hasIns;
  int changedChars;
  int bridgedGapChars;
  int editOpCount;
  String? firstInsRPrXml;
  List<String> insertCommentIds;
}

final RegExp _nonSentencePunctOrSpaceRe =
    RegExp(r'^[\s,，、;；:：\-–—/（）()【】\[\]"' "'" r'“”‘’《》]+$');
final RegExp _sentencePunctOrSpaceRe = RegExp(r'^[\s.!?。！？]+$');
final RegExp _containsNewlineRe = RegExp(r'[\r\n]');
final RegExp _containsSentencePunctRe = RegExp(r'[.!?。！？]');
final RegExp _containsClausePunctRe = RegExp(r'[,，、;；:：.!?。！？]');
final RegExp _hasCjkRe = RegExp(r'[\u3400-\u9FFF\uF900-\uFAFF]');

bool _isPureNonSentencePunctOrSpace(String text) {
  return text.isNotEmpty && text.length <= 4 && _nonSentencePunctOrSpaceRe.hasMatch(text);
}

bool _isPureSentencePunctOrSpace(String text) {
  return text.isNotEmpty && text.length <= 3 && _sentencePunctOrSpaceRe.hasMatch(text);
}

bool _containsSentencePunct(String text) {
  return _containsSentencePunctRe.hasMatch(text);
}

bool _isShortClusterGlue(String text) {
  if (_containsNewlineRe.hasMatch(text)) return false;
  if (_isPureNonSentencePunctOrSpace(text) || _isPureSentencePunctOrSpace(text)) return true;
  if (_containsClausePunctRe.hasMatch(text)) return false;
  final trimmed = text.trim();
  if (trimmed.isEmpty) return text.length <= 4;
  if (_hasCjkRe.hasMatch(trimmed)) return trimmed.length <= 4;
  return trimmed.length <= 8 && trimmed.split(RegExp(r'\s+')).length <= 2;
}

List<String> _dedupeIds(List<String> ids) {
  if (ids.length <= 1) return List<String>.from(ids);
  return ids.toSet().toList();
}

List<String> _mergeCommentIds(List<String> target, List<String> extra) {
  if (extra.isEmpty) return target;
  if (target.isEmpty) return _dedupeIds(extra);
  final out = List<String>.from(target);
  for (final id in extra) {
    if (!out.contains(id)) out.add(id);
  }
  return out;
}

void _appendPart(List<_TextPart> parts, _TextPart part) {
  if (part.text.isEmpty) return;
  if (parts.isNotEmpty) {
    final prev = parts.last;
    if (prev.rPrXml == part.rPrXml &&
        prev.commentIds.length == part.commentIds.length &&
        _listsEqual(prev.commentIds, part.commentIds)) {
      prev.text += part.text;
      return;
    }
  }
  parts.add(_TextPart(
    text: part.text,
    commentIds: List<String>.from(part.commentIds),
    rPrXml: part.rPrXml,
  ));
}

bool _listsEqual(List<String> a, List<String> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

_RevGroup _mergeGroupWithGapAndNext(_RevGroup left, _TextNode gap, _RevGroup right) {
  final originalParts = <_TextPart>[];
  for (final p in left.originalParts) {
    _appendPart(originalParts, p);
  }
  for (final p in gap.parts) {
    _appendPart(originalParts, p);
  }
  for (final p in right.originalParts) {
    _appendPart(originalParts, p);
  }

  final insertCommentIds = _mergeCommentIds(left.insertCommentIds, right.insertCommentIds);
  if (originalParts.isNotEmpty) {
    if (left.originalParts.isEmpty && left.insertCommentIds.isNotEmpty) {
      originalParts[0] = _TextPart(
        text: originalParts[0].text,
        commentIds: _mergeCommentIds(originalParts[0].commentIds, left.insertCommentIds),
        rPrXml: originalParts[0].rPrXml,
      );
    }
    if (right.originalParts.isEmpty && right.insertCommentIds.isNotEmpty) {
      final lastIdx = originalParts.length - 1;
      originalParts[lastIdx] = _TextPart(
        text: originalParts[lastIdx].text,
        commentIds: _mergeCommentIds(originalParts[lastIdx].commentIds, right.insertCommentIds),
        rPrXml: originalParts[lastIdx].rPrXml,
      );
    }
  }

  return _RevGroup(
    author: left.author,
    date: left.date.isNotEmpty ? left.date : right.date,
    originalParts: originalParts,
    originalText: '${left.originalText}${gap.text}${right.originalText}',
    suggestedText: '${left.suggestedText}${gap.text}${right.suggestedText}',
    hasDel: left.hasDel || right.hasDel,
    hasIns: left.hasIns || right.hasIns,
    changedChars: left.changedChars + right.changedChars,
    bridgedGapChars: left.bridgedGapChars + gap.text.length + right.bridgedGapChars,
    editOpCount: left.editOpCount + right.editOpCount,
    firstInsRPrXml: left.firstInsRPrXml ?? right.firstInsRPrXml,
    insertCommentIds: insertCommentIds,
  );
}

bool _canPairMerge(_RevGroup left, _TextNode gap, _RevGroup right) {
  final combinedChanged = left.changedChars + right.changedChars;
  final combinedGaps = left.bridgedGapChars + gap.text.length + right.bridgedGapChars;

  if (_isPureSentencePunctOrSpace(gap.text)) {
    return combinedChanged >= 12;
  }
  if (_containsSentencePunct(gap.text)) {
    return false;
  }

  final hasReplaceSide = (left.hasDel && left.hasIns) || (right.hasDel && right.hasIns);
  final trimmedLen = gap.text.trim().length;

  if (trimmedLen <= 1 && (combinedChanged >= 8 || hasReplaceSide)) {
    return true;
  }
  if (combinedChanged >= 16 && combinedGaps * 3 <= combinedChanged) {
    return true;
  }
  if (hasReplaceSide &&
      trimmedLen <= 3 &&
      combinedChanged >= 12 &&
      combinedGaps * 2 <= combinedChanged) {
    return true;
  }
  return false;
}

class StitchableParagraphAccessors<T> {
  const StitchableParagraphAccessors({
    required this.isNormalParagraph,
    required this.getTokens,
    required this.setTokens,
    required this.getParaMarkRevision,
    required this.setParaMarkRevision,
    required this.hasPageBreakBefore,
    required this.hasPageBreakAfter,
    required this.hasSectionBreak,
    required this.copyTrailingBreakProps,
    required this.markReviewMarkup,
    this.onMerged,
  });

  final bool Function(T item) isNormalParagraph;
  final List<ParagraphToken> Function(T item) getTokens;
  final void Function(T item, List<ParagraphToken> tokens) setTokens;
  final ParaMarkRevision? Function(T item) getParaMarkRevision;
  final void Function(T item, ParaMarkRevision? rev) setParaMarkRevision;
  final bool Function(T item) hasPageBreakBefore;
  final bool Function(T item) hasPageBreakAfter;
  final bool Function(T item) hasSectionBreak;
  final void Function(T from, T to) copyTrailingBreakProps;
  final void Function(T item) markReviewMarkup;
  final void Function(T absorbed, T target)? onMerged;
}

List<T> stitchParagraphTokenBlocks<T>(
  List<T> items,
  StitchableParagraphAccessors<T> acc,
) {
  final out = <T>[];

  for (final curr in items) {
    if (out.isEmpty) {
      out.add(curr);
      continue;
    }

    final prev = out.last;
    if (!acc.isNormalParagraph(prev) ||
        !acc.isNormalParagraph(curr) ||
        acc.hasPageBreakAfter(prev) ||
        acc.hasSectionBreak(prev) ||
        acc.hasPageBreakBefore(curr)) {
      out.add(curr);
      continue;
    }

    final prevTokens = acc.getTokens(prev);
    final currTokens = acc.getTokens(curr);
    final prevPm = acc.getParaMarkRevision(prev);
    final currPm = acc.getParaMarkRevision(curr);

    if (currTokens.isEmpty &&
        currPm?.kind == 'insert' &&
        prevPm?.kind == 'insert' &&
        currPm!.author == prevPm!.author) {
      acc.setParaMarkRevision(prev, currPm);
      acc.copyTrailingBreakProps(curr, prev);
      acc.markReviewMarkup(prev);
      acc.onMerged?.call(curr, prev);
      continue;
    }

    if (prevTokens.isEmpty || currTokens.isEmpty) {
      out.add(curr);
      continue;
    }

    ParagraphToken? separatorToken;

    if (prevPm?.kind == 'insert') {
      separatorToken = ParagraphToken(
        kind: 'ins',
        text: '\n\n',
        author: prevPm!.author,
        date: prevPm.date,
      );
    } else if (prevPm?.kind == 'delete') {
      separatorToken = ParagraphToken(
        kind: 'del',
        text: '\n\n',
        author: prevPm!.author,
        date: prevPm.date,
      );
    } else {
      final currFirstAuthor = currTokens.first.author ?? '';
      final currAllSameIns = currFirstAuthor.isNotEmpty &&
          currTokens.every((t) => t.kind == 'ins' && (t.author ?? '') == currFirstAuthor);
      final prevAllSameIns = currFirstAuthor.isNotEmpty &&
          prevTokens.every((t) => t.kind == 'ins' && (t.author ?? '') == currFirstAuthor);

      if (currAllSameIns && prevAllSameIns) {
        separatorToken = ParagraphToken(
          kind: 'ins',
          text: '\n\n',
          author: currFirstAuthor,
          date: currTokens.first.date ?? '',
        );
      } else {
        final currAllSameDel = currFirstAuthor.isNotEmpty &&
            currTokens.every((t) => t.kind == 'del' && (t.author ?? '') == currFirstAuthor);
        final prevAllSameDel = currFirstAuthor.isNotEmpty &&
            prevTokens.every((t) => t.kind == 'del' && (t.author ?? '') == currFirstAuthor);

        if (currAllSameDel && prevAllSameDel) {
          separatorToken = ParagraphToken(
            kind: 'del',
            text: '\n\n',
            author: currFirstAuthor,
            date: currTokens.first.date ?? '',
          );
        }
      }
    }

    if (separatorToken == null) {
      out.add(curr);
      continue;
    }

    acc.setTokens(prev, [...prevTokens, separatorToken, ...currTokens]);
    acc.setParaMarkRevision(prev, currPm);
    acc.copyTrailingBreakProps(curr, prev);
    acc.markReviewMarkup(prev);
    acc.onMerged?.call(curr, prev);
  }

  return out;
}

({List<CoalescedSegment> segments, List<CoalescedRevisionMeta> revisions})
    coalesceParagraphTokens(
  List<ParagraphToken> tokens, {
  required String insertionAnchorToken,
  required String Function() nextRevId,
}) {
  if (tokens.isEmpty) {
    return (segments: const [], revisions: const []);
  }

  // Pass A: Zero-gap same-author grouping
  final passA = <_CoalesceNode>[];
  for (final tok in tokens) {
    if (tok.text.isEmpty) continue;
    if (tok.kind == 'text') {
      final isProt = tok.isProtected;
      final prev = passA.isNotEmpty ? passA.last : null;
      if (!isProt && prev is _TextNode && !prev.isProtected) {
        _appendPart(
          prev.parts,
          _TextPart(
            text: tok.text,
            commentIds: tok.commentIds,
            rPrXml: tok.rPrXml,
          ),
        );
        prev.text += tok.text;
      } else {
        passA.add(_TextNode(
          parts: [
            _TextPart(
              text: tok.text,
              commentIds: List<String>.from(tok.commentIds),
              rPrXml: tok.rPrXml,
            ),
          ],
          text: tok.text,
          isProtected: isProt,
        ));
      }
      continue;
    }

    final author = tok.author ?? '';
    final date = tok.date ?? '';
    final prev = passA.isNotEmpty ? passA.last : null;
    if (prev is _RevGroup && prev.author == author) {
      if (tok.kind == 'del') {
        _appendPart(
          prev.originalParts,
          _TextPart(
            text: tok.text,
            commentIds: tok.commentIds,
            rPrXml: tok.rPrXml,
          ),
        );
        prev.originalText += tok.text;
        prev.hasDel = true;
      } else {
        prev.suggestedText += tok.text;
        prev.hasIns = true;
        if (prev.firstInsRPrXml == null && tok.rPrXml != null) {
          prev.firstInsRPrXml = tok.rPrXml;
        }
        prev.insertCommentIds = _mergeCommentIds(prev.insertCommentIds, tok.commentIds);
      }
      if (prev.date.isEmpty && date.isNotEmpty) prev.date = date;
      prev.changedChars += tok.text.length;
      prev.editOpCount += 1;
    } else {
      final isDel = tok.kind == 'del';
      passA.add(_RevGroup(
        author: author,
        date: date,
        originalParts: isDel
            ? [
                _TextPart(
                  text: tok.text,
                  commentIds: List<String>.from(tok.commentIds),
                  rPrXml: tok.rPrXml,
                ),
              ]
            : <_TextPart>[],
        originalText: isDel ? tok.text : '',
        suggestedText: isDel ? '' : tok.text,
        hasDel: isDel,
        hasIns: !isDel,
        changedChars: tok.text.length,
        bridgedGapChars: 0,
        editOpCount: 1,
        firstInsRPrXml: !isDel ? tok.rPrXml : null,
        insertCommentIds: !isDel ? _dedupeIds(tok.commentIds) : <String>[],
      ));
    }
  }

  // Pass B-1: Guaranteed non-sentence micro-gap merge
  final passB1 = <_CoalesceNode>[];
  for (var i = 0; i < passA.length; i++) {
    final node = passA[i];
    final prev = passB1.isNotEmpty ? passB1.last : null;
    final next = i + 1 < passA.length ? passA[i + 1] : null;
    if (prev is _RevGroup &&
        node is _TextNode &&
        !node.isProtected &&
        _isPureNonSentencePunctOrSpace(node.text) &&
        next is _RevGroup &&
        next.author == prev.author) {
      passB1[passB1.length - 1] = _mergeGroupWithGapAndNext(prev, node, next);
      i += 1;
      continue;
    }
    passB1.add(node);
  }

  // Pass B-2: Dense local edit-cluster bridging
  final passB2 = <_CoalesceNode>[];
  var idx = 0;
  while (idx < passB1.length) {
    final head = passB1[idx];
    if (head is! _RevGroup) {
      passB2.add(head);
      idx += 1;
      continue;
    }

    final chainRevs = <_RevGroup>[head];
    final chainGaps = <_TextNode>[];
    var scan = idx + 1;
    while (scan + 1 < passB1.length) {
      final gap = passB1[scan];
      final nextRev = passB1[scan + 1];
      if (gap is _TextNode &&
          !gap.isProtected &&
          _isShortClusterGlue(gap.text) &&
          nextRev is _RevGroup &&
          nextRev.author == head.author) {
        chainGaps.add(gap);
        chainRevs.add(nextRev);
        scan += 2;
      } else {
        break;
      }
    }

    if (chainRevs.length == 1) {
      passB2.add(head);
      idx += 1;
      continue;
    }

    final k = chainGaps.length;
    final totalChanged = chainRevs.fold<int>(0, (sum, r) => sum + r.changedChars);
    final totalGaps = chainRevs.fold<int>(0, (sum, r) => sum + r.bridgedGapChars) +
        chainGaps.fold<int>(0, (sum, g) => sum + g.text.length);

    if (k >= 2 && totalChanged >= 10 && totalGaps * 2 <= totalChanged) {
      var merged = chainRevs[0];
      for (var j = 0; j < k; j++) {
        merged = _mergeGroupWithGapAndNext(merged, chainGaps[j], chainRevs[j + 1]);
      }
      passB2.add(merged);
    } else {
      final acc = <_CoalesceNode>[chainRevs[0]];
      for (var j = 0; j < k; j++) {
        final last = acc.last as _RevGroup;
        final gap = chainGaps[j];
        final nextRev = chainRevs[j + 1];
        if (_canPairMerge(last, gap, nextRev)) {
          acc[acc.length - 1] = _mergeGroupWithGapAndNext(last, gap, nextRev);
        } else {
          acc.add(gap);
          acc.add(nextRev);
        }
      }
      passB2.addAll(acc);
    }

    idx = scan;
  }

  // Emit final segments and revision metadata
  final segments = <CoalescedSegment>[];
  final revisions = <CoalescedRevisionMeta>[];

  for (final node in passB2) {
    if (node is _TextNode) {
      for (final part in node.parts) {
        segments.add(CoalescedSegment(
          text: part.text,
          commentIds: List<String>.from(part.commentIds),
          rPrXml: part.rPrXml,
        ));
      }
      continue;
    }

    final revGroup = node as _RevGroup;
    final hasOrig = revGroup.originalText.isNotEmpty;
    final hasSug = revGroup.suggestedText.isNotEmpty;
    if (!hasOrig && !hasSug) continue;

    final kind = hasOrig && hasSug
        ? 'replace'
        : hasOrig
            ? 'delete'
            : 'insert';
    final revId = nextRevId();

    revisions.add(CoalescedRevisionMeta(
      id: revId,
      kind: kind,
      author: revGroup.author,
      date: revGroup.date,
      originalText: revGroup.originalText,
      suggestedText: revGroup.suggestedText,
    ));

    if (kind == 'insert') {
      segments.add(CoalescedSegment(
        text: insertionAnchorToken,
        commentIds: List<String>.from(revGroup.insertCommentIds),
        revisionId: revId,
        rPrXml: revGroup.firstInsRPrXml,
      ));
    } else {
      for (final part in revGroup.originalParts) {
        segments.add(CoalescedSegment(
          text: part.text,
          commentIds: List<String>.from(part.commentIds),
          revisionId: revId,
          rPrXml: part.rPrXml,
        ));
      }
    }
  }

  return (segments: segments, revisions: revisions);
}
