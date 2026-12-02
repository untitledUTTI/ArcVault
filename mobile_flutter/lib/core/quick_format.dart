import 'dart:math' as math;
import '../models/archive_models.dart';

enum QuickFormatCategoryId {
  format,
  heading,
  list,
  block,
  tableMath,
  insert,
}

enum QuickFormatCommandId {
  bold,
  italic,
  strike,
  highlight,
  inlineCode,
  clearFormat,
  h1,
  h2,
  h3,
  h4,
  h5,
  h6,
  bulletList,
  orderedList,
  taskList,
  indent,
  outdent,
  blockquote,
  callout,
  codeBlock,
  hr,
  tableGrid,
  inlineMath,
  blockMath,
  numberedEq,
  link,
  image,
  footnote,
  comment,
}

class QuickFormatOptions {
  const QuickFormatOptions({this.rows = 3, this.cols = 3});
  final int rows;
  final int cols;
}

class QuickFormatEditResult {
  const QuickFormatEditResult({
    required this.text,
    required this.selectionStart,
    required this.selectionEnd,
  });

  final String text;
  final int selectionStart;
  final int selectionEnd;
}

class QuickFormatActionMeta {
  const QuickFormatActionMeta({
    required this.id,
    required this.labelZh,
    required this.labelEn,
    this.shortTag,
  });

  final QuickFormatCommandId id;
  final String labelZh;
  final String labelEn;
  final String? shortTag;
}

class QuickFormatCategoryMeta {
  const QuickFormatCategoryMeta({
    required this.id,
    required this.labelZh,
    required this.labelEn,
    required this.actions,
  });

  final QuickFormatCategoryId id;
  final String labelZh;
  final String labelEn;
  final List<QuickFormatActionMeta> actions;
}

const List<QuickFormatCategoryMeta> kQuickFormatCategories = [
  QuickFormatCategoryMeta(
    id: QuickFormatCategoryId.format,
    labelZh: '格式',
    labelEn: 'Format',
    actions: [
      QuickFormatActionMeta(
          id: QuickFormatCommandId.bold,
          labelZh: '粗体',
          labelEn: 'Bold',
          shortTag: 'B'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.italic,
          labelZh: '斜体',
          labelEn: 'Italic',
          shortTag: 'I'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.strike,
          labelZh: '删除线',
          labelEn: 'Strikethrough',
          shortTag: 'S'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.highlight,
          labelZh: '高亮',
          labelEn: 'Highlight',
          shortTag: '=='),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.inlineCode,
          labelZh: '行内代码',
          labelEn: 'Inline Code',
          shortTag: '</>'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.clearFormat,
          labelZh: '清除格式',
          labelEn: 'Clear',
          shortTag: 'Tx'),
    ],
  ),
  QuickFormatCategoryMeta(
    id: QuickFormatCategoryId.heading,
    labelZh: '标题',
    labelEn: 'Heading',
    actions: [
      QuickFormatActionMeta(
          id: QuickFormatCommandId.h1,
          labelZh: '一级标题',
          labelEn: 'Heading 1',
          shortTag: 'H1'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.h2,
          labelZh: '二级标题',
          labelEn: 'Heading 2',
          shortTag: 'H2'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.h3,
          labelZh: '三级标题',
          labelEn: 'Heading 3',
          shortTag: 'H3'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.h4,
          labelZh: '四级标题',
          labelEn: 'Heading 4',
          shortTag: 'H4'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.h5,
          labelZh: '五级标题',
          labelEn: 'Heading 5',
          shortTag: 'H5'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.h6,
          labelZh: '六级标题',
          labelEn: 'Heading 6',
          shortTag: 'H6'),
    ],
  ),
  QuickFormatCategoryMeta(
    id: QuickFormatCategoryId.list,
    labelZh: '列表',
    labelEn: 'List',
    actions: [
      QuickFormatActionMeta(
          id: QuickFormatCommandId.bulletList,
          labelZh: '无序列表',
          labelEn: 'Bulleted List',
          shortTag: '•'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.orderedList,
          labelZh: '有序列表',
          labelEn: 'Numbered List',
          shortTag: '1.'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.taskList,
          labelZh: '任务列表',
          labelEn: 'Task List',
          shortTag: '☑'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.indent,
          labelZh: '增加缩进',
          labelEn: 'Indent',
          shortTag: '→|'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.outdent,
          labelZh: '减少缩进',
          labelEn: 'Outdent',
          shortTag: '|←'),
    ],
  ),
  QuickFormatCategoryMeta(
    id: QuickFormatCategoryId.block,
    labelZh: '块级',
    labelEn: 'Block',
    actions: [
      QuickFormatActionMeta(
          id: QuickFormatCommandId.blockquote,
          labelZh: '引用块',
          labelEn: 'Quote',
          shortTag: '>'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.callout,
          labelZh: 'Callout',
          labelEn: 'Callout',
          shortTag: '[!]'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.codeBlock,
          labelZh: '代码块',
          labelEn: 'Code Block',
          shortTag: '```'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.hr,
          labelZh: '分割线',
          labelEn: 'Divider',
          shortTag: '—'),
    ],
  ),
  QuickFormatCategoryMeta(
    id: QuickFormatCategoryId.tableMath,
    labelZh: '表/公式',
    labelEn: 'Table/Math',
    actions: [
      QuickFormatActionMeta(
          id: QuickFormatCommandId.inlineMath,
          labelZh: '行内公式',
          labelEn: 'Inline Math',
          shortTag: r'$'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.blockMath,
          labelZh: '块级公式',
          labelEn: 'Block Math',
          shortTag: r'$$'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.numberedEq,
          labelZh: '编号公式',
          labelEn: 'Numbered Eq',
          shortTag: '(1)'),
    ],
  ),
  QuickFormatCategoryMeta(
    id: QuickFormatCategoryId.insert,
    labelZh: '其他',
    labelEn: 'Other',
    actions: [
      QuickFormatActionMeta(
          id: QuickFormatCommandId.link,
          labelZh: '超链接',
          labelEn: 'Link',
          shortTag: '[]'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.image,
          labelZh: '图片',
          labelEn: 'Image',
          shortTag: '![]'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.footnote,
          labelZh: '脚注',
          labelEn: 'Footnote',
          shortTag: '[^]'),
      QuickFormatActionMeta(
          id: QuickFormatCommandId.comment,
          labelZh: '注释',
          labelEn: 'Comment',
          shortTag: '%%'),
    ],
  ),
];

