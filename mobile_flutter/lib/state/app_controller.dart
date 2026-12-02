import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../core/academic_engines.dart';
import '../core/cas_store.dart';
import '../core/command_history.dart';
import '../core/demo_seed.dart';
import '../core/device_layout.dart';
import '../core/diff_engine.dart';
import '../core/document_layout_engine.dart';
import '../core/export_template_engine.dart';
import '../core/export_typography.dart';
import '../core/quick_format.dart';
import '../core/export_work_titles.dart';
import '../core/haptics_service.dart';
import '../core/office_parser.dart';
import '../core/ooxml_engine.dart';
import '../core/table_quote_engine.dart';
import '../core/tutorial_flow.dart';
import '../core/vault_crypto.dart';
import '../core/workspace_storage.dart';
import '../models/archive_models.dart';
import '../theme/arc_theme.dart';

class AppController extends ChangeNotifier {
  AppController() {
    _spaces = DemoSeed.defaultSpaces;
    _init();
  }

  static const _shareChannel = MethodChannel('com.arcvault.mobile/share_intake');
  static const _displayChannel = MethodChannel('com.arcvault.mobile/display_metrics');

  late final List<Space> _spaces;
  CasObjectStore _cas = CasObjectStore();
  final CommandHistory _history = CommandHistory();
  final List<ArchiveDocument> _documents = [];
  final List<Branch> _branches = [];
  final List<Snapshot> _snapshots = [];
  final List<DeletedDarling> _darlings = [];
  final List<MotivationAttachment> _motivations = [];
  final List<LinkedAsset> _linkedAssets = [];
  final List<WritingActivityDay> _writingActivity = [];
  final List<ExportTemplate> _exportTemplates = [];
  final List<TableStylePreset> _tableStylePresets = [];
  LongQuoteConfig _longQuoteConfig = TableQuoteEngine.defaultLongQuoteConfig;
  final List<SyncConflictItem> _syncConflicts = [];
  final List<SyncOpLogEntry> _syncOplog = [];

  AppSettingsModel _settings = const AppSettingsModel();
  String _activeSpaceId = 'sp_paper';
  String? _activeDocId;
  bool _splitPreview = false;
  bool _vaultUnlocked = true;
  String? _vaultPasscode;
  String? _vaultPassHash;

  String _resolvedVaultDir = '';
  String _resolvedBackupDir = '';
  String? _lastBackupAt;
  bool _ready = false;
  String? _toastMessage;
  Timer? _toastTimer;
  Timer? _autosaveTimer;

  TutorialMode? _tutorialMode;
  final TutorialTargetRegistry tourTargets = TutorialTargetRegistry();
  String? _selectedAnnotationId;
  int? _locateOffset;
  int _locateNonce = 0;
  final Map<String, EditorFormat> _dirtyFormatSource = {};
  Timer? _formatSyncTimer;
  String? _pendingShareTitle;
  String? _pendingShareText;

  // Getters
  bool get isReady => _ready;
  List<Space> get spaces => _spaces;
  AppSettingsModel get settings => _settings;
  ArcThemeTokens get themeTokens => ArcThemeTokens.fromSettings(_settings);
  String get activeSpaceId => _activeSpaceId;
  Space get activeSpace =>
      _spaces.firstWhere((s) => s.id == _activeSpaceId, orElse: () => _spaces.first);
  List<ArchiveDocument> get allDocuments => List.unmodifiable(_documents);
  List<ArchiveDocument> get activeSpaceDocuments => _documents
      .where((d) => !d.isTrashed && d.spaceId == _activeSpaceId)
      .toList();
  List<ArchiveDocument> get trashedDocuments =>
      _documents.where((d) => d.isTrashed).toList();
  ArchiveDocument? get activeDoc {
    if (_activeDocId == null) return null;
    for (final d in _documents) {
      if (d.id == _activeDocId && !d.isTrashed) return d;
    }
    return null;
  }

  List<Branch> branchesForDoc(String docId) =>
      _branches.where((b) => b.documentId == docId).toList();
  List<Snapshot> snapshotsForDoc(String docId) =>
      _snapshots.where((s) => s.documentId == docId).toList();
  List<DeletedDarling> darlingsForDoc(String docId) =>
      _darlings.where((d) => d.documentId == docId).toList();
  List<MotivationAttachment> motivationsForDoc(String docId) =>
      _motivations.where((m) => m.documentId == docId).toList();
  List<LinkedAsset> assetsForDoc(String docId) =>
      _linkedAssets.where((a) => a.documentId == docId).toList();
  List<WritingActivityDay> get writingActivity => List.unmodifiable(_writingActivity);
  List<ExportTemplate> get exportTemplates => List.unmodifiable(_exportTemplates);
  List<ExportTemplate> get allLatexTemplates => [
        ..._exportTemplates.where((t) => t.kind == 'latex'),
        ...ExportTemplateEngine.builtinLatexTemplates
            .where((b) => !_exportTemplates.any((t) => t.id == b.id)),
      ];
  List<ExportTemplate> get wordExportTemplates =>
      _exportTemplates.where((t) => t.kind == 'word').toList();
  List<TableStylePreset> get tableStylePresets => List.unmodifiable(_tableStylePresets);
  List<TableStylePreset> get allTableStylePresets =>
      TableQuoteEngine.getAllTableStylePresets(_tableStylePresets);
  LongQuoteConfig get longQuoteConfig => _longQuoteConfig;
  List<SyncConflictItem> get syncConflicts => List.unmodifiable(_syncConflicts);
  List<SyncOpLogEntry> get syncOplog => List.unmodifiable(_syncOplog);

  CasObjectStore get cas => _cas;
  bool get splitPreview => _splitPreview;
  bool get vaultUnlocked => _vaultUnlocked;
  bool get hasVaultPasscode => _vaultPassHash != null;
  String get resolvedVaultDir => _resolvedVaultDir;
  String get resolvedBackupDir => _resolvedBackupDir;
  String? get lastBackupAt => _lastBackupAt;
  String? get toastMessage => _toastMessage;
  TutorialMode? get tutorialMode => _tutorialMode;
  String? get selectedAnnotationId => _selectedAnnotationId;
  int? get locateOffset => _locateOffset;
  int get locateNonce => _locateNonce;
  String? get pendingShareTitle => _pendingShareTitle;
  String? get pendingShareText => _pendingShareText;

  bool get canUndo => _history.canUndo;
  bool get canRedo => _history.canRedo;
  String? get undoLabel => _history.undoLabel;
  String? get redoLabel => _history.redoLabel;

  AiPrivacyPolicy get effectiveAiPolicy {
    final doc = activeDoc;
    return AiGateway.resolveEffectivePolicy(
      activeSpace.aiPolicy,
      docOverride: doc?.aiPolicyOverride,
      isVaultSpace: activeSpace.kind == SpaceKind.vault,
    );
  }

  Future<void> _init() async {
    _settings = await WorkspaceStorage.loadSettings();
    final mergedSkills = SkillRegistry.resolveMerged(_settings.skills);
    _settings = _settings.copyWith(skills: mergedSkills);

    await _refreshStoragePaths();

    final restored = await WorkspaceStorage.loadWorkspaceBackup(_settings);
    if (restored != null && restored.documents.isNotEmpty) {
      _cas = CasObjectStore(restored.casObjects);
      _documents
        ..clear()
        ..addAll(restored.documents);
      _branches
        ..clear()
        ..addAll(restored.branches);
      _snapshots
        ..clear()
        ..addAll(restored.snapshots);
      _darlings
        ..clear()
        ..addAll(restored.darlings);
      _motivations
        ..clear()
        ..addAll(restored.motivations);
      _linkedAssets
        ..clear()
        ..addAll(restored.linkedAssets);
      _writingActivity
        ..clear()
        ..addAll(restored.writingActivity);
      _exportTemplates
        ..clear()
        ..addAll(restored.exportTemplates);
      _tableStylePresets
        ..clear()
        ..addAll(restored.tableStylePresets);
      if (restored.longQuoteConfig != null) {
        _longQuoteConfig = restored.longQuoteConfig!;
      }
      _activeSpaceId = restored.activeSpaceId;
      _activeDocId = restored.activeDocId;
      _lastBackupAt = restored.savedAt;
    } else {
      final seeded = DemoSeed.createInitialWorkspace();
      _cas = seeded.cas;
      _documents.addAll(seeded.documents);
      _branches.addAll(seeded.branches);
      _snapshots.addAll(seeded.snapshots);
      _darlings.addAll(seeded.darlings);
      _motivations.addAll(seeded.motivations);
      _linkedAssets.addAll(seeded.linkedAssets);
      _writingActivity.addAll(seeded.writingActivity);
      _activeDocId = seeded.documents.first.id;
    }

    final done = await WorkspaceStorage.hasCompletedOnboarding();
    _tutorialMode = done ? null : TutorialMode.firstRun;

    _setupShareListener();
    _ready = true;
    notifyListeners();
  }

  Future<void> _refreshStoragePaths() async {
    try {
      final paths = await WorkspaceStorage.resolveEffectivePaths(_settings);
      await WorkspaceStorage.ensureDirectories(paths);
      _resolvedVaultDir = paths.vaultDir;
      _resolvedBackupDir = paths.backupDir;
    } catch (_) {
      _resolvedVaultDir = 'App Sandbox / ArcVault_Vault';
      _resolvedBackupDir = 'App Sandbox / ArcVault_Backups';
    }
  }

  void _setupShareListener() {
    _shareChannel.setMethodCallHandler((call) async {
      if (call.method == 'onShareReceived' && call.arguments is Map) {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        _pendingShareTitle = args['title']?.toString();
        _pendingShareText = args['text']?.toString();
        notifyListeners();
      }
    });
    _shareChannel.invokeMapMethod<String, dynamic>('consumeInitialShare').then((payload) {
      if (payload != null) {
        _pendingShareTitle = payload['title']?.toString();
        _pendingShareText = payload['text']?.toString();
        notifyListeners();
      }
    }).catchError((_) {});

    _setupDisplayCornerListener();
  }

  void _setupDisplayCornerListener() {
    _displayChannel.setMethodCallHandler((call) async {
      if (call.method == 'onCornerRadiiChanged' && call.arguments is Map) {
        final next = DisplayCornerRadii.fromMap(
          Map<Object?, Object?>.from(call.arguments as Map),
        );
        DisplayCornerMetricsStore.instance.update(next);
        notifyListeners();
      }
    });
    _displayChannel.invokeMapMethod<Object?, Object?>('getDisplayCornerRadii').then((raw) {
      if (raw != null) {
        DisplayCornerMetricsStore.instance.update(DisplayCornerRadii.fromMap(raw));
        notifyListeners();
      }
    }).catchError((_) {});
  }

  void clearPendingShare() {
    _pendingShareTitle = null;
    _pendingShareText = null;
    notifyListeners();
  }

  void triggerHaptic(HapticPattern pattern) {
    HapticsService.trigger(pattern, _settings.haptics);
  }

