import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/table_quote_engine.dart';
import '../../models/archive_models.dart';
import '../../state/app_controller.dart';
import '../../theme/arc_theme.dart';

class LongQuoteConfigModal extends StatefulWidget {
  const LongQuoteConfigModal({
    super.key,
    required this.controller,
    this.onClose,
  });

  final AppController controller;
  final VoidCallback? onClose;

  @override
  State<LongQuoteConfigModal> createState() => _LongQuoteConfigModalState();
}

class _LongQuoteConfigModalState extends State<LongQuoteConfigModal> {
  late LongQuoteConfig _draft;
  String? _notice;
  String _selectedTplId = '';
  int _styleNonce = 0;

  @override
  void initState() {
    super.initState();
    _draft = widget.controller.longQuoteConfig;
  }

  void _close() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _importFromDocx() async {
    setState(() => _notice = null);
    final res = await widget.controller.extractLongQuoteStyleFromPickedDocx();
    if (!mounted) return;
    if (res.error != null) {
      setState(() => _notice = res.error);
      return;
    }
    if (res.style == null) {
      setState(() {
        _notice = widget.controller.settings.locale.isZh
            ? '未在该 .docx 中识别到长引用段落样式'
            : 'No long quote style found in .docx';
      });
      return;
    }
    setState(() {
      _draft = _draft.copyWith(style: res.style);
      _styleNonce++;
      _notice = widget.controller.settings.locale.isZh
          ? '已从 .docx 提取长引用样式'
          : 'Extracted quote style from .docx';
    });
  }

