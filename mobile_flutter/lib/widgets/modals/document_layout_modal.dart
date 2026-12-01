import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/document_layout_engine.dart';
import '../../models/archive_models.dart';
import '../../state/app_controller.dart';
import '../../theme/arc_theme.dart';

class DocumentLayoutModal extends StatefulWidget {
  const DocumentLayoutModal({
    super.key,
    required this.controller,
    this.initialTab = 'structure',
    this.initialSectionId,
    this.initialTocId,
    this.onClose,
  });

  final AppController controller;
  final String initialTab;
  final String? initialSectionId;
  final String? initialTocId;
  final VoidCallback? onClose;

  @override
  State<DocumentLayoutModal> createState() => _DocumentLayoutModalState();
}

class _DocumentLayoutModalState extends State<DocumentLayoutModal> {
  late String _tab;
  late DocumentLayoutSidecar _draft;
  late String _selectedSectionId;
  late String _selectedTocId;
  String _slotVariant = 'default';
  String _previewSide = 'odd';
  String? _notice;

  final _customWCtrl = TextEditingController();
  final _customHCtrl = TextEditingController();
  final _marginTopCtrl = TextEditingController();
  final _marginBottomCtrl = TextEditingController();
  final _marginLeftCtrl = TextEditingController();
  final _marginRightCtrl = TextEditingController();
  final _marginHeaderCtrl = TextEditingController();
  final _marginFooterCtrl = TextEditingController();

  final _hdrLeftCtrl = TextEditingController();
  final _hdrCenterCtrl = TextEditingController();
  final _hdrRightCtrl = TextEditingController();
  final _ftrLeftCtrl = TextEditingController();
  final _ftrCenterCtrl = TextEditingController();
  final _ftrRightCtrl = TextEditingController();