QuickFormatEditResult _applyInlineWrap(
  String text,
  int from,
  int to,
  String prefix,
  String suffix,
) {
  final selected = text.substring(from, to);
  if (from == to) {
    if (from >= prefix.length &&
        from + suffix.length <= text.length &&
        text.substring(from - prefix.length, from) == prefix &&
        text.substring(from, from + suffix.length) == suffix) {
      final next = text.substring(0, from - prefix.length) +
          text.substring(from + suffix.length);
      final caret = from - prefix.length;
      return QuickFormatEditResult(
          text: next, selectionStart: caret, selectionEnd: caret);
    }
    final next = text.substring(0, from) + prefix + suffix + text.substring(to);
    final caret = from + prefix.length;
    return QuickFormatEditResult(
        text: next, selectionStart: caret, selectionEnd: caret);
  }

  if (selected.length >= prefix.length + suffix.length &&
      selected.startsWith(prefix) &&
      selected.endsWith(suffix)) {
    final inner =
        selected.substring(prefix.length, selected.length - suffix.length);
    final next = text.substring(0, from) + inner + text.substring(to);
    return QuickFormatEditResult(
        text: next, selectionStart: from, selectionEnd: from + inner.length);
  }

  if (from >= prefix.length &&
      to + suffix.length <= text.length &&
      text.substring(from - prefix.length, from) == prefix &&
      text.substring(to, to + suffix.length) == suffix) {
    final next = text.substring(0, from - prefix.length) +
        selected +
        text.substring(to + suffix.length);
    final start = from - prefix.length;
    return QuickFormatEditResult(
        text: next,
        selectionStart: start,
        selectionEnd: start + selected.length);
  }

  final next =
      text.substring(0, from) + prefix + selected + suffix + text.substring(to);
  return QuickFormatEditResult(
    text: next,
    selectionStart: from + prefix.length,
    selectionEnd: from + prefix.length + selected.length,
  );
}

