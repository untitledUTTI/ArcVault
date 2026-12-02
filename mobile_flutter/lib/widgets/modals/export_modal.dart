import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/document_layout_engine.dart';
import '../../core/export_typography.dart';
import '../../core/export_work_titles.dart';
import '../../core/table_quote_engine.dart';
import '../../models/archive_models.dart';
import '../../state/app_controller.dart';
import '../../theme/arc_theme.dart';
import 'document_layout_modal.dart';
import 'long_quote_config_modal.dart';
import 'table_preset_manager_modal.dart';
import 'template_manager_modal.dart';

class ExportModal extends StatefulWidget {
  const ExportModal({
    super.key,
    required this.controller,
    this.initialMode = 'clean',
    this.onExportSuccess,
    this.onClose,
  });

  final AppController controller;
  final String initialMode; // 'clean' | 'redline' | 'md' | 'tex'
  final void Function(String exportedFileName)? onExportSuccess;
  final VoidCallback? onClose;

  @override
  State<ExportModal> createState() => _ExportModalState();
}

class _ExportModalState extends State<ExportModal> {
  int _stepIndex = 0; // 0: format & tables, 1: long quotes, 2: work titles / italics
  late String _mode;
  late TextEditingController _nameCtrl;
  late TextEditingController _coreTitleCtrl;
  late TextEditingController _coreAuthorCtrl;
  late TextEditingController _coreModByCtrl;
  late TextEditingController _coreRevCtrl;
  late TextEditingController _newTitleCtrl;

  String? _targetDir;
  String? _selectedWordTplId;
  String? _selectedLatexTplId;
  late ExportCoverPolicy _coverPolicy;
  late ExportPaperLanguage _paperLanguage;
  bool _coreExpanded = false;
  bool _allParagraphsExpanded = false;
  String _paraSearch = '';
  bool _exporting = false;

  late Map<String, String> _tableOverrides;
  late Map<String, String> _quoteOverrides;
  late Map<String, String> _workTitleOverrides;
  late List<CustomWorkTitleTerm> _customWorkTitles;
  List<AiDetectedWorkTitle> _aiWorkTitles = const [];
  bool _aiScanningTitles = false;
  String? _aiTitleStatus;
  String _newTitleStyle = 'guillemet';
  final Map<String, bool> _expandedTitleGroups = {};
  bool _ignoredTitlesExpanded = false;
  Set<String> _cachedDocxQuoteKeys = const {};

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _targetDir = widget.controller.settings.lastExportDir;
    final doc = widget.controller.activeDoc;
    _nameCtrl = TextEditingController(text: _defaultStem(_mode));
    _coverPolicy = (doc?.coverXmlNodes.isNotEmpty ?? false)
        ? ExportCoverPolicy.sourceCover
        : ExportCoverPolicy.none;
    _paperLanguage = doc?.exportPaperLanguage ?? ExportPaperLanguage.auto;
    _selectedWordTplId = doc?.defaultExportTemplateId;
    _selectedLatexTplId = doc?.defaultExportTemplateId;
    _tableOverrides = Map<String, String>.from(doc?.tablePresetOverrides ?? const {});
    _quoteOverrides = Map<String, String>.from(doc?.longQuoteOverrides ?? const {});
    _workTitleOverrides = Map<String, String>.from(doc?.workTitleOverrides ?? const {});
    _customWorkTitles = List<CustomWorkTitleTerm>.from(doc?.customWorkTitles ?? const []);
    _cachedDocxQuoteKeys =
        TableQuoteEngine.extractDocxQuoteKeysFromBase64(doc?.baseDocxBase64);

