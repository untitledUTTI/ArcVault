import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/export_template_engine.dart';
import '../../core/table_quote_engine.dart';
import '../../models/archive_models.dart';
import '../../state/app_controller.dart';
import '../../theme/arc_theme.dart';

class WordTemplateWizardModal extends StatefulWidget {
  const WordTemplateWizardModal({
    super.key,
    required this.controller,
    required this.inspection,
    this.editingTemplate,
    this.onClose,
  });

  final AppController controller;
  final WordTemplateInspectionResult inspection;
  final ExportTemplate? editingTemplate;
  final VoidCallback? onClose;

  @override
  State<WordTemplateWizardModal> createState() => _WordTemplateWizardModalState();
}

class _WordTemplateWizardModalState extends State<WordTemplateWizardModal> {
  static const _roles = <({String key, String zh, String en})>[
    (key: 'h1', zh: '一级标题 H1', en: 'H1'),
    (key: 'h2', zh: '二级标题 H2', en: 'H2'),
    (key: 'h3', zh: '三级标题 H3', en: 'H3'),
    (key: 'h4', zh: '四级标题 H4', en: 'H4'),
    (key: 'h5', zh: '五级标题 H5', en: 'H5'),
    (key: 'body', zh: '正文', en: 'Body'),
    (key: 'bodyIndent', zh: '首行缩进', en: 'Indent'),
    (key: 'zhAbstractTitle', zh: '中文摘要标题', en: 'ZH Abs Title'),
    (key: 'zhAbstractBody', zh: '中文摘要正文', en: 'ZH Abs Body'),
    (key: 'zhAbstractKeywords', zh: '中文摘要关键词', en: 'ZH Keywords'),
    (key: 'enAbstractTitle', zh: '英文摘要标题', en: 'EN Abs Title'),
    (key: 'enAbstractBody', zh: '英文摘要正文', en: 'EN Abs Body'),
    (key: 'enAbstractKeywords', zh: '英文摘要关键词', en: 'EN Keywords'),
    (key: 'refAckTitle', zh: '目录/参考文献/致谢标题', en: 'TOC/Ref/Ack Title'),
    (key: 'refBody', zh: '参考文献正文', en: 'Ref Body'),
    (key: 'longQuote', zh: '长引用', en: 'Quote'),
    (key: 'table', zh: '表格', en: 'Table'),
  ];

  String _roleLabel(String key, bool isZh) {
    for (final r in _roles) {
      if (r.key == key) return isZh ? r.zh : r.en;
    }
    return key.toUpperCase();
  }

  late TextEditingController _nameCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _coreTitleCtrl;
  late TextEditingController _coreAuthorCtrl;
  late TextEditingController _coreModByCtrl;
  late TextEditingController _coreRevCtrl;
  late TextEditingController _coreSubjectCtrl;
  late TextEditingController _coreKeywordsCtrl;

  late int _coverEndIndex;
  late Map<String, int> _assignments;
  final Map<String, WordParagraphStyleSpec> _roleOverrides = {};
  String? _defaultTablePresetId;
  String _activeRole = 'h1';
  int _tabIndex = 0; // 0: blocks, 1: style detail, 2: core.xml & cover
  int _visibleCount = 80;

