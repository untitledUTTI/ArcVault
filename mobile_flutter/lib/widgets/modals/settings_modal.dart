import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/academic_engines.dart';
import '../../core/arc_typography.dart';
import '../../core/device_layout.dart';
import '../../core/free_cursor.dart';
import '../../core/open_source_licenses.dart';
import '../../core/tutorial_flow.dart';
import '../../i18n/dictionaries.dart';
import '../../models/archive_models.dart';
import '../../state/app_controller.dart';
import '../../theme/arc_theme.dart';
import '../../theme/monet_engine.dart';
import '../arc_vault_logo.dart';
import '../touch_scroll_scrubber.dart';
import 'template_manager_modal.dart';
import 'table_preset_manager_modal.dart';
import 'long_quote_config_modal.dart';

enum SettingsTab { appearance, typography, archive, device, ai, about }

class SettingsModal extends StatefulWidget {
  const SettingsModal({
    super.key,
    required this.controller,
    this.initialTab = SettingsTab.appearance,
    required this.onOpenSync,
    this.onClose,
  });

  final AppController controller;
  final SettingsTab initialTab;
  final VoidCallback onOpenSync;
  final VoidCallback? onClose;

  @override
  State<SettingsModal> createState() => _SettingsModalState();
}

class _SettingsModalState extends State<SettingsModal> {
  late SettingsTab _tab = widget.initialTab;
  final ScrollController _bodyScroll = ScrollController();
  bool _testingAi = false;
  String? _aiTestResult;