  void showToast(String msg) {
    _toastMessage = msg;
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(seconds: 3), () {
      _toastMessage = null;
      notifyListeners();
    });
    notifyListeners();
  }

  Future<void> updateSettings(AppSettingsModel next) async {
    _settings = next;
    notifyListeners();
    await WorkspaceStorage.saveSettings(next);
    await _refreshStoragePaths();
  }

  Future<void> updatePhrasebankCapsulePosition(double normX, double normY) async {
    final clampedX = normX.clamp(0.0, 1.0);
    final clampedY = normY.clamp(0.0, 1.0);
    final current = _settings.phrasebank;
    if (current.capsuleNormX == clampedX && current.capsuleNormY == clampedY) {
      return;
    }
    _settings = _settings.copyWith(
      phrasebank: current.copyWith(
        capsuleNormX: clampedX,
        capsuleNormY: clampedY,
      ),
    );
    notifyListeners();
    await WorkspaceStorage.saveSettings(_settings);
  }

  Future<void> setCustomDirectories({String? vaultDir, String? backupDir}) async {
    final next = _settings.copyWith(
      customVaultDir: vaultDir ?? _settings.customVaultDir,
      customBackupDir: backupDir ?? _settings.customBackupDir,
    );
    await updateSettings(next);
    await runManualBackup();
    showToast(_settings.locale.isZh ? '已更新缓存与备份目录' : 'Updated vault & backup directories');
  }

  Future<void> pickCustomDirectory({required bool forBackup}) async {
    final picked = await FilePicker.platform.getDirectoryPath();
    if (picked == null || picked.isEmpty) return;
    if (forBackup) {
      await setCustomDirectories(backupDir: picked);
    } else {
      await setCustomDirectories(vaultDir: picked);
    }
  }

  Future<String?> pickLocalModelFile() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.any);
    if (res == null || res.files.isEmpty) return null;
    final file = res.files.first;
    final path = (file.path ?? '').trim().isNotEmpty ? file.path!.trim() : file.name.trim();
    if (path.isEmpty) return null;
    final fileName = file.name.trim();
    final shouldFillModel = _settings.aiModel.trim().isEmpty || _settings.aiModel == 'local-model';
    await updateSettings(_settings.copyWith(
      aiLocalModelPath: path,
      aiModel: shouldFillModel && fileName.isNotEmpty ? fileName : _settings.aiModel,
    ));
    showToast(_settings.locale.isZh ? '已设置本地模型路径' : 'Local model path updated');
    return path;
  }

  Future<String?> pickLocalModelDirectory() async {
    final picked = await FilePicker.platform.getDirectoryPath();
    if (picked == null || picked.trim().isEmpty) return null;
    final path = picked.trim();
    await updateSettings(_settings.copyWith(aiLocalModelPath: path));
    showToast(_settings.locale.isZh ? '已设置本地模型目录' : 'Local model directory updated');
    return path;
  }

  void selectSpace(String spaceId) {
    _activeSpaceId = spaceId;
    final docs = activeSpaceDocuments;
    if (docs.isNotEmpty && !docs.any((d) => d.id == _activeDocId)) {
      _activeDocId = docs.first.id;
    } else if (docs.isEmpty) {
      _activeDocId = null;
    }
    _history.clear();
    _selectedAnnotationId = null;
    triggerHaptic(HapticPattern.selection);
    notifyListeners();
  }

  void selectDocument(String docId) {
    _activeDocId = docId;
    _history.clear();
    _selectedAnnotationId = null;
    triggerHaptic(HapticPattern.selection);
    notifyListeners();
  }

  void selectAnnotation(String? id) {
    _selectedAnnotationId = id;
    notifyListeners();
  }

  void locateAnnotation(AnnotationItem ann) {
    _selectedAnnotationId = ann.id;
    _locateOffset = ann.anchorStart;
    _locateNonce++;
    notifyListeners();
  }

  void locateOffsetInEditor(int offset) {
    _locateOffset = offset < 0 ? 0 : offset;
    _locateNonce++;
    notifyListeners();
  }

  ArchiveDocument _syncDocFormatsIfDirty(ArchiveDocument doc) {
    final sourceFmt = _dirtyFormatSource.remove(doc.id);
    if (sourceFmt == null) return doc;
    if (sourceFmt == EditorFormat.markdown) {
      final nextTex = OoxmlEngine.markdownToLatex(doc.markdownText);
      return nextTex == doc.latexText ? doc : doc.copyWith(latexText: nextTex);
    }
    final nextMd = OoxmlEngine.latexToMarkdown(doc.latexText);
    return nextMd == doc.markdownText ? doc : doc.copyWith(markdownText: nextMd);
  }

  void _flushDirtyFormatSyncs({bool notify = true}) {
    _formatSyncTimer?.cancel();
    _formatSyncTimer = null;
    if (_dirtyFormatSource.isEmpty) return;
    var changed = false;
    for (var i = 0; i < _documents.length; i++) {
      final d = _documents[i];
      if (_dirtyFormatSource.containsKey(d.id)) {
        final synced = _syncDocFormatsIfDirty(d);
        if (!identical(synced, d)) {
          _documents[i] = synced;
          changed = true;
        }
      }
    }
    if (changed && notify) {
      notifyListeners();
    }
  }

  void _scheduleDeferredFormatSync(String docId, EditorFormat sourceFmt) {
    _dirtyFormatSource[docId] = sourceFmt;
    _formatSyncTimer?.cancel();
    final delayMs = (_splitPreview && sourceFmt == EditorFormat.latex) ? 350 : 1200;
    _formatSyncTimer = Timer(Duration(milliseconds: delayMs), () {
      _flushDirtyFormatSyncs();
    });
  }

  void toggleSplitPreview() {
    _splitPreview = !_splitPreview;
    if (_splitPreview && activeDoc != null && _dirtyFormatSource.containsKey(activeDoc!.id)) {
      _flushDirtyFormatSyncs(notify: false);
    }
    triggerHaptic(HapticPattern.selection);
    notifyListeners();
  }

  void toggleActiveFormat() {
    final doc = activeDoc;
    if (doc == null) return;
    _history.breakMergeChain();
    final synced = _syncDocFormatsIfDirty(doc);
    final nextFmt =
        synced.activeFormat == EditorFormat.markdown ? EditorFormat.latex : EditorFormat.markdown;
    final syncedText = OoxmlEngine.syncFormatText(synced.activeText, synced.activeFormat, nextFmt);
    final updated = synced.copyWith(
      activeFormat: nextFmt,
      markdownText: nextFmt == EditorFormat.markdown ? syncedText : synced.markdownText,
      latexText: nextFmt == EditorFormat.latex ? syncedText : synced.latexText,
      updatedAt: DateTime.now().toIso8601String(),
    );
    _replaceDocument(updated);
    triggerHaptic(HapticPattern.selection);
  }

  void updateActiveDocumentText(String nextText, {String historyLabel = '正文编辑'}) {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return;
    final prevText = doc.activeText;
    if (prevText == nextText) return;

    final before = DocEditableState(
      markdownText: doc.markdownText,
      latexText: doc.latexText,
      annotations: doc.annotations,
      activeFormat: doc.activeFormat,
    );

    final nextAnnotations = adjustAnchorsForTextEdit(
      annotations: doc.annotations,
      oldText: prevText,
      newText: nextText,
    );

    final nextMd = doc.activeFormat == EditorFormat.markdown ? nextText : doc.markdownText;
    final nextTex = doc.activeFormat == EditorFormat.latex ? nextText : doc.latexText;

    final after = DocEditableState(
      markdownText: nextMd,
      latexText: nextTex,
      annotations: nextAnnotations,
      activeFormat: doc.activeFormat,
    );
    _history.push(
      historyLabel,
      before,
      after,
      mergeKey: historyLabel == '正文编辑' ? 'text-edit' : null,
      mergeWindowMs: 500,
      skipClone: true,
    );

    _replaceDocument(doc.copyWith(
      markdownText: nextMd,
      latexText: nextTex,
      annotations: nextAnnotations,
      updatedAt: DateTime.now().toIso8601String(),
    ));
    _scheduleDeferredFormatSync(doc.id, doc.activeFormat);
    _scheduleAutosave();
  }

  void Function(QuickFormatCommandId, QuickFormatOptions)? _quickFormatHandler;

  void registerQuickFormatHandler(
    void Function(QuickFormatCommandId, QuickFormatOptions) handler,
  ) {
    _quickFormatHandler = handler;
  }

  void unregisterQuickFormatHandler(
    void Function(QuickFormatCommandId, QuickFormatOptions) handler,
  ) {
    if (_quickFormatHandler == handler) {
      _quickFormatHandler = null;
    }
  }

  void applyQuickFormat(
    QuickFormatCommandId commandId, {
    QuickFormatOptions options = const QuickFormatOptions(),
  }) {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return;
    if (_quickFormatHandler != null) {
      _quickFormatHandler!(commandId, options);
      return;
    }
    final cur = doc.activeText;
    final res = applyQuickFormatEdit(
      cur,
      cur.length,
      cur.length,
      commandId,
      doc.activeFormat,
      options: options,
    );
    updateActiveDocumentText(res.text, historyLabel: '快捷格式');
  }

  void insertSnippet(String snippet) {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return;
    final cur = doc.activeText;
    final next = cur.endsWith('\n') || cur.isEmpty ? '$cur$snippet' : '$cur\n$snippet';
    updateActiveDocumentText(next, historyLabel: '插入学术片段');
  }

  void undo() {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return;
    _history.breakMergeChain();
    final state = _history.undo();
    if (state == null) return;
    _replaceDocument(doc.copyWith(
      markdownText: state.markdownText,
      latexText: state.latexText,
      annotations: state.annotations,
      activeFormat: state.activeFormat,
      updatedAt: DateTime.now().toIso8601String(),
    ));
    _scheduleDeferredFormatSync(doc.id, state.activeFormat);
    triggerHaptic(HapticPattern.light);
  }

  void redo() {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return;
    _history.breakMergeChain();
    final state = _history.redo();
    if (state == null) return;
    _replaceDocument(doc.copyWith(
      markdownText: state.markdownText,
      latexText: state.latexText,
      annotations: state.annotations,
      activeFormat: state.activeFormat,
      updatedAt: DateTime.now().toIso8601String(),
    ));
    _scheduleDeferredFormatSync(doc.id, state.activeFormat);
    triggerHaptic(HapticPattern.light);
  }

  void acceptRevision(String annId) => _applyRevisionAction(annId, accept: true);
  void rejectRevision(String annId) => _applyRevisionAction(annId, accept: false);

  void _applyRevisionAction(String annId, {required bool accept}) {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return;
    final ann = doc.annotations.where((a) => a.id == annId).firstOrNull;
    if (ann == null) return;

    final before = DocEditableState(
      markdownText: doc.markdownText,
      latexText: doc.latexText,
      annotations: doc.annotations,
      activeFormat: doc.activeFormat,
    );

    final replacement = accept
        ? (ann.revisionKind == RevisionKind.delete ? '' : (ann.suggestedText ?? ann.originalText))
        : (ann.revisionKind == RevisionKind.insert ? '' : ann.originalText);

    final res = applyAnnotationTextReplacement(
      text: doc.activeText,
      annotations: doc.annotations,
      targetAnnotationId: annId,
      replacement: replacement,
      nextStatus: accept ? AnnotationStatus.accepted : AnnotationStatus.rejected,
    );

    final nextMd = doc.activeFormat == EditorFormat.markdown ? res.text : doc.markdownText;
    final nextTex = doc.activeFormat == EditorFormat.latex ? res.text : doc.latexText;

    _history.push(
      accept ? '接受修订' : '拒绝修订',
      before,
      DocEditableState(
        markdownText: nextMd,
        latexText: nextTex,
        annotations: res.annotations,
        activeFormat: doc.activeFormat,
      ),
      skipClone: true,
    );

    _replaceDocument(doc.copyWith(
      markdownText: nextMd,
      latexText: nextTex,
      annotations: res.annotations,
      updatedAt: DateTime.now().toIso8601String(),
    ));
    _scheduleDeferredFormatSync(doc.id, doc.activeFormat);
    triggerHaptic(HapticPattern.success);
  }

  int batchAcceptRevisions({Set<String>? targetIds}) =>
      _applyBatchAction(BatchAnnotationAction.acceptRevisions, targetIds: targetIds);

  int batchRejectRevisions({Set<String>? targetIds}) =>
      _applyBatchAction(BatchAnnotationAction.rejectRevisions, targetIds: targetIds);

  int batchResolveComments({Set<String>? targetIds}) =>
      _applyBatchAction(BatchAnnotationAction.resolveComments, targetIds: targetIds);

  int _applyBatchAction(
    BatchAnnotationAction action, {
    Set<String>? targetIds,
  }) {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return 0;

    final res = applyBatchAnnotationAction(
      text: doc.activeText,
      annotations: doc.annotations,
      action: action,
      targetIds: targetIds,
    );
    if (res.affectedCount == 0) return 0;

    final before = DocEditableState(
      markdownText: doc.markdownText,
      latexText: doc.latexText,
      annotations: doc.annotations,
      activeFormat: doc.activeFormat,
    );

    final nextMd = doc.activeFormat == EditorFormat.markdown ? res.text : doc.markdownText;
    final nextTex = doc.activeFormat == EditorFormat.latex ? res.text : doc.latexText;

    final label = switch (action) {
      BatchAnnotationAction.acceptRevisions => '批量接受修订',
      BatchAnnotationAction.rejectRevisions => '批量拒绝修订',
      BatchAnnotationAction.resolveComments => '批量解决批注',
      BatchAnnotationAction.reopenComments => '批量重开批注',
    };

    _history.push(
      label,
      before,
      DocEditableState(
        markdownText: nextMd,
        latexText: nextTex,
        annotations: res.annotations,
        activeFormat: doc.activeFormat,
      ),
      skipClone: true,
    );

    _replaceDocument(doc.copyWith(
      markdownText: nextMd,
      latexText: nextTex,
      annotations: res.annotations,
      updatedAt: DateTime.now().toIso8601String(),
    ));
    if (action == BatchAnnotationAction.acceptRevisions ||
        action == BatchAnnotationAction.rejectRevisions) {
      _scheduleDeferredFormatSync(doc.id, doc.activeFormat);
    }
    _scheduleAutosave();
    triggerHaptic(HapticPattern.success);

    final isZh = _settings.locale.isZh;
    final msg = switch (action) {
      BatchAnnotationAction.acceptRevisions =>
        isZh ? '已批量接受 ${res.affectedCount} 条修订' : 'Accepted ${res.affectedCount} revisions',
      BatchAnnotationAction.rejectRevisions =>
        isZh ? '已批量拒绝 ${res.affectedCount} 条修订' : 'Rejected ${res.affectedCount} revisions',
      BatchAnnotationAction.resolveComments =>
        isZh ? '已批量解决 ${res.affectedCount} 条批注' : 'Resolved ${res.affectedCount} comments',
      BatchAnnotationAction.reopenComments =>
        isZh ? '已批量重开 ${res.affectedCount} 条批注' : 'Reopened ${res.affectedCount} comments',
    };
    showToast(msg);
    return res.affectedCount;
  }

  void applyAiRewriteToAnnotation(String annId, String rewrite) {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return;
    final before = DocEditableState(
      markdownText: doc.markdownText,
      latexText: doc.latexText,
      annotations: doc.annotations,
      activeFormat: doc.activeFormat,
    );
    final res = applyAnnotationTextReplacement(
      text: doc.activeText,
      annotations: doc.annotations,
      targetAnnotationId: annId,
      replacement: rewrite,
      nextStatus: AnnotationStatus.resolved,
    );
    final nextMd = doc.activeFormat == EditorFormat.markdown ? res.text : doc.markdownText;
    final nextTex = doc.activeFormat == EditorFormat.latex ? res.text : doc.latexText;
    _history.push(
      '应用 AI 改写',
      before,
      DocEditableState(
        markdownText: nextMd,
        latexText: nextTex,
        annotations: res.annotations,
        activeFormat: doc.activeFormat,
      ),
      skipClone: true,
    );
    _replaceDocument(doc.copyWith(
      markdownText: nextMd,
      latexText: nextTex,
      annotations: res.annotations,
      updatedAt: DateTime.now().toIso8601String(),
    ));
    _scheduleDeferredFormatSync(doc.id, doc.activeFormat);
    triggerHaptic(HapticPattern.success);
  }

  void commitAiInlineRevision({
    required int targetFrom,
    required int targetTo,
    required String replacementText,
    required List<String> matchedAnnotationIds,
  }) {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return;
    final activeText = doc.activeText;
    final safeFrom = targetFrom.clamp(0, activeText.length);
    final safeTo = targetTo.clamp(safeFrom, activeText.length);
    final nextText =
        activeText.substring(0, safeFrom) + replacementText + activeText.substring(safeTo);
    final matchedSet = matchedAnnotationIds.toSet();
    final adjustedAnns = adjustAnchorsForTextEdit(
      oldText: activeText,
      newText: nextText,
      annotations: doc.annotations,
    )
        .map((ann) {
          if (!matchedSet.contains(ann.id) || ann.status != AnnotationStatus.open) {
            return ann;
          }
          return ann.copyWith(
            status: ann.type == AnnotationType.revision
                ? AnnotationStatus.accepted
                : AnnotationStatus.resolved,
          );
        })
        .toList();

    final before = DocEditableState(
      markdownText: doc.markdownText,
      latexText: doc.latexText,
      annotations: doc.annotations,
      activeFormat: doc.activeFormat,
    );
    final nextMd = doc.activeFormat == EditorFormat.markdown ? nextText : doc.markdownText;
    final nextTex = doc.activeFormat == EditorFormat.latex ? nextText : doc.latexText;
    _history.push(
      'AI 智能修改替换',
      before,
      DocEditableState(
        markdownText: nextMd,
        latexText: nextTex,
        annotations: adjustedAnns,
        activeFormat: doc.activeFormat,
      ),
      skipClone: true,
    );
    _replaceDocument(doc.copyWith(
      markdownText: nextMd,
      latexText: nextTex,
      annotations: adjustedAnns,
      updatedAt: DateTime.now().toIso8601String(),
    ));
    _scheduleDeferredFormatSync(doc.id, doc.activeFormat);
    triggerHaptic(HapticPattern.success);
    showToast(_settings.locale.isZh
        ? '已应用 AI 智能修改并同步更新关联批注/修订'
        : 'Applied AI inline revision and updated linked annotations');
  }

  void toggleResolveComment(String annId) {
    final doc = activeDoc;
    if (doc == null) return;
    final nextAnns = doc.annotations
        .map((a) => a.id == annId
            ? a.copyWith(
                status: a.status == AnnotationStatus.resolved
                    ? AnnotationStatus.open
                    : AnnotationStatus.resolved,
              )
            : a)
        .toList();
    _replaceDocument(doc.copyWith(annotations: nextAnns));
    triggerHaptic(HapticPattern.selection);
  }

  void replyToComment(String annId, String text) {
    final doc = activeDoc;
    if (doc == null || text.trim().isEmpty) return;
    final nextAnns = doc.annotations.map((a) {
      if (a.id != annId) return a;
      final replies = [
        ...a.replies,
        AnnotationReply(
          id: 'rep_${const Uuid().v4().substring(0, 6)}',
          author: _settings.locale.isZh ? '我（移动端）' : 'Me (Mobile)',
          date: DateTime.now().toIso8601String(),
          text: text.trim(),
        ),
      ];
      return a.copyWith(replies: replies);
    }).toList();
    _replaceDocument(doc.copyWith(annotations: nextAnns));
    triggerHaptic(HapticPattern.light);
  }

  Future<void> saveMilestoneSnapshot({String? label, String? motivationNote}) async {
    _flushDirtyFormatSyncs(notify: false);
    final doc = activeDoc;
    if (doc == null) return;
    final docSnaps = snapshotsForDoc(doc.id).where((s) => s.branchId == doc.currentBranchId).toList();
    final latest = docSnaps.isNotEmpty ? docSnaps.last : null;
    final oldText = latest != null ? (_cas.get(latest.contentHash) ?? '') : '';

    final aiSummary = await AiGateway.generateSnapshotSummary(
      oldText: oldText,
      newText: doc.activeText,
      settings: _settings,
      policy: effectiveAiPolicy,
    );

    final res = createDocumentSnapshot(
      cas: _cas,
      doc: doc,
      latestSnapshot: latest,
      label: label?.trim().isNotEmpty == true ? label!.trim() : '里程碑 v${docSnaps.length + 1}',
      isMilestone: true,
      aiSummary: aiSummary.text,
      motivationNote: motivationNote,
    );

    if (res.snapshot != null) {
      _snapshots.add(res.snapshot!);
      final newDarlings = extractDeletedDarlings(
        documentId: doc.id,
        snapshotId: res.snapshot!.id,
        oldText: oldText,
        newText: doc.activeText,
      );
      _darlings.addAll(newDarlings);

      final bIdx = _branches.indexWhere((b) => b.id == doc.currentBranchId);
      if (bIdx >= 0) {
        _branches[bIdx] = _branches[bIdx].copyWith(headSnapshotId: res.snapshot!.id);
      }
      await runManualBackup();
      triggerHaptic(HapticPattern.success);
      showToast(_settings.locale.isZh
          ? '已保存里程碑快照「${res.snapshot!.label}」'
          : 'Saved milestone "${res.snapshot!.label}"');
    }
    notifyListeners();
  }

  void rollbackToSnapshot(Snapshot snap) {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return;
    final restoredText = _cas.get(snap.contentHash);
    if (restoredText == null) return;
    updateActiveDocumentText(restoredText, historyLabel: '回滚至 ${snap.label}');
    showToast(_settings.locale.isZh ? '已回滚至「${snap.label}」' : 'Restored "${snap.label}"');
  }

  void createBranch(String name) {
    final doc = activeDoc;
    if (doc == null || name.trim().isEmpty) return;
    final docSnaps = snapshotsForDoc(doc.id);
    final headId = docSnaps.isNotEmpty ? docSnaps.last.id : null;
    final branch = Branch(
      id: 'br_${const Uuid().v4().substring(0, 8)}',
      documentId: doc.id,
      name: name.trim(),
      isMain: false,
      createdAt: DateTime.now().toIso8601String(),
      headSnapshotId: headId,
    );
    _branches.add(branch);
    _replaceDocument(doc.copyWith(currentBranchId: branch.id));
    triggerHaptic(HapticPattern.success);
    showToast(_settings.locale.isZh ? '已切换至新分支：${branch.name}' : 'Created branch ${branch.name}');
  }

  void switchBranch(String branchId) {
    final doc = activeDoc;
    if (doc == null) return;
    final branch = _branches.where((b) => b.id == branchId).firstOrNull;
    if (branch == null) return;
    String nextMd = doc.markdownText;
    if (branch.headSnapshotId != null) {
      final head = _snapshots.where((s) => s.id == branch.headSnapshotId).firstOrNull;
      if (head != null) {
        nextMd = _cas.get(head.markdownHash) ?? nextMd;
      }
    }
    _replaceDocument(doc.copyWith(
      currentBranchId: branchId,
      markdownText: nextMd,
      latexText: OoxmlEngine.markdownToLatex(nextMd),
    ));
    triggerHaptic(HapticPattern.selection);
  }

  void toggleSealActiveDoc() {
    _flushDirtyFormatSyncs(notify: false);
    final doc = activeDoc;
    if (doc == null) return;
    if (doc.isSealed) {
      _replaceDocument(doc.copyWith(isSealed: false, clearSealedHash: true, clearSealedAt: true));
      showToast(_settings.locale.isZh ? '已解除只读封存锁定' : 'Document unsealed');
    } else {
      final hash = VaultCrypto.sha256Hex(doc.markdownText);
      _replaceDocument(doc.copyWith(
        isSealed: true,
        sealedHash: hash,
        sealedAt: DateTime.now().toIso8601String(),
      ));
      showToast(_settings.locale.isZh ? '已开启只读封存锁定（SHA-256 指纹已生成）' : 'Document sealed');
    }
    triggerHaptic(HapticPattern.medium);
  }

  void cycleActiveDocAiPolicy() {
    final doc = activeDoc;
    if (doc == null) return;
    const order = [
      AiPrivacyPolicy.cloudOrLocal,
      AiPrivacyPolicy.localOnly,
      AiPrivacyPolicy.disabled,
    ];
    final cur = effectiveAiPolicy;
    var next = order[(order.indexOf(cur) + 1) % order.length];
    if (activeSpace.kind == SpaceKind.vault && next == AiPrivacyPolicy.cloudOrLocal) {
      next = AiPrivacyPolicy.localOnly;
    }
    _replaceDocument(doc.copyWith(aiPolicyOverride: next));
    triggerHaptic(HapticPattern.selection);
  }

  void createBlankDocument() {
    final id = 'doc_${const Uuid().v4().substring(0, 8)}';
    final brId = 'br_main_$id';
    final now = DateTime.now().toIso8601String();
    final title = _settings.locale.isZh ? '未命名文档' : 'Untitled Document';
    final md = '# $title\n\n';
    final doc = ArchiveDocument(
      id: id,
      spaceId: _activeSpaceId,
      title: title,
      sourceExt: '.md',
      sourceFileName: '$title.md',
      backupFormat: _settings.defaultBackupFormat,
      activeFormat: EditorFormat.markdown,
      markdownText: md,
      latexText: OoxmlEngine.markdownToLatex(md),
      coverRule: CoverRule(documentId: id, coverEndBlockIndex: 0, remember: false, coverBlockCount: 0),
      updatedAt: now,
      createdAt: now,
      currentBranchId: brId,
    );
    _documents.insert(0, doc);
    _branches.add(Branch(id: brId, documentId: id, name: '主线', isMain: true, createdAt: now));
    _activeDocId = id;
    _scheduleAutosave();
    notifyListeners();
  }

  void importSamplePaperDocx() {
    final bytes = OoxmlEngine.buildSamplePaperDocx();
    final bundle = OoxmlEngine.parseDocxBytes(bytes);
    final extracted = OoxmlEngine.extractBodyWithCoverIndex(
      bundle,
      bundle.detectedCoverEndIndex,
      EditorFormat.markdown,
    );
    final id = 'doc_sample_${const Uuid().v4().substring(0, 6)}';
    final now = DateTime.now().toIso8601String();
    final doc = ArchiveDocument(
      id: id,
      spaceId: 'sp_paper',
      title: '硕士论文示例（含封面与导师批注）',
      sourceExt: '.docx',
      sourceFileName: '硕士论文_示例.docx',
      backupFormat: BackupFormat.both,
      activeFormat: EditorFormat.markdown,
      markdownText: extracted.text,
      latexText: OoxmlEngine.markdownToLatex(extracted.text),
      annotations: extracted.annotations,
      baseDocxBase64: base64Encode(bytes),
      coverXmlNodes: extracted.coverXmlNodes,
      coverRule: CoverRule(
        documentId: id,
        coverEndBlockIndex: bundle.detectedCoverEndIndex,
        remember: true,
        coverBlockCount: extracted.coverBlockCount,
      ),
      citationsSidecar: extracted.citationsSidecar,
      sectionBreaksSidecar: extracted.sectionBreaksSidecar,
      layoutSidecar: extracted.layoutSidecar,
      mediaAssets: extracted.mediaAssets,
      updatedAt: now,
      createdAt: now,
      currentBranchId: 'br_main_$id',
      tags: const ['示例论文'],
    );
    _documents.insert(0, doc);
    _activeSpaceId = 'sp_paper';
    _activeDocId = id;
    _scheduleAutosave();
    showToast(_settings.locale.isZh ? '已生成并导入示例论文 .docx' : 'Imported sample thesis .docx');
    notifyListeners();
  }

  Future<ParsedDocxBundle?> importFileFromPicker() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['docx', 'doc', 'md', 'tex', 'txt', 'pptx', 'xlsx', 'pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) return null;
    final name = file.name;
    final lower = name.toLowerCase();
    final stem = name.replaceAll(RegExp(r'\.[^.]+$'), '');
    final id = 'doc_imp_${const Uuid().v4().substring(0, 8)}';
    final now = DateTime.now().toIso8601String();

    if (lower.endsWith('.doc') &&
        !(bytes.length >= 4 &&
            bytes[0] == 0x50 &&
            bytes[1] == 0x4B &&
            bytes[2] == 0x03 &&
            bytes[3] == 0x04)) {
      showToast(
        _settings.locale.isZh
            ? '移动端暂不支持直接无损解析旧版 .doc，请先在 WPS 或 Microsoft Word 中「另存为 .docx」后再导入'
            : 'Legacy .doc cannot be converted directly on mobile. Please Save As .docx in Word/WPS first.',
      );
      return null;
    }

    if (lower.endsWith('.docx') || lower.endsWith('.doc')) {
      final bundle = OoxmlEngine.parseDocxBytes(bytes);
      final extracted = OoxmlEngine.extractBodyWithCoverIndex(
        bundle,
        bundle.detectedCoverEndIndex,
        EditorFormat.markdown,
      );
      final doc = ArchiveDocument(
        id: id,
        spaceId: _activeSpaceId,
        title: stem,
        sourceExt: '.docx',
        sourceFileName: name,
        backupFormat: BackupFormat.both,
        activeFormat: EditorFormat.markdown,
        markdownText: extracted.text,
        latexText: OoxmlEngine.markdownToLatex(extracted.text),
        annotations: extracted.annotations,
        baseDocxBase64: base64Encode(bytes),
        coverXmlNodes: extracted.coverXmlNodes,
        coverRule: CoverRule(
          documentId: id,
          coverEndBlockIndex: bundle.detectedCoverEndIndex,
          remember: true,
          coverBlockCount: extracted.coverBlockCount,
        ),
        citationsSidecar: extracted.citationsSidecar,
        sectionBreaksSidecar: extracted.sectionBreaksSidecar,
        layoutSidecar: extracted.layoutSidecar,
        mediaAssets: extracted.mediaAssets,
        docCoreProperties: extracted.coreProperties,
        updatedAt: now,
        createdAt: now,
        currentBranchId: 'br_main_$id',
      );
      _documents.insert(0, doc);
      _activeDocId = id;
      _scheduleAutosave();
      notifyListeners();
      return bundle;
    }

    if (lower.endsWith('.pptx') || lower.endsWith('.xlsx')) {
      final preview = lower.endsWith('.pptx')
          ? OfficeParser.parsePptxBytes(bytes)
          : OfficeParser.parseXlsxBytes(bytes);
      final summaryText = preview.kind == 'pptx'
          ? preview.slides.map((s) => '# ${s.title}\n${s.bullets.join('\n')}').join('\n\n')
          : preview.sheets.map((s) => '# ${s.name}\n${s.rows.map((r) => r.join(' | ')).join('\n')}').join('\n\n');
      final doc = ArchiveDocument(
        id: id,
        spaceId: _activeSpaceId,
        title: stem,
        sourceExt: lower.endsWith('.pptx') ? '.pptx' : '.xlsx',
        sourceFileName: name,
        backupFormat: BackupFormat.markdown,
        activeFormat: EditorFormat.markdown,
        markdownText: summaryText,
        latexText: OoxmlEngine.markdownToLatex(summaryText),
        coverRule: CoverRule(documentId: id, coverEndBlockIndex: 0, remember: false, coverBlockCount: 0),
        officePreview: preview,
        updatedAt: now,
        createdAt: now,
        currentBranchId: 'br_main_$id',
      );
      _documents.insert(0, doc);
      _activeDocId = id;
      _scheduleAutosave();
      notifyListeners();
      return null;
    }

    final text = utf8.decode(bytes, allowMalformed: true);
    final isTex = lower.endsWith('.tex');
    final doc = ArchiveDocument(
      id: id,
      spaceId: _activeSpaceId,
      title: stem,
      sourceExt: isTex ? '.tex' : '.md',
      sourceFileName: name,
      backupFormat: BackupFormat.both,
      activeFormat: isTex ? EditorFormat.latex : EditorFormat.markdown,
      markdownText: isTex ? OoxmlEngine.latexToMarkdown(text) : text,
      latexText: isTex ? text : OoxmlEngine.markdownToLatex(text),
      coverRule: CoverRule(documentId: id, coverEndBlockIndex: 0, remember: false, coverBlockCount: 0),
      updatedAt: now,
      createdAt: now,
      currentBranchId: 'br_main_$id',
    );
    _documents.insert(0, doc);
    _activeDocId = id;
    _scheduleAutosave();
    notifyListeners();
    return null;
  }

  void applyCoverSplit(int coverEndBlockIndex, bool remember) {
    final doc = activeDoc;
    if (doc == null || doc.baseDocxBase64 == null) return;
    final bundle = OoxmlEngine.parseDocxBytes(base64Decode(doc.baseDocxBase64!));
    final extracted = OoxmlEngine.extractBodyWithCoverIndex(
      bundle,
      coverEndBlockIndex,
      doc.activeFormat,
    );
    _replaceDocument(doc.copyWith(
      markdownText: doc.activeFormat == EditorFormat.markdown
          ? extracted.text
          : OoxmlEngine.latexToMarkdown(extracted.text),
      latexText: doc.activeFormat == EditorFormat.latex
          ? extracted.text
          : OoxmlEngine.markdownToLatex(extracted.text),
      annotations: extracted.annotations,
      coverXmlNodes: extracted.coverXmlNodes,
      coverRule: CoverRule(
        documentId: doc.id,
        coverEndBlockIndex: coverEndBlockIndex,
        remember: remember,
        coverBlockCount: extracted.coverBlockCount,
      ),
      citationsSidecar: extracted.citationsSidecar,
      sectionBreaksSidecar: extracted.sectionBreaksSidecar,
      layoutSidecar: extracted.layoutSidecar,
      updatedAt: DateTime.now().toIso8601String(),
    ));
    showToast(_settings.locale.isZh ? '已更新封面切分边界' : 'Updated cover split boundary');
  }

  Future<String?> pickExportDirectory() async {
    try {
      final picked = await FilePicker.platform.getDirectoryPath(
        dialogTitle: _settings.locale.isZh ? '选择导出目录' : 'Choose Export Folder',
        initialDirectory:
            (_settings.lastExportDir != null && _settings.lastExportDir!.isNotEmpty)
                ? _settings.lastExportDir
                : null,
      );
      if (picked != null && picked.trim().isNotEmpty) {
        updateSettings(_settings.copyWith(lastExportDir: picked.trim()));
        return picked.trim();
      }
    } catch (_) {
      // Platform may require OS saveFile dialog instead of directory path picker (e.g. iOS)
    }
    return null;
  }

  void clearExportDirectory() {
    updateSettings(_settings.copyWith(clearLastExportDir: true));
  }

  Future<bool> exportActiveDocumentWithOptions({
    required String mode, // 'clean' | 'redline' | 'md' | 'tex'
    String? customFileName,
    String? targetDir,
    bool shareAfter = false,
    String? templateId,
    ExportCoverPolicy? coverPolicy,
    DocxCoreProperties? corePropertiesOverride,
    Map<String, String>? tablePresetOverrides,
    Map<String, String>? longQuoteOverrides,
    ExportPaperLanguage? paperLanguage,
    Map<String, String>? workTitleOverrides,
    List<CustomWorkTitleTerm>? customWorkTitles,
    List<WorkTitleExportDecision>? workTitleDecisions,
  }) async {
    _flushDirtyFormatSyncs(notify: false);
    var doc = activeDoc;
    if (doc == null) return false;
    final isZh = _settings.locale.isZh;

    if (tablePresetOverrides != null ||
        longQuoteOverrides != null ||
        paperLanguage != null ||
        workTitleOverrides != null ||
        customWorkTitles != null) {
      doc = doc.copyWith(
        tablePresetOverrides: tablePresetOverrides ?? doc.tablePresetOverrides,
        longQuoteOverrides: longQuoteOverrides ?? doc.longQuoteOverrides,
        exportPaperLanguage: paperLanguage ?? doc.exportPaperLanguage,
        workTitleOverrides: workTitleOverrides ?? doc.workTitleOverrides,
        customWorkTitles: customWorkTitles ?? doc.customWorkTitles,
      );
      final idx = _documents.indexWhere((d) => d.id == doc!.id);
      if (idx >= 0) _documents[idx] = doc;
      _scheduleAutosave();
      notifyListeners();
    }

    final effectivePaperLangPref = paperLanguage ?? doc.exportPaperLanguage;
    final resolvedPaperLang = ExportTypography.resolveEffectivePaperLanguage(
      effectivePaperLangPref,
      doc.activeText,
      doc.activeFormat,
    );
    final effectiveWorkTitleDecisions = workTitleDecisions ??
        ExportWorkTitles.analyzeWorkTitles(
          bodyText: doc.activeText,
          format: doc.activeFormat,
          paperLanguage: resolvedPaperLang,
          overrides: workTitleOverrides ?? doc.workTitleOverrides,
          customTerms: customWorkTitles ?? doc.customWorkTitles,
        ).effectiveDecisions;

    final allTemplates = <ExportTemplate>[
      ..._exportTemplates,
      ...ExportTemplateEngine.builtinLatexTemplates
          .where((b) => !_exportTemplates.any((t) => t.id == b.id)),
    ];
    final selectedTpl = templateId != null && templateId.isNotEmpty
        ? allTemplates.where((t) => t.id == templateId).firstOrNull
        : null;

    final safeStem = doc.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    final baseStem = safeStem.isEmpty ? 'ArcVault_Document' : safeStem;
    late final Uint8List outBytes;
    late final String defaultFileName;

    if (mode == 'md') {
      final mdWithTitles = ExportWorkTitles.applyWorkTitlesToDocumentText(
        doc.markdownText,
        EditorFormat.markdown,
        effectiveWorkTitleDecisions,
      );
      final finalMd = ExportTypography.applyKeywordPrefixBoldToDocumentText(
        mdWithTitles,
        EditorFormat.markdown,
      );
      outBytes = Uint8List.fromList(utf8.encode(finalMd));
      defaultFileName = '$baseStem.md';
    } else if (mode == 'tex') {
      var effectiveBodyTex = ExportWorkTitles.applyWorkTitlesToDocumentText(
        doc.latexText,
        EditorFormat.latex,
        effectiveWorkTitleDecisions,
      );
      effectiveBodyTex = ExportTypography.applyKeywordPrefixBoldToDocumentText(
        effectiveBodyTex,
        EditorFormat.latex,
      );
      if (_longQuoteConfig.enabled) {
        final docxKeys = _longQuoteConfig.detectDocxQuoteStyle
            ? TableQuoteEngine.extractDocxQuoteKeysFromBase64(doc.baseDocxBase64)
            : const <String>{};
        final analysis = TableQuoteEngine.analyzeLongQuotes(
          bodyText: effectiveBodyTex,
          format: EditorFormat.latex,
          config: _longQuoteConfig,
          docxQuoteKeys: docxKeys,
          overrides: longQuoteOverrides ?? doc.longQuoteOverrides,
        );
        effectiveBodyTex = TableQuoteEngine.applyLongQuotesToLatex(effectiveBodyTex, analysis);
      }
      final layoutApplied = DocumentLayoutEngine.applyDocumentLayoutToLatex(
        effectiveBodyTex,
        doc.layoutSidecar,
        title: doc.docCoreProperties?.title ?? doc.title,
      );
      effectiveBodyTex = layoutApplied.bodyTex;
      if (selectedTpl != null && selectedTpl.kind == 'latex' && selectedTpl.latex != null) {
        final ltx = selectedTpl.latex!;
        final metaTitle = doc.docCoreProperties?.title ?? doc.title;
        final metaAuthor = doc.docCoreProperties?.creator ?? 'ArcVault Author';
        final metaDate = DateTime.now().toIso8601String().substring(0, 10);
        if (ltx.mode == 'zip-bundle' && ltx.bundleZipCasHash != null) {
          final zipBytes = _cas.getBytes(ltx.bundleZipCasHash!);
          if (zipBytes == null) {
            showToast(isZh ? '导出失败：LaTeX .zip 基底在 CAS 中缺失' : 'LaTeX zip bundle missing in CAS');
            return false;
          }
          outBytes = ExportTemplateEngine.exportLatexZipBundle(
            zipBytes: zipBytes,
            entryTexPath: ltx.entryTexPath ?? 'main.tex',
            bodyTex: effectiveBodyTex,
            title: metaTitle,
            author: metaAuthor,
            date: metaDate,
            placeholderToken: ltx.placeholderToken,
            overrideEntryTex: ltx.preambleTex,
            requiredPackages: layoutApplied.requiredPackages,
          );
          defaultFileName = '$baseStem.zip';
        } else {
          final rendered = ExportTemplateEngine.renderLatexWithSingleTemplate(
            ltx.preambleTex,
            effectiveBodyTex,
            title: metaTitle,
            author: metaAuthor,
            date: metaDate,
            placeholderToken: ltx.placeholderToken,
            requiredPackages: layoutApplied.requiredPackages,
          );
          outBytes = Uint8List.fromList(utf8.encode(rendered));
          defaultFileName = '$baseStem.tex';
        }
      } else {
        final renderedStandalone = DocumentLayoutEngine.injectLatexRequiredPackages(
          effectiveBodyTex,
          layoutApplied.requiredPackages,
        );
        outBytes = Uint8List.fromList(utf8.encode(renderedStandalone));
        defaultFileName = '$baseStem.tex';
      }
    } else {
      final baselineSnap = snapshotsForDoc(doc.id).firstOrNull;
      final baseline = baselineSnap != null ? _cas.get(baselineSnap.markdownHash) : null;
      final wordTpl = (selectedTpl != null && selectedTpl.kind == 'word') ? selectedTpl : null;
      final tplBytes = (wordTpl?.word?.baseDocxCasHash != null)
          ? _cas.getBytes(wordTpl!.word!.baseDocxCasHash!)
          : null;

      outBytes = OoxmlEngine.exportToDocx(
        baseDocxBase64: doc.baseDocxBase64,
        coverXmlNodes: doc.coverXmlNodes,
        bodyText: doc.activeText,
        format: doc.activeFormat,
        citationsSidecar: doc.citationsSidecar,
        sectionBreaksSidecar: doc.sectionBreaksSidecar,
        layoutSidecar: doc.layoutSidecar,
        mode: mode == 'redline' ? 'redline' : 'clean',
        baselineText: baseline,
        title: doc.title,
        exportTemplate: wordTpl,
        templateBaseDocxBytes: tplBytes,
        coverPolicy: coverPolicy,
        corePropertiesOverride: corePropertiesOverride,
        tableStylePresets: _tableStylePresets,
        tablePresetOverrides: tablePresetOverrides ?? doc.tablePresetOverrides,
        longQuoteConfig: _longQuoteConfig,
        longQuoteOverrides: longQuoteOverrides ?? doc.longQuoteOverrides,
        paperLanguage: effectivePaperLangPref,
        workTitleDecisions: effectiveWorkTitleDecisions,
      );
      final suffix = mode == 'redline' ? '_redline' : '_with_cover';
      defaultFileName = '$baseStem$suffix.docx';
    }

    final rawCustom = customFileName?.trim() ?? '';
    final sanitizedCustom = rawCustom.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    final fileName = sanitizedCustom.isNotEmpty ? sanitizedCustom : defaultFileName;

    final appDir = _resolvedBackupDir.isNotEmpty ? _resolvedBackupDir : Directory.systemTemp.path;

    if (shareAfter) {
      final outFile = File('$appDir${Platform.pathSeparator}$fileName');
      await outFile.writeAsBytes(outBytes);
      await Share.shareXFiles([XFile(outFile.path)], text: doc.title);
      showToast(isZh ? '已导出并调起分享：${outFile.path}' : 'Exported & shared: ${outFile.path}');
      return true;
    }

    final effectiveDir = (targetDir ?? _settings.lastExportDir ?? '').trim();
    if (effectiveDir.isNotEmpty) {
      try {
        final dirObj = Directory(effectiveDir);
        if (!await dirObj.exists()) {
          await dirObj.create(recursive: true);
        }
        final outFile = File('$effectiveDir${Platform.pathSeparator}$fileName');
        await outFile.writeAsBytes(outBytes);
        showToast(isZh ? '已导出至：${outFile.path}' : 'Exported to ${outFile.path}');
        return true;
      } catch (_) {
        // Fallback to OS native Save As picker if direct filesystem write is restricted
      }
    }

    try {
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: isZh ? '选择保存位置与导出目录' : 'Choose Export Location',
        fileName: fileName,
        bytes: outBytes,
      );
      if (savedPath == null) {
        return false;
      }
      final parentDir = File(savedPath).parent.path;
      if (parentDir.isNotEmpty) {
        updateSettings(_settings.copyWith(lastExportDir: parentDir));
      }
      showToast(isZh ? '已导出至：$savedPath' : 'Exported to $savedPath');
      return true;
    } catch (_) {
      final outFile = File('$appDir${Platform.pathSeparator}$fileName');
      await outFile.writeAsBytes(outBytes);
      await Share.shareXFiles([XFile(outFile.path)], text: doc.title);
      showToast(isZh ? '已导出：${outFile.path}' : 'Exported ${outFile.path}');
      return true;
    }
  }

  Future<void> exportActiveDocument(String mode) async {
    await exportActiveDocumentWithOptions(
      mode: mode,
      targetDir: _settings.lastExportDir,
      shareAfter: _settings.lastExportDir == null || _settings.lastExportDir!.isEmpty,
    );
  }

  // Export Templates & Self-Contained Backup / Restore (Phase 2)
  void upsertExportTemplate(ExportTemplate tpl) {
    final idx = _exportTemplates.indexWhere((t) => t.id == tpl.id);
    if (idx >= 0) {
      _exportTemplates[idx] = tpl;
    } else {
      _exportTemplates.insert(0, tpl);
    }
    _scheduleAutosave();
    showToast(_settings.locale.isZh ? '已保存导出模板：${tpl.name}' : 'Saved template: ${tpl.name}');
    notifyListeners();
  }

  void deleteExportTemplate(String id) {
    _exportTemplates.removeWhere((t) => t.id == id);
    _scheduleAutosave();
    showToast(_settings.locale.isZh ? '已删除导出模板' : 'Deleted export template');
    notifyListeners();
  }

  void duplicateExportTemplate(ExportTemplate tpl) {
    final now = DateTime.now().toIso8601String();
    final copy = tpl.copyWith(
      id: 'tpl_copy_${const Uuid().v4().substring(0, 8)}',
      name: '${tpl.name} (${_settings.locale.isZh ? '副本' : 'Copy'})',
      isBuiltin: false,
      createdAt: now,
      updatedAt: now,
    );
    _exportTemplates.insert(0, copy);
    _scheduleAutosave();
    showToast(_settings.locale.isZh ? '已复制模板：${copy.name}' : 'Duplicated template');
    notifyListeners();
  }

  Future<bool> exportTemplateBackup(ExportTemplate tpl) async {
    final isZh = _settings.locale.isZh;
    final raw = ExportTemplateEngine.serializeTemplateBackup([tpl], _cas);
    final bytes = Uint8List.fromList(utf8.encode(raw));
    final safeName = tpl.name.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_').trim();
    final fileName = 'arcvault-template-${safeName.isNotEmpty ? safeName : 'template'}.json';

    try {
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: isZh ? '导出模板备份文件 (.json)' : 'Export Template Backup',
        fileName: fileName,
        bytes: bytes,
      );
      if (savedPath != null) {
        showToast(isZh ? '已导出模板备份：$savedPath' : 'Exported template backup: $savedPath');
        return true;
      }
    } catch (_) {
      // Fallback to share sheet on mobile platforms
    }

    final appDir = _resolvedBackupDir.isNotEmpty ? _resolvedBackupDir : Directory.systemTemp.path;
    final outFile = File('$appDir${Platform.pathSeparator}$fileName');
    await outFile.writeAsBytes(bytes);
    await Share.shareXFiles([XFile(outFile.path)], text: tpl.name);
    showToast(isZh ? '已导出模板备份：${outFile.path}' : 'Exported template backup');
    return true;
  }

  Future<({int importedCount, String? error})> pickAndImportTemplateBackup() async {
    final isZh = _settings.locale.isZh;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) {
      return (importedCount: 0, error: null);
    }
    final file = result.files.first;
    final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) {
      return (
        importedCount: 0,
        error: isZh ? '无法读取所选模板备份文件' : 'Cannot read selected file',
      );
    }
    final raw = utf8.decode(bytes, allowMalformed: true);
    final parsed = ExportTemplateEngine.parseTemplateBackup(raw);
    if (parsed == null) {
      return (
        importedCount: 0,
        error: isZh
            ? '无效的模板备份文件，请选择 ArcVault 导出的 .json 模板备份。'
            : 'Invalid template backup file.',
      );
    }

    _cas.importAll(parsed.casObjects);
    final existingIds = <String>{
      ..._exportTemplates.map((t) => t.id),
      ...ExportTemplateEngine.builtinLatexTemplates.map((t) => t.id),
    };
    final now = DateTime.now().toIso8601String();
    final imported = <ExportTemplate>[];
    for (final tpl in parsed.templates) {
      var nextId = tpl.id;
      if (existingIds.contains(nextId)) {
        nextId = 'tpl_imp_${const Uuid().v4().substring(0, 8)}';
      }
      existingIds.add(nextId);
      imported.add(tpl.copyWith(id: nextId, isBuiltin: false, updatedAt: now));
    }
    _exportTemplates.insertAll(0, imported);
    _scheduleAutosave();
    showToast(
      isZh
          ? '已导入 ${imported.length} 个模板：${imported.map((t) => t.name).join('、')}'
          : 'Imported ${imported.length} template(s)',
    );
    notifyListeners();
    return (importedCount: imported.length, error: null);
  }

  // Table Style Presets & Long Quote Rules (Phase 3)
  void upsertTableStylePreset(TableStylePreset preset) {
    final idx = _tableStylePresets.indexWhere((p) => p.id == preset.id);
    if (idx >= 0) {
      _tableStylePresets[idx] = preset;
    } else {
      _tableStylePresets.insert(0, preset);
    }
    _scheduleAutosave();
    showToast(_settings.locale.isZh ? '已保存表格预设：${preset.name}' : 'Saved table preset');
    notifyListeners();
  }

  void deleteTableStylePreset(String id) {
    _tableStylePresets.removeWhere((p) => p.id == id);
    _scheduleAutosave();
    showToast(_settings.locale.isZh ? '已删除表格预设' : 'Deleted table preset');
    notifyListeners();
  }

  void duplicateTableStylePreset(TableStylePreset preset) {
    final now = DateTime.now().toIso8601String();
    final copy = preset.copyWith(
      id: 'tbl_preset_${const Uuid().v4().substring(0, 8)}',
      name: '${preset.name} (${_settings.locale.isZh ? '副本' : 'Copy'})',
      isBuiltin: false,
      source: 'custom',
      createdAt: now,
      updatedAt: now,
    );
    _tableStylePresets.insert(0, copy);
    _scheduleAutosave();
    showToast(_settings.locale.isZh ? '已复制表格预设：${copy.name}' : 'Duplicated preset');
    notifyListeners();
  }

  Future<({List<TableStylePreset> presets, String? error})> pickAndExtractTablePresetsFromDocx() async {
    final isZh = _settings.locale.isZh;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['docx', 'doc'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) {
      return (presets: const <TableStylePreset>[], error: null);
    }
    final file = result.files.first;
    final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) {
      return (presets: const <TableStylePreset>[], error: isZh ? '无法读取所选文件' : 'Could not read file');
    }
    final isZip = bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04;
    if (file.name.toLowerCase().endsWith('.doc') && !isZip) {
      return (
        presets: const <TableStylePreset>[],
        error: isZh
            ? '移动端暂不支持直接解析旧版 .doc，请先另存为 .docx 后再导入提取表格样式。'
            : 'Please Save As .docx first.',
      );
    }
    try {
      final extracted = TableQuoteEngine.extractTablePresetsFromDocx(
        bytes,
        sourceFileName: file.name,
      );
      for (final p in extracted) {
        upsertTableStylePreset(p);
      }
      return (presets: extracted, error: null);
    } catch (e) {
      return (presets: const <TableStylePreset>[], error: e.toString());
    }
  }

  List<TableStylePreset> extractTablePresetsFromActiveDoc() {
    final doc = activeDoc;
    if (doc == null || doc.baseDocxBase64 == null || doc.baseDocxBase64!.isEmpty) {
      return const [];
    }
    final bytes = Uint8List.fromList(base64Decode(doc.baseDocxBase64!));
    final extracted = TableQuoteEngine.extractTablePresetsFromDocx(
      bytes,
      sourceFileName: doc.sourceFileName,
    );
    for (final p in extracted) {
      upsertTableStylePreset(p);
    }
    return extracted;
  }

  void updateLongQuoteConfig(LongQuoteConfig next) {
    _longQuoteConfig = next;
    _scheduleAutosave();
    showToast(_settings.locale.isZh ? '已保存长引用规则与排版样式' : 'Saved long quote config');
    notifyListeners();
  }

  Future<({LongQuoteStyleSpec? style, String? error})> extractLongQuoteStyleFromPickedDocx() async {
    final isZh = _settings.locale.isZh;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['docx', 'doc'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return (style: null, error: null);
    final file = result.files.first;
    final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) return (style: null, error: isZh ? '无法读取文件' : 'Could not read file');
    final isZip = bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04;
    if (file.name.toLowerCase().endsWith('.doc') && !isZip) {
      return (
        style: null,
        error: isZh ? '请先将 .doc 另存为 .docx 后再导入提取。' : 'Please Save As .docx first.',
      );
    }
    try {
      final style = TableQuoteEngine.extractLongQuoteStyleFromDocx(bytes);
      return (style: style, error: null);
    } catch (e) {
      return (style: null, error: e.toString());
    }
  }

  LongQuoteStyleSpec? extractLongQuoteStyleFromActiveDoc() {
    final doc = activeDoc;
    if (doc == null || doc.baseDocxBase64 == null || doc.baseDocxBase64!.isEmpty) {
      return null;
    }
    final bytes = Uint8List.fromList(base64Decode(doc.baseDocxBase64!));
    return TableQuoteEngine.extractLongQuoteStyleFromDocx(bytes);
  }

  void updateActiveDocExportOverrides({
    Map<String, String>? tablePresetOverrides,
    Map<String, String>? longQuoteOverrides,
    ExportPaperLanguage? exportPaperLanguage,
    Map<String, String>? workTitleOverrides,
    List<CustomWorkTitleTerm>? customWorkTitles,
  }) {
    final doc = activeDoc;
    if (doc == null) return;
    final idx = _documents.indexWhere((d) => d.id == doc.id);
    if (idx < 0) return;
    _documents[idx] = doc.copyWith(
      tablePresetOverrides: tablePresetOverrides ?? doc.tablePresetOverrides,
      longQuoteOverrides: longQuoteOverrides ?? doc.longQuoteOverrides,
      exportPaperLanguage: exportPaperLanguage ?? doc.exportPaperLanguage,
      workTitleOverrides: workTitleOverrides ?? doc.workTitleOverrides,
      customWorkTitles: customWorkTitles ?? doc.customWorkTitles,
    );
    _scheduleAutosave();
    notifyListeners();
  }

  Future<List<AiDetectedWorkTitle>> aiDetectWorkTitlesForActiveDoc(
    String paperLanguage,
  ) async {
    _flushDirtyFormatSyncs(notify: false);
    final doc = activeDoc;
    if (doc == null) return const [];
    return ExportWorkTitles.detectWorkTitlesWithAi(
      bodyText: doc.activeText,
      format: doc.activeFormat,
      paperLanguage: paperLanguage,
      settings: _settings,
      policy: effectiveAiPolicy,
    );
  }

  WordTemplateInspectionResult? inspectCurrentDocForTemplate() {
    final doc = activeDoc;
    if (doc == null || doc.baseDocxBase64 == null || doc.baseDocxBase64!.isEmpty) {
      return null;
    }
    final bytes = Uint8List.fromList(base64Decode(doc.baseDocxBase64!));
    return ExportTemplateEngine.inspectDocxForTemplate(
      bytes,
      sourceFileName: doc.sourceFileName,
    );
  }

  WordTemplateInspectionResult? reinspectWordTemplate(ExportTemplate tpl) {
    final hash = tpl.word?.baseDocxCasHash;
    if (hash == null) return null;
    final bytes = _cas.getBytes(hash);
    if (bytes == null) return null;
    return ExportTemplateEngine.inspectDocxForTemplate(
      bytes,
      sourceFileName: tpl.word?.sourceFileName ?? '${tpl.name}.docx',
    );
  }

  Future<({WordTemplateInspectionResult? inspection, String? error})> pickWordTemplateFile() async {
    final isZh = _settings.locale.isZh;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['docx', 'doc'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) {
      return (inspection: null, error: null);
    }
    final file = result.files.first;
    final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) {
      return (inspection: null, error: isZh ? '无法读取所选文件' : 'Could not read selected file');
    }
    final lower = file.name.toLowerCase();
    final isZip = bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04;
    if (lower.endsWith('.doc') && !isZip) {
      return (
        inspection: null,
        error: isZh
            ? '移动端暂不支持自动转换旧版 .doc 模板，请先在 WPS Office 或 Microsoft Word 中将学校模板「另存为 .docx」后再导入。'
            : 'Legacy .doc cannot be converted automatically on mobile. Please Save As .docx in Word/WPS first.',
      );
    }
    try {
      final inspection = ExportTemplateEngine.inspectDocxForTemplate(
        bytes,
        sourceFileName: file.name,
      );
      return (inspection: inspection, error: null);
    } catch (e) {
      return (inspection: null, error: e.toString());
    }
  }

  Future<
      ({
        String mode,
        String name,
        String description,
        String preambleTex,
        LatexZipInspectionResult? zipInspection,
        String? error,
      })?> pickAndImportLatexTemplate() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['tex', 'zip'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) return null;
    final lower = file.name.toLowerCase();
    if (lower.endsWith('.zip')) {
      try {
        final inspection = ExportTemplateEngine.inspectLatexZipTemplate(
          bytes,
          sourceFileName: file.name,
        );
        return (
          mode: 'zip-bundle',
          name: file.name.replaceAll(RegExp(r'\.zip$', caseSensitive: false), ''),
          description: 'LaTeX .zip (${inspection.clsFiles.join(', ')})',
          preambleTex: inspection.entryTexContent,
          zipInspection: inspection,
          error: null,
        );
      } catch (e) {
        return (
          mode: 'zip-bundle',
          name: file.name,
          description: '',
          preambleTex: '',
          zipInspection: null,
          error: e.toString(),
        );
      }
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    return (
      mode: 'single-tex',
      name: file.name.replaceAll(RegExp(r'\.tex$', caseSensitive: false), ''),
      description: _settings.locale.isZh ? '导入自 .tex 文件' : 'Imported from .tex',
      preambleTex: text,
      zipInspection: null,
      error: null,
    );
  }

  Future<bool> exportFullWorkspaceBackup() async {
    _flushDirtyFormatSyncs(notify: false);
    final isZh = _settings.locale.isZh;
    final now = DateTime.now().toIso8601String();
    final state = PersistedWorkspaceState(
      savedAt: now,
      activeSpaceId: _activeSpaceId,
      activeDocId: _activeDocId,
      documents: _documents,
      branches: _branches,
      snapshots: _snapshots,
      darlings: _darlings,
      motivations: _motivations,
      linkedAssets: _linkedAssets,
      writingActivity: _writingActivity,
      casObjects: _cas.exportAll(),
      exportTemplates: _exportTemplates,
      tableStylePresets: _tableStylePresets,
      longQuoteConfig: _longQuoteConfig,
    );
    final raw = state.toRawJson();
    final bytes = Uint8List.fromList(utf8.encode(raw));
    final stamp = now.substring(0, 19).replaceAll(RegExp(r'[:T]'), '-');
    final fileName = 'arcvault-full-backup-$stamp.json';

    try {
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: isZh ? '导出全量自包含备份 (.json)' : 'Export Full Backup',
        fileName: fileName,
        bytes: bytes,
      );
      if (savedPath != null) {
        showToast(isZh
            ? '已导出全量备份（含 ${_exportTemplates.length} 个模板、${_tableStylePresets.length} 个表格预设）：$savedPath'
            : 'Exported full backup: $savedPath');
        return true;
      }
    } catch (_) {
      // Fallback to share sheet on mobile platforms
    }

    final appDir = _resolvedBackupDir.isNotEmpty ? _resolvedBackupDir : Directory.systemTemp.path;
    final outFile = File('$appDir${Platform.pathSeparator}$fileName');
    await outFile.writeAsBytes(bytes);
    await Share.shareXFiles([XFile(outFile.path)], text: 'ArcVault Full Backup');
    showToast(isZh
        ? '已导出全量自包含备份（含 ${_exportTemplates.length} 个模板）'
        : 'Exported full backup (${_exportTemplates.length} templates)');
    return true;
  }

  Future<bool> restoreWorkspaceFromBackupFile() async {
    final isZh = _settings.locale.isZh;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return false;
    final file = result.files.first;
    final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) return false;
    final raw = utf8.decode(bytes, allowMalformed: true);
    final restored = PersistedWorkspaceState.tryParse(raw);
    if (restored == null) {
      showToast(isZh ? '备份文件格式无效，无法恢复' : 'Invalid backup file');
      return false;
    }

    _cas = CasObjectStore(restored.casObjects);
    _documents
      ..clear()
      ..addAll(restored.documents);
    _branches
      ..clear()
      ..addAll(restored.branches);
    _snapshots
      ..clear()
      ..addAll(restored.snapshots);
    _darlings
      ..clear()
      ..addAll(restored.darlings);
    _motivations
      ..clear()
      ..addAll(restored.motivations);
    _linkedAssets
      ..clear()
      ..addAll(restored.linkedAssets);
    _writingActivity
      ..clear()
      ..addAll(restored.writingActivity);
    _exportTemplates
      ..clear()
      ..addAll(restored.exportTemplates);
    _tableStylePresets
      ..clear()
      ..addAll(restored.tableStylePresets);
    if (restored.longQuoteConfig != null) {
      _longQuoteConfig = restored.longQuoteConfig!;
    }
    _activeSpaceId = restored.activeSpaceId;
    _activeDocId = restored.activeDocId ??
        (restored.documents.isNotEmpty ? restored.documents.first.id : null);
    _lastBackupAt = restored.savedAt;

    await runManualBackup();
    showToast(isZh
        ? '已恢复工作区：${restored.documents.length} 篇文档 · ${restored.exportTemplates.length} 个模板 · ${restored.tableStylePresets.length} 个表格预设'
        : 'Restored ${restored.documents.length} docs & ${restored.exportTemplates.length} templates');
    notifyListeners();
    return true;
  }

  // Trash (permanent retention, never auto-purged)
  bool canMoveToTrash(ArchiveDocument doc) {
    if (doc.isSealed) return false;
    if (doc.spaceId == 'sp_vault' && !_vaultUnlocked) return false;
    return true;
  }

  void moveToTrash(String docId) {
    final idx = _documents.indexWhere((d) => d.id == docId);
    if (idx < 0) return;
    final doc = _documents[idx];
    if (!canMoveToTrash(doc)) {
      showToast(doc.isSealed ? '已封存锁定，请先解除封存' : '请先解锁保险箱');
      return;
    }
    _documents[idx] = doc.copyWith(
      trashedAt: DateTime.now().toIso8601String(),
      trashedFromSpaceId: doc.spaceId,
    );
    if (_activeDocId == docId) {
      final next = activeSpaceDocuments;
      _activeDocId = next.isNotEmpty ? next.first.id : null;
    }
    _scheduleAutosave();
    triggerHaptic(HapticPattern.warning);
    showToast(_settings.locale.isZh ? '已移入内置永久回收站' : 'Moved to Permanent Trash');
    notifyListeners();
  }

  void restoreFromTrash(String docId) {
    final idx = _documents.indexWhere((d) => d.id == docId);
    if (idx < 0) return;
    final doc = _documents[idx];
    final targetSpace = doc.trashedFromSpaceId ?? 'sp_paper';
    _documents[idx] = doc.copyWith(
      spaceId: targetSpace,
      clearTrashedAt: true,
      clearTrashedFromSpaceId: true,
    );
    _activeSpaceId = targetSpace;
    _activeDocId = docId;
    _scheduleAutosave();
    triggerHaptic(HapticPattern.success);
    showToast(_settings.locale.isZh ? '已一键还原文档至原空间' : 'Document restored');
    notifyListeners();
  }

  int permanentlyDeleteFromTrash(String docId) {
    final idx = _documents.indexWhere((d) => d.id == docId);
    if (idx < 0 || !_documents[idx].isTrashed) return 0;
    final doc = _documents[idx];
    _documents.removeAt(idx);
    _branches.removeWhere((b) => b.documentId == docId);
    _snapshots.removeWhere((s) => s.documentId == docId);
    _scheduleAutosave();
    triggerHaptic(HapticPattern.warning);
    showToast(_settings.locale.isZh
        ? '已永久删除「${doc.title}」'
        : 'Permanently deleted "${doc.title}"');
    notifyListeners();
    return 1;
  }

  int emptyTrash() {
    final trashedIds =
        _documents.where((d) => d.isTrashed).map((d) => d.id).toSet();
    if (trashedIds.isEmpty) return 0;
    _documents.removeWhere((d) => trashedIds.contains(d.id));
    _branches.removeWhere((b) => trashedIds.contains(b.documentId));
    _snapshots.removeWhere((s) => trashedIds.contains(s.documentId));
    _scheduleAutosave();
    triggerHaptic(HapticPattern.warning);
    showToast(_settings.locale.isZh
        ? '已清空回收站（共永久删除 ${trashedIds.length} 项）'
        : 'Emptied Trash (${trashedIds.length} items permanently deleted)');
    notifyListeners();
    return trashedIds.length;
  }

  // Vault Encryption & Biometric
  Future<void> lockVaultWithPasscode(String passcode) async {
    if (passcode.trim().isEmpty) return;
    _flushDirtyFormatSyncs(notify: false);
    _vaultPasscode = passcode;
    _vaultPassHash = VaultCrypto.sha256Hex(passcode);
    for (var i = 0; i < _documents.length; i++) {
      final d = _documents[i];
      if (d.spaceId == 'sp_vault' && !d.isTrashed && d.encryptedPayload == null) {
        final enc = await VaultCrypto.encryptVaultText(d.markdownText, passcode);
        _documents[i] = d.copyWith(encryptedPayload: enc, markdownText: '[已加密封锁]');
      }
    }
    _vaultUnlocked = false;
    _scheduleAutosave();
    notifyListeners();
  }

  Future<bool> unlockVaultWithPasscode(String passcode) async {
    if (_vaultPassHash != null && VaultCrypto.sha256Hex(passcode) != _vaultPassHash) {
      triggerHaptic(HapticPattern.error);
      return false;
    }
    for (var i = 0; i < _documents.length; i++) {
      final d = _documents[i];
      if (d.spaceId == 'sp_vault' && d.encryptedPayload != null) {
        try {
          final plain = await VaultCrypto.decryptVaultText(d.encryptedPayload!, passcode);
          _documents[i] = d.copyWith(
            markdownText: plain,
            latexText: OoxmlEngine.markdownToLatex(plain),
            clearEncryptedPayload: true,
          );
        } catch (_) {
          triggerHaptic(HapticPattern.error);
          return false;
        }
      }
    }
    _vaultPasscode = passcode;
    _vaultUnlocked = true;
    triggerHaptic(HapticPattern.success);
    notifyListeners();
    return true;
  }

  Future<void> unlockVaultByBiometrics() async {
    if (_vaultPasscode != null) {
      await unlockVaultWithPasscode(_vaultPasscode!);
    } else {
      _vaultUnlocked = true;
      notifyListeners();
    }
  }

  // Motivation & Research Assets
  void addMotivation(String title, String content, String kind) {
    final doc = activeDoc;
    if (doc == null) return;
    _motivations.insert(
      0,
      MotivationAttachment(
        id: 'mot_${const Uuid().v4().substring(0, 6)}',
        documentId: doc.id,
        kind: kind,
        title: title,
        content: content,
        createdAt: DateTime.now().toIso8601String(),
      ),
    );
    _scheduleAutosave();
    notifyListeners();
  }

  Future<void> pickLinkedAsset() async {
    final doc = activeDoc;
    if (doc == null) return;
    final res = await FilePicker.platform.pickFiles(withData: true);
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    final bytes = f.bytes ?? const <int>[];
    final ext = f.extension?.toLowerCase() ?? '';
    final cat = (ext == 'png' || ext == 'jpg' || ext == 'svg')
        ? 'figure'
        : (ext == 'csv' || ext == 'xlsx')
            ? 'data'
            : (ext == 'bib')
                ? 'bibliography'
                : 'code';
    _linkedAssets.add(LinkedAsset(
      id: 'asset_${const Uuid().v4().substring(0, 6)}',
      documentId: doc.id,
      name: f.name,
      category: cat,
      relativePath: f.path ?? f.name,
      sizeBytes: f.size,
      contentHash: VaultCrypto.sha256BytesHex(bytes),
      updatedAt: DateTime.now().toIso8601String(),
    ));
    _scheduleAutosave();
    notifyListeners();
  }

  // Share & Camera Scan Intake
  void ingestTextDocument({required String title, required String body, List<String> tags = const ['分享入库']}) {
    final id = 'doc_in_${const Uuid().v4().substring(0, 8)}';
    final now = DateTime.now().toIso8601String();
    final doc = ArchiveDocument(
      id: id,
      spaceId: _activeSpaceId,
      title: title.trim().isEmpty ? '系统分享摘录' : title.trim(),
      sourceExt: '.md',
      sourceFileName: '${title.trim().isEmpty ? 'share' : title.trim()}.md',
      backupFormat: BackupFormat.both,
      activeFormat: EditorFormat.markdown,
      markdownText: body,
      latexText: OoxmlEngine.markdownToLatex(body),
      coverRule: CoverRule(documentId: id, coverEndBlockIndex: 0, remember: false, coverBlockCount: 0),
      updatedAt: now,
      createdAt: now,
      currentBranchId: 'br_main_$id',
      tags: tags,
    );
    _documents.insert(0, doc);
    _activeDocId = id;
    _scheduleAutosave();
    notifyListeners();
  }

  // Tutorial control
  void notifyTutorialAction(TutorialActionId action) {
    if (_tutorialMode != null) {
      tourTargets.notifyAction(action);
    }
  }

  void setSplitPreview(bool value) {
    if (_splitPreview == value) return;
    _splitPreview = value;
    notifyListeners();
  }

  void setActiveFormatForDoc(String docId, EditorFormat format) {
    final idx = _documents.indexWhere((d) => d.id == docId);
    if (idx < 0) return;
    final doc = _syncDocFormatsIfDirty(_documents[idx]);
    if (doc.activeFormat == format) return;
    final syncedText = OoxmlEngine.syncFormatText(doc.activeText, doc.activeFormat, format);
    _documents[idx] = doc.copyWith(
      activeFormat: format,
      markdownText: format == EditorFormat.markdown ? syncedText : doc.markdownText,
      latexText: format == EditorFormat.latex ? syncedText : doc.latexText,
      updatedAt: DateTime.now().toIso8601String(),
    );
    notifyListeners();
  }

  void ensureDemoSceneDocument(String preferredDocId, String fallbackSpaceId) {
    final active = _documents.where((d) => !d.isTrashed).toList();
    ArchiveDocument? target = active.where((d) => d.id == preferredDocId).firstOrNull;
    target ??= active.where((d) => d.spaceId == fallbackSpaceId).firstOrNull;
    target ??= active.firstOrNull;
    if (target == null) {
      _activeSpaceId = fallbackSpaceId;
      _activeDocId = null;
      notifyListeners();
      return;
    }
    _activeSpaceId = target.spaceId;
    _activeDocId = target.id;
    if (target.annotations.isNotEmpty && _selectedAnnotationId == null) {
      _selectedAnnotationId = target.annotations.first.id;
    }
    notifyListeners();
  }

  void openTutorialReplay() {
    _tutorialMode = TutorialMode.replay;
    notifyListeners();
  }

  Future<void> completeTutorial() async {
    await WorkspaceStorage.setOnboardingCompleted(true);
    _tutorialMode = null;
    notifyListeners();
  }

  void closeTutorialReplay() {
    _tutorialMode = null;
    notifyListeners();
  }

  void updateActiveDocumentLayoutSidecar(DocumentLayoutSidecar sidecar) {
    final doc = activeDoc;
    if (doc == null) return;
    _replaceDocument(doc.copyWith(
      layoutSidecar: sidecar,
      updatedAt: DateTime.now().toIso8601String(),
    ));
    _scheduleAutosave();
  }

  String? insertStructureAnchor({
    required String kind, // 'page-break' | 'section-break' | 'toc'
    String breakType = 'nextPage',
    int? cursorOffset,
  }) {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return null;
    final current = doc.activeText;
    final ensured = DocumentLayoutEngine.ensureDocumentLayoutSidecar(
      doc.layoutSidecar,
      current,
      isZh: _settings.locale.isZh,
    );

    String? createdId;
    late final String token;
    var nextSidecar = ensured;
    if (kind == 'page-break') {
      token = DocumentLayoutEngine.buildPageBreakAnchor(doc.activeFormat);
    } else if (kind == 'section-break') {
      final secId = DocumentLayoutEngine.generateNextSectionId(current, ensured);
      createdId = secId;
      token = DocumentLayoutEngine.buildSectionBreakAnchor(secId, breakType, doc.activeFormat);
      nextSidecar = ensured.copyWith(
        sections: [
          ...ensured.sections,
          DocumentLayoutEngine.createDefaultSectionConfig(
            id: secId,
            breakType: breakType,
          ),
        ],
      );
    } else {
      final tocId = DocumentLayoutEngine.generateNextTocId(current, ensured);
      createdId = tocId;
      token = DocumentLayoutEngine.buildTocAnchor(tocId, doc.activeFormat);
      nextSidecar = ensured.copyWith(
        tocBlocks: [
          ...ensured.tocBlocks,
          DocumentLayoutEngine.createDefaultTocConfig(
            id: tocId,
            isZh: _settings.locale.isZh,
          ),
        ],
      );
    }

    final safeOffset = (cursorOffset ?? current.length).clamp(0, current.length);
    final before = current.substring(0, safeOffset);
    final after = current.substring(safeOffset);
    final leadingGap = before.isEmpty
        ? ''
        : (before.endsWith('\n\n')
            ? ''
            : (before.endsWith('\n') ? '\n' : '\n\n'));
    final trailingGap = after.isEmpty
        ? ''
        : (after.startsWith('\n\n')
            ? ''
            : (after.startsWith('\n') ? '\n' : '\n\n'));
    final nextText = '$before$leadingGap$token$trailingGap$after';

    _replaceDocument(doc.copyWith(layoutSidecar: nextSidecar));
    updateActiveDocumentText(nextText);
    return createdId;
  }

  void deleteStructureAnchor(int fromOffset, int toOffset) {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return;
    final nextText = DocumentLayoutEngine.removeAnchorFromText(
      doc.activeText,
      fromOffset,
      toOffset,
    );
    updateActiveDocumentText(nextText);
  }

  void updateSectionBreakTypeInActiveDoc(String sectionId, String nextBreakType) {
    final doc = activeDoc;
    if (doc == null || doc.isSealed) return;
    final ensured = DocumentLayoutEngine.ensureDocumentLayoutSidecar(
      doc.layoutSidecar,
      doc.activeText,
      isZh: _settings.locale.isZh,
    );
    final updatedSections = ensured.sections
        .map((s) => s.id == sectionId
            ? s.copyWith(breakType: nextBreakType, customized: true)
            : s)
        .toList();
    final nextText = DocumentLayoutEngine.updateSectionBreakAnchorType(
      doc.activeText,
      sectionId,
      nextBreakType,
      doc.activeFormat,
    );
    _replaceDocument(doc.copyWith(
      layoutSidecar: ensured.copyWith(sections: updatedSections),
    ));
    if (nextText != doc.activeText) {
      updateActiveDocumentText(nextText);
    } else {
      _scheduleAutosave();
    }
  }

  void _replaceDocument(ArchiveDocument updated) {
    final idx = _documents.indexWhere((d) => d.id == updated.id);
    if (idx >= 0) {
      _documents[idx] = updated;
      notifyListeners();
    }
  }

  void _scheduleAutosave() {
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(seconds: 2), () {
      runManualBackup();
    });
  }

  Future<void> runManualBackup() async {
    _flushDirtyFormatSyncs(notify: false);
    final now = DateTime.now().toIso8601String();
    final state = PersistedWorkspaceState(
      savedAt: now,
      activeSpaceId: _activeSpaceId,
      activeDocId: _activeDocId,
      documents: _documents,
      branches: _branches,
      snapshots: _snapshots,
      darlings: _darlings,
      motivations: _motivations,
      linkedAssets: _linkedAssets,
      writingActivity: _writingActivity,
      casObjects: _cas.exportAll(),
      exportTemplates: _exportTemplates,
      tableStylePresets: _tableStylePresets,
      longQuoteConfig: _longQuoteConfig,
    );
    try {
      await WorkspaceStorage.saveWorkspaceBackup(state, _settings);
      _lastBackupAt = now;
      notifyListeners();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Backup save skipped: $e');
      }
    }
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _autosaveTimer?.cancel();
    _formatSyncTimer?.cancel();
    tourTargets.dispose();
    super.dispose();
  }
}
