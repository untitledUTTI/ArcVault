import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/archive_models.dart';

/// Built-in Google Fonts families bundled via the `google_fonts` catalog.
enum ArcGoogleFont {
  notoSansSc(
    familyName: 'Noto Sans SC',
    labelZh: '思源黑体 (Noto Sans SC)',
    labelEn: 'Noto Sans SC',
    fallback: ['Noto Sans SC', 'PingFang SC', 'Roboto', 'sans-serif'],
  ),
  notoSerifSc(
    familyName: 'Noto Serif SC',
    labelZh: '思源宋体 (Noto Serif SC)',
    labelEn: 'Noto Serif SC',
    fallback: ['Noto Serif SC', 'Songti SC', 'Noto Serif CJK SC', 'serif'],
  ),
  lxgwWenKaiTc(
    familyName: 'LXGW WenKai TC',
    labelZh: '霞鹜文楷 (LXGW WenKai TC)',
    labelEn: 'LXGW WenKai TC',
    fallback: ['LXGW WenKai TC', 'LXGW WenKai', 'Kaiti SC', 'serif'],
  ),
  zcoolXiaoWei(
    familyName: 'ZCOOL XiaoWei',
    labelZh: '站酷小薇体 (ZCOOL XiaoWei)',
    labelEn: 'ZCOOL XiaoWei',
    fallback: ['ZCOOL XiaoWei', 'Noto Serif SC', 'Songti SC', 'serif'],
  );

  const ArcGoogleFont({
    required this.familyName,
    required this.labelZh,
    required this.labelEn,
    required this.fallback,
  });

  final String familyName;
  final String labelZh;
  final String labelEn;
  final List<String> fallback;
}

/// Resolves UI & editor typography across Google Fonts, system fonts, and custom stacks.
class ArcTypography {
  ArcTypography._();

  static const List<String> _defaultUiFallback = [
    'SF Pro Text',
    'Segoe UI',
    'Roboto',
    'Helvetica Neue',
    'Noto Sans SC',
    'PingFang SC',
    'sans-serif',
  ];

  static const List<String> _defaultEditorFallback = [
    'SF Pro Text',
    'Segoe UI',
    'Roboto',
    'Helvetica Neue',
    'Noto Sans SC',
    'PingFang SC',
    'sans-serif',
  ];

  /// Strips unsafe style punctuation and trims whitespace from a user-entered font name.
  static String sanitizeFontName(String raw) {
    return raw.trim().replaceAll(RegExp(r'[;{}\x27"]'), '').trim();
  }

