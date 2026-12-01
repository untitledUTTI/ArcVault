import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/table_quote_engine.dart';
import '../../models/archive_models.dart';
import '../../state/app_controller.dart';
import '../../theme/arc_theme.dart';

class TablePresetManagerModal extends StatefulWidget {
  const TablePresetManagerModal({
    super.key,
    required this.controller,
    this.onClose,
  });

  final AppController controller;
  final VoidCallback? onClose;

  @override
  State<TablePresetManagerModal> createState() => _TablePresetManagerModalState();
}

class _TablePresetManagerModalState extends State<TablePresetManagerModal> {
  late String _selectedId;
  late TableStylePreset _draft;
  String? _notice;

  @override
  void initState() {
    super.initState();
    final all = widget.controller.allTableStylePresets;
    _selectedId = all.first.id;
    _draft = all.first;
  }

  void _close() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _selectPreset(TableStylePreset p) {
    setState(() {
      _selectedId = p.id;
      _draft = p;
    });
  }

  Future<void> _importDocx() async {
    setState(() => _notice = null);
    final res = await widget.controller.pickAndExtractTablePresetsFromDocx();
    if (!mounted) return;
    if (res.error != null) {
      setState(() => _notice = res.error);
      return;
    }
    if (res.presets.isEmpty) {
      setState(() {
        _notice = widget.controller.settings.locale.isZh
            ? '未在 .docx 中检测到自定义表格样式或表格实例'
            : 'No custom table styles found in .docx';
      });
      return;
    }
    _selectPreset(res.presets.first);
    setState(() {
      _notice = widget.controller.settings.locale.isZh
          ? '已提取 ${res.presets.length} 个 Word 表格预设'
          : 'Extracted ${res.presets.length} table preset(s)';
    });
  }

  void _extractFromActiveDoc() {
    final extracted = widget.controller.extractTablePresetsFromActiveDoc();
    if (extracted.isEmpty) {
      setState(() {
        _notice = widget.controller.settings.locale.isZh
            ? '当前文档没有可提取的表格样式'
            : 'No table styles in current doc';
      });
      return;
    }
    _selectPreset(extracted.first);
    setState(() {
      _notice = widget.controller.settings.locale.isZh
          ? '已从当前文档提取 ${extracted.length} 个表格预设'
          : 'Extracted ${extracted.length} preset(s)';
    });
  }

  void _createNew() {
    final isZh = widget.controller.settings.locale.isZh;
    final fresh = TableQuoteEngine.createBlankTablePreset(isZh ? '新表格预设' : 'New Table Preset');
    widget.controller.upsertTableStylePreset(fresh);
    _selectPreset(fresh);
  }

  void _saveDraft() {
    final isZh = widget.controller.settings.locale.isZh;
    final now = DateTime.now().toIso8601String();
    if (_draft.isBuiltin) {
      final custom = _draft.copyWith(
        id: 'tbl_preset_${DateTime.now().millisecondsSinceEpoch}',
        name: '${_draft.name} (${isZh ? '自定义' : 'Custom'})',
        isBuiltin: false,
        source: 'custom',
        createdAt: now,
        updatedAt: now,
      );
      widget.controller.upsertTableStylePreset(custom);
      _selectPreset(custom);
    } else {
      final updated = _draft.copyWith(updatedAt: now);
      widget.controller.upsertTableStylePreset(updated);
      _selectPreset(updated);
    }
  }

  BorderSide _borderSideFromSpec(TableBorderSpec? spec, Color fallback) {
    if (spec == null || spec.style == 'none' || spec.sizeEighthPt <= 0) {
      return BorderSide.none;
    }
    final width = (spec.sizeEighthPt / 8.0 * 1.3).clamp(0.8, 4.0);
    final hex = spec.color.replaceFirst('#', '').trim();
    Color color = fallback;
    if (hex.length == 6 && hex.toLowerCase() != 'auto') {
      final parsed = int.tryParse('FF$hex', radix: 16);
      if (parsed != null) color = Color(parsed);
    }
    return BorderSide(color: color, width: width);
  }

