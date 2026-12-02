import 'dart:math' as math;

import '../models/archive_models.dart';

const int kBlackboardNotesPerRow = 6;

class BlackboardLevel1Section {
  const BlackboardLevel1Section({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
  });

  final String id;
  final String title;
  final int start;
  final int end;
}

class BlackboardGridPartition {
  BlackboardGridPartition({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    required this.isHeading,
    List<AnnotationItem>? commentNotes,
    List<AnnotationItem>? revisionNotes,
    this.openCount = 0,
  })  : commentNotes = commentNotes ?? <AnnotationItem>[],
        revisionNotes = revisionNotes ?? <AnnotationItem>[];

  final String id;
  final String title;
  final int start;
  final int end;
  final bool isHeading;
  final List<AnnotationItem> commentNotes;
  final List<AnnotationItem> revisionNotes;
  int openCount;
}

class BlackboardGridDimensions {
  const BlackboardGridDimensions({
    required this.cols,
    required this.rows,
  });

  final int cols;
  final int rows;
}

/// Extracts only Level-1 Markdown headings (`# Heading`) from [documentText].
/// Subheadings (`##`, `###`, etc.) are intentionally excluded.
List<BlackboardLevel1Section> extractLevel1Sections(String documentText) {
  final raw = <({String title, int start})>[];
  final lines = documentText.split('\n');
  var offset = 0;
  final h1Reg = RegExp(r'^#\s+');
  for (final line in lines) {
    final trimmed = line.trim();
    if (h1Reg.hasMatch(trimmed)) {
      final title = trimmed.replaceFirst(h1Reg, '').trim();
      if (title.isNotEmpty) {
        raw.add((title: title, start: offset));
      }
    }
    offset += line.length + 1;
  }

  final endSentinel = math.max(documentText.length + 1, offset + 1);
  return [
    for (var i = 0; i < raw.length; i++)
      BlackboardLevel1Section(
        id: 'h1-$i-${raw[i].start}',
        title: raw[i].title,
        start: raw[i].start,
        end: i + 1 < raw.length ? raw[i + 1].start : endSentinel,
      ),
  ];
}

/// Partitions filtered annotation/revision notes into chapter grid cells keyed
/// by Level-1 headings, keeping comments and revisions independent.
List<BlackboardGridPartition> buildBlackboardGridPartitions({
  required String documentText,
  required List<AnnotationItem> notes,
  required bool isZh,
}) {
  final h1Sections = extractLevel1Sections(documentText);
  final endSentinel = documentText.length + 1;

  final cells = <BlackboardGridPartition>[];
  if (h1Sections.isEmpty) {
    cells.add(
      BlackboardGridPartition(
        id: '__all__',
        title: isZh ? '全文' : 'Full Document',
        start: 0,
        end: endSentinel,
        isHeading: false,
      ),
    );
  } else {
    final hasPrefaceNote = notes.any((a) => a.anchorStart < h1Sections.first.start);
    if (hasPrefaceNote) {
      cells.add(
        BlackboardGridPartition(
          id: '__preface__',
          title: isZh ? '前言' : 'Preface',
          start: 0,
          end: h1Sections.first.start,
          isHeading: false,
        ),
      );
    }
    for (final sec in h1Sections) {
      cells.add(
        BlackboardGridPartition(
          id: sec.id,
          title: sec.title,
          start: sec.start,
          end: sec.end,
          isHeading: true,
        ),
      );
    }
  }

  for (final ann in notes) {
    var target = cells.last;
    if (ann.anchorStart < cells.first.start) {
      target = cells.first;
    } else {
      for (final cell in cells) {
        if (ann.anchorStart >= cell.start && ann.anchorStart < cell.end) {
          target = cell;
          break;
        }
      }
    }
    if (ann.type == AnnotationType.comment) {
      target.commentNotes.add(ann);
    } else {
      target.revisionNotes.add(ann);
    }
    if (ann.status == AnnotationStatus.open) {
      target.openCount += 1;
    }
  }

  return cells;
}

/// Computes horizontal grid dimensions (`cols >= rows`) for [count] partitions.
/// For example, 6 partitions produce a 3x2 horizontal grid.
BlackboardGridDimensions computeBlackboardGridDimensions(int count) {
  if (count <= 1) {
    return const BlackboardGridDimensions(cols: 1, rows: 1);
  }
  if (count <= 3) {
    return BlackboardGridDimensions(cols: count, rows: 1);
  }
  final cols = math.sqrt(count).ceil();
  final rows = (count / cols).ceil();
  return BlackboardGridDimensions(cols: cols, rows: rows);
}

/// Splits [items] into consecutive rows of at most [maxPerRow] (default 6).
List<List<T>> chunkBlackboardNotes<T>(
  List<T> items, {
  int maxPerRow = kBlackboardNotesPerRow,
}) {
  if (items.isEmpty || maxPerRow <= 0) return const [];
  final rows = <List<T>>[];
  for (var i = 0; i < items.length; i += maxPerRow) {
    final end = math.min(i + maxPerRow, items.length);
    rows.add(items.sublist(i, end));
  }
  return rows;
}
