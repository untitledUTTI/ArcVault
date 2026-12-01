import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../state/app_controller.dart';
import '../../theme/arc_theme.dart';

class PostExportChecklistModal extends StatefulWidget {
  const PostExportChecklistModal({
    super.key,
    required this.controller,
    this.exportedFileName,
    this.onClose,
  });

  final AppController controller;
  final String? exportedFileName;
  final VoidCallback? onClose;

  @override
  State<PostExportChecklistModal> createState() =>
      _PostExportChecklistModalState();
}

class _PostExportChecklistModalState extends State<PostExportChecklistModal> {
  static const _items = <({int id, String zh, String en})>[
    (
      id: 1,
      zh: '检查长引用',
      en: 'Check long quotations',
    ),
    (
      id: 2,
      zh: '检查参考文献',
      en: 'Check references / bibliography',
    ),
    (
      id: 3,
      zh: '检查单双引号是否与手动打出来的一致',
      en: 'Check whether single and double quotation marks match manually typed ones',
    ),
    (
      id: 4,
      zh: '检查全文中所有的书籍名或其他需要斜体（或书名号）的字段是否显示为斜体（或书名号）',
      en: 'Check whether all book titles or other fields requiring italics (or Chinese title marks) throughout the document are formatted properly',
    ),
    (
      id: 5,
      zh: '如果有表格或图片的也要检查一下',
      en: 'Check tables and figures/images if present',
    ),
    (
      id: 6,
      zh: '从头到尾再检查一遍，然后手动更新目录',
      en: 'Review the entire document from start to finish, then manually update the Table of Contents',
    ),
  ];

  final Map<int, bool> _checked = {};

  void _close() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final isZh = widget.controller.settings.locale.isZh;
    final checkedCount = _items.where((it) => _checked[it.id] == true).length;
    final allChecked = checkedCount == _items.length;

    return ArcSurface(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.clipboardCheck, size: 18, color: t.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isZh
                          ? '导出完成 · 校对清单'
                          : 'Export Complete · Proofreading Checklist',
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
              if (widget.exportedFileName != null &&
                  widget.exportedFileName!.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: t.bgSubtle.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: t.borderSubtle),
                  ),
                  child: Text(
                    isZh
                        ? '已导出文件：${widget.exportedFileName}'
                        : 'Exported file: ${widget.exportedFileName}',
                    style: TextStyle(fontSize: 12, color: t.textSecondary),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                isZh
                    ? '由于软件限制，在导出后请您务必再次校对/修改以下内容：'
                    : 'Due to software limitations, please carefully proofread / modify the following items after export:',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: t.textPrimary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    final isDone = _checked[item.id] == true;
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _checked[item.id] = !isDone),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: isDone
                              ? t.accent.withValues(alpha: 0.1)
                              : t.bgSubtle.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDone ? t.accent : t.borderSubtle,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: Checkbox(
                                value: isDone,
                                activeColor: t.accent,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                onChanged: (v) => setState(
                                    () => _checked[item.id] = v ?? false),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '${item.id}. ${isZh ? item.zh : item.en}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.45,
                                    color:
                                        isDone ? t.textMuted : t.textPrimary,
                                    decoration: isDone
                                        ? TextDecoration.lineThrough
                                        : TextDecoration.none,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isZh
                          ? '每项核对完后您可以在序号前打勾备忘，也可以直接跳过'
                          : 'Check off each item above as you verify it, or skip directly.',
                      style: TextStyle(fontSize: 11.5, color: t.textMuted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isZh
                        ? '$checkedCount / ${_items.length}'
                        : '$checkedCount / ${_items.length}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: t.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: _close,
                    icon: const Icon(LucideIcons.skipForward, size: 14),
                    label: Text(isZh ? '跳过' : 'Skip'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _close,
                    icon: const Icon(LucideIcons.check, size: 14),
                    label: Text(
                      allChecked
                          ? (isZh ? '全部核对完成' : 'All Checked')
                          : (isZh ? '完成' : 'Done'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