QuickFormatEditResult _applyLineTransform(
  String text,
  int from,
  int to,
  List<String> Function(List<String> lines) transform,
) {
  final lineStart =
      from <= 0 ? 0 : text.lastIndexOf('\n', math.max(0, from - 1)) + 1;
  final searchFrom =
      to > from && text.codeUnitAt(to - 1) == 10 ? to - 1 : to;
  final nlAfter = text.indexOf('\n', searchFrom);
  final lineEnd = nlAfter == -1 ? text.length : nlAfter;

  final block = text.substring(lineStart, lineEnd);
  final lines = block.split('\n');
  final nextLines = transform(lines);
  final replacement = nextLines.join('\n');
  final nextText =
      text.substring(0, lineStart) + replacement + text.substring(lineEnd);
  final delta = replacement.length - block.length;
  if (from == to) {
    final caret = math.max(
        lineStart, math.min(lineStart + replacement.length, from + delta));
    return QuickFormatEditResult(
        text: nextText, selectionStart: caret, selectionEnd: caret);
  }
  return QuickFormatEditResult(
    text: nextText,
    selectionStart: lineStart,
    selectionEnd: lineStart + replacement.length,
  );
}

QuickFormatEditResult _insertBlockSnippet(
  String text,
  int from,
  int to,
  String snippet,
  int caretOffsetInSnippet,
) {
  final needsLeading = from > 0 && text.codeUnitAt(from - 1) != 10;
  final lead = needsLeading ? '\n' : '';
  final needsTrailing = to < text.length && text.codeUnitAt(to) != 10;
  final trail = needsTrailing ? '\n' : '';
  final inserted = '$lead$snippet$trail';
  final nextText = text.substring(0, from) + inserted + text.substring(to);
  final caret = from + lead.length + caretOffsetInSnippet;
  return QuickFormatEditResult(
      text: nextText, selectionStart: caret, selectionEnd: caret);
}

({String snippet, int caretOffset}) _buildMarkdownTable(int rows, int cols) {
  final r = rows.clamp(2, 8);
  final c = cols.clamp(1, 8);
  final headerCells = List.generate(c, (i) => ' 列${i + 1} ');
  final sepCells = List.generate(c, (_) => ' --- ');
  final header = '|${headerCells.join('|')}|';
  final sep = '|${sepCells.join('|')}|';
  final bodyRow = '|${List.generate(c, (_) => '   ').join('|')}|';
  final bodyRows = List.generate(r - 1, (_) => bodyRow);
  return (snippet: '$header\n$sep\n${bodyRows.join('\n')}', caretOffset: 2);
}

({String snippet, int caretOffset}) _buildLatexTable(int rows, int cols) {
  final r = rows.clamp(2, 8);
  final c = cols.clamp(1, 8);
  final align = 'l' * c;
  final header = '${List.generate(c, (i) => 'Col ${i + 1}').join(' & ')} \\\\';
  final rowLine = '${List.generate(c, (_) => ' ').join(' & ')} \\\\';
  final body = List.generate(r - 1, (_) => rowLine).join('\n');
  final prefix = '\\begin{tabular}{$align}\n\\hline\n';
  return (
    snippet: '$prefix$header\n\\hline\n$body\n\\hline\n\\end{tabular}',
    caretOffset: prefix.length,
  );
}

