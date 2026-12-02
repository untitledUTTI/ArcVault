import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/export_template_engine.dart';
import '../../models/archive_models.dart';
import '../../state/app_controller.dart';
import '../../theme/arc_theme.dart';
import 'word_template_wizard_modal.dart';
import 'table_preset_manager_modal.dart';
import 'long_quote_config_modal.dart';

class TemplateManagerModal extends StatefulWidget {
  const TemplateManagerModal({
    super.key,
    required this.controller,
    this.onClose,
  });

  final AppController controller;
  final VoidCallback? onClose;

  @override
  State<TemplateManagerModal> createState() => _TemplateManagerModalState();
}

class _TemplateManagerModalState extends State<TemplateManagerModal> {
  String _filter = 'all'; // 'all' | 'word' | 'latex'
  String? _notice;

  // LaTeX editor state
  bool _editingLatex = false;
  String? _editId;
  String _editMode = 'single-tex';
  final _nameCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController(text: '{{BODY}}');
  final _preambleCtrl = TextEditingController();
  String? _entryTexPath;
  LatexZipInspectionResult? _zipInspection;
  String? _existingZipCasHash;
  List<String> _existingClsFiles = const [];

  @override
  void dispose() {
    _nameCtrl.dispose();
    _tokenCtrl.dispose();
    _preambleCtrl.dispose();
    super.dispose();
  }