  /// Splits a comma-separated custom font stack into primary font and fallback chain.
  static ({String? primary, List<String> fallback}) parseCustomFontStack(
    String raw,
    List<String> defaultFallback,
  ) {
    final parts = raw
        .split(',')
        .map(sanitizeFontName)
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      return (primary: null, fallback: defaultFallback);
    }
    return (
      primary: parts.first,
      fallback: [...parts.skip(1), ...defaultFallback],
    );
  }

  /// Returns the [ArcGoogleFont] backing a [UiFontPreset], if any.
  static ArcGoogleFont? googleFontForUiPreset(UiFontPreset preset) {
    switch (preset) {
      case UiFontPreset.notoSansSc:
        return ArcGoogleFont.notoSansSc;
      case UiFontPreset.serif:
        return ArcGoogleFont.notoSerifSc;
      case UiFontPreset.wenkai:
        return ArcGoogleFont.lxgwWenKaiTc;
      case UiFontPreset.xiaowei:
        return ArcGoogleFont.zcoolXiaoWei;
      case UiFontPreset.systemSans:
      case UiFontPreset.pingfang:
      case UiFontPreset.rounded:
      case UiFontPreset.custom:
        return null;
    }
  }

  /// Returns the [ArcGoogleFont] backing an [EditorFontPreset], if any.
  static ArcGoogleFont? googleFontForEditorPreset(EditorFontPreset preset) {
    switch (preset) {
      case EditorFontPreset.notoSansSc:
        return ArcGoogleFont.notoSansSc;
      case EditorFontPreset.academicSerif:
        return ArcGoogleFont.notoSerifSc;
      case EditorFontPreset.wenkai:
        return ArcGoogleFont.lxgwWenKaiTc;
      case EditorFontPreset.xiaowei:
        return ArcGoogleFont.zcoolXiaoWei;
      case EditorFontPreset.sans:
      case EditorFontPreset.mono:
      case EditorFontPreset.custom:
        return null;
    }
  }

  /// Localized display label for a [UiFontPreset].
  static String uiPresetLabel(UiFontPreset preset, {required bool isZh}) {
    final gf = googleFontForUiPreset(preset);
    if (gf != null) {
      return isZh ? gf.labelZh : gf.labelEn;
    }
    switch (preset) {
      case UiFontPreset.systemSans:
        return isZh ? '系统无衬线' : 'System Sans';
      case UiFontPreset.pingfang:
        return isZh ? '苹果 / 鸿蒙无衬线' : 'PingFang / HarmonyOS';
      case UiFontPreset.rounded:
        return isZh ? '圆润几何体' : 'Rounded Geometric';
      case UiFontPreset.custom:
        return isZh ? '自定义本机字体' : 'Custom Font';
      case UiFontPreset.notoSansSc:
      case UiFontPreset.serif:
      case UiFontPreset.wenkai:
      case UiFontPreset.xiaowei:
        return preset.wire;
    }
  }

  /// Short subtitle describing a [UiFontPreset].
  static String uiPresetSubtitle(UiFontPreset preset, {required bool isZh}) {
    switch (preset) {
      case UiFontPreset.systemSans:
        return isZh ? '系统默认清晰无衬线' : 'Default platform sans-serif';
      case UiFontPreset.notoSansSc:
        return isZh ? '现代均衡 · Google Fonts' : 'Clean modern sans · Google Fonts';
      case UiFontPreset.serif:
        return isZh ? '人文刊物 · Google Fonts' : 'Editorial serif · Google Fonts';
      case UiFontPreset.wenkai:
        return isZh ? '温润手写 · Google Fonts' : 'Humanist kai · Google Fonts';
      case UiFontPreset.xiaowei:
        return isZh ? '雅致秀丽 · Google Fonts' : 'Calligraphic display · Google Fonts';
      case UiFontPreset.pingfang:
        return isZh ? 'PingFang SC / HarmonyOS' : 'PingFang SC / HarmonyOS Sans';
      case UiFontPreset.rounded:
        return isZh ? 'SF Pro Rounded / 幼圆' : 'SF Pro Rounded / Nunito';
      case UiFontPreset.custom:
        return isZh ? '输入本机已安装字体名' : 'Specify local system font name';
    }
  }

  /// Localized display label for an [EditorFontPreset].
  static String editorPresetLabel(EditorFontPreset preset, {required bool isZh}) {
    final gf = googleFontForEditorPreset(preset);
    if (gf != null) {
      return isZh ? gf.labelZh : gf.labelEn;
    }
    switch (preset) {
      case EditorFontPreset.sans:
        return isZh ? '现代无衬线' : 'Modern Sans';
      case EditorFontPreset.mono:
        return isZh ? '等宽代码体' : 'Monospace';
      case EditorFontPreset.custom:
        return isZh ? '自定义本机字体' : 'Custom Font';
      case EditorFontPreset.notoSansSc:
      case EditorFontPreset.academicSerif:
      case EditorFontPreset.wenkai:
      case EditorFontPreset.xiaowei:
        return preset.wire;
    }
  }

  /// Short subtitle describing an [EditorFontPreset].
  static String editorPresetSubtitle(EditorFontPreset preset, {required bool isZh}) {
    switch (preset) {
      case EditorFontPreset.sans:
        return isZh ? '清晰高对比 · 系统默认' : 'Crisp contrast · Platform default';
      case EditorFontPreset.notoSansSc:
        return isZh ? '结构严谨 · Google Fonts' : 'Balanced CJK sans · Google Fonts';
      case EditorFontPreset.academicSerif:
        return isZh ? '论文长文衬线 · Google Fonts' : 'Academic serif · Google Fonts';
      case EditorFontPreset.wenkai:
        return isZh ? '手写文楷 · Google Fonts' : 'Literary kai · Google Fonts';
      case EditorFontPreset.xiaowei:
        return isZh ? '复古宋体风 · Google Fonts' : 'Stylized serif · Google Fonts';
      case EditorFontPreset.mono:
        return isZh ? 'LaTeX / 代码等宽对齐' : 'Monospaced LaTeX & code alignment';
      case EditorFontPreset.custom:
        return isZh ? '输入本机已安装字体名' : 'Specify local system font name';
    }
  }

  /// Applies a built-in [ArcGoogleFont] to [baseStyle], respecting runtime fetching config.
  static TextStyle applyGoogleFont(ArcGoogleFont font, TextStyle baseStyle) {
    if (!GoogleFonts.config.allowRuntimeFetching) {
      return baseStyle.copyWith(
        fontFamily: font.familyName,
        fontFamilyFallback: font.fallback,
      );
    }
    final TextStyle styled = switch (font) {
      ArcGoogleFont.notoSansSc => GoogleFonts.notoSansSc(textStyle: baseStyle),
      ArcGoogleFont.notoSerifSc => GoogleFonts.notoSerifSc(textStyle: baseStyle),
      ArcGoogleFont.lxgwWenKaiTc => GoogleFonts.lxgwWenKaiTc(textStyle: baseStyle),
      ArcGoogleFont.zcoolXiaoWei => GoogleFonts.zcoolXiaoWei(textStyle: baseStyle),
    };
    return styled.copyWith(fontFamilyFallback: font.fallback);
  }

  /// Applies a built-in [ArcGoogleFont] to [baseTheme], respecting runtime fetching config.
  static TextTheme applyGoogleFontTextTheme(
    ArcGoogleFont font,
    TextTheme baseTheme,
  ) {
    if (!GoogleFonts.config.allowRuntimeFetching) {
      return baseTheme.apply(
        fontFamily: font.familyName,
        fontFamilyFallback: font.fallback,
      );
    }
    TextStyle? styleSlot(TextStyle? s) =>
        s == null ? null : applyGoogleFont(font, s);
    return baseTheme.copyWith(
      displayLarge: styleSlot(baseTheme.displayLarge),
      displayMedium: styleSlot(baseTheme.displayMedium),
      displaySmall: styleSlot(baseTheme.displaySmall),
      headlineLarge: styleSlot(baseTheme.headlineLarge),
      headlineMedium: styleSlot(baseTheme.headlineMedium),
      headlineSmall: styleSlot(baseTheme.headlineSmall),
      titleLarge: styleSlot(baseTheme.titleLarge),
      titleMedium: styleSlot(baseTheme.titleMedium),
      titleSmall: styleSlot(baseTheme.titleSmall),
      bodyLarge: styleSlot(baseTheme.bodyLarge),
      bodyMedium: styleSlot(baseTheme.bodyMedium),
      bodySmall: styleSlot(baseTheme.bodySmall),
      labelLarge: styleSlot(baseTheme.labelLarge),
      labelMedium: styleSlot(baseTheme.labelMedium),
      labelSmall: styleSlot(baseTheme.labelSmall),
    );
  }

  /// Resolves the Material [TextTheme] for UI chrome from [typography].
  static TextTheme resolveUiTextTheme(
    TextTheme baseTheme,
    TypographySettingsModel typography,
  ) {
    final gf = googleFontForUiPreset(typography.uiFontPreset);
    if (gf != null) {
      return applyGoogleFontTextTheme(gf, baseTheme);
    }
    switch (typography.uiFontPreset) {
      case UiFontPreset.pingfang:
        return baseTheme.apply(
          fontFamily: 'PingFang SC',
          fontFamilyFallback: const ['HarmonyOS Sans SC', 'Noto Sans SC', 'sans-serif'],
        );
      case UiFontPreset.rounded:
        return baseTheme.apply(
          fontFamily: 'SF Pro Rounded',
          fontFamilyFallback: const ['Nunito', 'YouYuan', 'sans-serif'],
        );
      case UiFontPreset.custom:
        final parsed = parseCustomFontStack(
          typography.uiFontCustom,
          _defaultUiFallback,
        );
        if (parsed.primary != null) {
          return baseTheme.apply(
            fontFamily: parsed.primary,
            fontFamilyFallback: parsed.fallback,
          );
        }
        return baseTheme;
      case UiFontPreset.systemSans:
      case UiFontPreset.notoSansSc:
      case UiFontPreset.serif:
      case UiFontPreset.wenkai:
      case UiFontPreset.xiaowei:
        return baseTheme;
    }
  }

  /// Resolves a single [TextStyle] for UI font previews from [typography].
  static TextStyle resolveUiTextStyle(
    TypographySettingsModel typography, {
    required TextStyle baseStyle,
  }) {
    final gf = googleFontForUiPreset(typography.uiFontPreset);
    if (gf != null) {
      return applyGoogleFont(gf, baseStyle);
    }
    switch (typography.uiFontPreset) {
      case UiFontPreset.pingfang:
        return baseStyle.copyWith(
          fontFamily: 'PingFang SC',
          fontFamilyFallback: const ['HarmonyOS Sans SC', 'Noto Sans SC', 'sans-serif'],
        );
      case UiFontPreset.rounded:
        return baseStyle.copyWith(
          fontFamily: 'SF Pro Rounded',
          fontFamilyFallback: const ['Nunito', 'YouYuan', 'sans-serif'],
        );
      case UiFontPreset.custom:
        final parsed = parseCustomFontStack(
          typography.uiFontCustom,
          _defaultUiFallback,
        );
        if (parsed.primary != null) {
          return baseStyle.copyWith(
            fontFamily: parsed.primary,
            fontFamilyFallback: parsed.fallback,
          );
        }
        return baseStyle;
      case UiFontPreset.systemSans:
      case UiFontPreset.notoSansSc:
      case UiFontPreset.serif:
      case UiFontPreset.wenkai:
      case UiFontPreset.xiaowei:
        return baseStyle;
    }
  }

  /// Resolves the [TextStyle] for the document editor, Markdown preview, and review panes.
  static TextStyle resolveEditorTextStyle(
    TypographySettingsModel typography, {
    TextStyle baseStyle = const TextStyle(),
    bool applySizeAndHeight = true,
  }) {
    final sized = applySizeAndHeight
        ? baseStyle.copyWith(
            fontSize: typography.editorFontSize,
            height: typography.editorLineHeight,
          )
        : baseStyle;

    final gf = googleFontForEditorPreset(typography.editorFontPreset);
    if (gf != null) {
      return applyGoogleFont(gf, sized);
    }

    switch (typography.editorFontPreset) {
      case EditorFontPreset.mono:
        return sized.copyWith(
          fontFamily: 'monospace',
          fontFamilyFallback: const [
            'JetBrains Mono',
            'Cascadia Code',
            'Fira Code',
            'Consolas',
          ],
        );
      case EditorFontPreset.custom:
        final parsed = parseCustomFontStack(
          typography.editorFontCustom,
          _defaultEditorFallback,
        );
        if (parsed.primary != null) {
          return sized.copyWith(
            fontFamily: parsed.primary,
            fontFamilyFallback: parsed.fallback,
          );
        }
        return sized;
      case EditorFontPreset.sans:
      case EditorFontPreset.notoSansSc:
      case EditorFontPreset.academicSerif:
      case EditorFontPreset.wenkai:
      case EditorFontPreset.xiaowei:
        return sized.copyWith(fontFamilyFallback: _defaultEditorFallback);
    }
  }
}