    _coreTitleCtrl = TextEditingController(text: doc?.docCoreProperties?.title ?? doc?.title ?? '');
    _coreAuthorCtrl = TextEditingController(text: doc?.docCoreProperties?.creator ?? '');
    _coreModByCtrl = TextEditingController(text: doc?.docCoreProperties?.lastModifiedBy ?? '');
    _coreRevCtrl = TextEditingController(text: doc?.docCoreProperties?.revision ?? '');
    _newTitleCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _coreTitleCtrl.dispose();
    _coreAuthorCtrl.dispose();
    _coreModByCtrl.dispose();
    _coreRevCtrl.dispose();
    _newTitleCtrl.dispose();
    super.dispose();
  }

  String _defaultStem(String mode) {
    final title = widget.controller.activeDoc?.title ?? 'ArcVault_Document';
    final clean = title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    final stem = clean.isEmpty ? 'ArcVault_Document' : clean;
    if (mode == 'clean') return '${stem}_with_cover';
    if (mode == 'redline') return '${stem}_redline';
    return stem;
  }

  ExportTemplate? get _selectedTemplate {
    final c = widget.controller;
    if (_mode == 'clean' || _mode == 'redline') {
      return c.wordExportTemplates.where((t) => t.id == _selectedWordTplId).firstOrNull;
    }
    if (_mode == 'tex') {
      return c.allLatexTemplates.where((t) => t.id == _selectedLatexTplId).firstOrNull;
    }
    return null;
  }

  bool get _isLatexZipBundle =>
      _mode == 'tex' && _selectedTemplate?.latex?.mode == 'zip-bundle';

  String _extFor(String mode) {
    if (mode == 'md') return '.md';
    if (mode == 'tex') return _isLatexZipBundle ? '.zip' : '.tex';
    return '.docx';
  }

  String get _fullFileName {
    final stem = _nameCtrl.text.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    final safe = stem.isEmpty ? 'export' : stem;
    final ext = _extFor(_mode);
    return safe.toLowerCase().endsWith(ext) ? safe : '$safe$ext';
  }

  void _close() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _openTemplateManager() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TemplateManagerModal(controller: widget.controller),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openTablePresetManager() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TablePresetManagerModal(controller: widget.controller),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openLongQuoteConfig() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => LongQuoteConfigModal(controller: widget.controller),
    );
    if (mounted) setState(() {});
  }

  Future<void> _pickFolder() async {
    final picked = await widget.controller.pickExportDirectory();
    if (!mounted) return;
    if (picked != null) {
      setState(() => _targetDir = picked);
    } else {
      final isZh = widget.controller.settings.locale.isZh;
      widget.controller.showToast(
        isZh
            ? '当前系统可通过下方「保存到目录」调用系统文件面板选择位置'
            : 'Use Save to Folder below to pick a destination via the system dialog',
      );
    }
  }

  void _setTableOverride(String key, String? presetId) {
    setState(() {
      if (presetId == null || presetId.isEmpty) {
        _tableOverrides.remove(key);
      } else {
        _tableOverrides[key] = presetId;
      }
    });
    widget.controller.updateActiveDocExportOverrides(tablePresetOverrides: _tableOverrides);
  }

  void _applyAllTables(List<DocumentTableSummary> tables, String presetId) {
    setState(() {
      if (presetId == '__reset__' || presetId.isEmpty) {
        _tableOverrides.clear();
      } else {
        for (final t in tables) {
          _tableOverrides[t.key] = presetId;
        }
      }
    });
    widget.controller.updateActiveDocExportOverrides(tablePresetOverrides: _tableOverrides);
  }

  void _setQuoteDecision(String key, String? decision) {
    setState(() {
      if (decision == null || decision.isEmpty) {
        _quoteOverrides.remove(key);
      } else {
        _quoteOverrides[key] = decision;
      }
    });
    widget.controller.updateActiveDocExportOverrides(longQuoteOverrides: _quoteOverrides);
  }

  void _includeAllSuspected(LongQuoteAnalysisResult analysis) {
    setState(() {
      for (final item in analysis.suspectedItems) {
        _quoteOverrides[item.key] = 'include';
      }
    });
    widget.controller.updateActiveDocExportOverrides(longQuoteOverrides: _quoteOverrides);
  }

  void _setWorkTitleActionForKeys(List<String> keys, String? decision) {
    setState(() {
      for (final k in keys) {
        if (decision == null || decision.isEmpty) {
          _workTitleOverrides.remove(k);
        } else {
          _workTitleOverrides[k] = decision;
        }
      }
    });
    widget.controller.updateActiveDocExportOverrides(
      workTitleOverrides: _workTitleOverrides,
    );
  }

  void _includeAllSuspectedWorkTitles(WorkTitleAnalysisResult analysis) {
    setState(() {
      for (final item in analysis.suspectedItems) {
        _workTitleOverrides[item.key] = item.suggestedStyle;
      }
    });
    widget.controller.updateActiveDocExportOverrides(
      workTitleOverrides: _workTitleOverrides,
    );
  }

  void _addCustomWorkTitle() {
    final trimmed = _newTitleCtrl.text.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      final idx = _customWorkTitles.indexWhere((t) => t.text == trimmed);
      if (idx >= 0) {
        _customWorkTitles[idx] =
            CustomWorkTitleTerm(text: trimmed, style: _newTitleStyle);
      } else {
        _customWorkTitles.add(
          CustomWorkTitleTerm(text: trimmed, style: _newTitleStyle),
        );
      }
      _newTitleCtrl.clear();
    });
    widget.controller.updateActiveDocExportOverrides(
      customWorkTitles: _customWorkTitles,
    );
  }

  void _removeCustomWorkTitle(String text) {
    setState(() {
      _customWorkTitles.removeWhere((t) => t.text == text);
    });
    widget.controller.updateActiveDocExportOverrides(
      customWorkTitles: _customWorkTitles,
    );
  }

  Future<void> _runAiDetectWorkTitles(String effectiveLang) async {
    if (_aiScanningTitles) return;
    setState(() {
      _aiScanningTitles = true;
      _aiTitleStatus = null;
    });
    final isZh = widget.controller.settings.locale.isZh;
    try {
      final hits = await widget.controller.aiDetectWorkTitlesForActiveDoc(effectiveLang);
      if (!mounted) return;
      setState(() {
        _aiWorkTitles = hits;
        _aiTitleStatus = isZh
            ? (hits.isNotEmpty
                ? 'AI 识别到 ${hits.length} 处候选字段'
                : 'AI 扫描完成，未发现额外需斜体/加书名号字段')
            : 'AI found ${hits.length} item(s)';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _aiTitleStatus = e.toString());
    } finally {
      if (mounted) setState(() => _aiScanningTitles = false);
    }
  }

  Future<void> _runExport({
    required bool shareAfter,
    required List<WorkTitleExportDecision> workTitleDecisions,
  }) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final isWord = _mode == 'clean' || _mode == 'redline';
      final needsQuotes = (isWord || _mode == 'tex') && widget.controller.longQuoteConfig.enabled;
      final ok = await widget.controller.exportActiveDocumentWithOptions(
        mode: _mode,
        customFileName: _fullFileName,
        targetDir: _targetDir,
        shareAfter: shareAfter,
        templateId: _selectedTemplate?.id,
        coverPolicy: isWord ? _coverPolicy : null,
        corePropertiesOverride: isWord
            ? DocxCoreProperties(
                title: _coreTitleCtrl.text.trim(),
                creator: _coreAuthorCtrl.text.trim(),
                lastModifiedBy: _coreModByCtrl.text.trim(),
                revision: _coreRevCtrl.text.trim(),
              )
            : null,
        tablePresetOverrides: isWord ? _tableOverrides : null,
        longQuoteOverrides: needsQuotes ? _quoteOverrides : null,
        paperLanguage: _paperLanguage,
        workTitleOverrides: _workTitleOverrides,
        customWorkTitles: _customWorkTitles,
        workTitleDecisions: workTitleDecisions,
      );
      if (ok && mounted) {
        final exportedName = _fullFileName;
        _close();
        widget.onExportSuccess?.call(exportedName);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final c = widget.controller;
    final isZh = c.settings.locale.isZh;
    final doc = c.activeDoc;
    final coverCount = doc?.coverXmlNodes.length ?? 0;
    final breakCount = doc?.sectionBreaksSidecar.length ?? 0;
    final isWord = _mode == 'clean' || _mode == 'redline';
    final tplCoverCount = _selectedTemplate?.word?.coverXmlNodes.length ?? 0;
    final lqConfig = c.longQuoteConfig;
    final needsQuoteConfirm = (isWord || _mode == 'tex') && lqConfig.enabled;

    final docTables = doc != null
        ? TableQuoteEngine.extractDocumentTables(doc.activeText, doc.activeFormat)
        : const <DocumentTableSummary>[];
    final allTablePresets = c.allTableStylePresets;
    final defaultTplPresetId = _selectedTemplate?.word?.defaultTablePresetId;
    final defaultTplPresetName = defaultTplPresetId != null
        ? allTablePresets.where((p) => p.id == defaultTplPresetId).firstOrNull?.name
        : null;

    final lqAnalysis = doc != null && needsQuoteConfirm
        ? TableQuoteEngine.analyzeLongQuotes(
            bodyText: doc.activeText,
            format: doc.activeFormat,
            config: lqConfig,
            docxQuoteKeys: lqConfig.detectDocxQuoteStyle ? _cachedDocxQuoteKeys : const {},
            overrides: _quoteOverrides,
          )
        : null;

    final detectedLang = doc != null
        ? ExportTypography.detectPaperLanguage(doc.activeText, doc.activeFormat)
        : 'zh';
    final effectiveLang = _paperLanguage == ExportPaperLanguage.auto
        ? detectedLang
        : _paperLanguage.wire;

    final wtAnalysis = doc != null
        ? ExportWorkTitles.analyzeWorkTitles(
            bodyText: doc.activeText,
            format: doc.activeFormat,
            paperLanguage: effectiveLang,
            overrides: _workTitleOverrides,
            customTerms: _customWorkTitles,
            aiCandidates: _aiWorkTitles,
          )
        : const WorkTitleAnalysisResult(
            recommendedItems: [],
            suspectedItems: [],
            ignoredRecommendedItems: [],
            allItems: [],
            effectiveDecisions: [],
          );

    final activeStepIndex = (!needsQuoteConfirm && _stepIndex == 1) ? 0 : _stepIndex;

    final modes = <({String id, String zh, String en})>[
      (id: 'clean', zh: 'Word 交付版', en: 'Clean Word'),
      (id: 'redline', zh: 'Word 红线版', en: 'Redline Word'),
      (id: 'md', zh: 'Markdown', en: 'Markdown'),
      (id: 'tex', zh: 'LaTeX', en: 'LaTeX'),
    ];

    final availableTemplates = isWord ? c.wordExportTemplates : c.allLatexTemplates;
    final currentTplId = isWord
        ? (_selectedWordTplId ?? '')
        : (_selectedLatexTplId ?? '');
    final validTplId = availableTemplates.any((tpl) => tpl.id == currentTplId)
        ? currentTplId
        : '';

    return ArcSurface(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(LucideIcons.download, size: 18, color: t.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isZh ? '导出文档与样式确认' : 'Export Document & Style Review',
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
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: [
                ButtonSegment(
                  value: 0,
                  label: Text(isZh ? '1. 格式' : '1. Format',
                      style: const TextStyle(fontSize: 11)),
                ),
                if (needsQuoteConfirm)
                  ButtonSegment(
                    value: 1,
                    label: Text(
                      isZh
                          ? '2. 引文(${lqAnalysis?.matchedItems.length ?? 0})'
                          : '2. Quotes(${lqAnalysis?.matchedItems.length ?? 0})',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ButtonSegment(
                  value: 2,
                  label: Text(
                    isZh
                        ? '${needsQuoteConfirm ? 3 : 2}. 书名/斜体(${wtAnalysis.recommendedItems.length})'
                        : '${needsQuoteConfirm ? 3 : 2}. Titles(${wtAnalysis.recommendedItems.length})',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
              selected: {activeStepIndex},
              onSelectionChanged: (s) => setState(() => _stepIndex = s.first),
            ),
            const SizedBox(height: 10),
            if (activeStepIndex == 0) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: t.bgSubtle.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: t.borderSubtle),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.shieldCheck,
                      size: 16,
                      color: coverCount > 0 ? Colors.green : t.textMuted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        coverCount > 0
                            ? (isZh
                                ? '已无损封存原文档封面（$coverCount 个 XML 块）${breakCount > 0 ? ' · $breakCount 处分节符' : ''}'
                                : 'Cover sealed ($coverCount XML blocks)${breakCount > 0 ? ' · $breakCount section break(s)' : ''}')
                            : (isZh
                                ? '当前文档无独立封面包（将直接导出正文）'
                                : 'No sealed cover blocks (body exports directly)'),
                        style: TextStyle(fontSize: 12, color: t.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Builder(builder: (context) {
                final activeDoc = widget.controller.activeDoc;
                final sidecar = DocumentLayoutEngine.ensureDocumentLayoutSidecar(
                  activeDoc?.layoutSidecar,
                  activeDoc?.activeText ?? '',
                  isZh: isZh,
                );
                final customSecs =
                    sidecar.sections.where((sec) => sec.customized).length;
                final tocCount = sidecar.tocBlocks.length;
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: t.bgSubtle.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: t.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.layers, size: 15, color: t.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isZh
                              ? '文档布局：${sidecar.sections.length} 节${customSecs > 0 ? ' ($customSecs 已配置)' : ''} · $tocCount 处目录'
                              : 'Layout: ${sidecar.sections.length} section(s)${customSecs > 0 ? ' ($customSecs custom)' : ''} · $tocCount TOC',
                          style: TextStyle(fontSize: 11.5, color: t.textSecondary),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () async {
                          await showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (_) => DocumentLayoutModal(
                              controller: widget.controller,
                            ),
                          );
                          if (mounted) setState(() {});
                        },
                        child: Text(
                          isZh ? '配置' : 'Configure',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 12),
              Text(
                isZh ? '导出格式' : 'Export Format',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: t.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: modes.map((m) {
                  final selected = _mode == m.id;
                  return ChoiceChip(
                    label: Text(isZh ? m.zh : m.en),
                    selected: selected,
                    onSelected: (_) {
                      setState(() {
                        _mode = m.id;
                        _nameCtrl.text = _defaultStem(m.id);
                        if (m.id == 'md') _stepIndex = 0;
                      });
                    },
                  );
                }).toList(),
              ),
              if (isWord || _mode == 'tex') ...[
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isWord
                          ? (isZh ? 'Word 导出样式模板' : 'Word Export Template')
                          : (isZh ? 'LaTeX 导出模板' : 'LaTeX Export Template'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: t.textSecondary,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _openTemplateManager,
                      icon: const Icon(LucideIcons.layers, size: 13),
                      label: Text(isZh ? '管理模板' : 'Templates', style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                DropdownButtonFormField<String>(
                  key: ValueKey('tpl_dd_${_mode}_$validTplId'),
                  initialValue: validTplId,
                  isDense: true,
                  decoration: InputDecoration(
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(
                        isWord
                            ? (isZh ? '沿用原文档样式（无外部模板）' : 'Use source styles')
                            : (isZh ? '仅导出正文 LaTeX' : 'Body LaTeX only'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...availableTemplates.map(
                      (tpl) => DropdownMenuItem(
                        value: tpl.id,
                        child: Text(
                          tpl.kind == 'latex' && tpl.latex?.mode == 'zip-bundle'
                              ? '${tpl.name} [.zip]'
                              : tpl.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    setState(() {
                      if (isWord) {
                        _selectedWordTplId = (val == null || val.isEmpty) ? null : val;
                        final tpl = _selectedTemplate;
                        if (tpl?.word != null) {
                          if (coverCount == 0 && tpl!.word!.coverXmlNodes.isNotEmpty) {
                            _coverPolicy = ExportCoverPolicy.templateCover;
                          }
                          if ((tpl!.word!.coreProperties.creator ?? '').isNotEmpty &&
                              _coreAuthorCtrl.text.isEmpty) {
                            _coreAuthorCtrl.text = tpl.word!.coreProperties.creator!;
                          }
                        }
                      } else {
                        _selectedLatexTplId = (val == null || val.isEmpty) ? null : val;
                      }
                    });
                  },
                ),
              ],
              const SizedBox(height: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isZh ? '论文语言与排版规范' : 'Paper Language & Typography',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: t.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<ExportPaperLanguage>(
                    segments: [
                      ButtonSegment(
                        value: ExportPaperLanguage.auto,
                        label: Text(
                          isZh
                              ? '自动(${detectedLang == 'en' ? '英' : '中'})'
                              : 'Auto(${detectedLang == 'en' ? 'En' : 'Zh'})',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                      ButtonSegment(
                        value: ExportPaperLanguage.zh,
                        label: Text(
                          isZh ? '中文论文' : 'Chinese',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                      ButtonSegment(
                        value: ExportPaperLanguage.en,
                        label: Text(
                          isZh ? '英文论文' : 'English',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                    selected: {_paperLanguage},
                    onSelectionChanged: (s) {
                      final next = s.first;
                      setState(() => _paperLanguage = next);
                      c.updateActiveDocExportOverrides(
                        exportPaperLanguage: next,
                      );
                    },
                  ),
                  const SizedBox(height: 4),
                  Text(
                    effectiveLang == 'en'
                        ? (isZh
                            ? '英文模式：摘要「关键词：/ Keywords: 」将自动加粗；书名与术语默认建议斜体（可在下一步二次确认）。Word 中弯引号锁定半角西文字体。'
                            : 'English mode: "Keywords: / 关键词：" auto-bolded; book titles default to italics (confirmed next). Word locks curly quotes to Western font.')
                        : (isZh
                            ? '中文模式：摘要「关键词：/ Keywords: 」将自动加粗；中文书名默认建议《书名号》、外文著作建议斜体（可在下一步二次确认）。'
                            : 'Chinese mode: "关键词：/ Keywords: " auto-bolded; Chinese titles default to 《guillemets》 and Western to italics (confirmed next).'),
                    style: TextStyle(fontSize: 11, color: t.textMuted),
                  ),
                ],
              ),
              if (isWord && docTables.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: t.bgSubtle.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: t.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(LucideIcons.table, size: 14, color: t.accent),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              isZh
                                  ? '逐表样式 (${docTables.length} 个表格)'
                                  : 'Table Presets (${docTables.length})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: t.textPrimary,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _openTablePresetManager,
                            child: Text(isZh ? '管理预设' : 'Presets', style: const TextStyle(fontSize: 11.5)),
                          ),
                        ],
                      ),
                      DropdownButtonFormField<String>(
                        key: ValueKey('batch_tbl_${allTablePresets.length}'),
                        initialValue: '',
                        isDense: true,
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        items: [
                          DropdownMenuItem(value: '', child: Text(isZh ? '全部套用…' : 'Apply to all…', style: const TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: '__reset__', child: Text(isZh ? '全部恢复默认' : 'Reset all', style: const TextStyle(fontSize: 12))),
                          ...allTablePresets.map(
                            (p) => DropdownMenuItem(
                              value: p.id,
                              child: Text(p.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                            ),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null && v.isNotEmpty) _applyAllTables(docTables, v);
                        },
                      ),
                      const SizedBox(height: 8),
                      for (final tbl in docTables) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${isZh ? '表格' : 'Table'} ${tbl.tableIndex + 1} (${tbl.rowCount}×${tbl.colCount}) · ${tbl.headerPreview}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: t.textSecondary),
                              ),
                              const SizedBox(height: 4),
                              Builder(builder: (_) {
                                final rawVal = _tableOverrides[tbl.key] ?? '';
                                final isValid = rawVal.isEmpty ||
                                    rawVal == '__source__' ||
                                    allTablePresets.any((p) => p.id == rawVal);
                                final safeVal = isValid ? rawVal : '';
                                return DropdownButtonFormField<String>(
                                  key: ValueKey('tbl_${tbl.key}_$safeVal'),
                                  initialValue: safeVal,
                                  isDense: true,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    contentPadding:
                                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  items: [
                                    DropdownMenuItem(
                                      value: '',
                                      child: Text(
                                        defaultTplPresetName != null
                                            ? (isZh
                                                ? '跟随模板 ($defaultTplPresetName)'
                                                : 'Template ($defaultTplPresetName)')
                                            : (isZh ? '跟随默认' : 'Follow Default'),
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: '__source__',
                                      child: Text(
                                        isZh ? '保留原文档表格样式' : 'Keep Source Table',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    ...allTablePresets.map(
                                      (p) => DropdownMenuItem(
                                        value: p.id,
                                        child: Text(
                                          p.name,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ),
                                  ],
                                  onChanged: (v) => _setTableOverride(tbl.key, v),
                                );
                              }),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (isWord) ...[
                const SizedBox(height: 12),
                Text(
                  isZh ? '封面策略' : 'Cover Policy',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: t.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text(isZh ? '原文档封面 ($coverCount)' : 'Source ($coverCount)'),
                      selected: _coverPolicy == ExportCoverPolicy.sourceCover,
                      onSelected: coverCount > 0
                          ? (_) => setState(() => _coverPolicy = ExportCoverPolicy.sourceCover)
                          : null,
                    ),
                    ChoiceChip(
                      label: Text(isZh ? '模板封面 ($tplCoverCount)' : 'Template ($tplCoverCount)'),
                      selected: _coverPolicy == ExportCoverPolicy.templateCover,
                      onSelected: tplCoverCount > 0
                          ? (_) => setState(() => _coverPolicy = ExportCoverPolicy.templateCover)
                          : null,
                    ),
                    ChoiceChip(
                      label: Text(isZh ? '无封面' : 'None'),
                      selected: _coverPolicy == ExportCoverPolicy.none,
                      onSelected: (_) => setState(() => _coverPolicy = ExportCoverPolicy.none),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => setState(() => _coreExpanded = !_coreExpanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          _coreExpanded ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                          size: 15,
                          color: t.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isZh ? '微调 Word 文件属性 (core.xml)' : 'Word File Properties (core.xml)',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_coreExpanded) ...[
                  const SizedBox(height: 6),
                  TextField(
                    controller: _coreTitleCtrl,
                    decoration: InputDecoration(isDense: true, labelText: isZh ? '标题' : 'Title', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _coreAuthorCtrl,
                          decoration: InputDecoration(isDense: true, labelText: isZh ? '作者' : 'Author', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: _coreRevCtrl,
                          decoration: InputDecoration(isDense: true, labelText: isZh ? '修订号' : 'Revision', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _coreModByCtrl,
                    decoration: InputDecoration(isDense: true, labelText: isZh ? '最后修改者' : 'Last Modified By', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                  ),
                ],
              ],
              const SizedBox(height: 12),
              Text(
                isZh ? '导出文件名' : 'Filename',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: t.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _nameCtrl,
                decoration: InputDecoration(
                  isDense: true,
                  suffixText: _extFor(_mode),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Text(
                isZh ? '导出目录' : 'Export Directory',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: t.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: t.bgSubtle.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.borderSubtle),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        (_targetDir != null && _targetDir!.isNotEmpty)
                            ? _targetDir!
                            : (isZh
                                ? '未预设目录（保存时由系统文件选择器指定）'
                                : 'Not set (system picker chooses folder)'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: (_targetDir != null && _targetDir!.isNotEmpty)
                              ? t.textPrimary
                              : t.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _pickFolder,
                      icon: const Icon(LucideIcons.folderOpen, size: 14),
                      label: Text(isZh ? '选择目录' : 'Choose', style: const TextStyle(fontSize: 12)),
                    ),
                    if (_targetDir != null && _targetDir!.isNotEmpty)
                      IconButton(
                        tooltip: isZh ? '清除目录' : 'Clear folder',
                        onPressed: () {
                          c.clearExportDirectory();
                          setState(() => _targetDir = null);
                        },
                        icon: Icon(LucideIcons.x, size: 13, color: t.textMuted),
                      ),
                  ],
                ),
              ),
            ] else if (activeStepIndex == 1 && lqAnalysis != null) ...[
              /* Step 1: Long Quote Confirmation Flow */
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: t.bgSubtle.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.borderSubtle),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.quote, size: 15, color: t.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _mode == 'tex'
                            ? (isZh ? '已确认段落将导出为 \\begin{quote}...\\end{quote}' : 'Confirmed quotes wrap in quote env')
                            : (isZh
                                ? '样式：${lqConfig.style.fontEastAsia ?? '楷体'} · 缩进 ${lqConfig.style.leftIndentTwips ?? 720}'
                                : 'ArcLongQuote style active'),
                        style: TextStyle(fontSize: 12, color: t.textSecondary),
                      ),
                    ),
                    TextButton(
                      onPressed: _openLongQuoteConfig,
                      child: Text(isZh ? '样式/规则' : 'Config', style: const TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                isZh
                    ? '已命中长引用（${lqAnalysis.matchedItems.length} 段）'
                    : 'Matched (${lqAnalysis.matchedItems.length})',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.green),
              ),
              const SizedBox(height: 6),
              if (lqAnalysis.matchedItems.isEmpty)
                Text(
                  isZh ? '暂无已命中长引用，可从下方候选或全文段落添加。' : 'No matched long quotes yet.',
                  style: TextStyle(fontSize: 11.5, color: t.textMuted),
                ),
              for (final item in lqAnalysis.matchedItems)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.green.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '#${item.blockIndex + 1} · ${item.reasonLabel}',
                              style: TextStyle(fontSize: 10.5, color: t.textMuted),
                            ),
                            const SizedBox(height: 2),
                            Text(item.excerpt, style: TextStyle(fontSize: 12, color: t.textPrimary)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      TextButton(
                        onPressed: () => _setQuoteDecision(
                          item.key,
                          item.baseCategory == 'matched' ? 'exclude' : null,
                        ),
                        child: Text(isZh ? '取消误用' : 'Exclude', style: const TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ),
              for (final ex in lqAnalysis.otherItems
                  .where((i) => i.baseCategory == 'matched' && i.overrideDecision == 'exclude'))
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: t.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          ex.excerpt,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: t.textMuted),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _setQuoteDecision(ex.key, null),
                        child: Text(isZh ? '恢复' : 'Restore', style: const TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isZh
                          ? '疑似候选长引用（${lqAnalysis.suspectedItems.length} 段）'
                          : 'Suspected (${lqAnalysis.suspectedItems.length})',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.amber),
                    ),
                  ),
                  if (lqAnalysis.suspectedItems.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => _includeAllSuspected(lqAnalysis),
                      icon: const Icon(LucideIcons.sparkles, size: 12),
                      label: Text(isZh ? '全部加入' : 'Add All', style: const TextStyle(fontSize: 11.5)),
                    ),
                ],
              ),
              for (final item in lqAnalysis.suspectedItems)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '#${item.blockIndex + 1} · ${item.reasonLabel}',
                              style: TextStyle(fontSize: 10.5, color: t.textMuted),
                            ),
                            const SizedBox(height: 2),
                            Text(item.excerpt, style: TextStyle(fontSize: 12, color: t.textPrimary)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilledButton.tonal(
                        onPressed: () => _setQuoteDecision(item.key, 'include'),
                        child: Text(isZh ? '加入' : 'Add', style: const TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              InkWell(
                onTap: () => setState(() => _allParagraphsExpanded = !_allParagraphsExpanded),
                child: Row(
                  children: [
                    Icon(
                      _allParagraphsExpanded ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                      size: 15,
                      color: t.textSecondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isZh
                          ? '展开全文其余段落补选 (${lqAnalysis.otherItems.length})'
                          : 'Other Paragraphs (${lqAnalysis.otherItems.length})',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.textSecondary),
                    ),
                  ],
                ),
              ),
              if (_allParagraphsExpanded) ...[
                const SizedBox(height: 6),
                TextField(
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(LucideIcons.search, size: 14),
                    hintText: isZh ? '搜索段落内容…' : 'Search…',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onChanged: (v) => setState(() => _paraSearch = v),
                ),
                const SizedBox(height: 6),
                for (final item in lqAnalysis.otherItems.where((i) =>
                    _paraSearch.trim().isEmpty ||
                    i.plainText.toLowerCase().contains(_paraSearch.trim().toLowerCase())))
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: false,
                    title: Text(item.excerpt, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5)),
                    subtitle: Text('#${item.blockIndex + 1} · ${item.charCount}字', style: const TextStyle(fontSize: 10.5)),
                    onChanged: (_) => _setQuoteDecision(item.key, 'include'),
                  ),
              ],
            ] else ...[
              /* Step 2: Work-Title (Book / Italic / Guillemet) Confirmation Flow */
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: t.bgSubtle.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.borderSubtle),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.bookOpen, size: 15, color: t.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isZh
                            ? '已排除封面；摘要「关键词：/ Keywords: 」将自动加粗。请确认正文/参考文献中需斜体或加《书名号》的字段：'
                            : 'Cover excluded; "Keywords: / 关键词：" auto-bolded. Confirm titles for italics or 《guillemets》:',
                        style: TextStyle(fontSize: 11.5, color: t.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    TextButton.icon(
                      onPressed: (_aiScanningTitles ||
                              c.effectiveAiPolicy == AiPrivacyPolicy.disabled)
                          ? null
                          : () => _runAiDetectWorkTitles(effectiveLang),
                      icon: const Icon(LucideIcons.sparkles, size: 13),
                      label: Text(
                        _aiScanningTitles
                            ? (isZh ? '识别中…' : 'Scanning…')
                            : (isZh ? 'AI识别' : 'AI Scan'),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
              if (_aiTitleStatus != null) ...[
                const SizedBox(height: 6),
                Text(
                  _aiTitleStatus!,
                  style: TextStyle(fontSize: 11.5, color: t.accent),
                ),
              ],
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: t.bgSubtle.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _newTitleCtrl,
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: isZh
                                  ? '手动补充书籍名或需斜体字段…'
                                  : 'Add book title or term…',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            style: const TextStyle(fontSize: 12),
                            onChanged: (v) {
                              if (v.trim().isNotEmpty) {
                                setState(() {
                                  _newTitleStyle =
                                      ExportWorkTitles.suggestWorkTitleStyle(v);
                                });
                              } else {
                                setState(() {});
                              }
                            },
                            onSubmitted: (_) => _addCustomWorkTitle(),
                          ),
                        ),
                        const SizedBox(width: 6),
                        DropdownButton<String>(
                          value: _newTitleStyle,
                          isDense: true,
                          items: [
                            DropdownMenuItem(
                              value: 'guillemet',
                              child: Text(isZh ? '《书名号》' : '《》',
                                  style: const TextStyle(fontSize: 12)),
                            ),
                            DropdownMenuItem(
                              value: 'italic',
                              child: Text(isZh ? '斜体' : 'Italic',
                                  style: const TextStyle(fontSize: 12)),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _newTitleStyle = val);
                            }
                          },
                        ),
                        const SizedBox(width: 4),
                        FilledButton.tonal(
                          onPressed: _newTitleCtrl.text.trim().isEmpty
                              ? null
                              : _addCustomWorkTitle,
                          child: Text(isZh ? '添加' : 'Add',
                              style: const TextStyle(fontSize: 11.5)),
                        ),
                      ],
                    ),
                    if (_customWorkTitles.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: _customWorkTitles
                            .map((term) => InputChip(
                                  label: Text(
                                    term.style == 'guillemet'
                                        ? '《${term.text}》'
                                        : term.text,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontStyle: term.style == 'italic'
                                          ? FontStyle.italic
                                          : FontStyle.normal,
                                    ),
                                  ),
                                  onDeleted: () =>
                                      _removeCustomWorkTitle(term.text),
                                ))
                            .toList(),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Builder(builder: (context) {
                List<({String text, List<WorkTitleCandidate> items, List<String> keys, String uniformAction, String suggestedStyle, String reasons})>
                    groupItems(List<WorkTitleCandidate> list) {
                  final map = <String, List<WorkTitleCandidate>>{};
                  for (final it in list) {
                    map.putIfAbsent(it.text, () => []).add(it);
                  }
                  return map.entries.map((e) {
                    final actions = e.value.map((i) => i.effectiveAction).toSet();
                    final uniform =
                        actions.length == 1 ? e.value.first.effectiveAction : 'mixed';
                    final reasons =
                        e.value.map((i) => i.reasonLabel).toSet().join(' / ');
                    return (
                      text: e.key,
                      items: e.value,
                      keys: e.value.map((i) => i.key).toList(),
                      uniformAction: uniform,
                      suggestedStyle: e.value.first.suggestedStyle,
                      reasons: reasons,
                    );
                  }).toList();
                }

                final recGroups = groupItems(wtAnalysis.recommendedItems);
                final susGroups = groupItems(wtAnalysis.suspectedItems);
                final ignGroups = groupItems(wtAnalysis.ignoredRecommendedItems);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isZh
                          ? '已确认待格式化（${recGroups.length} 项 · ${wtAnalysis.recommendedItems.length} 处）'
                          : 'Confirmed (${recGroups.length} terms / ${wtAnalysis.recommendedItems.length})',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.green,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (recGroups.isEmpty)
                      Text(
                        isZh
                            ? '未检测到需要额外处理的未格式化书名或斜体字段。'
                            : 'No unformatted titles detected.',
                        style: TextStyle(fontSize: 11.5, color: t.textMuted),
                      )
                    else
                      for (final grp in recGroups) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: Colors.green.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: Colors.green.withValues(alpha: 0.35)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      grp.uniformAction == 'guillemet'
                                          ? '《${grp.text}》'
                                          : grp.text,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        fontStyle: grp.uniformAction == 'italic'
                                            ? FontStyle.italic
                                            : FontStyle.normal,
                                        color: t.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (grp.items.length > 1)
                                    Text(
                                      isZh
                                          ? '共 ${grp.items.length} 处'
                                          : '${grp.items.length}x',
                                      style: TextStyle(
                                          fontSize: 10.5, color: t.textMuted),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '#${grp.items.first.blockIndex + 1} · ${grp.reasons} · ${grp.items.first.excerpt}',
                                style: TextStyle(
                                    fontSize: 11, color: t.textSecondary),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  ChoiceChip(
                                    label: Text(isZh ? '斜体' : 'Italic',
                                        style: const TextStyle(fontSize: 11)),
                                    selected: grp.uniformAction == 'italic',
                                    onSelected: (_) =>
                                        _setWorkTitleActionForKeys(
                                            grp.keys, 'italic'),
                                  ),
                                  ChoiceChip(
                                    label: Text(isZh ? '《书名号》' : '《》',
                                        style: const TextStyle(fontSize: 11)),
                                    selected: grp.uniformAction == 'guillemet',
                                    onSelected: (_) =>
                                        _setWorkTitleActionForKeys(
                                            grp.keys, 'guillemet'),
                                  ),
                                  ActionChip(
                                    label: Text(isZh ? '忽略' : 'Ignore',
                                        style: const TextStyle(fontSize: 11)),
                                    onPressed: () =>
                                        _setWorkTitleActionForKeys(
                                            grp.keys, 'ignore'),
                                  ),
                                ],
                              ),
                              if (grp.items.length > 1) ...[
                                TextButton(
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () => setState(() {
                                    final gk = 'rec_${grp.text}';
                                    _expandedTitleGroups[gk] =
                                        !(_expandedTitleGroups[gk] ?? false);
                                  }),
                                  child: Text(
                                    (_expandedTitleGroups['rec_${grp.text}'] ??
                                            false)
                                        ? (isZh ? '收起位置' : 'Hide')
                                        : (isZh
                                            ? '展开 ${grp.items.length} 处逐一调整'
                                            : 'Inspect ${grp.items.length}'),
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ),
                                if (_expandedTitleGroups['rec_${grp.text}'] ??
                                    false)
                                  for (final occ in grp.items)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '#${occ.blockIndex + 1} · ${occ.excerpt}',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                color: t.textSecondary,
                                              ),
                                            ),
                                          ),
                                          TextButton(
                                            onPressed: () =>
                                                _setWorkTitleActionForKeys(
                                                    [occ.key], 'italic'),
                                            child: Text(isZh ? '斜' : 'I',
                                                style: const TextStyle(
                                                    fontSize: 10.5)),
                                          ),
                                          TextButton(
                                            onPressed: () =>
                                                _setWorkTitleActionForKeys(
                                                    [occ.key], 'guillemet'),
                                            child: const Text('《》',
                                                style:
                                                    TextStyle(fontSize: 10.5)),
                                          ),
                                          TextButton(
                                            onPressed: () =>
                                                _setWorkTitleActionForKeys(
                                                    [occ.key], 'ignore'),
                                            child: Text(isZh ? '略' : 'Skip',
                                                style: const TextStyle(
                                                    fontSize: 10.5)),
                                          ),
                                        ],
                                      ),
                                    ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    if (susGroups.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              isZh
                                  ? '疑似候选（${susGroups.length} 项）'
                                  : 'Suspected (${susGroups.length})',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.amber,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () =>
                                _includeAllSuspectedWorkTitles(wtAnalysis),
                            icon: const Icon(LucideIcons.sparkles, size: 12),
                            label: Text(isZh ? '全部确认' : 'Apply All',
                                style: const TextStyle(fontSize: 11.5)),
                          ),
                        ],
                      ),
                      for (final grp in susGroups)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: Colors.amber.withValues(alpha: 0.35)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      grp.text,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: t.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      '#${grp.items.first.blockIndex + 1} · ${grp.reasons} · ${grp.items.first.excerpt}',
                                      style: TextStyle(
                                          fontSize: 11, color: t.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              FilledButton.tonal(
                                onPressed: () => _setWorkTitleActionForKeys(
                                  grp.keys,
                                  grp.suggestedStyle,
                                ),
                                child: Text(
                                  grp.suggestedStyle == 'guillemet'
                                      ? (isZh ? '加《》' : '《》')
                                      : (isZh ? '斜体' : 'Italic'),
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    if (ignGroups.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      InkWell(
                        onTap: () => setState(() =>
                            _ignoredTitlesExpanded = !_ignoredTitlesExpanded),
                        child: Row(
                          children: [
                            Icon(
                              _ignoredTitlesExpanded
                                  ? LucideIcons.chevronDown
                                  : LucideIcons.chevronRight,
                              size: 14,
                              color: t.textMuted,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isZh
                                  ? '已忽略的自动推荐 (${ignGroups.length})'
                                  : 'Ignored Suggestions (${ignGroups.length})',
                              style:
                                  TextStyle(fontSize: 11.5, color: t.textMuted),
                            ),
                          ],
                        ),
                      ),
                      if (_ignoredTitlesExpanded)
                        for (final grp in ignGroups)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${grp.text} (${grp.items.length})',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            trailing: TextButton(
                              onPressed: () =>
                                  _setWorkTitleActionForKeys(grp.keys, null),
                              child: Text(isZh ? '恢复' : 'Restore',
                                  style: const TextStyle(fontSize: 11)),
                            ),
                          ),
                    ],
                  ],
                );
              }),
            ],
            const SizedBox(height: 16),
            if (activeStepIndex == 0)
              FilledButton.icon(
                onPressed: () => setState(
                    () => _stepIndex = needsQuoteConfirm ? 1 : 2),
                icon: Icon(
                  needsQuoteConfirm ? LucideIcons.quote : LucideIcons.bookOpen,
                  size: 15,
                ),
                label: Text(
                  needsQuoteConfirm
                      ? (isZh
                          ? '下一步：长引用确认 (${lqAnalysis?.matchedItems.length ?? 0} 命中)'
                          : 'Next: Confirm Long Quotes')
                      : (isZh
                          ? '下一步：书名号/斜体确认 (${wtAnalysis.recommendedItems.length} 项)'
                          : 'Next: Confirm Titles & Italics'),
                ),
              )
            else if (activeStepIndex == 1)
              FilledButton.icon(
                onPressed: () => setState(() => _stepIndex = 2),
                icon: const Icon(LucideIcons.bookOpen, size: 15),
                label: Text(
                  isZh
                      ? '下一步：书名号/斜体确认 (${wtAnalysis.recommendedItems.length} 项)'
                      : 'Next: Confirm Titles & Italics',
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _exporting
                          ? null
                          : () => _runExport(
                                shareAfter: true,
                                workTitleDecisions:
                                    wtAnalysis.effectiveDecisions,
                              ),
                      icon: const Icon(LucideIcons.share2, size: 15),
                      label: Text(isZh ? '导出并分享' : 'Export & Share'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _exporting
                          ? null
                          : () => _runExport(
                                shareAfter: false,
                                workTitleDecisions:
                                    wtAnalysis.effectiveDecisions,
                              ),
                      icon: const Icon(LucideIcons.download, size: 15),
                      label: Text(
                        _exporting
                            ? (isZh ? '正在导出...' : 'Exporting...')
                            : (isZh ? '保存到目录' : 'Save to Folder'),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