  Color? _parseHexColor(String? hex) {
    if (hex == null || hex.trim().isEmpty || hex.toLowerCase() == 'auto') return null;
    final clean = hex.replaceFirst('#', '').trim();
    if (clean.length != 6) return null;
    final val = int.tryParse('FF$clean', radix: 16);
    return val != null ? Color(val) : null;
  }

  Widget _buildPreviewTable(TableStylePreset p, ArcThemeTokens t) {
    final top = _borderSideFromSpec(p.borderTop, t.textPrimary);
    final bottom = _borderSideFromSpec(p.borderBottom, t.textPrimary);
    final left = _borderSideFromSpec(p.borderLeft, t.textPrimary);
    final right = _borderSideFromSpec(p.borderRight, t.textPrimary);
    final insideH = _borderSideFromSpec(p.borderInsideH, t.textPrimary);
    final insideV = _borderSideFromSpec(p.borderInsideV, t.textPrimary);
    final hdrBottom = (p.headerBottomBorder != null && p.headerBottomBorder!.style != 'none')
        ? _borderSideFromSpec(p.headerBottomBorder, t.textPrimary)
        : insideH;

    final hdrBg = _parseHexColor(p.headerFillHex);
    final bandBg = p.bandedRows ? _parseHexColor(p.bandedRowFillHex) : null;
    final hdrColor = _parseHexColor(p.headerColorHex) ?? t.textPrimary;
    final bodyColor = _parseHexColor(p.bodyColorHex) ?? t.textPrimary;

    Widget cell(String text, {bool isHeader = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Text(
            text,
            textAlign: (isHeader ? p.headerAlignment : p.bodyAlignment) == 'center'
                ? TextAlign.center
                : (isHeader ? p.headerAlignment : p.bodyAlignment) == 'right'
                    ? TextAlign.right
                    : TextAlign.left,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: isHeader && p.headerBold ? FontWeight.w700 : FontWeight.w400,
              color: isHeader ? hdrColor : bodyColor,
            ),
          ),
        );

    return Container(
      decoration: BoxDecoration(
        border: Border(top: top, bottom: bottom, left: left, right: right),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            decoration: BoxDecoration(
              color: hdrBg,
              border: Border(bottom: hdrBottom),
            ),
            child: Row(
              children: [
                Expanded(child: cell('方法', isHeader: true)),
                if (insideV != BorderSide.none) Container(width: insideV.width, height: 24, color: insideV.color),
                Expanded(child: cell('准确率', isHeader: true)),
                if (insideV != BorderSide.none) Container(width: insideV.width, height: 24, color: insideV.color),
                Expanded(child: cell('耗时', isHeader: true)),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(border: Border(bottom: insideH)),
            child: Row(
              children: [
                Expanded(child: cell('Baseline')),
                if (insideV != BorderSide.none) Container(width: insideV.width, height: 24, color: insideV.color),
                Expanded(child: cell('86.4%')),
                if (insideV != BorderSide.none) Container(width: insideV.width, height: 24, color: insideV.color),
                Expanded(child: cell('42ms')),
              ],
            ),
          ),
          Container(
            color: bandBg,
            child: Row(
              children: [
                Expanded(child: cell('ArcVault')),
                if (insideV != BorderSide.none) Container(width: insideV.width, height: 24, color: insideV.color),
                Expanded(child: cell('94.2%')),
                if (insideV != BorderSide.none) Container(width: insideV.width, height: 24, color: insideV.color),
                Expanded(child: cell('18ms')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBorderRow(
    String label,
    TableBorderSpec spec,
    void Function(TableBorderSpec next) onChanged,
  ) {
    const styles = ['none', 'single', 'double', 'dashed', 'dotted', 'thick'];
    final safeStyle = styles.contains(spec.style) ? spec.style : 'single';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(width: 72, child: Text(label, style: const TextStyle(fontSize: 12))),
          Expanded(
            flex: 2,
            child: DropdownButtonFormField<String>(
              key: ValueKey('bdr_${_selectedId}_${label}_$safeStyle'),
              initialValue: safeStyle,
              isDense: true,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
              items: styles
                  .map((s) => DropdownMenuItem(value: s, child: Text(s, style: const TextStyle(fontSize: 12))))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                onChanged(spec.copyWith(
                  style: v,
                  sizeEighthPt: v == 'none' ? 0 : (spec.sizeEighthPt <= 0 ? 4 : spec.sizeEighthPt),
                  color: v == 'none' ? 'auto' : (spec.color == 'auto' ? '000000' : spec.color),
                ));
              },
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 58,
            child: TextFormField(
              key: ValueKey('bsz_${_selectedId}_$label'),
              initialValue: '${spec.sizeEighthPt}',
              enabled: safeStyle != 'none',
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                isDense: true,
                labelText: '1/8pt',
                contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onChanged: (v) {
                final n = int.tryParse(v);
                if (n != null) onChanged(spec.copyWith(sizeEighthPt: n));
              },
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 72,
            child: TextFormField(
              key: ValueKey('bcl_${_selectedId}_$label'),
              initialValue: spec.color,
              enabled: safeStyle != 'none',
              decoration: InputDecoration(
                isDense: true,
                labelText: 'HEX',
                contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onChanged: (v) => onChanged(spec.copyWith(color: v.trim())),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final c = widget.controller;
    final isZh = c.settings.locale.isZh;
    final all = c.allTableStylePresets;
    if (!all.any((p) => p.id == _selectedId) && all.isNotEmpty) {
      _selectedId = all.first.id;
      _draft = all.first;
    }

    return ArcSurface(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.86,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
              child: Row(
                children: [
                  Icon(LucideIcons.table, size: 18, color: t.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isZh ? '全局 Word 表格样式预设库' : 'Word Table Style Presets',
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.icon(
                    onPressed: _importDocx,
                    icon: const Icon(LucideIcons.upload, size: 14),
                    label: Text(isZh ? '从 .docx 提取' : 'Extract .docx'),
                  ),
                  if (c.activeDoc?.baseDocxBase64 != null)
                    OutlinedButton.icon(
                      onPressed: _extractFromActiveDoc,
                      icon: const Icon(LucideIcons.sparkles, size: 14),
                      label: Text(isZh ? '从当前文档提取' : 'Current Doc'),
                    ),
                  OutlinedButton.icon(
                    onPressed: _createNew,
                    icon: const Icon(LucideIcons.plus, size: 14),
                    label: Text(isZh ? '新建预设' : 'New'),
                  ),
                ],
              ),
            ),
            if (_notice != null) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: t.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.circleAlert, size: 15, color: t.accent),
                      const SizedBox(width: 6),
                      Expanded(child: Text(_notice!, style: TextStyle(fontSize: 12, color: t.textPrimary))),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                itemCount: all.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, idx) {
                  final p = all[idx];
                  return ChoiceChip(
                    label: Text(p.name, style: const TextStyle(fontSize: 11.5)),
                    selected: p.id == _selectedId,
                    onSelected: (_) => _selectPreset(p),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                children: [
                  _buildPreviewTable(_draft, t),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: ValueKey('pname_$_selectedId'),
                          initialValue: _draft.name,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '预设名称' : 'Name',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (v) => _draft = _draft.copyWith(name: v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: isZh ? '复制' : 'Clone',
                        onPressed: () => c.duplicateTableStylePreset(_draft),
                        icon: const Icon(LucideIcons.copy, size: 16),
                      ),
                      if (!_draft.isBuiltin)
                        IconButton(
                          tooltip: isZh ? '删除' : 'Delete',
                          onPressed: () {
                            c.deleteTableStylePreset(_draft.id);
                            final remaining = c.allTableStylePresets;
                            if (remaining.isNotEmpty) _selectPreset(remaining.first);
                          },
                          icon: const Icon(LucideIcons.trash2, size: 16, color: Colors.red),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      FilterChip(
                        label: Text(isZh ? '跨页重复表头' : 'Repeat Header'),
                        selected: _draft.repeatHeaderRow,
                        onSelected: (v) => setState(() => _draft = _draft.copyWith(repeatHeaderRow: v)),
                      ),
                      FilterChip(
                        label: Text(isZh ? '禁止行断行' : 'Keep Row'),
                        selected: _draft.cantSplitRows,
                        onSelected: (v) => setState(() => _draft = _draft.copyWith(cantSplitRows: v)),
                      ),
                      FilterChip(
                        label: Text(isZh ? '表头加粗' : 'Bold Header'),
                        selected: _draft.headerBold,
                        onSelected: (v) => setState(() => _draft = _draft.copyWith(headerBold: v)),
                      ),
                      FilterChip(
                        label: Text(isZh ? '斑马纹' : 'Banded'),
                        selected: _draft.bandedRows,
                        onSelected: (v) => setState(() => _draft = _draft.copyWith(bandedRows: v)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isZh ? '边框设置 (1/8pt: 4=0.5pt, 12=1.5pt)' : 'Borders',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: t.textSecondary),
                  ),
                  const SizedBox(height: 6),
                  _buildBorderRow(isZh ? '上框线' : 'Top', _draft.borderTop,
                      (next) => setState(() => _draft = _draft.copyWith(borderTop: next))),
                  _buildBorderRow(
                      isZh ? '表头下线' : 'Hdr Bot',
                      _draft.headerBottomBorder ??
                          const TableBorderSpec(style: 'none', sizeEighthPt: 0, color: 'auto'),
                      (next) => setState(() => _draft = _draft.copyWith(headerBottomBorder: next))),
                  _buildBorderRow(isZh ? '下框线' : 'Bottom', _draft.borderBottom,
                      (next) => setState(() => _draft = _draft.copyWith(borderBottom: next))),
                  _buildBorderRow(isZh ? '左框线' : 'Left', _draft.borderLeft,
                      (next) => setState(() => _draft = _draft.copyWith(borderLeft: next))),
                  _buildBorderRow(isZh ? '右框线' : 'Right', _draft.borderRight,
                      (next) => setState(() => _draft = _draft.copyWith(borderRight: next))),
                  _buildBorderRow(isZh ? '内横线' : 'In H', _draft.borderInsideH,
                      (next) => setState(() => _draft = _draft.copyWith(borderInsideH: next))),
                  _buildBorderRow(isZh ? '内竖线' : 'In V', _draft.borderInsideV,
                      (next) => setState(() => _draft = _draft.copyWith(borderInsideV: next))),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: ValueKey('hfill_$_selectedId'),
                          initialValue: _draft.headerFillHex ?? '',
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '表头底纹 HEX' : 'Header Fill',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (v) => setState(
                            () => _draft = v.trim().isEmpty
                                ? _draft.copyWith(clearHeaderFillHex: true)
                                : _draft.copyWith(headerFillHex: v.trim()),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          key: ValueKey('bfill_$_selectedId'),
                          initialValue: _draft.bandedRowFillHex ?? '',
                          enabled: _draft.bandedRows,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '斑马纹 HEX' : 'Band Fill',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (v) => setState(
                            () => _draft = v.trim().isEmpty
                                ? _draft.copyWith(clearBandedRowFillHex: true)
                                : _draft.copyWith(bandedRowFillHex: v.trim()),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: ValueKey('bfont_$_selectedId'),
                          initialValue: _draft.bodyFontEastAsia ?? '',
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '正文中文字体' : 'Body CN Font',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (v) => _draft = _draft.copyWith(bodyFontEastAsia: v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          key: ValueKey('bsz_$_selectedId'),
                          initialValue: _draft.bodyFontSizeHalfPt != null
                              ? '${_draft.bodyFontSizeHalfPt! / 2}'
                              : '',
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: isZh ? '正文字号 (pt)' : 'Body Size (pt)',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (v) {
                            final pt = double.tryParse(v);
                            if (pt != null && pt > 0) {
                              _draft = _draft.copyWith(bodyFontSizeHalfPt: (pt * 2).round());
                            }
                          },
                        ),
                      ),
                    ],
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
                      child: Text(isZh ? '关闭' : 'Close'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: _saveDraft,
                      icon: const Icon(LucideIcons.check, size: 15),
                      label: Text(
                        _draft.isBuiltin
                            ? (isZh ? '另存为自定义预设' : 'Save Custom')
                            : (isZh ? '保存预设修改' : 'Save Preset'),
                      ),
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