  final _startAtCtrl = TextEditingController();
  final _pageTemplateCtrl = TextEditingController();
  final _tocTitleCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    final doc = widget.controller.activeDoc;
    final isZh = widget.controller.settings.locale.isZh;
    _draft = DocumentLayoutEngine.ensureDocumentLayoutSidecar(
      doc?.layoutSidecar,
      doc?.activeText ?? '',
      isZh: isZh,
    );
    _selectedSectionId = widget.initialSectionId ??
        (_draft.sections.isNotEmpty
            ? _draft.sections.first.id
            : DocumentLayoutEngine.defaultSectionId);
    if (!_draft.sections.any((s) => s.id == _selectedSectionId) &&
        _draft.sections.isNotEmpty) {
      _selectedSectionId = _draft.sections.first.id;
    }
    _selectedTocId = widget.initialTocId ??
        (_draft.tocBlocks.isNotEmpty ? _draft.tocBlocks.first.id : 'toc-1');
    _syncControllers();
  }

  @override
  void dispose() {
    _customWCtrl.dispose();
    _customHCtrl.dispose();
    _marginTopCtrl.dispose();
    _marginBottomCtrl.dispose();
    _marginLeftCtrl.dispose();
    _marginRightCtrl.dispose();
    _marginHeaderCtrl.dispose();
    _marginFooterCtrl.dispose();
    _hdrLeftCtrl.dispose();
    _hdrCenterCtrl.dispose();
    _hdrRightCtrl.dispose();
    _ftrLeftCtrl.dispose();
    _ftrCenterCtrl.dispose();
    _ftrRightCtrl.dispose();
    _startAtCtrl.dispose();
    _pageTemplateCtrl.dispose();
    _tocTitleCtrl.dispose();
    super.dispose();
  }

  void _close() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).pop();
    }
  }

  DocumentSectionConfig get _activeSection {
    for (final s in _draft.sections) {
      if (s.id == _selectedSectionId) return s;
    }
    return _draft.sections.isNotEmpty
        ? _draft.sections.first
        : DocumentLayoutEngine.createDefaultSectionConfig();
  }

  DocumentTocConfig? get _activeToc {
    for (final t in _draft.tocBlocks) {
      if (t.id == _selectedTocId) return t;
    }
    return _draft.tocBlocks.isNotEmpty ? _draft.tocBlocks.first : null;
  }

  HeaderFooterSlotConfig _readSlot(DocumentSectionConfig s, String kind) {
    if (_slotVariant == 'first') {
      return kind == 'header'
          ? (s.headerFirst ?? const HeaderFooterSlotConfig(showRule: true))
          : (s.footerFirst ?? const HeaderFooterSlotConfig(showRule: false));
    }
    if (_slotVariant == 'even') {
      return kind == 'header'
          ? (s.headerEven ?? s.headerDefault)
          : (s.footerEven ?? s.footerDefault);
    }
    return kind == 'header' ? s.headerDefault : s.footerDefault;
  }

  void _syncControllers() {
    final s = _activeSection;
    _customWCtrl.text = (s.customWidthMm ?? 210).toStringAsFixed(0);
    _customHCtrl.text = (s.customHeightMm ?? 297).toStringAsFixed(0);
    _marginTopCtrl.text = s.marginsMm.top.toStringAsFixed(1);
    _marginBottomCtrl.text = s.marginsMm.bottom.toStringAsFixed(1);
    _marginLeftCtrl.text = s.marginsMm.left.toStringAsFixed(1);
    _marginRightCtrl.text = s.marginsMm.right.toStringAsFixed(1);
    _marginHeaderCtrl.text = s.marginsMm.header.toStringAsFixed(1);
    _marginFooterCtrl.text = s.marginsMm.footer.toStringAsFixed(1);

    final hdr = _readSlot(s, 'header');
    final ftr = _readSlot(s, 'footer');
    _hdrLeftCtrl.text = hdr.left;
    _hdrCenterCtrl.text = hdr.center;
    _hdrRightCtrl.text = hdr.right;
    _ftrLeftCtrl.text = ftr.left;
    _ftrCenterCtrl.text = ftr.center;
    _ftrRightCtrl.text = ftr.right;

    _startAtCtrl.text = '${s.pageNumber.startAt}';
    _pageTemplateCtrl.text = s.pageNumber.template ?? '{PAGE}';

    final toc = _activeToc;
    _tocTitleCtrl.text = toc?.title ?? '';
  }

  void _updateActiveSection(
    DocumentSectionConfig Function(DocumentSectionConfig) updater, {
    bool syncInputs = false,
  }) {
    setState(() {
      final sections = _draft.sections.map((s) {
        if (s.id != _activeSection.id) return s;
        return updater(s).copyWith(customized: true);
      }).toList();
      _draft = _draft.copyWith(sections: sections);
      if (syncInputs) _syncControllers();
    });
  }

  void _updateSlot(
    String kind,
    HeaderFooterSlotConfig Function(HeaderFooterSlotConfig) updater,
  ) {
    _updateActiveSection((s) {
      final cur = _readSlot(s, kind);
      final next = updater(cur);
      if (_slotVariant == 'first') {
        return kind == 'header'
            ? s.copyWith(headerFirst: next)
            : s.copyWith(footerFirst: next);
      }
      if (_slotVariant == 'even') {
        return kind == 'header'
            ? s.copyWith(headerEven: next)
            : s.copyWith(footerEven: next);
      }
      return kind == 'header'
          ? s.copyWith(headerDefault: next)
          : s.copyWith(footerDefault: next);
    });
  }

  void _updateActiveToc(DocumentTocConfig Function(DocumentTocConfig) updater) {
    final toc = _activeToc;
    if (toc == null) return;
    setState(() {
      _draft = _draft.copyWith(
        tocBlocks: _draft.tocBlocks
            .map((t) => t.id == toc.id ? updater(t) : t)
            .toList(),
      );
    });
  }

  void _insertAnchor(String kind, {String breakType = 'nextPage'}) {
    widget.controller.updateActiveDocumentLayoutSidecar(_draft);
    final createdId = widget.controller.insertStructureAnchor(
      kind: kind,
      breakType: breakType,
    );
    final doc = widget.controller.activeDoc;
    final isZh = widget.controller.settings.locale.isZh;
    setState(() {
      _draft = DocumentLayoutEngine.ensureDocumentLayoutSidecar(
        doc?.layoutSidecar ?? _draft,
        doc?.activeText ?? '',
        isZh: isZh,
      );
      if (kind == 'section-break' && createdId != null) {
        _selectedSectionId = createdId;
        _tab = 'sections';
        _syncControllers();
      } else if (kind == 'toc' && createdId != null) {
        _selectedTocId = createdId;
        _tab = 'toc';
        _syncControllers();
      }
      _notice = isZh
          ? (kind == 'page-break'
              ? '已插入分页符'
              : kind == 'section-break'
                  ? '已插入分节符并切换到该节设置'
                  : '已插入目录块并切换到目录配置')
          : (kind == 'page-break'
              ? 'Page break inserted'
              : kind == 'section-break'
                  ? 'Section break inserted'
                  : 'TOC block inserted');
    });
  }

  void _saveAndClose() {
    widget.controller.updateActiveDocumentLayoutSidecar(_draft);
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final c = widget.controller;
    final doc = c.activeDoc;
    final isZh = c.settings.locale.isZh;

    if (doc == null) {
      return ArcSurface(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(isZh ? '无活动文档' : 'No active document'),
        ),
      );
    }

    final anchors = DocumentLayoutEngine.scanDocumentStructureAnchors(doc.activeText);

    return ArcSurface(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.88,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 6),
              child: Row(
                children: [
                  Icon(LucideIcons.layers, size: 18, color: t.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isZh ? '文档结构与页眉页脚' : 'Document Layout & Headers',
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
              child: SegmentedButton<String>(
                segments: [
                  ButtonSegment(
                    value: 'structure',
                    label: Text(
                      isZh ? '结构与插入' : 'Structure',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  ButtonSegment(
                    value: 'sections',
                    label: Text(
                      isZh
                          ? '分节/页眉 (${_draft.sections.length})'
                          : 'Sections (${_draft.sections.length})',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  ButtonSegment(
                    value: 'toc',
                    label: Text(
                      isZh
                          ? '目录 (${_draft.tocBlocks.length})'
                          : 'TOC (${_draft.tocBlocks.length})',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (sel) {
                  setState(() {
                    _tab = sel.first;
                    _syncControllers();
                  });
                },
              ),
            ),
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: t.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: t.accent.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    _notice!,
                    style: TextStyle(fontSize: 11.5, color: t.accent),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
                children: [
                  if (_tab == 'structure') ..._buildStructureTab(doc, anchors, isZh, t),
                  if (_tab == 'sections') ..._buildSectionsTab(doc, isZh, t),
                  if (_tab == 'toc') ..._buildTocTab(doc, isZh, t),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: BoxDecoration(
                color: t.bgSurface,
                border: Border(top: BorderSide(color: t.borderSubtle)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      isZh
                          ? '已配置 ${_draft.sections.length} 节 · ${_draft.tocBlocks.length} 处目录 · ${anchors.length} 个结构标记'
                          : '${_draft.sections.length} section(s) · ${_draft.tocBlocks.length} TOC(s) · ${anchors.length} marker(s)',
                      style: TextStyle(fontSize: 11, color: t.textMuted),
                    ),
                  ),
                  TextButton(
                    onPressed: _close,
                    child: Text(isZh ? '取消' : 'Cancel'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    onPressed: _saveAndClose,
                    icon: const Icon(LucideIcons.check, size: 15),
                    label: Text(isZh ? '保存布局配置' : 'Save Layout'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildStructureTab(
    ArchiveDocument doc,
    List<ScannedStructureAnchor> anchors,
    bool isZh,
    ArcThemeTokens t,
  ) {
    final sealedCoverCount = doc.coverXmlNodes.length;
    return [
      _sectionHeader(isZh ? '一键插入结构标记' : 'Quick Insert Markers', t),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _actionCardBtn(
            icon: LucideIcons.scissors,
            title: isZh ? '插入分页符' : 'Page Break',
            subtitle: doc.activeFormat == EditorFormat.latex
                ? r'\newpage'
                : '<!-- arc:page-break -->',
            t: t,
            onTap: () => _insertAnchor('page-break'),
          ),
          _actionCardBtn(
            icon: LucideIcons.columns2,
            title: isZh ? '插入分节符 (下一页)' : 'Section Break (Next Page)',
            subtitle: isZh ? '可切换横竖版与独立页眉页脚' : 'Independent margins & headers',
            t: t,
            onTap: () => _insertAnchor('section-break', breakType: 'nextPage'),
          ),
          _actionCardBtn(
            icon: LucideIcons.list,
            title: isZh ? '插入目录块 (TOC)' : 'Table of Contents (TOC)',
            subtitle: isZh ? 'Word 自动域 + 级别过滤' : 'Word native TOC field',
            t: t,
            onTap: () => _insertAnchor('toc'),
          ),
        ],
      ),
      const SizedBox(height: 14),
      _sectionHeader(isZh ? '文档结构总览' : 'Document Structure Overview', t),
      const SizedBox(height: 6),
      if (sealedCoverCount > 0)
        _infoBanner(
          icon: LucideIcons.bookOpen,
          text: isZh
              ? '独立封面节（已无损封存 $sealedCoverCount 个原始 XML 块，导出时通过 <w:sectPr> 与正文自动隔离，无页码）'
              : 'Sealed cover section ($sealedCoverCount raw XML blocks, isolated from body)',
          t: t,
          color: t.commentColor,
        ),
      const SizedBox(height: 6),
      ...List.generate(_draft.sections.length, (idx) {
        final sec = _draft.sections[idx];
        final isDefault = sec.id == DocumentLayoutEngine.defaultSectionId;
        final orientLabel = sec.orientation == 'landscape'
            ? (isZh ? '横向' : 'Landscape')
            : (isZh ? '纵向' : 'Portrait');
        return Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: t.bgSubtle.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: t.borderSubtle),
          ),
          child: Row(
            children: [
              Icon(LucideIcons.fileText, size: 15, color: t.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isDefault
                          ? (isZh ? '第 ${idx + 1} 节 · 正文默认节' : 'Section ${idx + 1} · Default')
                          : (isZh ? '第 ${idx + 1} 节 · ${sec.id}' : 'Section ${idx + 1} · ${sec.id}'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: t.textPrimary,
                      ),
                    ),
                    Text(
                      '${sec.paperSize} · $orientLabel · ${isZh ? '页码' : 'Page#'} ${sec.pageNumber.enabled ? sec.pageNumber.format : 'off'}${sec.customized ? (isZh ? ' · 已自定义' : ' · custom') : ''}',
                      style: TextStyle(fontSize: 11, color: t.textMuted),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () {
                  setState(() {
                    _selectedSectionId = sec.id;
                    _tab = 'sections';
                    _syncControllers();
                  });
                },
                child: Text(isZh ? '配置' : 'Configure'),
              ),
            ],
          ),
        );
      }),
      const SizedBox(height: 12),
      _sectionHeader(
        isZh ? '正文结构标记列表 (${anchors.length})' : 'Body Structure Markers (${anchors.length})',
        t,
      ),
      const SizedBox(height: 6),
      if (anchors.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            isZh ? '当前正文尚未插入任何分页符、分节符或目录标记。' : 'No page breaks, section breaks, or TOC markers in body.',
            style: TextStyle(fontSize: 12, color: t.textMuted),
          ),
        )
      else
        ...anchors.map((a) {
          final kindLabel = a.kind == 'page-break'
              ? (isZh ? '分页符' : 'Page Break')
              : a.kind == 'section-break'
                  ? (isZh ? '分节符 (${a.breakType ?? 'nextPage'})' : 'Section Break (${a.breakType ?? 'nextPage'})')
                  : (isZh ? '目录块 (${a.id ?? 'toc-1'})' : 'TOC (${a.id ?? 'toc-1'})');
          return Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: t.bgSurface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: t.borderSubtle),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'L${a.lineIndex + 1} · $kindLabel',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: t.textPrimary,
                        ),
                      ),
                      Text(
                        a.raw,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'monospace',
                          color: t.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: isZh ? '跳转到正文' : 'Locate',
                  icon: Icon(LucideIcons.arrowUpRight, size: 15, color: t.accent),
                  onPressed: () {
                    widget.controller.locateOffsetInEditor(a.fromOffset);
                    _close();
                  },
                ),
                if (a.kind != 'page-break')
                  IconButton(
                    tooltip: isZh ? '配置' : 'Configure',
                    icon: Icon(LucideIcons.settings, size: 15, color: t.textSecondary),
                    onPressed: () {
                      setState(() {
                        if (a.kind == 'section-break' && a.id != null) {
                          _selectedSectionId = a.id!;
                          _tab = 'sections';
                        } else if (a.kind == 'toc' && a.id != null) {
                          _selectedTocId = a.id!;
                          _tab = 'toc';
                        }
                        _syncControllers();
                      });
                    },
                  ),
                IconButton(
                  tooltip: isZh ? '删除' : 'Delete',
                  icon: Icon(LucideIcons.trash2, size: 15, color: t.revisionColor),
                  onPressed: () {
                    widget.controller.deleteStructureAnchor(a.fromOffset, a.toOffset);
                    final docNow = widget.controller.activeDoc;
                    setState(() {
                      _draft = DocumentLayoutEngine.ensureDocumentLayoutSidecar(
                        docNow?.layoutSidecar ?? _draft,
                        docNow?.activeText ?? '',
                        isZh: isZh,
                      );
                    });
                  },
                ),
              ],
            ),
          );
        }),
    ];
  }

  List<Widget> _buildSectionsTab(
    ArchiveDocument doc,
    bool isZh,
    ArcThemeTokens t,
  ) {
    final s = _activeSection;
    final isDefault = s.id == DocumentLayoutEngine.defaultSectionId;
    final inherits = !isDefault && s.linkToPrevious;
    final safePaper = ['A4', 'Letter', 'B5', 'custom'].contains(s.paperSize)
        ? s.paperSize
        : 'A4';

    return [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: List.generate(_draft.sections.length, (idx) {
          final sec = _draft.sections[idx];
          final active = sec.id == s.id;
          return ChoiceChip(
            selected: active,
            label: Text(
              sec.id == DocumentLayoutEngine.defaultSectionId
                  ? (isZh ? '第${idx + 1}节 (正文)' : 'Sec ${idx + 1} (Body)')
                  : (isZh ? '第${idx + 1}节 (${sec.id})' : 'Sec ${idx + 1} (${sec.id})'),
              style: const TextStyle(fontSize: 11.5),
            ),
            onSelected: (_) {
              setState(() {
                _selectedSectionId = sec.id;
                _syncControllers();
              });
            },
          );
        }),
      ),
      const SizedBox(height: 10),
      if (!isDefault) ...[
        _sectionHeader(isZh ? '分节类型' : 'Break Type', t),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            for (final item in [
              ('nextPage', isZh ? '下一页分节' : 'Next Page'),
              ('continuous', isZh ? '连续分节' : 'Continuous'),
              ('evenPage', isZh ? '偶数页' : 'Even Page'),
              ('oddPage', isZh ? '奇数页' : 'Odd Page'),
            ])
              ChoiceChip(
                selected: s.breakType == item.$1,
                label: Text(item.$2, style: const TextStyle(fontSize: 11.5)),
                onSelected: (_) {
                  _updateActiveSection((sec) => sec.copyWith(breakType: item.$1));
                  widget.controller.updateSectionBreakTypeInActiveDoc(s.id, item.$1);
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
      _sectionHeader(isZh ? '纸张尺寸、方向与页边距 (mm)' : 'Paper Size, Orientation & Margins (mm)', t),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              key: ValueKey('paper-${s.id}-$safePaper'),
              initialValue: safePaper,
              decoration: _inputDeco(isZh ? '纸张' : 'Paper', t),
              items: const [
                DropdownMenuItem(value: 'A4', child: Text('A4 (210×297)')),
                DropdownMenuItem(value: 'Letter', child: Text('Letter (216×279)')),
                DropdownMenuItem(value: 'B5', child: Text('B5 (176×250)')),
                DropdownMenuItem(value: 'custom', child: Text('Custom')),
              ],
              onChanged: (v) {
                if (v != null) {
                  _updateActiveSection((sec) => sec.copyWith(paperSize: v));
                }
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'portrait',
                  label: Text(isZh ? '纵向' : 'Port', style: const TextStyle(fontSize: 11.5)),
                ),
                ButtonSegment(
                  value: 'landscape',
                  label: Text(isZh ? '横向' : 'Land', style: const TextStyle(fontSize: 11.5)),
                ),
              ],
              selected: {s.orientation},
              onSelectionChanged: (sel) {
                _updateActiveSection((sec) => sec.copyWith(orientation: sel.first));
              },
            ),
          ),
        ],
      ),
      if (s.paperSize == 'custom') ...[
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _numField(
                _customWCtrl,
                isZh ? '宽 (mm)' : 'Width (mm)',
                t,
                (v) => _updateActiveSection((sec) => sec.copyWith(customWidthMm: v)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _numField(
                _customHCtrl,
                isZh ? '高 (mm)' : 'Height (mm)',
                t,
                (v) => _updateActiveSection((sec) => sec.copyWith(customHeightMm: v)),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: _numField(
              _marginTopCtrl,
              isZh ? '上' : 'Top',
              t,
              (v) => _updateActiveSection(
                  (sec) => sec.copyWith(marginsMm: sec.marginsMm.copyWith(top: v))),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _numField(
              _marginBottomCtrl,
              isZh ? '下' : 'Bottom',
              t,
              (v) => _updateActiveSection(
                  (sec) => sec.copyWith(marginsMm: sec.marginsMm.copyWith(bottom: v))),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _numField(
              _marginLeftCtrl,
              isZh ? '左' : 'Left',
              t,
              (v) => _updateActiveSection(
                  (sec) => sec.copyWith(marginsMm: sec.marginsMm.copyWith(left: v))),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _numField(
              _marginRightCtrl,
              isZh ? '右' : 'Right',
              t,
              (v) => _updateActiveSection(
                  (sec) => sec.copyWith(marginsMm: sec.marginsMm.copyWith(right: v))),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: _numField(
              _marginHeaderCtrl,
              isZh ? '页眉距边 (mm)' : 'Header (mm)',
              t,
              (v) => _updateActiveSection(
                  (sec) => sec.copyWith(marginsMm: sec.marginsMm.copyWith(header: v))),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _numField(
              _marginFooterCtrl,
              isZh ? '页脚距边 (mm)' : 'Footer (mm)',
              t,
              (v) => _updateActiveSection(
                  (sec) => sec.copyWith(marginsMm: sec.marginsMm.copyWith(footer: v))),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      _sectionHeader(isZh ? '页眉页脚与页面模式' : 'Headers, Footers & Page Modes', t),
      if (!isDefault)
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(isZh ? '同前节 (继承上一节页眉页脚)' : 'Link to Previous Section'),
          value: s.linkToPrevious,
          onChanged: (v) => _updateActiveSection((sec) => sec.copyWith(linkToPrevious: v)),
        ),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(isZh ? '首页不同 (常用于独立章节首页)' : 'Different First Page'),
        value: s.differentFirstPage,
        onChanged: (v) => _updateActiveSection((sec) => sec.copyWith(differentFirstPage: v)),
      ),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(isZh ? '奇偶页不同 (双面装订书籍版式)' : 'Different Odd & Even Pages'),
        value: s.differentOddEven,
        onChanged: (v) => _updateActiveSection((sec) => sec.copyWith(differentOddEven: v)),
      ),
      if (inherits)
        _infoBanner(
          icon: LucideIcons.info,
          text: isZh
              ? '当前节启用了「同前节」，Word 将直接继承上一节的页眉与页脚。关闭「同前节」后可编辑独立内容。'
              : 'Link to Previous is active; headers/footers inherit from the prior section.',
          t: t,
          color: t.accent,
        )
      else ...[
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(
              value: 'default',
              label: Text(
                s.differentOddEven
                    ? (isZh ? '默认/奇数页' : 'Odd/Default')
                    : (isZh ? '常规页' : 'Default'),
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
            if (s.differentFirstPage)
              ButtonSegment(
                value: 'first',
                label: Text(isZh ? '首页' : 'First', style: const TextStyle(fontSize: 11.5)),
              ),
            if (s.differentOddEven)
              ButtonSegment(
                value: 'even',
                label: Text(isZh ? '偶数页' : 'Even', style: const TextStyle(fontSize: 11.5)),
              ),
          ],
          selected: {_slotVariant},
          onSelectionChanged: (sel) {
            setState(() {
              _slotVariant = sel.first;
              _syncControllers();
            });
          },
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            for (final token in ['{PAGE}', '{NUMPAGES}', '{TITLE}', '{SECTION}'])
              ActionChip(
                label: Text(token, style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
                onPressed: () {
                  final next = _ftrCenterCtrl.text.isEmpty
                      ? token
                      : '${_ftrCenterCtrl.text} $token';
                  _ftrCenterCtrl.text = next;
                  _updateSlot('footer', (sl) => sl.copyWith(center: next));
                },
              ),
          ],
        ),
        const SizedBox(height: 6),
        _slotEditorCard(
          title: isZh ? '页眉 (左 / 中 / 右)' : 'Header (L / C / R)',
          leftCtrl: _hdrLeftCtrl,
          centerCtrl: _hdrCenterCtrl,
          rightCtrl: _hdrRightCtrl,
          showRule: _readSlot(s, 'header').showRule == true,
          ruleLabel: isZh ? '页眉底线' : 'Bottom Rule',
          t: t,
          onChanged: () => _updateSlot(
            'header',
            (sl) => sl.copyWith(
              left: _hdrLeftCtrl.text,
              center: _hdrCenterCtrl.text,
              right: _hdrRightCtrl.text,
            ),
          ),
          onToggleRule: (v) => _updateSlot('header', (sl) => sl.copyWith(showRule: v)),
        ),
        const SizedBox(height: 6),
        _slotEditorCard(
          title: isZh ? '页脚 (左 / 中 / 右)' : 'Footer (L / C / R)',
          leftCtrl: _ftrLeftCtrl,
          centerCtrl: _ftrCenterCtrl,
          rightCtrl: _ftrRightCtrl,
          showRule: _readSlot(s, 'footer').showRule == true,
          ruleLabel: isZh ? '页脚顶线' : 'Top Rule',
          t: t,
          onChanged: () => _updateSlot(
            'footer',
            (sl) => sl.copyWith(
              left: _ftrLeftCtrl.text,
              center: _ftrCenterCtrl.text,
              right: _ftrRightCtrl.text,
            ),
          ),
          onToggleRule: (v) => _updateSlot('footer', (sl) => sl.copyWith(showRule: v)),
        ),
      ],
      const SizedBox(height: 10),
      _sectionHeader(isZh ? '页码格式与编号' : 'Page Numbering', t),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(isZh ? '启用本节页码' : 'Enable Page Numbering'),
        value: s.pageNumber.enabled,
        onChanged: (v) => _updateActiveSection(
          (sec) => sec.copyWith(pageNumber: sec.pageNumber.copyWith(enabled: v)),
        ),
      ),
      if (s.pageNumber.enabled) ...[
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('pn-fmt-${s.id}-${s.pageNumber.format}'),
                initialValue: s.pageNumber.format,
                decoration: _inputDeco(isZh ? '数字格式' : 'Format', t),
                items: [
                  DropdownMenuItem(value: 'decimal', child: Text(isZh ? '阿拉伯数字 (1,2,3)' : '1, 2, 3')),
                  DropdownMenuItem(value: 'upperRoman', child: Text(isZh ? '大写罗马 (I,II)' : 'I, II, III')),
                  DropdownMenuItem(value: 'lowerRoman', child: Text(isZh ? '小写罗马 (i,ii)' : 'i, ii, iii')),
                  const DropdownMenuItem(value: 'upperLetter', child: Text('A, B, C')),
                  const DropdownMenuItem(value: 'lowerLetter', child: Text('a, b, c')),
                  DropdownMenuItem(value: 'none', child: Text(isZh ? '无' : 'None')),
                ],
                onChanged: (v) {
                  if (v != null) {
                    _updateActiveSection(
                      (sec) => sec.copyWith(pageNumber: sec.pageNumber.copyWith(format: v)),
                    );
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('pn-pos-${s.id}-${s.pageNumber.position}'),
                initialValue: s.pageNumber.position,
                decoration: _inputDeco(isZh ? '默认位置' : 'Position', t),
                items: [
                  DropdownMenuItem(value: 'footer-center', child: Text(isZh ? '页脚居中' : 'Footer Center')),
                  DropdownMenuItem(value: 'footer-right', child: Text(isZh ? '页脚右侧' : 'Footer Right')),
                  DropdownMenuItem(value: 'footer-left', child: Text(isZh ? '页脚左侧' : 'Footer Left')),
                  DropdownMenuItem(value: 'header-right', child: Text(isZh ? '页眉右侧' : 'Header Right')),
                  DropdownMenuItem(value: 'header-center', child: Text(isZh ? '页眉居中' : 'Header Center')),
                  DropdownMenuItem(value: 'custom', child: Text(isZh ? '自定义占位符' : 'Custom')),
                ],
                onChanged: (v) {
                  if (v != null) {
                    _updateActiveSection(
                      (sec) => sec.copyWith(pageNumber: sec.pageNumber.copyWith(position: v)),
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
              child: SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(isZh ? '重新编号' : 'Restart', style: const TextStyle(fontSize: 12)),
                value: s.pageNumber.restartNumbering,
                onChanged: (v) => _updateActiveSection(
                  (sec) => sec.copyWith(
                      pageNumber: sec.pageNumber.copyWith(restartNumbering: v)),
                ),
              ),
            ),
            if (s.pageNumber.restartNumbering) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: 82,
                child: _numField(
                  _startAtCtrl,
                  isZh ? '起始' : 'Start',
                  t,
                  (v) => _updateActiveSection(
                    (sec) => sec.copyWith(
                        pageNumber: sec.pageNumber.copyWith(startAt: v.round())),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _pageTemplateCtrl,
                decoration: _inputDeco(isZh ? '格式模板' : 'Template', t),
                style: const TextStyle(fontSize: 12),
                onChanged: (val) => _updateActiveSection(
                  (sec) => sec.copyWith(
                      pageNumber: sec.pageNumber.copyWith(template: val)),
                ),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 10),
      Row(
        children: [
          _sectionHeader(isZh ? '实时微缩页面预览' : 'Live Mini-Page Preview', t),
          const Spacer(),
          TextButton.icon(
            onPressed: () {
              _updateActiveSection(
                (sec) => DocumentLayoutEngine.createDefaultSectionConfig(
                  id: sec.id,
                  breakType: sec.breakType,
                ),
                syncInputs: true,
              );
            },
            icon: const Icon(LucideIcons.rotateCcw, size: 13),
            label: Text(isZh ? '重置本节' : 'Reset', style: const TextStyle(fontSize: 11.5)),
          ),
        ],
      ),
      const SizedBox(height: 4),
      _buildMiniPagePreview(s, doc, isZh, t),
    ];
  }

  Widget _buildMiniPagePreview(
    DocumentSectionConfig s,
    ArchiveDocument doc,
    bool isZh,
    ArcThemeTokens t,
  ) {
    final hdr = DocumentLayoutEngine.resolveEffectiveSlotWithPageNumber('header', _slotVariant, s);
    final ftr = DocumentLayoutEngine.resolveEffectiveSlotWithPageNumber('footer', _slotVariant, s);
    final pnSample = DocumentLayoutEngine.formatPageNumberSample(
      s.pageNumber.format,
      s.pageNumber.restartNumbering ? s.pageNumber.startAt : (_previewSide == 'even' ? 2 : 1),
    );
    String renderTokens(String raw) => raw
        .replaceAll('{PAGE}', pnSample)
        .replaceAll('{NUMPAGES}', '12')
        .replaceAll('{TITLE}', doc.title)
        .replaceAll('{SECTION}', s.id);

    final isLand = s.orientation == 'landscape';
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ChoiceChip(
              selected: _previewSide == 'odd',
              label: Text(isZh ? '奇数页' : 'Odd Page', style: const TextStyle(fontSize: 11)),
              onSelected: (_) => setState(() => _previewSide = 'odd'),
            ),
            const SizedBox(width: 6),
            ChoiceChip(
              selected: _previewSide == 'even',
              label: Text(isZh ? '偶数页' : 'Even Page', style: const TextStyle(fontSize: 11)),
              onSelected: (_) => setState(() => _previewSide = 'even'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Center(
          child: Container(
            width: isLand ? 250 : 185,
            height: isLand ? 175 : 245,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: t.borderSubtle),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.only(bottom: 3),
                  decoration: BoxDecoration(
                    border: hdr.showRule == true
                        ? Border(bottom: BorderSide(color: Colors.grey.shade400, width: 0.6))
                        : null,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(renderTokens(hdr.left),
                            style: TextStyle(fontSize: 7.5, color: Colors.grey.shade700),
                            overflow: TextOverflow.ellipsis),
                      ),
                      Expanded(
                        child: Text(renderTokens(hdr.center),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 7.5, color: Colors.grey.shade700),
                            overflow: TextOverflow.ellipsis),
                      ),
                      Expanded(
                        child: Text(renderTokens(hdr.right),
                            textAlign: TextAlign.right,
                            style: TextStyle(fontSize: 7.5, color: Colors.grey.shade700),
                            overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(height: 5, width: 85, color: Colors.grey.shade300),
                      const SizedBox(height: 6),
                      for (var i = 0; i < 6; i++) ...[
                        Container(
                          height: 3.5,
                          width: i == 5 ? 95 : double.infinity,
                          color: Colors.grey.shade200,
                        ),
                        const SizedBox(height: 5),
                      ],
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.only(top: 3),
                  decoration: BoxDecoration(
                    border: ftr.showRule == true
                        ? Border(top: BorderSide(color: Colors.grey.shade400, width: 0.6))
                        : null,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(renderTokens(ftr.left),
                            style: TextStyle(fontSize: 7.5, color: Colors.grey.shade700),
                            overflow: TextOverflow.ellipsis),
                      ),
                      Expanded(
                        child: Text(renderTokens(ftr.center),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 7.5, color: Colors.grey.shade700),
                            overflow: TextOverflow.ellipsis),
                      ),
                      Expanded(
                        child: Text(renderTokens(ftr.right),
                            textAlign: TextAlign.right,
                            style: TextStyle(fontSize: 7.5, color: Colors.grey.shade700),
                            overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildTocTab(
    ArchiveDocument doc,
    bool isZh,
    ArcThemeTokens t,
  ) {
    final toc = _activeToc;
    if (toc == null) {
      return [
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Column(
              children: [
                Text(
                  isZh ? '正文尚无目录块 (TOC)' : 'No TOC blocks yet',
                  style: TextStyle(fontSize: 13, color: t.textMuted),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => _insertAnchor('toc'),
                  icon: const Icon(LucideIcons.plus, size: 15),
                  label: Text(isZh ? '插入目录块到正文' : 'Insert TOC Block'),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    final headings = DocumentLayoutEngine.extractDocumentHeadingsForToc(
      doc.activeText,
      doc.activeFormat,
      minLevel: toc.minLevel,
      maxLevel: toc.maxLevel,
    );

    return [
      Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 6,
              children: _draft.tocBlocks.map((item) {
                return ChoiceChip(
                  selected: item.id == toc.id,
                  label: Text('${item.id} (${item.title})'),
                  onSelected: (_) {
                    setState(() {
                      _selectedTocId = item.id;
                      _syncControllers();
                    });
                  },
                );
              }).toList(),
            ),
          ),
          TextButton.icon(
            onPressed: () => _insertAnchor('toc'),
            icon: const Icon(LucideIcons.plus, size: 14),
            label: Text(isZh ? '新增目录' : 'Add TOC'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _tocTitleCtrl,
        decoration: _inputDeco(isZh ? '目录标题' : 'TOC Title', t),
        onChanged: (v) => _updateActiveToc((item) => item.copyWith(title: v)),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              key: ValueKey('toc-min-${toc.id}-${toc.minLevel}'),
              initialValue: toc.minLevel.clamp(1, 6),
              decoration: _inputDeco(isZh ? '起始级别' : 'Min Level', t),
              items: [
                for (var i = 1; i <= 6; i++)
                  DropdownMenuItem(value: i, child: Text('H$i')),
              ],
              onChanged: (v) {
                if (v != null) {
                  _updateActiveToc((item) => item.copyWith(
                        minLevel: v,
                        maxLevel: item.maxLevel < v ? v : item.maxLevel,
                      ));
                }
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<int>(
              key: ValueKey('toc-max-${toc.id}-${toc.maxLevel}'),
              initialValue: toc.maxLevel.clamp(1, 6),
              decoration: _inputDeco(isZh ? '终止级别' : 'Max Level', t),
              items: [
                for (var i = 1; i <= 6; i++)
                  DropdownMenuItem(value: i, child: Text('H$i')),
              ],
              onChanged: (v) {
                if (v != null) {
                  _updateActiveToc((item) => item.copyWith(
                        maxLevel: v,
                        minLevel: item.minLevel > v ? v : item.minLevel,
                      ));
                }
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              key: ValueKey('toc-leader-${toc.id}-${toc.tabLeader}'),
              initialValue: toc.tabLeader,
              decoration: _inputDeco(isZh ? '前导符' : 'Leader', t),
              items: [
                DropdownMenuItem(value: 'dot', child: Text(isZh ? '点线 (...)' : 'Dots')),
                DropdownMenuItem(value: 'hyphen', child: Text(isZh ? '虚线 (---)' : 'Hyphen')),
                DropdownMenuItem(value: 'underscore', child: Text(isZh ? '下划线' : 'Underline')),
                DropdownMenuItem(value: 'none', child: Text(isZh ? '无' : 'None')),
              ],
              onChanged: (v) {
                if (v != null) {
                  _updateActiveToc((item) => item.copyWith(tabLeader: v));
                }
              },
            ),
          ),
        ],
      ),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(isZh ? '显示右侧页码与前导符' : 'Show Page Numbers'),
        value: toc.showPageNumbers,
        onChanged: (v) => _updateActiveToc((item) => item.copyWith(showPageNumbers: v)),
      ),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(isZh ? '启用可点击超链接 (\\h)' : 'Hyperlinks (\\h)'),
        value: toc.hyperlinks,
        onChanged: (v) => _updateActiveToc((item) => item.copyWith(hyperlinks: v)),
      ),
      const SizedBox(height: 8),
      _sectionHeader(isZh ? '目录实时预览 (${headings.length} 条目)' : 'Live TOC Preview (${headings.length})', t),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: t.bgSubtle.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: t.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Text(
                toc.title,
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: t.textPrimary),
              ),
            ),
            const SizedBox(height: 6),
            if (headings.isEmpty)
              Text(
                isZh ? '当前范围内未扫描到标题 (# / ##)' : 'No headings matched in range',
                style: TextStyle(fontSize: 11.5, color: t.textMuted),
              )
            else
              ...headings.take(24).map((h) {
                final indent = ((h.level - toc.minLevel).clamp(0, 4)) * 12.0;
                return Padding(
                  padding: EdgeInsets.fromLTRB(indent, 2, 0, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          h.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: t.textPrimary),
                        ),
                      ),
                      if (toc.showPageNumbers)
                        Text(
                          '${h.lineIndex + 1}',
                          style: TextStyle(fontSize: 11, color: t.textMuted),
                        ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    ];
  }

  Widget _sectionHeader(String text, ArcThemeTokens t) => Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: t.textSecondary,
        ),
      );

  Widget _infoBanner({
    required IconData icon,
    required String text,
    required ArcThemeTokens t,
    required Color color,
  }) =>
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: TextStyle(fontSize: 11.5, color: t.textPrimary)),
            ),
          ],
        ),
      );

  Widget _actionCardBtn({
    required IconData icon,
    required String title,
    required String subtitle,
    required ArcThemeTokens t,
    required VoidCallback onTap,
  }) =>
      InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 190,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: t.bgSubtle.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: t.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 15, color: t.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: t.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: t.textMuted),
              ),
            ],
          ),
        ),
      );

  InputDecoration _inputDeco(String label, ArcThemeTokens t) => InputDecoration(
        labelText: label,
        labelStyle: TextStyle(fontSize: 11, color: t.textMuted),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      );

  Widget _numField(
    TextEditingController ctrl,
    String label,
    ArcThemeTokens t,
    ValueChanged<double> onChanged,
  ) =>
      TextField(
        controller: ctrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: _inputDeco(label, t),
        style: const TextStyle(fontSize: 12),
        onChanged: (raw) {
          final parsed = double.tryParse(raw.trim());
          if (parsed != null) onChanged(parsed);
        },
      );

  Widget _slotEditorCard({
    required String title,
    required TextEditingController leftCtrl,
    required TextEditingController centerCtrl,
    required TextEditingController rightCtrl,
    required bool showRule,
    required String ruleLabel,
    required ArcThemeTokens t,
    required VoidCallback onChanged,
    required ValueChanged<bool> onToggleRule,
  }) =>
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: t.bgSubtle.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: t.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: t.textPrimary,
                  ),
                ),
                const Spacer(),
                Text(ruleLabel, style: TextStyle(fontSize: 11, color: t.textMuted)),
                Switch(value: showRule, onChanged: onToggleRule),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: leftCtrl,
                    decoration: _inputDeco('L', t),
                    style: const TextStyle(fontSize: 11.5),
                    onChanged: (_) => onChanged(),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: centerCtrl,
                    decoration: _inputDeco('C', t),
                    style: const TextStyle(fontSize: 11.5),
                    onChanged: (_) => onChanged(),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: rightCtrl,
                    decoration: _inputDeco('R', t),
                    style: const TextStyle(fontSize: 11.5),
                    onChanged: (_) => onChanged(),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
}
