import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/tutorial_flow.dart';
import '../../i18n/dictionaries.dart';
import '../../state/app_controller.dart';
import '../../theme/arc_theme.dart';

class TrashModal extends StatefulWidget {
  const TrashModal({super.key, required this.controller, this.onClose});
  final AppController controller;
  final VoidCallback? onClose;

  @override
  State<TrashModal> createState() => _TrashModalState();
}

class _TrashModalState extends State<TrashModal> {
  String _query = '';
  String? _expandedId;

  Future<bool> _confirmPermanentDelete({
    required BuildContext context,
    required ArcStrings d,
    required String message,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(d.confirmDeleteBtn),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(d.cancelBtn),
          ),
          FilledButton(
            key: const Key('arc_trash_confirm_delete_btn'),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(d.confirmDeleteBtn),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final c = widget.controller;
    final d = ArcStrings.of(c.settings.locale);

    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final allTrashed = c.trashedDocuments;
        final items = allTrashed.where((doc) {
          if (_query.trim().isEmpty) return true;
          final q = _query.trim().toLowerCase();
          return doc.title.toLowerCase().contains(q) ||
              doc.markdownText.toLowerCase().contains(q);
        }).toList();

        return ArcSurface(
          key: c.tourTargets.keyFor(TutorialTargetId.trashModal),
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.78,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 10, 6),
                  child: Row(
                    children: [
                      Icon(LucideIcons.trash2, size: 18, color: t.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              d.trashTitle,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: t.textPrimary,
                              ),
                            ),
                            Text(
                              d.trashPermanentLong,
                              style: TextStyle(
                                fontSize: 11,
                                color: t.accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (allTrashed.isNotEmpty)
                        TextButton.icon(
                          key: const Key('arc_trash_empty_all_btn'),
                          onPressed: () async {
                            final ok = await _confirmPermanentDelete(
                              context: context,
                              d: d,
                              message: d.confirmEmptyTrash(allTrashed.length),
                            );
                            if (!ok || !mounted) return;
                            setState(() => _expandedId = null);
                            c.emptyTrash();
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.red.shade600,
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(LucideIcons.trash2, size: 14),
                          label: Text(
                            d.emptyTrashBtn,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      IconButton(
                        onPressed: () =>
                            (widget.onClose ?? () => Navigator.of(context).pop())(),
                        icon: Icon(
                          LucideIcons.x,
                          size: 18,
                          color: t.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: t.accentSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          d.trashNotice,
                          style: TextStyle(fontSize: 11.5, color: t.textPrimary),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        onChanged: (v) => setState(() => _query = v),
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(LucideIcons.search, size: 15),
                          hintText: d.trashSearchPlaceholder,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  d.trashEmptyTitle,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: t.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  d.trashEmptyDesc,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: t.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(14),
                          itemCount: items.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, idx) {
                            final doc = items[idx];
                            final expanded = _expandedId == doc.id;
                            return ArcCardSurface(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    doc.title,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                      color: t.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      TextButton(
                                        onPressed: () => setState(() =>
                                            _expandedId =
                                                expanded ? null : doc.id),
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        child: Text(
                                          expanded ? '收起' : '预览',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      FilledButton(
                                        onPressed: () {
                                          c.restoreFromTrash(doc.id);
                                          (widget.onClose ??
                                              () => Navigator.of(context)
                                                  .pop())();
                                        },
                                        style: FilledButton.styleFrom(
                                          backgroundColor: t.accent,
                                          foregroundColor: t.accentText,
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        child: Text(
                                          d.restoreBtn,
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        key: Key('arc_trash_delete_${doc.id}'),
                                        onPressed: () async {
                                          final ok =
                                              await _confirmPermanentDelete(
                                            context: context,
                                            d: d,
                                            message: d
                                                .confirmDeleteSingle(doc.title),
                                          );
                                          if (!ok || !mounted) return;
                                          if (_expandedId == doc.id) {
                                            setState(() => _expandedId = null);
                                          }
                                          c.permanentlyDeleteFromTrash(doc.id);
                                        },
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.red.shade600,
                                          side: BorderSide(
                                            color: Colors.red.shade300,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        icon: const Icon(
                                          LucideIcons.trash2,
                                          size: 13,
                                        ),
                                        label: Text(
                                          d.permanentDeleteBtn,
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (expanded) ...[
                                    const Divider(),
                                    Text(
                                      doc.markdownText.isEmpty
                                          ? '（空）'
                                          : doc.markdownText,
                                      maxLines: 8,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: t.textSecondary,
                                      ),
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
      },
    );
  }
}