QuickFormatEditResult applyQuickFormatEdit(
  String text,
  int rawStart,
  int rawEnd,
  QuickFormatCommandId commandId,
  EditorFormat format, {
  QuickFormatOptions options = const QuickFormatOptions(),
}) {
  final from = rawStart.clamp(0, text.length);
  final to = rawEnd.clamp(from, text.length);
  final isLatex = format == EditorFormat.latex;

  switch (commandId) {
    case QuickFormatCommandId.bold:
      return isLatex
          ? _applyInlineWrap(text, from, to, r'\textbf{', '}')
          : _applyInlineWrap(text, from, to, '**', '**');

    case QuickFormatCommandId.italic:
      return isLatex
          ? _applyInlineWrap(text, from, to, r'\textit{', '}')
          : _applyInlineWrap(text, from, to, '*', '*');

    case QuickFormatCommandId.strike:
      return isLatex
          ? _applyInlineWrap(text, from, to, r'\sout{', '}')
          : _applyInlineWrap(text, from, to, '~~', '~~');

    case QuickFormatCommandId.highlight:
      return isLatex
          ? _applyInlineWrap(text, from, to, r'\hl{', '}')
          : _applyInlineWrap(text, from, to, '==', '==');

    case QuickFormatCommandId.inlineCode:
      return isLatex
          ? _applyInlineWrap(text, from, to, r'\texttt{', '}')
          : _applyInlineWrap(text, from, to, '`', '`');

    case QuickFormatCommandId.clearFormat:
      String strip(String s) {
        var out = s.replaceAllMapped(
          RegExp(r'\\(?:textbf|textit|sout|hl|texttt)\{([^}]*)\}'),
          (m) => m.group(1) ?? '',
        );
        out = out.replaceAllMapped(
          RegExp(r'(\*\*|~~|==|`|\*)(.+?)\1'),
          (m) => m.group(2) ?? '',
        );
        out = out.replaceAll(RegExp(r'^#{1,6}\s+', multiLine: true), '');
        out = out.replaceAll(RegExp(r'^>\s?', multiLine: true), '');
        return out;
      }

      if (from != to) {
        final cleaned = strip(text.substring(from, to));
        final nextText =
            text.substring(0, from) + cleaned + text.substring(to);
        return QuickFormatEditResult(
          text: nextText,
          selectionStart: from,
          selectionEnd: from + cleaned.length,
        );
      }
      return _applyLineTransform(
          text, from, to, (lines) => lines.map(strip).toList());

    case QuickFormatCommandId.h1:
    case QuickFormatCommandId.h2:
    case QuickFormatCommandId.h3:
    case QuickFormatCommandId.h4:
    case QuickFormatCommandId.h5:
    case QuickFormatCommandId.h6:
      final level = switch (commandId) {
        QuickFormatCommandId.h1 => 1,
        QuickFormatCommandId.h2 => 2,
        QuickFormatCommandId.h3 => 3,
        QuickFormatCommandId.h4 => 4,
        QuickFormatCommandId.h5 => 5,
        _ => 6,
      };
      if (isLatex) {
        const latexCmds = [
          r'\part{',
          r'\section{',
          r'\subsection{',
          r'\subsubsection{',
          r'\paragraph{',
          r'\subparagraph{',
        ];
        final cmd = latexCmds[level - 1];
        if (from != to) {
          return _applyInlineWrap(text, from, to, cmd, '}');
        }
        return _applyLineTransform(
          text,
          from,
          to,
          (lines) => lines.map((line) {
            final stripped = line
                .replaceFirst(
                  RegExp(
                    r'^\\(?:part|chapter|section|subsection|subsubsection|paragraph|subparagraph)\{([^}]*)\}$',
                  ),
                  '',
                )
                .trim();
            if (stripped.isEmpty) {
              final m = RegExp(
                r'^\\(?:part|chapter|section|subsection|subsubsection|paragraph|subparagraph)\{([^}]*)\}$',
              ).firstMatch(line.trim());
              return '$cmd${m?.group(1) ?? ''}}';
            }
            return '$cmd${line.trim()}}';
          }).toList(),
        );
      }
      final prefix = '${'#' * level} ';
      return _applyLineTransform(text, from, to, (lines) {
        final allSame = lines.every((l) => l.startsWith(prefix));
        return lines.map((l) {
          final clean = l.replaceFirst(RegExp(r'^#{1,6}\s+'), '');
          return allSame ? clean : '$prefix$clean';
        }).toList();
      });

    case QuickFormatCommandId.bulletList:
      if (isLatex) {
        final body = from != to ? text.substring(from, to) : '';
        final snippet = '\\begin{itemize}\n  \\item $body\n\\end{itemize}';
        return _insertBlockSnippet(
            text, from, to, snippet, '\\begin{itemize}\n  \\item '.length);
      }
      return _applyLineTransform(text, from, to, (lines) {
        final allBullet = lines.every(
          (l) =>
              RegExp(r'^\s*-\s+').hasMatch(l) &&
              !RegExp(r'^\s*-\s+\[[ xX]\]\s+').hasMatch(l),
        );
        return lines.map((l) {
          if (allBullet) {
            return l.replaceFirst(RegExp(r'^(\s*)-\s+'), '');
          }
          final clean = l.replaceFirst(
              RegExp(r'^(\s*)(?:[-*+]|\d+\.)\s+(?:\[[ xX]\]\s+)?'), '');
          return '- $clean';
        }).toList();
      });

    case QuickFormatCommandId.orderedList:
      if (isLatex) {
        final body = from != to ? text.substring(from, to) : '';
        final snippet = '\\begin{enumerate}\n  \\item $body\n\\end{enumerate}';
        return _insertBlockSnippet(
            text, from, to, snippet, '\\begin{enumerate}\n  \\item '.length);
      }
      return _applyLineTransform(text, from, to, (lines) {
        final allOrdered =
            lines.every((l) => RegExp(r'^\s*\d+\.\s+').hasMatch(l));
        return [
          for (var i = 0; i < lines.length; i++)
            allOrdered
                ? lines[i].replaceFirst(RegExp(r'^(\s*)\d+\.\s+'), '')
                : '${i + 1}. ${lines[i].replaceFirst(RegExp(r'^(\s*)(?:[-*+]|\d+\.)\s+(?:\[[ xX]\]\s+)?'), '')}',
        ];
      });

    case QuickFormatCommandId.taskList:
      if (isLatex) {
        return _applyLineTransform(
          text,
          from,
          to,
          (lines) => lines
              .map((l) =>
                  l.startsWith(r'\item[$\square$] ') ? l : '\\item[\$\\square\$] $l')
              .toList(),
        );
      }
      return _applyLineTransform(text, from, to, (lines) {
        final allTask =
            lines.every((l) => RegExp(r'^\s*-\s+\[[ xX]\]\s+').hasMatch(l));
        return lines.map((l) {
          if (allTask) {
            return l.replaceFirst(RegExp(r'^(\s*)-\s+\[[ xX]\]\s+'), '');
          }
          final clean = l.replaceFirst(
              RegExp(r'^(\s*)(?:[-*+]|\d+\.)\s+(?:\[[ xX]\]\s+)?'), '');
          return '- [ ] $clean';
        }).toList();
      });

    case QuickFormatCommandId.indent:
      return _applyLineTransform(
          text, from, to, (lines) => lines.map((l) => '  $l').toList());

    case QuickFormatCommandId.outdent:
      return _applyLineTransform(
        text,
        from,
        to,
        (lines) =>
            lines.map((l) => l.replaceFirst(RegExp(r'^(?: {1,2}|\t)'), '')).toList(),
      );

    case QuickFormatCommandId.blockquote:
      if (isLatex) {
        final body = from != to ? text.substring(from, to) : '';
        final snippet = '\\begin{quote}\n$body\n\\end{quote}';
        return _insertBlockSnippet(
            text, from, to, snippet, '\\begin{quote}\n'.length);
      }
      return _applyLineTransform(text, from, to, (lines) {
        final allQuoted = lines.every((l) => l.startsWith('> '));
        return lines.map((l) => allQuoted ? l.substring(2) : '> $l').toList();
      });

    case QuickFormatCommandId.callout:
      if (isLatex) {
        final body = from != to ? text.substring(from, to) : '';
        final snippet = '\\begin{tcolorbox}[title=Note]\n$body\n\\end{tcolorbox}';
        return _insertBlockSnippet(
            text, from, to, snippet, '\\begin{tcolorbox}[title=Note]\n'.length);
      }
      final calloutBody =
          from != to ? text.substring(from, to).replaceAll('\n', '\n> ') : '';
      final calloutSnippet = '> [!note]\n> $calloutBody';
      return _insertBlockSnippet(
          text, from, to, calloutSnippet, '> [!note]\n> '.length);

    case QuickFormatCommandId.codeBlock:
      final codeBody = from != to ? text.substring(from, to) : '';
      if (isLatex) {
        final snippet = '\\begin{verbatim}\n$codeBody\n\\end{verbatim}';
        return _insertBlockSnippet(
            text, from, to, snippet, '\\begin{verbatim}\n'.length);
      }
      final snippet = '```\n$codeBody\n```';
      return _insertBlockSnippet(text, from, to, snippet, 4);

    case QuickFormatCommandId.hr:
      final snippet = isLatex ? r'\hrulefill' : '---';
      return _insertBlockSnippet(text, from, to, snippet, snippet.length);

    case QuickFormatCommandId.tableGrid:
      final built = isLatex
          ? _buildLatexTable(options.rows, options.cols)
          : _buildMarkdownTable(options.rows, options.cols);
      return _insertBlockSnippet(
          text, from, to, built.snippet, built.caretOffset);

    case QuickFormatCommandId.inlineMath:
      return _applyInlineWrap(text, from, to, r'$', r'$');

    case QuickFormatCommandId.blockMath:
      return _applyInlineWrap(text, from, to, '\$\$\n', '\n\$\$');

    case QuickFormatCommandId.numberedEq:
      final eqBody = from != to ? text.substring(from, to) : '';
      if (isLatex) {
        final snippet = '\\begin{equation}\n$eqBody\n\\end{equation}';
        return _insertBlockSnippet(
            text, from, to, snippet, '\\begin{equation}\n'.length);
      }
      final eqSnippet = '\$\$\n$eqBody\n\$\$ {#eq:1}';
      return _insertBlockSnippet(text, from, to, eqSnippet, 3);

    case QuickFormatCommandId.link:
      final selectedLink = text.substring(from, to);
      if (isLatex) {
        final label = selectedLink.isEmpty ? '文本' : selectedLink;
        final snippet = '\\href{https://}{$label}';
        final nextText =
            text.substring(0, from) + snippet + text.substring(to);
        final caret = from + '\\href{'.length;
        return QuickFormatEditResult(
          text: nextText,
          selectionStart: caret,
          selectionEnd: caret + 'https://'.length,
        );
      }
      if (selectedLink.isNotEmpty) {
        final snippet = '[$selectedLink](https://)';
        final nextText =
            text.substring(0, from) + snippet + text.substring(to);
        final urlStart = from + selectedLink.length + 3;
        return QuickFormatEditResult(
          text: nextText,
          selectionStart: urlStart,
          selectionEnd: urlStart + 'https://'.length,
        );
      }
      const emptyLink = '[](https://)';
      final nextLinkText =
          text.substring(0, from) + emptyLink + text.substring(to);
      return QuickFormatEditResult(
        text: nextLinkText,
        selectionStart: from + 1,
        selectionEnd: from + 1,
      );

    case QuickFormatCommandId.image:
      final selectedImg = text.substring(from, to);
      if (isLatex) {
        final path = selectedImg.isEmpty ? 'image.png' : selectedImg;
        final snippet = '\\includegraphics[width=0.8\\linewidth]{$path}';
        final nextText =
            text.substring(0, from) + snippet + text.substring(to);
        final start = from + r'\includegraphics[width=0.8\linewidth]{'.length;
        return QuickFormatEditResult(
          text: nextText,
          selectionStart: start,
          selectionEnd: start + path.length,
        );
      }
      final alt = selectedImg.isEmpty ? 'alt' : selectedImg;
      final snippet = '![$alt](path/to/image.png)';
      final nextText = text.substring(0, from) + snippet + text.substring(to);
      final urlStart = from + alt.length + 4;
      return QuickFormatEditResult(
        text: nextText,
        selectionStart: urlStart,
        selectionEnd: urlStart + 'path/to/image.png'.length,
      );

    case QuickFormatCommandId.footnote:
      if (isLatex) {
        return _applyInlineWrap(text, from, to, r'\footnote{', '}');
      }
      const fnSnippet = '[^1]';
      final nextText =
          text.substring(0, from) + fnSnippet + text.substring(to);
      return QuickFormatEditResult(
        text: nextText,
        selectionStart: from + 2,
        selectionEnd: from + 3,
      );

    case QuickFormatCommandId.comment:
      if (isLatex) {
        return _applyLineTransform(
          text,
          from,
          to,
          (lines) => lines
              .map((l) => l.startsWith('% ') ? l.substring(2) : '% $l')
              .toList(),
        );
      }
      return _applyInlineWrap(text, from, to, '%% ', ' %%');
  }
}