  void _extractFromActiveDoc() {
    final style = widget.controller.extractLongQuoteStyleFromActiveDoc();
    if (style == null) {
      setState(() {
        _notice = widget.controller.settings.locale.isZh
            ? '当前文档未检测到独立引文段落样式'
            : 'No quote style in current doc';
      });
      return;
    }
    setState(() {
      _draft = _draft.copyWith(style: style);
      _styleNonce++;
      _notice = widget.controller.settings.locale.isZh
          ? '已从当前文档提取长引用样式'
          : 'Extracted quote style from current doc';
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final c = widget.controller;
    final isZh = c.settings.locale.isZh;
    final wordQuoteTpls = c.wordExportTemplates
        .where((tpl) => tpl.word?.roleStyles.containsKey('longQuote') ?? false)
        .toList();
    final safeTplId = wordQuoteTpls.any((t) => t.id == _selectedTplId) ? _selectedTplId : '';
    final s = _draft.style;

    Color parseHex(String? hex, Color fallback) {
      if (hex == null || hex.isEmpty || hex.toLowerCase() == 'auto') return fallback;
      final clean = hex.replaceFirst('#', '').trim();
      if (clean.length != 6) return fallback;
      final v = int.tryParse('FF$clean', radix: 16);
      return v != null ? Color(v) : fallback;
    }

    return ArcSurface(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
              child: Row(
                children: [
                  Icon(LucideIcons.quote, size: 18, color: t.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isZh ? '长引用识别规则与排版样式' : 'Long Quote Rules & Style',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: t.textPrimary),
                    ),
                  ),
                  IconButton(
                    onPressed: _close,
                    icon: Icon(LucideIcons.x, size: 18, color: t.textSecondary),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                children: [
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(isZh ? '启用长引用与导出前确认流' : 'Enable Long Quotes & Confirm'),
                    value: _draft.enabled,
                    onChanged: (v) => setState(() => _draft = _draft.copyWith(enabled: v)),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(isZh ? '优先使用所选 Word 模板内置引文样式' : 'Prefer Template Style'),
                    value: _draft.preferTemplateStyle,
                    onChanged: (v) =>
                        setState(() => _draft = _draft.copyWith(preferTemplateStyle: v)),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(isZh ? '识别显式语法 (> / quote)' : 'Detect Explicit Syntax'),
                    value: _draft.detectExplicitSyntax,
                    onChanged: (v) =>
                        setState(() => _draft = _draft.copyWith(detectExplicitSyntax: v)),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(isZh ? '识别原 .docx 引文样式与缩进' : 'Detect .docx Quote Style'),
                    value: _draft.detectDocxQuoteStyle,
                    onChanged: (v) =>
                        setState(() => _draft = _draft.copyWith(detectDocxQuoteStyle: v)),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(isZh ? '启用疑似长引用启发式检测' : 'Heuristic Detection'),
                    value: _draft.detectHeuristic,
                    onChanged: (v) => setState(() => _draft = _draft.copyWith(detectHeuristic: v)),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(isZh ? '启发式需引号包裹（关闭则检测多行长段）' : 'Require Quotes'),
                    value: _draft.heuristicRequireQuotes,
                    onChanged: _draft.detectHeuristic
                        ? (v) =>
                            setState(() => _draft = _draft.copyWith(heuristicRequireQuotes: v))
                        : null,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          initialValue: '${_draft.heuristicMinChars}',
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '最少字数' : 'Min Chars',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (v) {
                            final n = int.tryParse(v);
                            if (n != null && n > 0) {
                              _draft = _draft.copyWith(heuristicMinChars: n);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          initialValue: '${_draft.heuristicMinLines}',
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '最少行数' : 'Min Lines',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (v) {
                            final n = int.tryParse(v);
                            if (n != null && n > 0) {
                              _draft = _draft.copyWith(heuristicMinLines: n);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _importFromDocx,
                        icon: const Icon(LucideIcons.upload, size: 14),
                        label: Text(isZh ? '从 .docx 提取样式' : 'Extract from .docx'),
                      ),
                      if (c.activeDoc?.baseDocxBase64 != null)
                        OutlinedButton.icon(
                          onPressed: _extractFromActiveDoc,
                          icon: const Icon(LucideIcons.sparkles, size: 14),
                          label: Text(isZh ? '从当前文档提取' : 'From Current Doc'),
                        ),
                    ],
                  ),
                  if (wordQuoteTpls.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      key: ValueKey('lq_tpl_$safeTplId'),
                      initialValue: safeTplId,
                      isDense: true,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: isZh ? '从 Word 模板导入引文样式' : 'Import from Template',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      items: [
                        DropdownMenuItem(value: '', child: Text(isZh ? '选择模板…' : 'Select…')),
                        ...wordQuoteTpls.map(
                          (tpl) => DropdownMenuItem(value: tpl.id, child: Text(tpl.name)),
                        ),
                      ],
                      onChanged: (val) {
                        if (val == null || val.isEmpty) return;
                        final tpl = wordQuoteTpls.where((t) => t.id == val).firstOrNull;
                        final extracted = TableQuoteEngine.extractLongQuoteStyleFromTemplate(tpl);
                        if (extracted != null) {
                          setState(() {
                            _selectedTplId = val;
                            _draft = _draft.copyWith(style: extracted);
                            _styleNonce++;
                            _notice = isZh ? '已从「${tpl?.name}」导入长引用样式' : 'Imported from ${tpl?.name}';
                          });
                        }
                      },
                    ),
                  ],
                  if (_notice != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: t.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(_notice!, style: TextStyle(fontSize: 12, color: t.textPrimary)),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    isZh ? '默认长引用样式 (ArcLongQuote)' : 'Default Style (ArcLongQuote)',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: t.textPrimary),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: ValueKey('ea_$_styleNonce'),
                          initialValue: s.fontEastAsia ?? '',
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '中文字体' : 'CN Font',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (v) => _draft = _draft.copyWith(style: s.copyWith(fontEastAsia: v)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          key: ValueKey('sz_$_styleNonce'),
                          initialValue: s.fontSizeHalfPt != null ? '${s.fontSizeHalfPt! / 2}' : '',
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '字号 (pt)' : 'Size (pt)',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (v) {
                            final pt = double.tryParse(v);
                            if (pt != null && pt > 0) {
                              _draft = _draft.copyWith(
                                style: s.copyWith(fontSizeHalfPt: (pt * 2).round()),
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: ValueKey('li_$_styleNonce'),
                          initialValue: '${s.leftIndentTwips ?? 720}',
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '左缩进 (twips)' : 'Left Indent',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (v) {
                            final tw = int.tryParse(v);
                            if (tw != null) {
                              setState(() => _draft = _draft.copyWith(style: s.copyWith(leftIndentTwips: tw)));
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          key: ValueKey('lb_$_styleNonce'),
                          initialValue: s.leftBorderColorHex ?? '',
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '左边框 HEX' : 'Left Border HEX',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (v) => setState(
                            () => _draft = _draft.copyWith(style: s.copyWith(leftBorderColorHex: v.trim())),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilterChip(
                        label: Text(isZh ? '斜体' : 'Italic'),
                        selected: s.italic,
                        onSelected: (v) =>
                            setState(() => _draft = _draft.copyWith(style: s.copyWith(italic: v))),
                      ),
                      FilterChip(
                        label: Text(isZh ? '加粗' : 'Bold'),
                        selected: s.bold,
                        onSelected: (v) =>
                            setState(() => _draft = _draft.copyWith(style: s.copyWith(bold: v))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    margin: EdgeInsets.only(
                      left: ((s.leftIndentTwips ?? 720) / 36).clamp(0.0, 28.0),
                    ),
                    decoration: BoxDecoration(
                      color: parseHex(s.shadingFillHex, t.bgSubtle.withValues(alpha: 0.6)),
                      border: Border(
                        left: BorderSide(
                          color: parseHex(s.leftBorderColorHex, t.accent),
                          width: 3,
                        ),
                      ),
                    ),
                    child: Text(
                      '“在学术论文写作中，超过三行的整段原话引述通常采用独立缩进的块级长引用排版，以清晰区分作者论述与被引用文献原文。”',
                      style: TextStyle(
                        fontSize: 12,
                        fontStyle: s.italic ? FontStyle.italic : FontStyle.normal,
                        fontWeight: s.bold ? FontWeight.w700 : FontWeight.w400,
                        color: parseHex(s.colorHex, t.textPrimary),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _close,
                      child: Text(isZh ? '取消' : 'Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: () {
                        c.updateLongQuoteConfig(_draft);
                        _close();
                      },
                      icon: const Icon(LucideIcons.check, size: 15),
                      label: Text(isZh ? '保存长引用配置' : 'Save Config'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