  late final TextEditingController _aiEndpointCtrl;
  late final TextEditingController _aiModelCtrl;
  late final TextEditingController _aiApiKeyCtrl;
  late final TextEditingController _aiLocalPathCtrl;
  late final TextEditingController _uiFontCustomCtrl;
  late final TextEditingController _editorFontCustomCtrl;

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _aiEndpointCtrl = TextEditingController(text: s.aiEndpoint);
    _aiModelCtrl = TextEditingController(text: s.aiModel);
    _aiApiKeyCtrl = TextEditingController(text: s.aiApiKey);
    _aiLocalPathCtrl = TextEditingController(text: s.aiLocalModelPath);
    _uiFontCustomCtrl = TextEditingController(text: s.typography.uiFontCustom);
    _editorFontCustomCtrl = TextEditingController(text: s.typography.editorFontCustom);
  }

  @override
  void dispose() {
    _bodyScroll.dispose();
    _aiEndpointCtrl.dispose();
    _aiModelCtrl.dispose();
    _aiApiKeyCtrl.dispose();
    _aiLocalPathCtrl.dispose();
    _uiFontCustomCtrl.dispose();
    _editorFontCustomCtrl.dispose();
    super.dispose();
  }

  void _syncAiControllers(AppSettingsModel s) {
    if (_aiEndpointCtrl.text != s.aiEndpoint) {
      _aiEndpointCtrl.text = s.aiEndpoint;
    }
    if (_aiModelCtrl.text != s.aiModel) {
      _aiModelCtrl.text = s.aiModel;
    }
    if (_aiApiKeyCtrl.text != s.aiApiKey) {
      _aiApiKeyCtrl.text = s.aiApiKey;
    }
    if (_aiLocalPathCtrl.text != s.aiLocalModelPath) {
      _aiLocalPathCtrl.text = s.aiLocalModelPath;
    }
    if (_uiFontCustomCtrl.text != s.typography.uiFontCustom) {
      _uiFontCustomCtrl.text = s.typography.uiFontCustom;
    }
    if (_editorFontCustomCtrl.text != s.typography.editorFontCustom) {
      _editorFontCustomCtrl.text = s.typography.editorFontCustom;
    }
  }

  @override
  void didUpdateWidget(covariant SettingsModal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _tab = widget.initialTab;
      if (_bodyScroll.hasClients) _bodyScroll.jumpTo(0);
    }
    _syncAiControllers(widget.controller.settings);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final c = widget.controller;
    final s = c.settings;
    final d = ArcStrings.of(s.locale);
    final isZh = s.locale.isZh;
    final layout = DeviceLayoutInfo.fromContext(
      context,
      cornerMode: s.displayCornerMode,
    );

    return Scaffold(
      key: c.tourTargets.keyFor(TutorialTargetId.settingsModal),
      backgroundColor: t.bgApp,
      body: Column(
        children: [
          // Immersive Top Header
          Container(
            padding: EdgeInsets.fromLTRB(
              layout.topBarLeftInset,
              layout.topBarTopPadding + 2,
              layout.topBarRightInset,
              10,
            ),
            decoration: BoxDecoration(
              color: t.bgSurface,
              border: Border(bottom: BorderSide(color: t.borderSubtle)),
            ),
            child: Row(
              children: [
                ArcVaultLogo(size: 24, themeId: s.theme),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    d.settingsTitle,
                    style: TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700, color: t.textPrimary),
                  ),
                ),
                TextButton(
                  onPressed: () => (widget.onClose ?? () => Navigator.of(context).pop())(),
                  child: Text(d.done, style: TextStyle(color: t.accent, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),

          // Horizontal Tab Bar
          Container(
            height: 46,
            decoration: BoxDecoration(
              color: t.bgSurface,
              border: Border(bottom: BorderSide(color: t.borderSubtle)),
            ),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(
                horizontal: math.max(10.0, layout.horizontalContentInset - 4),
                vertical: 6,
              ),
              children: [
                _tabChip(SettingsTab.appearance, LucideIcons.palette, isZh ? '外观与主题' : 'Themes'),
                _tabChip(SettingsTab.typography, LucideIcons.type, isZh ? '字体排版' : 'Typography'),
                _tabChip(SettingsTab.archive, LucideIcons.folderCog, isZh ? '目录与归档' : 'Archive'),
                _tabChip(SettingsTab.device, LucideIcons.smartphone, isZh ? '触控与多端' : 'Touch & Sync'),
                _tabChip(SettingsTab.ai, LucideIcons.cpu, isZh ? 'AI 与 Skills' : 'AI & Skills'),
                _tabChip(SettingsTab.about, LucideIcons.info, isZh ? '关于文溯' : 'About'),
              ],
            ),
          ),

          // Body Content
          Expanded(
            child: TouchScrollScrubberOverlay(
              scrollController: _bodyScroll,
              scrubberSettings: s.scrollScrubber,
              onHaptic: c.triggerHaptic,
              fallbackTitle: d.settingsTitle,
              isZh: isZh,
              resetToken: _tab,
              child: ListView(
                controller: _bodyScroll,
                padding: EdgeInsets.fromLTRB(
                  layout.horizontalContentInset,
                  14,
                  layout.horizontalContentInset,
                  24 + layout.bottomContentClearance,
                ),
                children: [
                  if (_tab == SettingsTab.appearance) ..._buildAppearanceTab(c, s, d, t, isZh),
                  if (_tab == SettingsTab.typography) ..._buildTypographyTab(c, s, t, isZh),
                  if (_tab == SettingsTab.archive) ..._buildArchiveTab(c, s, t, isZh),
                  if (_tab == SettingsTab.device) ..._buildDeviceTab(c, s, t, isZh, layout),
                  if (_tab == SettingsTab.ai) ..._buildAiTab(c, s, t, isZh),
                  if (_tab == SettingsTab.about) ..._buildAboutTab(t, isZh),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabChip(SettingsTab tab, IconData icon, String label) {
    final t = context.arcTheme;
    final active = _tab == tab;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: () {
          widget.controller.triggerHaptic(HapticPattern.selection);
          setState(() => _tab = tab);
          if (_bodyScroll.hasClients) _bodyScroll.jumpTo(0);
        },
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: active ? t.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: active ? t.accent : t.borderSubtle),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13.5, color: active ? t.accent : t.textSecondary),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? t.accent : t.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildAppearanceTab(
    AppController c,
    AppSettingsModel s,
    ArcStrings d,
    ArcThemeTokens t,
    bool isZh,
  ) {
    const themes = [
      MobileThemeId.light,
      MobileThemeId.dark,
      MobileThemeId.paper,
      MobileThemeId.m3Expressive,
    ];

    return [
      ScrubberSectionAnchor(
        title: isZh ? '预设界面主题（4 套移动引擎）' : 'Mobile Interface Themes (4)',
        child: ArcCardSurface(
          key: c.tourTargets.keyFor(TutorialTargetId.settingsThemesCard),
          padding: const EdgeInsets.all(14),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isZh ? '预设界面主题（4 套移动引擎）' : 'Mobile Interface Themes (4)',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary),
                  ),
                ),
                Text(
                  isZh ? '实时沉浸状态栏' : 'Immersive Status Bar',
                  style: TextStyle(fontSize: 11, color: t.accent, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...themes.map((id) {
              final active = s.theme == id;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  onTap: () {
                    c.triggerHaptic(HapticPattern.selection);
                    c.updateSettings(s.copyWith(theme: id));
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: active ? t.accentSoft : t.bgSubtle.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: active ? t.accent : t.borderSubtle,
                        width: active ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        _ThemeSwatchWidget(
                          themeId: id,
                          monetSeed: MonetEngine.parseHexArgb(s.monet.seedColor),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                d.themeName(id),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: t.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                d.themeDesc(id),
                                style: TextStyle(fontSize: 11.5, color: t.textMuted),
                              ),
                            ],
                          ),
                        ),
                        if (active) Icon(LucideIcons.check, size: 17, color: t.accent),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
      ),

      // Monet Console for M3 Expressive
      if (s.theme == MobileThemeId.m3Expressive) ...[
        const SizedBox(height: 12),
        ScrubberSectionAnchor(
          title: isZh ? 'M3 Expressive · 莫奈动态取色引擎' : 'Monet Dynamic Color Engine',
          child: ArcCardSurface(
            padding: const EdgeInsets.all(14),
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.wand2, size: 16, color: t.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isZh ? 'M3 Expressive · 莫奈动态取色引擎' : 'Monet Dynamic Color Engine',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary),
                    ),
                  ),
                  Switch(
                    value: s.monet.isDark,
                    onChanged: (v) => c.updateSettings(
                      s.copyWith(monet: s.monet.copyWith(isDark: v)),
                    ),
                  ),
                  Text(s.monet.isDark ? (isZh ? '深色' : 'Dark') : (isZh ? '浅色' : 'Light'),
                      style: TextStyle(fontSize: 11.5, color: t.textSecondary)),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final seed in MonetEngine.curatedSeeds)
                    InkWell(
                      onTap: () => c.updateSettings(
                        s.copyWith(monet: s.monet.copyWith(seedColor: seed.hex)),
                      ),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: Color(MonetEngine.parseHexArgb(seed.hex)),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: s.monet.seedColor.toLowerCase() == seed.hex.toLowerCase()
                                ? t.textPrimary
                                : Colors.white,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ActionChip(
                    avatar: const Icon(LucideIcons.imagePlus, size: 14),
                    label: Text(isZh ? '从图片提取取色' : 'Extract from Image',
                        style: const TextStyle(fontSize: 11.5)),
                    onPressed: () => _pickWallpaperSeedForMonet(c, s),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: MonetEngine.styles
                    .map((st) => ChoiceChip(
                          label: Text(isZh ? st.nameZh : st.nameEn, style: const TextStyle(fontSize: 11.5)),
                          selected: s.monet.style == st.id,
                          onSelected: (_) => c.updateSettings(
                            s.copyWith(monet: s.monet.copyWith(style: st.id)),
                          ),
                        ))
                    .toList(),
              ),
            ],
          ),
        ),
        ),
      ],
      const SizedBox(height: 12),
      ScrubberSectionAnchor(
        title: isZh ? '界面圆角自定义' : 'Custom Corner Radius',
        child: ArcCardSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.square, size: 16, color: t.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    isZh ? '界面圆角自定义' : 'Custom Corner Radius',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    c.triggerHaptic(HapticPattern.selection);
                    c.updateSettings(s.copyWith(
                      sidebarCornerRadius: 22.0,
                      cardCornerRadius: 24.0,
                    ));
                  },
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  child: Text(
                    isZh ? '恢复默认' : 'Reset',
                    style: TextStyle(fontSize: 11.5, color: t.accent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _sliderRow(
              label: isZh ? '侧栏圆角 (px)' : 'Sidebar Radius (px)',
              valueLabel: '${s.sidebarCornerRadius.round()} px',
              value: s.sidebarCornerRadius,
              min: 0,
              max: 100,
              onChanged: (v) => c.updateSettings(
                s.copyWith(sidebarCornerRadius: v.roundToDouble()),
              ),
            ),
            _sliderRow(
              label: isZh ? '卡片页面圆角（句库/时间轴/弹窗等）' : 'Card Pages Radius (Phrasebank/Timeline/Modals)',
              valueLabel: '${s.cardCornerRadius.round()} px',
              value: s.cardCornerRadius,
              min: 0,
              max: 100,
              onChanged: (v) => c.updateSettings(
                s.copyWith(cardCornerRadius: v.roundToDouble()),
              ),
            ),
          ],
        ),
      ),
      ),
    ];
  }

  Future<void> _pickWallpaperSeedForMonet(AppController c, AppSettingsModel s) async {
    final xfile = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 256);
    if (xfile == null) return;
    final bytes = await File(xfile.path).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return;
    final argbPixels = <int>[];
    for (var y = 0; y < decoded.height; y += 2) {
      for (var x = 0; x < decoded.width; x += 2) {
        final p = decoded.getPixel(x, y);
        final a = p.a.toInt();
        final r = p.r.toInt();
        final g = p.g.toInt();
        final b = p.b.toInt();
        argbPixels.add((a << 24) | (r << 16) | (g << 8) | b);
      }
    }
    final seeds = await MonetEngine.extractSeedsFromRgbaPixels(argbPixels);
    if (seeds.isNotEmpty) {
      await c.updateSettings(s.copyWith(
        monet: s.monet.copyWith(seedColor: seeds.first, extractedSeeds: seeds),
      ));
      c.showToast('已从壁纸提取莫奈主题色 ${seeds.first}');
    }
  }

  List<Widget> _buildTypographyTab(AppController c, AppSettingsModel s, ArcThemeTokens t, bool isZh) {
    final typo = s.typography;
    final uiPreviewStyle = ArcTypography.resolveUiTextStyle(
      typo,
      baseStyle: TextStyle(fontSize: 13.5, color: t.textPrimary, height: 1.45),
    );
    final editorPreviewStyle = ArcTypography.resolveEditorTextStyle(
      typo,
      baseStyle: TextStyle(color: t.textPrimary),
    );

    return [
      ScrubberSectionAnchor(
        title: isZh ? '界面 UI 字体' : 'Interface UI Font',
        child: ArcCardSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.layoutTemplate, size: 16, color: t.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isZh ? '界面 UI 字体' : 'Interface UI Font',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      c.triggerHaptic(HapticPattern.selection);
                      _uiFontCustomCtrl.clear();
                      _editorFontCustomCtrl.clear();
                      c.updateSettings(s.copyWith(typography: const TypographySettingsModel()));
                    },
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    child: Text(
                      isZh ? '恢复默认' : 'Reset',
                      style: TextStyle(fontSize: 11.5, color: t.accent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in UiFontPreset.values)
                    _buildFontOptionChip(
                      label: ArcTypography.uiPresetLabel(preset, isZh: isZh),
                      subtitle: ArcTypography.uiPresetSubtitle(preset, isZh: isZh),
                      selected: typo.uiFontPreset == preset,
                      isGoogleFont: ArcTypography.googleFontForUiPreset(preset) != null,
                      t: t,
                      onTap: () {
                        c.triggerHaptic(HapticPattern.selection);
                        c.updateSettings(
                          s.copyWith(typography: typo.copyWith(uiFontPreset: preset)),
                        );
                      },
                    ),
                ],
              ),
              if (typo.uiFontPreset == UiFontPreset.custom) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _uiFontCustomCtrl,
                  style: TextStyle(fontSize: 13, color: t.textPrimary),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: isZh ? '本机 UI 字体名称' : 'Local UI Font Name',
                    hintText: isZh ? '例如：PingFang SC, HarmonyOS Sans SC' : 'e.g. Inter, SF Pro',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onChanged: (v) => c.updateSettings(
                    s.copyWith(typography: typo.copyWith(uiFontCustom: v)),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: t.bgApp,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isZh ? '界面字体实时预览' : 'UI Font Live Preview',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: t.textMuted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isZh
                          ? 'ArcVault 文溯 · 学术版本管理与审阅工作台 12345'
                          : 'ArcVault · Academic Archive & Review Workspace 12345',
                      style: uiPreviewStyle,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      ScrubberSectionAnchor(
        title: isZh ? '正文编辑器字体与排版' : 'Editor Font & Typography',
        child: ArcCardSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.type, size: 16, color: t.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isZh ? '正文编辑器字体与排版' : 'Editor Font & Typography',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: t.accentSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      isZh ? 'Google Fonts 已内置' : 'Google Fonts Built-in',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: t.accent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in EditorFontPreset.values)
                    _buildFontOptionChip(
                      label: ArcTypography.editorPresetLabel(preset, isZh: isZh),
                      subtitle: ArcTypography.editorPresetSubtitle(preset, isZh: isZh),
                      selected: typo.editorFontPreset == preset,
                      isGoogleFont: ArcTypography.googleFontForEditorPreset(preset) != null,
                      t: t,
                      onTap: () {
                        c.triggerHaptic(HapticPattern.selection);
                        c.updateSettings(
                          s.copyWith(typography: typo.copyWith(editorFontPreset: preset)),
                        );
                      },
                    ),
                ],
              ),
              if (typo.editorFontPreset == EditorFontPreset.custom) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _editorFontCustomCtrl,
                  style: TextStyle(fontSize: 13, color: t.textPrimary),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: isZh ? '本机正文字体名称' : 'Local Editor Font Name',
                    hintText: isZh ? '例如：LXGW WenKai, KaiTi' : 'e.g. Georgia, Merriweather',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onChanged: (v) => c.updateSettings(
                    s.copyWith(typography: typo.copyWith(editorFontCustom: v)),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: t.bgApp,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isZh ? '正文与 Markdown 预览效果' : 'Live Editor & Preview Sample',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: t.textMuted),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      isZh
                          ? '本研究提出一种面向端到端加密学术文档库的语义演进模型；Empirical evaluations confirm consistent gains across heterogeneous corpora.'
                          : 'This study introduces a semantic evolution model for E2EE academic archives; 研究表明该方法在多语种语料中具有稳定增益。',
                      style: editorPreviewStyle,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _sliderRow(
                label: isZh ? '正文字号 (px)' : 'Font Size (px)',
                valueLabel: '${typo.editorFontSize.toStringAsFixed(1)} px',
                value: typo.editorFontSize,
                min: 12,
                max: 24,
                onChanged: (v) => c.updateSettings(
                  s.copyWith(typography: typo.copyWith(editorFontSize: v)),
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final sz in [13.0, 15.0, 17.0, 19.0])
                    ChoiceChip(
                      label: Text('${sz.toInt()}px', style: const TextStyle(fontSize: 11)),
                      selected: (typo.editorFontSize - sz).abs() < 0.25,
                      onSelected: (_) {
                        c.triggerHaptic(HapticPattern.selection);
                        c.updateSettings(s.copyWith(typography: typo.copyWith(editorFontSize: sz)));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _sliderRow(
                label: isZh ? '行高 (Line Height)' : 'Line Height',
                valueLabel: typo.editorLineHeight.toStringAsFixed(2),
                value: typo.editorLineHeight,
                min: 1.2,
                max: 2.4,
                onChanged: (v) => c.updateSettings(
                  s.copyWith(typography: typo.copyWith(editorLineHeight: v)),
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final lh in [1.45, 1.75, 2.05])
                    ChoiceChip(
                      label: Text(lh.toStringAsFixed(2), style: const TextStyle(fontSize: 11)),
                      selected: (typo.editorLineHeight - lh).abs() < 0.03,
                      onSelected: (_) {
                        c.triggerHaptic(HapticPattern.selection);
                        c.updateSettings(s.copyWith(typography: typo.copyWith(editorLineHeight: lh)));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                isZh
                    ? '内置 Google Fonts（Noto Sans SC、Noto Serif SC、LXGW WenKai TC、ZCOOL XiaoWei）按需拉取并自动缓存至本地，离线时自动复用或回退系统字体。'
                    : 'Built-in Google Fonts (Noto Sans SC, Noto Serif SC, LXGW WenKai TC, ZCOOL XiaoWei) download on demand and cache locally for offline reuse.',
                style: TextStyle(fontSize: 11, color: t.textMuted, height: 1.4),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _buildFontOptionChip({
    required String label,
    required String subtitle,
    required bool selected,
    required bool isGoogleFont,
    required ArcThemeTokens t,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        constraints: const BoxConstraints(minWidth: 148),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? t.accentSoft : t.bgSubtle.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? t.accent : t.borderSubtle,
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected ? t.accent : t.textPrimary,
                    ),
                  ),
                ),
                if (isGoogleFont) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: selected ? t.accent : t.bgSurface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: selected ? t.accent : t.borderSubtle),
                    ),
                    child: Text(
                      'GF',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: selected ? t.accentText : t.textMuted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(fontSize: 10.5, color: t.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildArchiveTab(AppController c, AppSettingsModel s, ArcThemeTokens t, bool isZh) {
    return [
      ScrubberSectionAnchor(
        title: isZh ? '自定义缓存目录与备份目录' : 'Custom Cache & Backup Directories',
        child: ArcCardSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(isZh ? '自定义缓存目录与备份目录' : 'Custom Cache & Backup Directories',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary)),
            const SizedBox(height: 8),
            Text('${isZh ? '当前缓存库目录：' : 'Vault Dir: '}${c.resolvedVaultDir}',
                style: TextStyle(fontSize: 12, color: t.textSecondary)),
            const SizedBox(height: 6),
            Text('${isZh ? '当前备份目录：' : 'Backup Dir: '}${c.resolvedBackupDir}',
                style: TextStyle(fontSize: 12, color: t.textSecondary)),
            if (c.lastBackupAt != null) ...[
              const SizedBox(height: 4),
              Text('${isZh ? '最近备份时间：' : 'Last Backup: '}${c.lastBackupAt}',
                  style: TextStyle(fontSize: 11, color: t.textMuted)),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () => c.pickCustomDirectory(forBackup: false),
                  icon: const Icon(LucideIcons.folderOpen, size: 14),
                  label: Text(isZh ? '更换缓存目录' : 'Change Vault Dir'),
                ),
                OutlinedButton.icon(
                  onPressed: () => c.pickCustomDirectory(forBackup: true),
                  icon: const Icon(LucideIcons.folderOpen, size: 14),
                  label: Text(isZh ? '更换备份目录' : 'Change Backup Dir'),
                ),
                FilledButton.icon(
                  onPressed: c.runManualBackup,
                  icon: const Icon(LucideIcons.save, size: 14),
                  label: Text(isZh ? '立即备份一次' : 'Backup Now'),
                  style: FilledButton.styleFrom(backgroundColor: t.accent, foregroundColor: t.accentText),
                ),
              ],
            ),
          ],
        ),
      ),
      ),
      const SizedBox(height: 12),
      ScrubberSectionAnchor(
        title: isZh ? '导出模板库 & CAS 全量自包含备份恢复' : 'Export Templates & Full Backup/Restore',
        child: ArcCardSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isZh ? '导出模板库 & CAS 全量备份恢复' : 'Export Templates & Self-Contained Backup',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: t.accentSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      isZh ? '${c.exportTemplates.length} 个自定义模板' : '${c.exportTemplates.length} Templates',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: t.accent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                isZh
                    ? '全量备份包含所有文档快照、Word/LaTeX 导出模板与经 CAS 去重的 .docx/.zip 模板基底，换机导入即可零损耗恢复。'
                    : 'Bundles documents, snapshots, custom Word/LaTeX templates, and CAS-deduplicated .docx/.zip bases.',
                style: TextStyle(fontSize: 12, color: t.textSecondary),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => TemplateManagerModal(controller: c),
                      );
                    },
                    icon: const Icon(LucideIcons.layers, size: 14),
                    label: Text(isZh ? '管理 Word / LaTeX 模板库' : 'Manage Templates'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => TablePresetManagerModal(controller: c),
                      );
                    },
                    icon: const Icon(LucideIcons.table, size: 14),
                    label: Text(isZh ? '表格预设 (${c.tableStylePresets.length})' : 'Table Presets'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => LongQuoteConfigModal(controller: c),
                      );
                    },
                    icon: const Icon(LucideIcons.quote, size: 14),
                    label: Text(isZh ? '长引用规则' : 'Long Quotes'),
                  ),
                  FilledButton.icon(
                    onPressed: c.exportFullWorkspaceBackup,
                    icon: const Icon(LucideIcons.download, size: 14),
                    label: Text(isZh ? '导出全量自包含备份 (.json)' : 'Export Full Backup'),
                    style: FilledButton.styleFrom(backgroundColor: t.accent, foregroundColor: t.accentText),
                  ),
                  OutlinedButton.icon(
                    onPressed: c.restoreWorkspaceFromBackupFile,
                    icon: const Icon(LucideIcons.upload, size: 14),
                    label: Text(isZh ? '从备份文件恢复' : 'Restore Backup'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildDeviceTab(
    AppController c,
    AppSettingsModel s,
    ArcThemeTokens t,
    bool isZh,
    DeviceLayoutInfo layout,
  ) {
    String cornerModeLabel(DisplayCornerAdaptationMode m) {
      switch (m) {
        case DisplayCornerAdaptationMode.auto:
          return isZh ? '自动适配（推荐）' : 'Auto (Recommended)';
        case DisplayCornerAdaptationMode.standard:
          return isZh ? '标准圆角' : 'Standard';
        case DisplayCornerAdaptationMode.largeR:
          return isZh ? '大 R 角增强' : 'Large R-Corner';
        case DisplayCornerAdaptationMode.compact:
          return isZh ? '紧凑关闭' : 'Compact Off';
      }
    }

    String scrubberShapeLabel(ScrollScrubberShape sh) {
      switch (sh) {
        case ScrollScrubberShape.auto:
          return isZh ? '跟随主题' : 'Follow Theme';
        case ScrollScrubberShape.orb:
          return isZh ? '圆球' : 'Orb';
        case ScrollScrubberShape.squircle:
          return isZh ? '圆角矩形' : 'Squircle';
        case ScrollScrubberShape.m3Burst:
          return isZh ? 'M3E 花瓣' : 'M3E Burst';
        case ScrollScrubberShape.m3Clover:
          return isZh ? 'M3E 四叶' : 'M3E Clover';
      }
    }

    final resolvedScrubberShape =
        TouchScrollScrubber.resolveShape(t.themeId, s.scrollScrubber.shape);

    return [
      ArcCardSurface(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ScrubberSectionAnchor(
              title: isZh ? '大 R 角屏幕避让适配' : 'Display R-Corner Adaptation',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isZh ? '大 R 角屏幕避让适配' : 'Display R-Corner Adaptation',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary),
                        ),
                      ),
                      Text(
                        isZh
                            ? '当前生效 ${layout.cornerRadii.maxAll.round()}dp'
                            : 'Active ${layout.cornerRadii.maxAll.round()}dp',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: t.accent),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isZh
                        ? '自动读取 Android 12+ 屏幕硬件圆角半径与 iPhone/iPad 安全区，自适应缩进顶栏、底栏、悬浮抽屉与弹窗边角。'
                        : 'Reads Android 12+ hardware display corner radii and iOS/iPadOS safe areas to keep bars, drawers, and sheets clear of large rounded corners.',
                    style: TextStyle(fontSize: 11.5, color: t.textSecondary, height: 1.45),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final cm in DisplayCornerAdaptationMode.values)
                        ChoiceChip(
                          label: Text(cornerModeLabel(cm), style: const TextStyle(fontSize: 11.5)),
                          selected: s.displayCornerMode == cm,
                          onSelected: (_) {
                            c.triggerHaptic(HapticPattern.selection);
                            c.updateSettings(s.copyWith(displayCornerMode: cm));
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 22),
            ScrubberSectionAnchor(
              title: isZh ? '侧边滑动组件外观与尺寸' : 'Touch Scroll Scrubber Appearance',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isZh ? '侧边滑动组件外观与尺寸' : 'Touch Scroll Scrubber Appearance',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary),
                        ),
                      ),
                      Text(
                        '${s.scrollScrubber.size}px',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: t.accent),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isZh
                        ? '隐藏原生轨道与滚动条，仅保留右侧悬浮可拖动手柄；上下滑动时淡入并同步显示左侧章节胶囊，停滑 2 秒或点击其他区域提前淡出。'
                        : 'Native scrollbars and full-height tracks are hidden. Scrolling reveals a floating draggable handle on the right with a section pill on the left (fades after 2s idle or tap outside).',
                    style: TextStyle(fontSize: 11.5, color: t.textSecondary, height: 1.45),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(minHeight: 74),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: t.bgApp,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: t.borderStrong.withValues(alpha: 0.7)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Flexible(
                          child: ScrubberLabelPill(
                            title: isZh ? '第一章 研究背景与动机' : 'Ch.1 Background & Motivation',
                            percent: 38,
                            theme: t,
                          ),
                        ),
                        const SizedBox(width: 10),
                        ScrubberHandleGlyph(
                          shape: resolvedScrubberShape,
                          size: s.scrollScrubber.size.toDouble(),
                          theme: t,
                          rotationDeg: 34,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _sliderRow(
                    label: isZh ? '滑动组件大小 (px)' : 'Scrubber Handle Size',
                    valueLabel: '${s.scrollScrubber.size}px',
                    value: s.scrollScrubber.size.toDouble(),
                    min: 28,
                    max: 60,
                    onChanged: (v) => c.updateSettings(
                      s.copyWith(scrollScrubber: s.scrollScrubber.copyWith(size: v.round())),
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in [
                        (label: isZh ? '紧凑 32px' : 'Compact 32px', size: 32),
                        (label: isZh ? '标准 40px' : 'Standard 40px', size: 40),
                        (label: isZh ? '大号 50px' : 'Large 50px', size: 50),
                      ])
                        ChoiceChip(
                          label: Text(preset.label, style: const TextStyle(fontSize: 11.5)),
                          selected: s.scrollScrubber.size == preset.size,
                          onSelected: (_) {
                            c.triggerHaptic(HapticPattern.selection);
                            c.updateSettings(
                              s.copyWith(scrollScrubber: s.scrollScrubber.copyWith(size: preset.size)),
                            );
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isZh ? '滑块几何图形' : 'Scrubber Shape',
                    style: TextStyle(fontSize: 12, color: t.textSecondary),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final sh in ScrollScrubberShape.values)
                        ChoiceChip(
                          label: Text(scrubberShapeLabel(sh), style: const TextStyle(fontSize: 11.5)),
                          selected: s.scrollScrubber.shape == sh,
                          onSelected: (_) {
                            c.triggerHaptic(HapticPattern.selection);
                            c.updateSettings(
                              s.copyWith(scrollScrubber: s.scrollScrubber.copyWith(shape: sh)),
                            );
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: t.borderSubtle),
                  const SizedBox(height: 10),
                  _sliderRow(
                    label: isZh
                        ? '自由光标边缘滚动最大速度'
                        : 'Free Cursor Edge Scroll Max Speed',
                    valueLabel: '${s.freeCursorMaxScrollSpeed.round()} px/s',
                    value: s.freeCursorMaxScrollSpeed,
                    min: kFreeCursorMaxScrollSpeedMin,
                    max: kFreeCursorMaxScrollSpeedMax,
                    onChanged: (v) => c.updateSettings(
                      s.copyWith(
                        freeCursorMaxScrollSpeed:
                            normalizeFreeCursorMaxScrollSpeed((v / 100).round() * 100.0),
                      ),
                    ),
                  ),
                  Text(
                    isZh
                        ? '在页面顶部或底部左右移动自由光标时，横向滑动加速页面滚动的上限速度。'
                        : 'Max auto-scroll speed when swiping left/right with the free cursor near the top or bottom edge.',
                    style: TextStyle(fontSize: 11.5, color: t.textSecondary, height: 1.45),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in [
                        (label: isZh ? '柔和 800' : 'Gentle 800', speed: 800.0),
                        (label: isZh ? '标准 1600' : 'Standard 1600', speed: 1600.0),
                        (label: isZh ? '快速 2400' : 'Fast 2400', speed: 2400.0),
                        (label: isZh ? '极速 3200' : 'Turbo 3200', speed: 3200.0),
                      ])
                        ChoiceChip(
                          label: Text(preset.label, style: const TextStyle(fontSize: 11.5)),
                          selected: s.freeCursorMaxScrollSpeed.round() == preset.speed.round(),
                          onSelected: (_) {
                            c.triggerHaptic(HapticPattern.selection);
                            c.updateSettings(
                              s.copyWith(freeCursorMaxScrollSpeed: preset.speed),
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 22),
            ScrubberSectionAnchor(
              title: isZh ? '触感震动反馈' : 'Haptic Feedback',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(isZh ? '触感震动反馈' : 'Haptic Feedback',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final hi in HapticIntensity.values)
                        ChoiceChip(
                          label: Text(hi.wire, style: const TextStyle(fontSize: 12)),
                          selected: s.haptics.intensity == hi,
                          onSelected: (_) {
                            c.updateSettings(s.copyWith(
                              haptics: s.haptics.copyWith(intensity: hi, enabled: hi != HapticIntensity.off),
                            ));
                            c.triggerHaptic(HapticPattern.selection);
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 22),
            ScrubberSectionAnchor(
              title: isZh ? '审阅模式原文编辑防误触策略' : 'Review Mode Inline Editing Strategy',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(isZh ? '审阅模式原文编辑防误触策略' : 'Review Mode Inline Editing Strategy',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary)),
            const SizedBox(height: 4),
            Text(
              isZh
                  ? '审阅模式支持在原文上直接原地改稿（零闪烁、自适应长段落且保留蓝/红高亮）。选择点击原文时的键盘呼出策略：'
                  : 'Edit paragraphs directly inline in Review Mode. Choose how taps interact with highlights and text:',
              style: TextStyle(fontSize: 11.5, color: t.textSecondary, height: 1.45),
            ),
            const SizedBox(height: 8),
            for (final opt in const [
              (
                id: ReviewEditStrategy.smartSplit,
                zhTitle: '策略 A · 分区域智能防误触（推荐）',
                enTitle: 'Strategy A · Smart Region Split (Recommended)',
                zhDesc: '点蓝/红高亮只定位批注、不弹键盘；点普通正文直接原地落光标改稿；双击高亮也可编辑。',
                enDesc: 'Tap blue/red highlights to locate notes without keyboard; tap body text to edit; double-tap highlights to edit.',
              ),
              (
                id: ReviewEditStrategy.doubleTap,
                zhTitle: '策略 B · 浏览优先 / 双击编辑',
                enTitle: 'Strategy B · Browse First / Double-Tap',
                zhDesc: '单击段落任意处只浏览定位、绝不误弹键盘；双击段落任意处（或点右上角铅笔图标）进入原地编辑。',
                enDesc: 'Single taps only browse & locate without keyboard; double-tap or tap the pencil icon to edit inline.',
              ),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    c.triggerHaptic(HapticPattern.selection);
                    c.updateSettings(s.copyWith(reviewEditStrategy: opt.id));
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: s.reviewEditStrategy == opt.id
                          ? t.accentSoft
                          : t.bgApp,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: s.reviewEditStrategy == opt.id ? t.accent : t.borderSubtle,
                        width: s.reviewEditStrategy == opt.id ? 1.5 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isZh ? opt.zhTitle : opt.enTitle,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: s.reviewEditStrategy == opt.id ? t.accent : t.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isZh ? opt.zhDesc : opt.enDesc,
                          style: TextStyle(fontSize: 11.5, color: t.textSecondary, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const Divider(height: 22),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () {
                    (widget.onClose ?? () => Navigator.of(context).pop())();
                    widget.onOpenSync();
                  },
                  icon: const Icon(LucideIcons.wifi, size: 14),
                  label: Text(isZh ? '打开 E2EE 多端同步' : 'Open E2EE Sync'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    (widget.onClose ?? () => Navigator.of(context).pop())();
                    c.openTutorialReplay();
                  },
                  icon: const Icon(LucideIcons.bookOpen, size: 14),
                  label: Text(isZh ? '重播互动使用教程' : 'Replay Tutorial'),
                ),
              ],
            ),
                ],
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildAiTab(AppController c, AppSettingsModel s, ArcThemeTokens t, bool isZh) {
    final isLocalMode = s.aiProvider == 'ollama';
    final isCloudMode = s.aiProvider == 'openai-compatible';
    final effort = s.aiThinkingEffort;
    return [
      ScrubberSectionAnchor(
        title: isZh ? 'AI 模型接入与网关' : 'AI Provider & Gateway',
        child: ArcCardSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(isZh ? 'AI 模型接入与网关' : 'AI Provider & Gateway',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: Text(isZh ? '离线智能启发式（免 Key）' : 'Offline Heuristic'),
                  selected: s.aiProvider == 'offline-smart',
                  onSelected: (_) => c.updateSettings(s.copyWith(aiProvider: 'offline-smart')),
                ),
                ChoiceChip(
                  label: Text(isZh ? '云端 OpenAI 兼容 API' : 'Cloud OpenAI-Compatible'),
                  selected: isCloudMode,
                  onSelected: (_) {
                    final ep = s.aiEndpoint;
                    final isLocalEp = ep.contains('11434') ||
                        ep.contains('1234') ||
                        ep.contains('8080') ||
                        ep.contains('8000') ||
                        ep.contains('localhost') ||
                        ep.contains('127.0.0.1');
                    final next = s.copyWith(
                      aiProvider: 'openai-compatible',
                      aiEndpoint: isLocalEp ? 'https://api.siliconflow.cn/v1' : ep,
                      aiModel: (s.aiModel.contains(':') || s.aiModel == 'local-model')
                          ? 'Qwen/Qwen2.5-7B-Instruct'
                          : s.aiModel,
                    );
                    c.updateSettings(next);
                    _syncAiControllers(next);
                  },
                ),
                ChoiceChip(
                  label: Text(isZh ? '本地模型（不出本机）' : 'Local Model (On-Device)'),
                  selected: isLocalMode,
                  onSelected: (_) {
                    final isCloudEp = s.aiEndpoint.trim().startsWith('https://');
                    final next = s.copyWith(
                      aiProvider: 'ollama',
                      aiEndpoint:
                          (isCloudEp || s.aiEndpoint.trim().isEmpty) ? 'http://localhost:11434/v1' : s.aiEndpoint,
                      aiModel: (s.aiModel.trim().isEmpty ||
                              s.aiModel.contains('deepseek-chat') ||
                              s.aiModel.contains('gpt-') ||
                              s.aiModel.contains('glm-') ||
                              s.aiModel.contains('ernie-') ||
                              s.aiModel.contains('hunyuan-'))
                          ? 'qwen3:8b'
                          : s.aiModel,
                    );
                    c.updateSettings(next);
                    _syncAiControllers(next);
                  },
                ),
              ],
            ),
            if (isCloudMode) ...[
              const SizedBox(height: 12),
              Text(
                isZh ? '国内可访问免费模型（点击一键填入）：' : 'China-Accessible Free Models:',
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF16A34A)),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in kAiCloudFreePresets)
                    ChoiceChip(
                      label: Text(
                        '${isZh ? p.labelZh : p.labelEn}${p.badgeZh != null ? ' · ${isZh ? p.badgeZh : p.badgeEn}' : ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      selected: s.aiEndpoint == p.endpoint && s.aiModel == p.model,
                      onSelected: (_) {
                        final next = s.copyWith(aiEndpoint: p.endpoint, aiModel: p.model);
                        c.updateSettings(next);
                        _syncAiControllers(next);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                isZh ? '其他常用预设：' : 'Other Presets:',
                style: TextStyle(fontSize: 11.5, color: t.textMuted),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in kAiCloudGeneralPresets)
                    ChoiceChip(
                      label: Text(isZh ? p.labelZh : p.labelEn, style: const TextStyle(fontSize: 11)),
                      selected: s.aiEndpoint == p.endpoint && s.aiModel == p.model,
                      onSelected: (_) {
                        final next = s.copyWith(aiEndpoint: p.endpoint, aiModel: p.model);
                        c.updateSettings(next);
                        _syncAiControllers(next);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                isZh
                    ? '提示：上述国内平台均可直连，注册后生成免费 API Key/Token 填入下方即可。'
                    : 'Tip: Domestic providers above are directly accessible in China with a free API key.',
                style: TextStyle(fontSize: 11, color: t.textMuted),
              ),
            ],
            if (isLocalMode) ...[
              const SizedBox(height: 12),
              Text(
                isZh ? '本地模型运行后端预设：' : 'Local Runtime Presets:',
                style: TextStyle(fontSize: 11.5, color: t.textMuted),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in kAiLocalRuntimePresets)
                    ChoiceChip(
                      label: Text(isZh ? p.labelZh : p.labelEn, style: const TextStyle(fontSize: 11)),
                      selected: s.aiEndpoint == p.endpoint,
                      onSelected: (_) {
                        final next = s.copyWith(aiEndpoint: p.endpoint, aiModel: p.model);
                        c.updateSettings(next);
                        _syncAiControllers(next);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _aiLocalPathCtrl,
                onChanged: (v) => c.updateSettings(s.copyWith(aiLocalModelPath: v)),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: isZh ? '自定义本地模型路径（文件或目录）' : 'Custom Local Model Path',
                  hintText: isZh ? '/storage/.../Qwen3-8B.gguf 或模型目录' : '/path/to/model.gguf or folder',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      await c.pickLocalModelFile();
                      if (mounted) _syncAiControllers(c.settings);
                    },
                    icon: const Icon(LucideIcons.fileCode, size: 14),
                    label: Text(isZh ? '选择模型文件' : 'Pick File'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await c.pickLocalModelDirectory();
                      if (mounted) _syncAiControllers(c.settings);
                    },
                    icon: const Icon(LucideIcons.folderOpen, size: 14),
                    label: Text(isZh ? '选择目录' : 'Pick Folder'),
                  ),
                  if (s.aiLocalModelPath.trim().isNotEmpty)
                    TextButton.icon(
                      onPressed: () {
                        final next = s.copyWith(aiLocalModelPath: '');
                        c.updateSettings(next);
                        _syncAiControllers(next);
                      },
                      icon: const Icon(LucideIcons.x, size: 14),
                      label: Text(isZh ? '清空' : 'Clear'),
                    ),
                ],
              ),
            ],
            if (s.aiProvider != 'offline-smart') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _aiEndpointCtrl,
                onChanged: (v) => c.updateSettings(s.copyWith(aiEndpoint: v)),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: isZh ? '接口地址（Endpoint URL）' : 'Endpoint URL',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _aiModelCtrl,
                onChanged: (v) => c.updateSettings(s.copyWith(aiModel: v)),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: isZh ? '模型名称（Model Name）' : 'Model Name',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              if (isCloudMode) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _aiApiKeyCtrl,
                  obscureText: true,
                  onChanged: (v) => c.updateSettings(s.copyWith(aiApiKey: v)),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: isZh ? 'API Key（仅存本机）' : 'API Key (Local Only)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: t.bgApp,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        isZh ? '深度思考（Deep Thinking）' : 'Deep Thinking',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.textPrimary),
                      ),
                      subtitle: Text(
                        isZh ? '默认开启；云端与本地推理模型均适用' : 'Default On; applies to both Cloud & Local models',
                        style: TextStyle(fontSize: 11, color: t.textMuted),
                      ),
                      value: s.aiDeepThinking,
                      onChanged: (v) => c.updateSettings(s.copyWith(aiDeepThinking: v)),
                    ),
                    const SizedBox(height: 4),
                    Opacity(
                      opacity: s.aiDeepThinking ? 1.0 : 0.5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isZh ? '模型思考程度（Thinking Effort）' : 'Thinking Effort',
                            style: TextStyle(fontSize: 11.5, color: t.textSecondary),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final opt in const [
                                (id: 'low', zh: '低 (low)', en: 'Low'),
                                (id: 'medium', zh: '中 (medium)', en: 'Medium'),
                                (id: 'high', zh: '高 (high)', en: 'High'),
                              ])
                                ChoiceChip(
                                  label: Text(isZh ? opt.zh : opt.en, style: const TextStyle(fontSize: 11.5)),
                                  selected: effort == opt.id,
                                  onSelected: s.aiDeepThinking
                                      ? (_) => c.updateSettings(s.copyWith(aiThinkingEffort: opt.id))
                                      : null,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(
                isZh ? 'AI 智能词 / 句 / 段落修改' : 'AI Smart Word / Sentence / Paragraph Revision',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                isZh
                    ? '默认开启（支持普通编辑与审阅模式）；划词支持扩缩选循环、Skills、学术句库、批注约束与连贯性检验'
                    : 'Default On (Standard & Review modes); supports expand/shrink selection, Skills, Phrasebank & coherence check',
                style: TextStyle(fontSize: 11, color: t.textMuted),
              ),
              value: s.aiInlineRevisionEnabled,
              onChanged: (v) {
                c.triggerHaptic(HapticPattern.selection);
                c.updateSettings(s.copyWith(aiInlineRevisionEnabled: v));
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                ElevatedButton.icon(
                  onPressed: _testingAi
                      ? null
                      : () async {
                          setState(() => _testingAi = true);
                          final res = await AiGateway.testConnection(c.settings);
                          if (mounted) {
                            setState(() {
                              _testingAi = false;
                              _aiTestResult = res.message;
                            });
                          }
                        },
                  icon: const Icon(LucideIcons.plugZap, size: 14),
                  label: Text(_testingAi ? '...' : (isZh ? '测试连接' : 'Test Connection')),
                ),
                if (_aiTestResult != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(_aiTestResult!, style: TextStyle(fontSize: 12, color: t.accent)),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
      ),
      const SizedBox(height: 12),
      ScrubberSectionAnchor(
        title: isZh ? '内置学术与降 AI Skills' : 'Built-in Academic & De-AI Skills',
        child: ArcCardSurface(
          padding: const EdgeInsets.all(14),
          child: Builder(
          builder: (context) {
            final mergedSkills = SkillRegistry.resolveMerged(s.skills);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(isZh ? '内置学术与降 AI Skills' : 'Built-in Academic & De-AI Skills',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: t.textPrimary)),
                const SizedBox(height: 6),
                ...mergedSkills.map((sk) {
                  final langLabel = sk.language == 'zh'
                      ? (isZh ? '中文' : 'ZH')
                      : sk.language == 'en'
                          ? 'English'
                          : (isZh ? '中英双语' : 'ZH/EN');
                  return SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(
                            sk.name,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: t.textPrimary),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: t.accentSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            langLabel,
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: t.accent),
                          ),
                        ),
                      ],
                    ),
                    subtitle: Text(sk.description, style: TextStyle(fontSize: 11, color: t.textMuted)),
                    value: sk.enabled,
                    onChanged: (v) {
                      final next = mergedSkills
                          .map((item) => item.id == sk.id ? item.copyWith(enabled: v) : item)
                          .toList();
                      c.updateSettings(s.copyWith(skills: next));
                    },
                  );
                }),
              ],
            );
          },
        ),
      ),
      ),
    ];
  }

  List<Widget> _buildAboutTab(ArcThemeTokens t, bool isZh) {
    return [
      ScrubberSectionAnchor(
        title: isZh ? '关于文溯' : 'About ArcVault',
        child: ArcCardSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ArcVaultLogo(size: 36, themeId: t.themeId),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('ArcVault · 文溯 Mobile v0.4.0',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: t.textPrimary)),
                      Text(isZh ? 'Flutter 手机 & 平板原生端 · MIT 开源协议' : 'Flutter Mobile & Tablet · MIT License',
                          style: TextStyle(fontSize: 12, color: t.textMuted)),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            Row(
              children: [
                Icon(LucideIcons.scale, size: 15, color: t.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    isZh
                        ? '致谢与开源许可 (${kOpenSourceProjects.length})'
                        : 'Open Source Credits & Licenses (${kOpenSourceProjects.length})',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: t.textPrimary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              isZh
                  ? '本软件的构建离不开以下优秀开源项目（轻点链接可复制项目主页）'
                  : 'Built with the following open-source projects (tap link to copy)',
              style: TextStyle(fontSize: 11, color: t.textMuted),
            ),
            const SizedBox(height: 10),
            ...kOpenSourceProjects.map((p) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: t.bgSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              p.name,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: t.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: t.accentSoft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              p.license,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: t.accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${isZh ? '作者：' : 'Author: '}${p.author}',
                        style: TextStyle(fontSize: 11, color: t.textMuted),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isZh ? p.descriptionZh : p.descriptionEn,
                        style: TextStyle(fontSize: 11.5, height: 1.45, color: t.textSecondary),
                      ),
                      const SizedBox(height: 5),
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () async {
                          await Clipboard.setData(ClipboardData(text: p.url));
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              duration: const Duration(seconds: 2),
                              content: Text(
                                isZh ? '已复制项目地址：${p.url}' : 'Copied URL: ${p.url}',
                              ),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(LucideIcons.externalLink, size: 11, color: t.accent),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  p.url,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: t.accent,
                                    decoration: TextDecoration.underline,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                )),
          ],
        ),
      ),
      ),
    ];
  }

  Widget _sliderRow({
    required String label,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required void Function(double) onChanged,
  }) {
    final t = context.arcTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: t.textSecondary)),
            Text(valueLabel, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: t.accent)),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _ThemeSwatchWidget extends StatelessWidget {
  const _ThemeSwatchWidget({
    required this.themeId,
    required this.monetSeed,
  });

  final MobileThemeId themeId;
  final int monetSeed;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color side;
    final Color accent;
    switch (themeId) {
      case MobileThemeId.light:
        bg = const Color(0xFFF6F7FB);
        side = const Color(0xFFFFFFFF);
        accent = const Color(0xFF3B5BDB);
      case MobileThemeId.dark:
        bg = const Color(0xFF0D1117);
        side = const Color(0xFF141A23);
        accent = const Color(0xFF60A5FA);
      case MobileThemeId.paper:
        bg = const Color(0xFFF3EDE0);
        side = const Color(0xFFFAF6EC);
        accent = const Color(0xFF8C5A2B);
      case MobileThemeId.m3Expressive:
        bg = const Color(0xFFF4EFFA);
        side = const Color(0xFFFDFBFF);
        accent = Color(monetSeed);
    }

    return Container(
      width: 44,
      height: 32,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            width: 14,
            decoration: BoxDecoration(
              color: side,
              borderRadius: const BorderRadius.horizontal(left: Radius.circular(6)),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    height: 5,
                    width: 16,
                    decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    height: 4,
                    width: 20,
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