  void _close() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _openWordWizard(
    WordTemplateInspectionResult inspection, {
    ExportTemplate? editingTemplate,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => WordTemplateWizardModal(
        controller: widget.controller,
        inspection: inspection,
        editingTemplate: editingTemplate,
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _importWord() async {
    setState(() => _notice = null);
    final res = await widget.controller.pickWordTemplateFile();
    if (!mounted) return;
    if (res.error != null) {
      setState(() => _notice = res.error);
      return;
    }
    if (res.inspection != null) {
      await _openWordWizard(res.inspection!);
    }
  }

  Future<void> _createFromActiveDoc() async {
    final insp = widget.controller.inspectCurrentDocForTemplate();
    if (insp == null) return;
    await _openWordWizard(insp);
  }

  Future<void> _importLatex() async {
    setState(() => _notice = null);
    final res = await widget.controller.pickAndImportLatexTemplate();
    if (!mounted || res == null) return;
    if (res.error != null) {
      setState(() => _notice = res.error);
      return;
    }
    setState(() {
      _editingLatex = true;
      _editId = null;
      _editMode = res.mode;
      _nameCtrl.text = res.name;
      _tokenCtrl.text = '{{BODY}}';
      _preambleCtrl.text = res.preambleTex;
      _zipInspection = res.zipInspection;
      _entryTexPath = res.zipInspection?.entryTexPath;
      _existingClsFiles = res.zipInspection?.clsFiles ?? const [];
      _existingZipCasHash = null;
    });
  }

  Future<void> _importTemplateBackup() async {
    setState(() => _notice = null);
    final res = await widget.controller.pickAndImportTemplateBackup();
    if (!mounted) return;
    if (res.error != null) {
      setState(() => _notice = res.error);
    } else if (res.importedCount > 0) {
      setState(() {});
    }
  }

  void _openNewLatex() {
    setState(() {
      _editingLatex = true;
      _editId = null;
      _editMode = 'single-tex';
      _nameCtrl.text = widget.controller.settings.locale.isZh
          ? '自定义 LaTeX 论文模板'
          : 'Custom LaTeX Template';
      _tokenCtrl.text = '{{BODY}}';
      _preambleCtrl.text = r'''\documentclass[12pt,a4paper]{ctexart}
\usepackage{amsmath,amssymb,booktabs,graphicx}
\title{{{TITLE}}}
\author{{{AUTHOR}}}
\date{{{DATE}}}
\begin{document}
\maketitle

{{BODY}}

\end{document}
''';
      _zipInspection = null;
      _entryTexPath = null;
      _existingClsFiles = const [];
      _existingZipCasHash = null;
    });
  }

  void _saveLatex() {
    final c = widget.controller;
    if (_zipInspection != null) {
      final tpl = ExportTemplateEngine.buildLatexZipTemplateFromInspection(
        inspection: _zipInspection!,
        cas: c.cas,
        name: _nameCtrl.text,
        entryTexPath: _entryTexPath ?? _zipInspection!.entryTexPath,
        preambleTex: _preambleCtrl.text,
        placeholderToken: _tokenCtrl.text,
        existingId: _editId,
      );
      c.upsertExportTemplate(tpl);
    } else {
      final now = DateTime.now().toIso8601String();
      final tpl = ExportTemplate(
        id: _editId ?? 'tpl_tex_${const Uuid().v4().substring(0, 8)}',
        name: _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'LaTeX Template',
        kind: 'latex',
        createdAt: now,
        updatedAt: now,
        latex: LatexTemplateConfig(
          mode: _editMode,
          preambleTex: _preambleCtrl.text,
          placeholderToken: _tokenCtrl.text.trim().isNotEmpty ? _tokenCtrl.text.trim() : '{{BODY}}',
          entryTexPath: _entryTexPath,
          bundleZipCasHash: _existingZipCasHash,
          clsFiles: _existingClsFiles,
        ),
      );
      c.upsertExportTemplate(tpl);
    }
    setState(() => _editingLatex = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final c = widget.controller;
    final isZh = c.settings.locale.isZh;
    final all = <ExportTemplate>[
      ...c.exportTemplates,
      ...ExportTemplateEngine.builtinLatexTemplates
          .where((b) => !c.exportTemplates.any((t) => t.id == b.id)),
    ].where((tpl) => _filter == 'all' || tpl.kind == _filter).toList();

    return ArcSurface(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.84,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
              child: Row(
                children: [
                  Icon(LucideIcons.layers, size: 18, color: t.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isZh ? '导出模板库（Word & LaTeX）' : 'Export Templates',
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
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _importWord,
                    icon: const Icon(LucideIcons.upload, size: 14),
                    label: Text(isZh ? '导入 Word (.docx/.doc)' : 'Import Word'),
                  ),
                  if (c.activeDoc?.baseDocxBase64 != null)
                    OutlinedButton.icon(
                      onPressed: _createFromActiveDoc,
                      icon: const Icon(LucideIcons.sparkles, size: 14),
                      label: Text(isZh ? '从当前文档提取' : 'From Current Doc'),
                    ),
                  OutlinedButton.icon(
                    onPressed: _importLatex,
                    icon: const Icon(LucideIcons.folderArchive, size: 14),
                    label: Text(isZh ? '导入 LaTeX (.tex/.zip)' : 'Import LaTeX'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _openNewLatex,
                    icon: const Icon(LucideIcons.plus, size: 14),
                    label: Text(isZh ? '新建 LaTeX' : 'New LaTeX'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _importTemplateBackup,
                    icon: const Icon(LucideIcons.upload, size: 14),
                    label: Text(isZh ? '导入模板备份 (.json)' : 'Import Backup'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => TablePresetManagerModal(controller: c),
                      );
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(LucideIcons.table, size: 14),
                    label: Text(isZh ? '表格预设库' : 'Table Presets'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => LongQuoteConfigModal(controller: c),
                      );
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(LucideIcons.quote, size: 14),
                    label: Text(isZh ? '长引用样式' : 'Long Quotes'),
                  ),
                ],
              ),
            ),
            if (_notice != null) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.circleAlert, size: 16, color: Colors.amber),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _notice!,
                          style: TextStyle(fontSize: 12, color: t.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  for (final f in [
                    ('all', isZh ? '全部' : 'All'),
                    ('word', 'Word'),
                    ('latex', 'LaTeX'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(f.$2, style: const TextStyle(fontSize: 12)),
                        selected: _filter == f.$1,
                        onSelected: (_) => setState(() => _filter = f.$1),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _editingLatex
                  ? ListView(
                      padding: const EdgeInsets.all(14),
                      children: [
                        TextField(
                          controller: _nameCtrl,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? 'LaTeX 模板名称' : 'Template Name',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _tokenCtrl,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '正文注入占位符' : 'Body Placeholder',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        if (_zipInspection != null) ...[
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            key: ValueKey('entry_tex_$_entryTexPath'),
                            initialValue: _entryTexPath,
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: isZh ? '主入口 .tex 文件' : 'Entry .tex',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            items: _zipInspection!.texFiles
                                .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() {
                                _entryTexPath = v;
                                _preambleCtrl.text =
                                    _zipInspection!.texFileContents[v] ?? _preambleCtrl.text;
                              });
                            },
                          ),
                        ],
                        const SizedBox(height: 8),
                        TextField(
                          controller: _preambleCtrl,
                          maxLines: 8,
                          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                          decoration: InputDecoration(
                            labelText: isZh ? '导言区 / 主文件源码' : 'Preamble / Main .tex',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => setState(() => _editingLatex = false),
                                child: Text(isZh ? '取消' : 'Cancel'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton(
                                onPressed: _saveLatex,
                                child: Text(isZh ? '保存 LaTeX 模板' : 'Save'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      itemCount: all.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, idx) {
                        final tpl = all[idx];
                        final isWord = tpl.kind == 'word';
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: t.bgSubtle.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: t.borderSubtle),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isWord ? LucideIcons.fileText : LucideIcons.fileCode2,
                                size: 18,
                                color: t.accent,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      tpl.name,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                        color: t.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isWord
                                          ? (isZh
                                              ? '${tpl.word?.roleStyles.length ?? 0} 个样式 · 封面 ${tpl.word?.coverEndBlockIndex ?? 0} 块'
                                              : '${tpl.word?.roleStyles.length ?? 0} styles · ${tpl.word?.coverEndBlockIndex ?? 0} cover blocks')
                                          : (tpl.latex?.mode == 'zip-bundle'
                                              ? 'LaTeX .zip (${tpl.latex?.entryTexPath})'
                                              : (tpl.isBuiltin ? 'Built-in LaTeX' : 'LaTeX .tex')),
                                      style: TextStyle(fontSize: 11.5, color: t.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              if (isWord && tpl.word?.baseDocxCasHash != null)
                                IconButton(
                                  tooltip: isZh ? '编辑样式/属性' : 'Edit',
                                  onPressed: () {
                                    final insp = c.reinspectWordTemplate(tpl);
                                    if (insp != null) {
                                      _openWordWizard(insp, editingTemplate: tpl);
                                    }
                                  },
                                  icon: const Icon(LucideIcons.pencil, size: 15),
                                ),
                              if (!isWord)
                                IconButton(
                                  tooltip: isZh ? '编辑' : 'Edit',
                                  onPressed: () {
                                    setState(() {
                                      _editingLatex = true;
                                      _editId = tpl.isBuiltin ? null : tpl.id;
                                      _editMode = tpl.latex?.mode ?? 'single-tex';
                                      _nameCtrl.text =
                                          tpl.isBuiltin ? '${tpl.name} (副本)' : tpl.name;
                                      _tokenCtrl.text =
                                          tpl.latex?.placeholderToken ?? '{{BODY}}';
                                      _preambleCtrl.text = tpl.latex?.preambleTex ?? '';
                                      _entryTexPath = tpl.latex?.entryTexPath;
                                      _existingZipCasHash = tpl.latex?.bundleZipCasHash;
                                      _existingClsFiles = tpl.latex?.clsFiles ?? const [];
                                      _zipInspection = null;
                                    });
                                  },
                                  icon: const Icon(LucideIcons.pencil, size: 15),
                                ),
                              IconButton(
                                tooltip: isZh ? '导出为备份文件 (.json)' : 'Export Backup (.json)',
                                onPressed: () => c.exportTemplateBackup(tpl),
                                icon: const Icon(LucideIcons.download, size: 15),
                              ),
                              if (!tpl.isBuiltin) ...[
                                IconButton(
                                  tooltip: isZh ? '复制' : 'Duplicate',
                                  onPressed: () => c.duplicateExportTemplate(tpl),
                                  icon: const Icon(LucideIcons.copy, size: 15),
                                ),
                                IconButton(
                                  tooltip: isZh ? '删除' : 'Delete',
                                  onPressed: () => c.deleteExportTemplate(tpl.id),
                                  icon: const Icon(LucideIcons.trash2, size: 15, color: Colors.red),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