  @override
  void initState() {
    super.initState();
    final stem = widget.inspection.sourceFileName
        .replaceAll(RegExp(r'\.docx?$', caseSensitive: false), '');
    _nameCtrl = TextEditingController(
      text: widget.editingTemplate?.name ?? (stem.isNotEmpty ? stem : 'Word 模板'),
    );
    _descCtrl = TextEditingController(text: widget.editingTemplate?.description ?? '');
    _coverEndIndex =
        widget.editingTemplate?.word?.coverEndBlockIndex ?? widget.inspection.detectedCoverEndIndex;
    _assignments = Map<String, int>.from(widget.inspection.initialAssignments);
    _defaultTablePresetId = widget.editingTemplate?.word?.defaultTablePresetId;
    _visibleCount = widget.inspection.candidates.length < 80
        ? widget.inspection.candidates.length
        : 80;

    final cp = widget.editingTemplate?.word?.coreProperties ?? widget.inspection.coreProperties;
    _coreTitleCtrl = TextEditingController(text: cp.title ?? '');
    _coreAuthorCtrl = TextEditingController(text: cp.creator ?? '');
    _coreModByCtrl = TextEditingController(text: cp.lastModifiedBy ?? '');
    _coreRevCtrl = TextEditingController(text: cp.revision ?? '');
    _coreSubjectCtrl = TextEditingController(text: cp.subject ?? '');
    _coreKeywordsCtrl = TextEditingController(text: cp.keywords ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _coreTitleCtrl.dispose();
    _coreAuthorCtrl.dispose();
    _coreModByCtrl.dispose();
    _coreRevCtrl.dispose();
    _coreSubjectCtrl.dispose();
    _coreKeywordsCtrl.dispose();
    super.dispose();
  }

  void _close() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).pop();
    }
  }

  WordParagraphStyleSpec _effectiveSpecFor(String role) {
    final over = _roleOverrides[role];
    final idx = _assignments[role];
    TemplateExemplarCandidate? cand;
    if (idx != null) {
      cand = widget.inspection.candidates.where((c) => c.blockIndex == idx).firstOrNull;
    }
    final base = cand?.resolvedSpec ?? const WordParagraphStyleSpec();
    if (over == null) return base;
    return base.copyWith(
      alignment: over.alignment,
      fontEastAsia: over.fontEastAsia,
      fontAscii: over.fontAscii,
      fontSizeHalfPt: over.fontSizeHalfPt,
      bold: over.bold,
      italic: over.italic,
      firstLineIndentTwips: over.firstLineIndentTwips,
      leftIndentTwips: over.leftIndentTwips,
    );
  }

  void _updateActiveSpec(WordParagraphStyleSpec Function(WordParagraphStyleSpec cur) updater) {
    if (_activeRole == 'table') return;
    final cur = _effectiveSpecFor(_activeRole);
    setState(() {
      _roleOverrides[_activeRole] = updater(cur);
    });
  }

  void _saveTemplate() {
    final tpl = ExportTemplateEngine.buildWordTemplateFromInspection(
      inspection: widget.inspection,
      cas: widget.controller.cas,
      name: _nameCtrl.text,
      description: _descCtrl.text,
      coverEndBlockIndex: _coverEndIndex,
      assignments: _assignments,
      roleStyleOverrides: _roleOverrides,
      defaultTablePresetId: _defaultTablePresetId,
      corePropertiesOverride: DocxCoreProperties(
        title: _coreTitleCtrl.text.trim(),
        creator: _coreAuthorCtrl.text.trim(),
        lastModifiedBy: _coreModByCtrl.text.trim(),
        revision: _coreRevCtrl.text.trim(),
        subject: _coreSubjectCtrl.text.trim(),
        keywords: _coreKeywordsCtrl.text.trim(),
      ),
      existingId: widget.editingTemplate?.id,
      createdAt: widget.editingTemplate?.createdAt,
    );
    widget.controller.upsertExportTemplate(tpl);
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final isZh = widget.controller.settings.locale.isZh;
    final candidates = widget.inspection.candidates;
    final visible = candidates.take(_visibleCount).toList();

    return ArcSurface(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.84,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
              child: Row(
                children: [
                  Icon(LucideIcons.sparkles, size: 18, color: t.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isZh ? 'Word 学校模板 · 范例样式提取' : 'Word Template Style Wizard',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: t.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _close,
                    icon: Icon(LucideIcons.x, size: 18, color: t.textSecondary),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: isZh ? '模板名称' : 'Template Name',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _roles.map((r) {
                        final active = _activeRole == r.key;
                        final assignedIdx = _assignments[r.key];
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(
                              '${isZh ? r.zh : r.en}${assignedIdx != null ? ' #${assignedIdx + 1}' : ''}',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            selected: active,
                            onSelected: (_) => setState(() => _activeRole = r.key),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<int>(
                    segments: [
                      ButtonSegment(value: 0, label: Text(isZh ? '勾选范例' : 'Blocks', style: const TextStyle(fontSize: 12))),
                      ButtonSegment(value: 1, label: Text(isZh ? '样式微调' : 'Style', style: const TextStyle(fontSize: 12))),
                      ButtonSegment(value: 2, label: Text(isZh ? '属性与封面' : 'Core & Cover', style: const TextStyle(fontSize: 12))),
                    ],
                    selected: {_tabIndex},
                    onSelectionChanged: (s) => setState(() => _tabIndex = s.first),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _tabIndex == 0
                  ? ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      itemCount: visible.length + (_visibleCount < candidates.length ? 1 : 0),
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (context, idx) {
                        if (idx >= visible.length) {
                          return OutlinedButton(
                            onPressed: () => setState(() => _visibleCount = candidates.length),
                            child: Text(isZh
                                ? '显示全部 (${candidates.length} 段)'
                                : 'Show All (${candidates.length})'),
                          );
                        }
                        final cand = visible[idx];
                        final isCover = cand.blockIndex < _coverEndIndex;
                        final isSelected = _assignments[_activeRole] == cand.blockIndex;
                        final assignedRoles = _assignments.entries
                            .where((e) => e.value == cand.blockIndex)
                            .map((e) => _roleLabel(e.key, isZh))
                            .toList();
                        final spec = cand.resolvedSpec;
                        final subtitleParts = <String>[
                          if (cand.pStyleId != null) '[${cand.pStyleId}]',
                          if (spec?.fontEastAsia != null) spec!.fontEastAsia!,
                          if (spec?.fontSizeHalfPt != null) '${spec!.fontSizeHalfPt! / 2}pt',
                          if (spec?.alignment != null) spec!.alignment!,
                        ];
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            setState(() {
                              if (cand.kind == 'table') {
                                _assignments['table'] = cand.blockIndex;
                                _activeRole = 'table';
                              } else if (_activeRole != 'table') {
                                _assignments[_activeRole] = cand.blockIndex;
                                _roleOverrides.remove(_activeRole);
                              }
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isCover
                                  ? Colors.amber.withValues(alpha: 0.12)
                                  : (isSelected ? t.accentSoft : t.bgSubtle.withValues(alpha: 0.5)),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected ? t.accent : t.borderSubtle,
                                width: isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '#${cand.blockIndex + 1} ${cand.previewText.isEmpty ? "[空块]" : cand.previewText}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: t.textPrimary,
                                        ),
                                      ),
                                    ),
                                    if (assignedRoles.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: t.accent,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          assignedRoles.join(','),
                                          style: TextStyle(fontSize: 10, color: t.accentText),
                                        ),
                                      ),
                                  ],
                                ),
                                if (subtitleParts.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    subtitleParts.join(' · '),
                                    style: TextStyle(fontSize: 11, color: t.textMuted),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    )
                  : _tabIndex == 1
                      ? _buildStyleEditorTab(t, isZh)
                      : _buildCoreAndCoverTab(t, isZh),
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
                      onPressed: _saveTemplate,
                      icon: const Icon(LucideIcons.check, size: 15),
                      label: Text(isZh ? '保存 Word 模板' : 'Save Template'),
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

  Widget _buildStyleEditorTab(ArcThemeTokens t, bool isZh) {
    if (_activeRole == 'table') {
      final tblIdx = _assignments['table'];
      final presets = widget.controller.allTableStylePresets;
      final safePresetId = presets.any((p) => p.id == _defaultTablePresetId)
          ? (_defaultTablePresetId ?? '')
          : '';
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Text(
            tblIdx != null
                ? (isZh ? '已绑定表格范例 #${tblIdx + 1}' : 'Bound table #${tblIdx + 1}')
                : (isZh ? '尚未绑定表格范例，可在「勾选范例」中点击表格块' : 'No table sample bound'),
            style: TextStyle(color: t.textSecondary),
          ),
          if (tblIdx != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () {
                final cand = widget.inspection.candidates
                    .where((c) => c.blockIndex == tblIdx)
                    .firstOrNull;
                if (cand == null) return;
                final extracted = TableQuoteEngine.extractTablePresetFromSampleXml(
                  cand.rawXml,
                  name: '${_nameCtrl.text.trim().isEmpty ? '模板' : _nameCtrl.text.trim()} 默认表格',
                  sourceFileName: widget.inspection.sourceFileName,
                );
                if (extracted != null) {
                  widget.controller.upsertTableStylePreset(extracted);
                  setState(() => _defaultTablePresetId = extracted.id);
                }
              },
              icon: const Icon(LucideIcons.sparkles, size: 14),
              label: Text(isZh ? '从该表格提取为全局预设并绑定' : 'Extract & Bind Preset'),
            ),
          ],
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('tpl_tbl_preset_$safePresetId'),
            initialValue: safePresetId,
            isDense: true,
            decoration: InputDecoration(
              isDense: true,
              labelText: isZh ? '模板默认表格样式预设' : 'Default Table Preset',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
            items: [
              DropdownMenuItem(
                value: '',
                child: Text(isZh ? '使用模板原表格范例 XML' : 'Use template sample XML'),
              ),
              ...presets.map(
                (p) => DropdownMenuItem(
                  value: p.id,
                  child: Text(p.name, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            onChanged: (v) => setState(() => _defaultTablePresetId = (v == null || v.isEmpty) ? null : v),
          ),
        ],
      );
    }
    final spec = _effectiveSpecFor(_activeRole);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          '${isZh ? "正在编辑角色：" : "Editing role: "}${_roleLabel(_activeRole, isZh)}',
          style: TextStyle(fontWeight: FontWeight.w700, color: t.accent),
        ),
        const SizedBox(height: 10),
        TextFormField(
          key: ValueKey('ea_$_activeRole'),
          initialValue: spec.fontEastAsia ?? '',
          decoration: InputDecoration(
            isDense: true,
            labelText: isZh ? '中文字体 (eastAsia)' : 'EastAsia Font',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onChanged: (v) => _updateActiveSpec((s) => s.copyWith(fontEastAsia: v)),
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('ascii_$_activeRole'),
          initialValue: spec.fontAscii ?? '',
          decoration: InputDecoration(
            isDense: true,
            labelText: isZh ? '西文字体 (ascii)' : 'ASCII Font',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onChanged: (v) => _updateActiveSpec((s) => s.copyWith(fontAscii: v)),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                key: ValueKey('sz_$_activeRole'),
                initialValue: spec.fontSizeHalfPt != null ? '${spec.fontSizeHalfPt! / 2}' : '',
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: isZh ? '字号 (pt)' : 'Size (pt)',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onChanged: (v) {
                  final pt = double.tryParse(v);
                  if (pt != null && pt > 0) {
                    _updateActiveSpec((s) => s.copyWith(fontSizeHalfPt: (pt * 2).round()));
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextFormField(
                key: ValueKey('fl_$_activeRole'),
                initialValue: spec.firstLineIndentTwips?.toString() ?? '',
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: isZh ? '首行缩进 (twips)' : 'First Line (twips)',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onChanged: (v) {
                  final tw = int.tryParse(v);
                  if (tw != null) {
                    _updateActiveSpec((s) => s.copyWith(firstLineIndentTwips: tw));
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            FilterChip(
              label: Text(isZh ? '加粗' : 'Bold'),
              selected: spec.bold == true,
              onSelected: (v) => _updateActiveSpec((s) => s.copyWith(bold: v)),
            ),
            FilterChip(
              label: Text(isZh ? '斜体' : 'Italic'),
              selected: spec.italic == true,
              onSelected: (v) => _updateActiveSpec((s) => s.copyWith(italic: v)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCoreAndCoverTab(ArcThemeTokens t, bool isZh) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          isZh ? '模板封面边界块数：$_coverEndIndex' : 'Template cover blocks: $_coverEndIndex',
          style: TextStyle(fontWeight: FontWeight.w600, color: t.textPrimary),
        ),
        Row(
          children: [
            Expanded(
              child: Slider(
                value: _coverEndIndex.toDouble(),
                min: 0,
                max: widget.inspection.candidates.length.toDouble().clamp(1, 200),
                onChanged: (v) => setState(() => _coverEndIndex = v.round()),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _coverEndIndex = 0),
              child: Text(isZh ? '清空封面' : 'None'),
            ),
          ],
        ),
        const Divider(),
        Text(
          isZh ? 'Word 文件属性 (docProps/core.xml)' : 'Document Properties (core.xml)',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: t.textPrimary),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _coreTitleCtrl,
          decoration: InputDecoration(isDense: true, labelText: isZh ? '标题 (title)' : 'Title', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _coreAuthorCtrl,
          decoration: InputDecoration(isDense: true, labelText: isZh ? '作者 (creator)' : 'Author', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _coreModByCtrl,
          decoration: InputDecoration(isDense: true, labelText: isZh ? '最后修改者 (lastModifiedBy)' : 'Last Modified By', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _coreRevCtrl,
          decoration: InputDecoration(isDense: true, labelText: isZh ? '修订号 (revision)' : 'Revision', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _coreSubjectCtrl,
          decoration: InputDecoration(isDense: true, labelText: isZh ? '主题 (subject)' : 'Subject', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _coreKeywordsCtrl,
          decoration: InputDecoration(isDense: true, labelText: isZh ? '关键词 (keywords)' : 'Keywords', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
      ],
    );
  }
}
