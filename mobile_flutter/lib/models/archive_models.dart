import 'dart:convert';

enum SpaceKind {
  paper('paper'),
  office('office'),
  writing('writing'),
  vault('vault');

  const SpaceKind(this.wire);
  final String wire;

  static SpaceKind fromWire(String? raw) =>
      SpaceKind.values.firstWhere((e) => e.wire == raw, orElse: () => SpaceKind.paper);
}

enum BackupFormat {
  markdown('markdown'),
  latex('latex'),
  both('both');

  const BackupFormat(this.wire);
  final String wire;

  static BackupFormat fromWire(String? raw) =>
      BackupFormat.values.firstWhere((e) => e.wire == raw, orElse: () => BackupFormat.both);
}

enum EditorFormat {
  markdown('markdown'),
  latex('latex');

  const EditorFormat(this.wire);
  final String wire;

  static EditorFormat fromWire(String? raw) =>
      EditorFormat.values.firstWhere((e) => e.wire == raw, orElse: () => EditorFormat.markdown);
}

enum LocaleId {
  zhCN('zh-CN'),
  enUS('en-US');

  const LocaleId(this.wire);
  final String wire;

  bool get isZh => this == LocaleId.zhCN;

  static LocaleId fromWire(String? raw) =>
      raw == 'en-US' ? LocaleId.enUS : LocaleId.zhCN;
}

/// Mobile theme set (4 themes):
/// celestial-optics, weather-live, and liquid-glass are removed on mobile.
enum MobileThemeId {
  light('light'),
  dark('dark'),
  paper('paper'),
  m3Expressive('m3-expressive');

  const MobileThemeId(this.wire);
  final String wire;

  static MobileThemeId fromWire(String? raw) {
    if (raw == 'celestial-optics' || raw == 'weather-live' || raw == 'liquid-glass') {
      return MobileThemeId.light;
    }
    return MobileThemeId.values.firstWhere(
      (e) => e.wire == raw,
      orElse: () => MobileThemeId.light,
    );
  }
}

enum MonetStyle {
  tonalSpot('tonal-spot'),
  neutral('neutral'),
  monochrome('monochrome'),
  vibrant('vibrant'),
  rainbow('rainbow'),
  expressive('expressive'),
  fantasy('fantasy'),
  content('content'),
  fruitSalad('fruit-salad'),
  fidelity('fidelity');

  const MonetStyle(this.wire);
  final String wire;

  static MonetStyle fromWire(String? raw) =>
      MonetStyle.values.firstWhere((e) => e.wire == raw, orElse: () => MonetStyle.expressive);
}

class MonetSettingsModel {
  const MonetSettingsModel({
    this.seedColor = '#6750a4',
    this.style = MonetStyle.expressive,
    this.isDark = false,
    this.contrastLevel = 0.0,
    this.extractedSeeds = const [],
    this.wallpaperThumbDataUrl,
  });

  final String seedColor;
  final MonetStyle style;
  final bool isDark;
  final double contrastLevel;
  final List<String> extractedSeeds;
  final String? wallpaperThumbDataUrl;

  MonetSettingsModel copyWith({
    String? seedColor,
    MonetStyle? style,
    bool? isDark,
    double? contrastLevel,
    List<String>? extractedSeeds,
    String? wallpaperThumbDataUrl,
  }) {
    return MonetSettingsModel(
      seedColor: seedColor ?? this.seedColor,
      style: style ?? this.style,
      isDark: isDark ?? this.isDark,
      contrastLevel: contrastLevel ?? this.contrastLevel,
      extractedSeeds: extractedSeeds ?? this.extractedSeeds,
      wallpaperThumbDataUrl: wallpaperThumbDataUrl ?? this.wallpaperThumbDataUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'seedColor': seedColor,
        'style': style.wire,
        'isDark': isDark,
        'contrastLevel': contrastLevel,
        'extractedSeeds': extractedSeeds,
        if (wallpaperThumbDataUrl != null) 'wallpaperThumbDataUrl': wallpaperThumbDataUrl,
      };

  factory MonetSettingsModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const MonetSettingsModel();
    return MonetSettingsModel(
      seedColor: (json['seedColor'] as String?) ?? '#6750a4',
      style: MonetStyle.fromWire(json['style'] as String?),
      isDark: json['isDark'] == true,
      contrastLevel: (json['contrastLevel'] as num?)?.toDouble().clamp(-1.0, 1.0) ?? 0.0,
      extractedSeeds: (json['extractedSeeds'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      wallpaperThumbDataUrl: json['wallpaperThumbDataUrl'] as String?,
    );
  }
}

enum AiPrivacyPolicy {
  cloudOrLocal('cloud-or-local'),
  localOnly('local-only'),
  disabled('disabled');

  const AiPrivacyPolicy(this.wire);
  final String wire;

  static AiPrivacyPolicy fromWire(String? raw) => AiPrivacyPolicy.values
      .firstWhere((e) => e.wire == raw, orElse: () => AiPrivacyPolicy.cloudOrLocal);
}

enum AnnotationType {
  comment('comment'),
  revision('revision');

  const AnnotationType(this.wire);
  final String wire;

  static AnnotationType fromWire(String? raw) =>
      raw == 'revision' ? AnnotationType.revision : AnnotationType.comment;
}

enum RevisionKind {
  delete('delete'),
  insert('insert'),
  replace('replace');

  const RevisionKind(this.wire);
  final String wire;

  static RevisionKind fromWire(String? raw) =>
      RevisionKind.values.firstWhere((e) => e.wire == raw, orElse: () => RevisionKind.replace);
}

enum AnnotationStatus {
  open('open'),
  accepted('accepted'),
  rejected('rejected'),
  resolved('resolved');

  const AnnotationStatus(this.wire);
  final String wire;

  static AnnotationStatus fromWire(String? raw) =>
      AnnotationStatus.values.firstWhere((e) => e.wire == raw, orElse: () => AnnotationStatus.open);
}

class AnnotationReply {
  const AnnotationReply({
    required this.id,
    required this.author,
    required this.date,
    required this.text,
  });

  final String id;
  final String author;
  final String date;
  final String text;

  Map<String, dynamic> toJson() => {
        'id': id,
        'author': author,
        'date': date,
        'text': text,
      };

  factory AnnotationReply.fromJson(Map<String, dynamic> json) => AnnotationReply(
        id: json['id']?.toString() ?? '',
        author: json['author']?.toString() ?? '',
        date: json['date']?.toString() ?? '',
        text: json['text']?.toString() ?? '',
      );
}

class AnnotationItem {
  const AnnotationItem({
    required this.id,
    required this.type,
    this.revisionKind,
    required this.author,
    required this.date,
    this.commentText,
    required this.originalText,
    this.suggestedText,
    required this.anchorStart,
    required this.anchorEnd,
    required this.status,
    this.replies = const [],
  });

  final String id;
  final AnnotationType type;
  final RevisionKind? revisionKind;
  final String author;
  final String date;
  final String? commentText;
  final String originalText;
  final String? suggestedText;
  final int anchorStart;
  final int anchorEnd;
  final AnnotationStatus status;
  final List<AnnotationReply> replies;

  AnnotationItem copyWith({
    String? id,
    AnnotationType? type,
    RevisionKind? revisionKind,
    String? author,
    String? date,
    String? commentText,
    String? originalText,
    String? suggestedText,
    int? anchorStart,
    int? anchorEnd,
    AnnotationStatus? status,
    List<AnnotationReply>? replies,
  }) {
    return AnnotationItem(
      id: id ?? this.id,
      type: type ?? this.type,
      revisionKind: revisionKind ?? this.revisionKind,
      author: author ?? this.author,
      date: date ?? this.date,
      commentText: commentText ?? this.commentText,
      originalText: originalText ?? this.originalText,
      suggestedText: suggestedText ?? this.suggestedText,
      anchorStart: anchorStart ?? this.anchorStart,
      anchorEnd: anchorEnd ?? this.anchorEnd,
      status: status ?? this.status,
      replies: replies ?? this.replies,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.wire,
        if (revisionKind != null) 'revisionKind': revisionKind!.wire,
        'author': author,
        'date': date,
        if (commentText != null) 'commentText': commentText,
        'originalText': originalText,
        if (suggestedText != null) 'suggestedText': suggestedText,
        'anchorStart': anchorStart,
        'anchorEnd': anchorEnd,
        'status': status.wire,
        'replies': replies.map((r) => r.toJson()).toList(),
      };

  factory AnnotationItem.fromJson(Map<String, dynamic> json) => AnnotationItem(
        id: json['id']?.toString() ?? '',
        type: AnnotationType.fromWire(json['type'] as String?),
        revisionKind: json['revisionKind'] != null
            ? RevisionKind.fromWire(json['revisionKind'] as String?)
            : null,
        author: json['author']?.toString() ?? '',
        date: json['date']?.toString() ?? '',
        commentText: json['commentText'] as String?,
        originalText: json['originalText']?.toString() ?? '',
        suggestedText: json['suggestedText'] as String?,
        anchorStart: (json['anchorStart'] as num?)?.toInt() ?? 0,
        anchorEnd: (json['anchorEnd'] as num?)?.toInt() ?? 0,
        status: AnnotationStatus.fromWire(json['status'] as String?),
        replies: (json['replies'] as List<dynamic>?)
                ?.map((e) => AnnotationReply.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
      );
}

class CoverRule {
  const CoverRule({
    required this.documentId,
    required this.coverEndBlockIndex,
    required this.remember,
    required this.coverBlockCount,
  });

  final String documentId;
  final int coverEndBlockIndex;
  final bool remember;
  final int coverBlockCount;

  CoverRule copyWith({
    String? documentId,
    int? coverEndBlockIndex,
    bool? remember,
    int? coverBlockCount,
  }) =>
      CoverRule(
        documentId: documentId ?? this.documentId,
        coverEndBlockIndex: coverEndBlockIndex ?? this.coverEndBlockIndex,
        remember: remember ?? this.remember,
        coverBlockCount: coverBlockCount ?? this.coverBlockCount,
      );

  Map<String, dynamic> toJson() => {
        'documentId': documentId,
        'coverEndBlockIndex': coverEndBlockIndex,
        'remember': remember,
        'coverBlockCount': coverBlockCount,
      };

  factory CoverRule.fromJson(Map<String, dynamic>? json, String fallbackDocId) {
    if (json == null) {
      return CoverRule(
        documentId: fallbackDocId,
        coverEndBlockIndex: 0,
        remember: false,
        coverBlockCount: 0,
      );
    }
    return CoverRule(
      documentId: json['documentId']?.toString() ?? fallbackDocId,
      coverEndBlockIndex: (json['coverEndBlockIndex'] as num?)?.toInt() ?? 0,
      remember: json['remember'] == true,
      coverBlockCount: (json['coverBlockCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class CitationSidecarEntry {
  const CitationSidecarEntry({
    required this.placeholder,
    required this.provider,
    required this.rawXml,
    required this.displayText,
  });

  final String placeholder;
  final String provider; // 'zotero' | 'endnote' | 'word-field'
  final String rawXml;
  final String displayText;

  Map<String, dynamic> toJson() => {
        'placeholder': placeholder,
        'provider': provider,
        'rawXml': rawXml,
        'displayText': displayText,
      };

  factory CitationSidecarEntry.fromJson(Map<String, dynamic> json) => CitationSidecarEntry(
        placeholder: json['placeholder']?.toString() ?? '',
        provider: json['provider']?.toString() ?? 'word-field',
        rawXml: json['rawXml']?.toString() ?? '',
        displayText: json['displayText']?.toString() ?? '',
      );
}

class DocxSectionBreakEntry {
  const DocxSectionBreakEntry({
    required this.id,
    this.breakType = 'nextPage',
    required this.sectPrXml,
  });

  final String id;
  final String breakType; // 'nextPage' | 'continuous' | 'evenPage' | 'oddPage'
  final String sectPrXml;

  Map<String, dynamic> toJson() => {
        'id': id,
        'breakType': breakType,
        'sectPrXml': sectPrXml,
      };

  factory DocxSectionBreakEntry.fromJson(Map<String, dynamic> json) => DocxSectionBreakEntry(
        id: json['id']?.toString() ?? '',
        breakType: normalizeBreakType(json['breakType']?.toString()),
        sectPrXml: json['sectPrXml']?.toString() ?? '',
      );

  static String normalizeBreakType(String? raw) {
    switch (raw) {
      case 'continuous':
      case 'evenPage':
      case 'oddPage':
      case 'nextPage':
        return raw!;
      default:
        return 'nextPage';
    }
  }
}

class HeaderFooterSlotConfig {
  const HeaderFooterSlotConfig({
    this.left = '',
    this.center = '',
    this.right = '',
    this.showRule,
  });

  final String left;
  final String center;
  final String right;
  final bool? showRule;

  HeaderFooterSlotConfig copyWith({
    String? left,
    String? center,
    String? right,
    bool? showRule,
  }) =>
      HeaderFooterSlotConfig(
        left: left ?? this.left,
        center: center ?? this.center,
        right: right ?? this.right,
        showRule: showRule ?? this.showRule,
      );

  Map<String, dynamic> toJson() => {
        'left': left,
        'center': center,
        'right': right,
        if (showRule != null) 'showRule': showRule,
      };

  factory HeaderFooterSlotConfig.fromJson(
    Map<String, dynamic>? json, {
    bool? defaultShowRule,
  }) {
    if (json == null) {
      return HeaderFooterSlotConfig(showRule: defaultShowRule);
    }
    return HeaderFooterSlotConfig(
      left: json['left']?.toString() ?? '',
      center: json['center']?.toString() ?? '',
      right: json['right']?.toString() ?? '',
      showRule: json['showRule'] is bool ? json['showRule'] as bool : defaultShowRule,
    );
  }
}

class PageMarginsMm {
  const PageMarginsMm({
    this.top = 25.4,
    this.bottom = 25.4,
    this.left = 31.7,
    this.right = 31.7,
    this.header = 15.0,
    this.footer = 17.5,
  });

  final double top;
  final double bottom;
  final double left;
  final double right;
  final double header;
  final double footer;

  PageMarginsMm copyWith({
    double? top,
    double? bottom,
    double? left,
    double? right,
    double? header,
    double? footer,
  }) =>
      PageMarginsMm(
        top: top ?? this.top,
        bottom: bottom ?? this.bottom,
        left: left ?? this.left,
        right: right ?? this.right,
        header: header ?? this.header,
        footer: footer ?? this.footer,
      );

  Map<String, dynamic> toJson() => {
        'top': top,
        'bottom': bottom,
        'left': left,
        'right': right,
        'header': header,
        'footer': footer,
      };

  factory PageMarginsMm.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PageMarginsMm();
    return PageMarginsMm(
      top: (json['top'] as num?)?.toDouble() ?? 25.4,
      bottom: (json['bottom'] as num?)?.toDouble() ?? 25.4,
      left: (json['left'] as num?)?.toDouble() ?? 31.7,
      right: (json['right'] as num?)?.toDouble() ?? 31.7,
      header: (json['header'] as num?)?.toDouble() ?? 15.0,
      footer: (json['footer'] as num?)?.toDouble() ?? 17.5,
    );
  }
}

class PageNumberConfig {
  const PageNumberConfig({
    this.enabled = true,
    this.format = 'decimal',
    this.restartNumbering = false,
    this.startAt = 1,
    this.position = 'footer-center',
    this.template = '{PAGE}',
  });

  final bool enabled;
  final String format; // 'decimal' | 'lowerRoman' | 'upperRoman' | 'lowerLetter' | 'upperLetter' | 'none'
  final bool restartNumbering;
  final int startAt;
  final String position; // 'footer-center' | 'footer-right' | 'footer-left' | 'header-right' | 'header-center' | 'custom'
  final String? template;

  PageNumberConfig copyWith({
    bool? enabled,
    String? format,
    bool? restartNumbering,
    int? startAt,
    String? position,
    String? template,
  }) =>
      PageNumberConfig(
        enabled: enabled ?? this.enabled,
        format: format ?? this.format,
        restartNumbering: restartNumbering ?? this.restartNumbering,
        startAt: startAt ?? this.startAt,
        position: position ?? this.position,
        template: template ?? this.template,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'format': format,
        'restartNumbering': restartNumbering,
        'startAt': startAt,
        'position': position,
        if (template != null) 'template': template,
      };

  factory PageNumberConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PageNumberConfig();
    return PageNumberConfig(
      enabled: json['enabled'] != false,
      format: json['format']?.toString() ?? 'decimal',
      restartNumbering: json['restartNumbering'] == true,
      startAt: (json['startAt'] as num?)?.toInt() ?? 1,
      position: json['position']?.toString() ?? 'footer-center',
      template: json['template'] as String? ?? '{PAGE}',
    );
  }
}

class DocumentSectionConfig {
  const DocumentSectionConfig({
    required this.id,
    this.label,
    this.breakType = 'nextPage',
    this.orientation = 'portrait',
    this.paperSize = 'A4',
    this.customWidthMm,
    this.customHeightMm,
    this.marginsMm = const PageMarginsMm(),
    this.linkToPrevious = false,
    this.differentFirstPage = false,
    this.differentOddEven = false,
    this.headerDefault = const HeaderFooterSlotConfig(showRule: true),
    this.footerDefault = const HeaderFooterSlotConfig(showRule: false),
    this.headerFirst,
    this.footerFirst,
    this.headerEven,
    this.footerEven,
    this.pageNumber = const PageNumberConfig(),
    this.customized = false,
  });

  final String id;
  final String? label;
  final String breakType;
  final String orientation; // 'portrait' | 'landscape'
  final String paperSize; // 'A4' | 'Letter' | 'B5' | 'custom'
  final double? customWidthMm;
  final double? customHeightMm;
  final PageMarginsMm marginsMm;
  final bool linkToPrevious;
  final bool differentFirstPage;
  final bool differentOddEven;
  final HeaderFooterSlotConfig headerDefault;
  final HeaderFooterSlotConfig footerDefault;
  final HeaderFooterSlotConfig? headerFirst;
  final HeaderFooterSlotConfig? footerFirst;
  final HeaderFooterSlotConfig? headerEven;
  final HeaderFooterSlotConfig? footerEven;
  final PageNumberConfig pageNumber;
  final bool customized;

  DocumentSectionConfig copyWith({
    String? id,
    String? label,
    String? breakType,
    String? orientation,
    String? paperSize,
    double? customWidthMm,
    double? customHeightMm,
    PageMarginsMm? marginsMm,
    bool? linkToPrevious,
    bool? differentFirstPage,
    bool? differentOddEven,
    HeaderFooterSlotConfig? headerDefault,
    HeaderFooterSlotConfig? footerDefault,
    HeaderFooterSlotConfig? headerFirst,
    HeaderFooterSlotConfig? footerFirst,
    HeaderFooterSlotConfig? headerEven,
    HeaderFooterSlotConfig? footerEven,
    PageNumberConfig? pageNumber,
    bool? customized,
  }) =>
      DocumentSectionConfig(
        id: id ?? this.id,
        label: label ?? this.label,
        breakType: breakType ?? this.breakType,
        orientation: orientation ?? this.orientation,
        paperSize: paperSize ?? this.paperSize,
        customWidthMm: customWidthMm ?? this.customWidthMm,
        customHeightMm: customHeightMm ?? this.customHeightMm,
        marginsMm: marginsMm ?? this.marginsMm,
        linkToPrevious: linkToPrevious ?? this.linkToPrevious,
        differentFirstPage: differentFirstPage ?? this.differentFirstPage,
        differentOddEven: differentOddEven ?? this.differentOddEven,
        headerDefault: headerDefault ?? this.headerDefault,
        footerDefault: footerDefault ?? this.footerDefault,
        headerFirst: headerFirst ?? this.headerFirst,
        footerFirst: footerFirst ?? this.footerFirst,
        headerEven: headerEven ?? this.headerEven,
        footerEven: footerEven ?? this.footerEven,
        pageNumber: pageNumber ?? this.pageNumber,
        customized: customized ?? this.customized,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        if (label != null) 'label': label,
        'breakType': breakType,
        'orientation': orientation,
        'paperSize': paperSize,
        if (customWidthMm != null) 'customWidthMm': customWidthMm,
        if (customHeightMm != null) 'customHeightMm': customHeightMm,
        'marginsMm': marginsMm.toJson(),
        'linkToPrevious': linkToPrevious,
        'differentFirstPage': differentFirstPage,
        'differentOddEven': differentOddEven,
        'headerDefault': headerDefault.toJson(),
        'footerDefault': footerDefault.toJson(),
        if (headerFirst != null) 'headerFirst': headerFirst!.toJson(),
        if (footerFirst != null) 'footerFirst': footerFirst!.toJson(),
        if (headerEven != null) 'headerEven': headerEven!.toJson(),
        if (footerEven != null) 'footerEven': footerEven!.toJson(),
        'pageNumber': pageNumber.toJson(),
        if (customized) 'customized': customized,
      };

  factory DocumentSectionConfig.fromJson(Map<String, dynamic> json) =>
      DocumentSectionConfig(
        id: json['id']?.toString() ?? 'sec-default',
        label: json['label'] as String?,
        breakType: DocxSectionBreakEntry.normalizeBreakType(json['breakType'] as String?),
        orientation: json['orientation']?.toString() == 'landscape' ? 'landscape' : 'portrait',
        paperSize: json['paperSize']?.toString() ?? 'A4',
        customWidthMm: (json['customWidthMm'] as num?)?.toDouble(),
        customHeightMm: (json['customHeightMm'] as num?)?.toDouble(),
        marginsMm: PageMarginsMm.fromJson(
          json['marginsMm'] is Map ? Map<String, dynamic>.from(json['marginsMm'] as Map) : null,
        ),
        linkToPrevious: json['linkToPrevious'] == true,
        differentFirstPage: json['differentFirstPage'] == true,
        differentOddEven: json['differentOddEven'] == true,
        headerDefault: HeaderFooterSlotConfig.fromJson(
          json['headerDefault'] is Map
              ? Map<String, dynamic>.from(json['headerDefault'] as Map)
              : null,
          defaultShowRule: true,
        ),
        footerDefault: HeaderFooterSlotConfig.fromJson(
          json['footerDefault'] is Map
              ? Map<String, dynamic>.from(json['footerDefault'] as Map)
              : null,
          defaultShowRule: false,
        ),
        headerFirst: json['headerFirst'] is Map
            ? HeaderFooterSlotConfig.fromJson(
                Map<String, dynamic>.from(json['headerFirst'] as Map),
                defaultShowRule: true,
              )
            : null,
        footerFirst: json['footerFirst'] is Map
            ? HeaderFooterSlotConfig.fromJson(
                Map<String, dynamic>.from(json['footerFirst'] as Map),
                defaultShowRule: false,
              )
            : null,
        headerEven: json['headerEven'] is Map
            ? HeaderFooterSlotConfig.fromJson(
                Map<String, dynamic>.from(json['headerEven'] as Map),
                defaultShowRule: true,
              )
            : null,
        footerEven: json['footerEven'] is Map
            ? HeaderFooterSlotConfig.fromJson(
                Map<String, dynamic>.from(json['footerEven'] as Map),
                defaultShowRule: false,
              )
            : null,
        pageNumber: PageNumberConfig.fromJson(
          json['pageNumber'] is Map
              ? Map<String, dynamic>.from(json['pageNumber'] as Map)
              : null,
        ),
        customized: json['customized'] == true,
      );
}

class DocumentTocConfig {
  const DocumentTocConfig({
    required this.id,
    this.title = '目录',
    this.minLevel = 1,
    this.maxLevel = 3,
    this.showPageNumbers = true,
    this.hyperlinks = true,
    this.tabLeader = 'dot',
  });

  final String id;
  final String title;
  final int minLevel;
  final int maxLevel;
  final bool showPageNumbers;
  final bool hyperlinks;
  final String? tabLeader; // 'dot' | 'hyphen' | 'underscore' | 'none'

  DocumentTocConfig copyWith({
    String? id,
    String? title,
    int? minLevel,
    int? maxLevel,
    bool? showPageNumbers,
    bool? hyperlinks,
    String? tabLeader,
  }) =>
      DocumentTocConfig(
        id: id ?? this.id,
        title: title ?? this.title,
        minLevel: minLevel ?? this.minLevel,
        maxLevel: maxLevel ?? this.maxLevel,
        showPageNumbers: showPageNumbers ?? this.showPageNumbers,
        hyperlinks: hyperlinks ?? this.hyperlinks,
        tabLeader: tabLeader ?? this.tabLeader,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'minLevel': minLevel,
        'maxLevel': maxLevel,
        'showPageNumbers': showPageNumbers,
        'hyperlinks': hyperlinks,
        if (tabLeader != null) 'tabLeader': tabLeader,
      };

  factory DocumentTocConfig.fromJson(Map<String, dynamic> json) =>
      DocumentTocConfig(
        id: json['id']?.toString() ?? 'toc-1',
        title: json['title']?.toString() ?? '目录',
        minLevel: (json['minLevel'] as num?)?.toInt().clamp(1, 6) ?? 1,
        maxLevel: (json['maxLevel'] as num?)?.toInt().clamp(1, 6) ?? 3,
        showPageNumbers: json['showPageNumbers'] != false,
        hyperlinks: json['hyperlinks'] != false,
        tabLeader: json['tabLeader'] as String? ?? 'dot',
      );
}

class DocumentLayoutSidecar {
  const DocumentLayoutSidecar({
    this.sections = const [],
    this.tocBlocks = const [],
  });

  final List<DocumentSectionConfig> sections;
  final List<DocumentTocConfig> tocBlocks;

  DocumentLayoutSidecar copyWith({
    List<DocumentSectionConfig>? sections,
    List<DocumentTocConfig>? tocBlocks,
  }) =>
      DocumentLayoutSidecar(
        sections: sections ?? this.sections,
        tocBlocks: tocBlocks ?? this.tocBlocks,
      );

  Map<String, dynamic> toJson() => {
        'sections': sections.map((s) => s.toJson()).toList(),
        'tocBlocks': tocBlocks.map((t) => t.toJson()).toList(),
      };

  factory DocumentLayoutSidecar.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const DocumentLayoutSidecar();
    return DocumentLayoutSidecar(
      sections: (json['sections'] as List<dynamic>?)
              ?.map((e) => DocumentSectionConfig.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      tocBlocks: (json['tocBlocks'] as List<dynamic>?)
              ?.map((e) => DocumentTocConfig.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
    );
  }
}

class DocxStyleDef {
  const DocxStyleDef({
    required this.styleId,
    required this.name,
    this.type = 'paragraph',
    this.basedOn,
    this.next,
    this.outlineLvl,
    this.isDefault = false,
    this.pPrXml,
    this.rPrXml,
  });

  final String styleId;
  final String name;
  final String type;
  final String? basedOn;
  final String? next;
  final int? outlineLvl;
  final bool isDefault;
  final String? pPrXml;
  final String? rPrXml;

  Map<String, dynamic> toJson() => {
        'styleId': styleId,
        'name': name,
        'type': type,
        if (basedOn != null) 'basedOn': basedOn,
        if (next != null) 'next': next,
        if (outlineLvl != null) 'outlineLvl': outlineLvl,
        if (isDefault) 'isDefault': isDefault,
        if (pPrXml != null) 'pPrXml': pPrXml,
        if (rPrXml != null) 'rPrXml': rPrXml,
      };

  factory DocxStyleDef.fromJson(Map<String, dynamic> json) => DocxStyleDef(
        styleId: json['styleId']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        type: json['type']?.toString() ?? 'paragraph',
        basedOn: json['basedOn'] as String?,
        next: json['next'] as String?,
        outlineLvl: (json['outlineLvl'] as num?)?.toInt(),
        isDefault: json['isDefault'] == true,
        pPrXml: json['pPrXml'] as String?,
        rPrXml: json['rPrXml'] as String?,
      );
}

class DocxCoreProperties {
  const DocxCoreProperties({
    this.title,
    this.subject,
    this.creator,
    this.keywords,
    this.description,
    this.lastModifiedBy,
    this.revision,
    this.category,
    this.created,
    this.modified,
  });

  final String? title;
  final String? subject;
  final String? creator;
  final String? keywords;
  final String? description;
  final String? lastModifiedBy;
  final String? revision;
  final String? category;
  final String? created;
  final String? modified;

  DocxCoreProperties copyWith({
    String? title,
    String? subject,
    String? creator,
    String? keywords,
    String? description,
    String? lastModifiedBy,
    String? revision,
    String? category,
    String? created,
    String? modified,
  }) =>
      DocxCoreProperties(
        title: title ?? this.title,
        subject: subject ?? this.subject,
        creator: creator ?? this.creator,
        keywords: keywords ?? this.keywords,
        description: description ?? this.description,
        lastModifiedBy: lastModifiedBy ?? this.lastModifiedBy,
        revision: revision ?? this.revision,
        category: category ?? this.category,
        created: created ?? this.created,
        modified: modified ?? this.modified,
      );

  DocxCoreProperties merge(DocxCoreProperties? override) {
    if (override == null) return this;
    String? pick(String? a, String? b) =>
        (b != null && b.trim().isNotEmpty) ? b.trim() : a;
    return DocxCoreProperties(
      title: pick(title, override.title),
      subject: pick(subject, override.subject),
      creator: pick(creator, override.creator),
      keywords: pick(keywords, override.keywords),
      description: pick(description, override.description),
      lastModifiedBy: pick(lastModifiedBy, override.lastModifiedBy),
      revision: pick(revision, override.revision),
      category: pick(category, override.category),
      created: pick(created, override.created),
      modified: pick(modified, override.modified),
    );
  }

  Map<String, dynamic> toJson() => {
        if (title != null && title!.isNotEmpty) 'title': title,
        if (subject != null && subject!.isNotEmpty) 'subject': subject,
        if (creator != null && creator!.isNotEmpty) 'creator': creator,
        if (keywords != null && keywords!.isNotEmpty) 'keywords': keywords,
        if (description != null && description!.isNotEmpty) 'description': description,
        if (lastModifiedBy != null && lastModifiedBy!.isNotEmpty)
          'lastModifiedBy': lastModifiedBy,
        if (revision != null && revision!.isNotEmpty) 'revision': revision,
        if (category != null && category!.isNotEmpty) 'category': category,
        if (created != null && created!.isNotEmpty) 'created': created,
        if (modified != null && modified!.isNotEmpty) 'modified': modified,
      };

  factory DocxCoreProperties.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const DocxCoreProperties();
    return DocxCoreProperties(
      title: json['title'] as String?,
      subject: json['subject'] as String?,
      creator: json['creator'] as String?,
      keywords: json['keywords'] as String?,
      description: json['description'] as String?,
      lastModifiedBy: json['lastModifiedBy'] as String?,
      revision: json['revision'] as String?,
      category: json['category'] as String?,
      created: json['created'] as String?,
      modified: json['modified'] as String?,
    );
  }
}

class WordParagraphStyleSpec {
  const WordParagraphStyleSpec({
    this.styleId,
    this.styleName,
    this.basedOn,
    this.nextStyleId,
    this.outlineLvl,
    this.alignment,
    this.fontAscii,
    this.fontEastAsia,
    this.fontHAnsi,
    this.fontCs,
    this.fontSizeHalfPt,
    this.bold,
    this.italic,
    this.colorHex,
    this.firstLineIndentTwips,
    this.firstLineChars,
    this.leftIndentTwips,
    this.rightIndentTwips,
    this.hangingIndentTwips,
    this.spaceBeforeTwips,
    this.spaceAfterTwips,
    this.lineSpacing,
    this.lineRule,
    this.rawPPrXml,
    this.rawRPrXml,
  });

  final String? styleId;
  final String? styleName;
  final String? basedOn;
  final String? nextStyleId;
  final int? outlineLvl;
  final String? alignment; // 'left' | 'center' | 'right' | 'both' | 'distribute'
  final String? fontAscii;
  final String? fontEastAsia;
  final String? fontHAnsi;
  final String? fontCs;
  final int? fontSizeHalfPt;
  final bool? bold;
  final bool? italic;
  final String? colorHex;
  final int? firstLineIndentTwips;
  final int? firstLineChars;
  final int? leftIndentTwips;
  final int? rightIndentTwips;
  final int? hangingIndentTwips;
  final int? spaceBeforeTwips;
  final int? spaceAfterTwips;
  final int? lineSpacing;
  final String? lineRule; // 'auto' | 'exact' | 'atLeast'
  final String? rawPPrXml;
  final String? rawRPrXml;

  WordParagraphStyleSpec copyWith({
    String? styleId,
    String? styleName,
    String? basedOn,
    String? nextStyleId,
    int? outlineLvl,
    String? alignment,
    String? fontAscii,
    String? fontEastAsia,
    String? fontHAnsi,
    String? fontCs,
    int? fontSizeHalfPt,
    bool? bold,
    bool? italic,
    String? colorHex,
    int? firstLineIndentTwips,
    int? firstLineChars,
    int? leftIndentTwips,
    int? rightIndentTwips,
    int? hangingIndentTwips,
    int? spaceBeforeTwips,
    int? spaceAfterTwips,
    int? lineSpacing,
    String? lineRule,
    String? rawPPrXml,
    String? rawRPrXml,
  }) {
    return WordParagraphStyleSpec(
      styleId: styleId ?? this.styleId,
      styleName: styleName ?? this.styleName,
      basedOn: basedOn ?? this.basedOn,
      nextStyleId: nextStyleId ?? this.nextStyleId,
      outlineLvl: outlineLvl ?? this.outlineLvl,
      alignment: alignment ?? this.alignment,
      fontAscii: fontAscii ?? this.fontAscii,
      fontEastAsia: fontEastAsia ?? this.fontEastAsia,
      fontHAnsi: fontHAnsi ?? this.fontHAnsi,
      fontCs: fontCs ?? this.fontCs,
      fontSizeHalfPt: fontSizeHalfPt ?? this.fontSizeHalfPt,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      colorHex: colorHex ?? this.colorHex,
      firstLineIndentTwips: firstLineIndentTwips ?? this.firstLineIndentTwips,
      firstLineChars: firstLineChars ?? this.firstLineChars,
      leftIndentTwips: leftIndentTwips ?? this.leftIndentTwips,
      rightIndentTwips: rightIndentTwips ?? this.rightIndentTwips,
      hangingIndentTwips: hangingIndentTwips ?? this.hangingIndentTwips,
      spaceBeforeTwips: spaceBeforeTwips ?? this.spaceBeforeTwips,
      spaceAfterTwips: spaceAfterTwips ?? this.spaceAfterTwips,
      lineSpacing: lineSpacing ?? this.lineSpacing,
      lineRule: lineRule ?? this.lineRule,
      rawPPrXml: rawPPrXml ?? this.rawPPrXml,
      rawRPrXml: rawRPrXml ?? this.rawRPrXml,
    );
  }

  Map<String, dynamic> toJson() => {
        if (styleId != null) 'styleId': styleId,
        if (styleName != null) 'styleName': styleName,
        if (basedOn != null) 'basedOn': basedOn,
        if (nextStyleId != null) 'nextStyleId': nextStyleId,
        if (outlineLvl != null) 'outlineLvl': outlineLvl,
        if (alignment != null) 'alignment': alignment,
        if (fontAscii != null) 'fontAscii': fontAscii,
        if (fontEastAsia != null) 'fontEastAsia': fontEastAsia,
        if (fontHAnsi != null) 'fontHAnsi': fontHAnsi,
        if (fontCs != null) 'fontCs': fontCs,
        if (fontSizeHalfPt != null) 'fontSizeHalfPt': fontSizeHalfPt,
        if (bold != null) 'bold': bold,
        if (italic != null) 'italic': italic,
        if (colorHex != null) 'colorHex': colorHex,
        if (firstLineIndentTwips != null) 'firstLineIndentTwips': firstLineIndentTwips,
        if (firstLineChars != null) 'firstLineChars': firstLineChars,
        if (leftIndentTwips != null) 'leftIndentTwips': leftIndentTwips,
        if (rightIndentTwips != null) 'rightIndentTwips': rightIndentTwips,
        if (hangingIndentTwips != null) 'hangingIndentTwips': hangingIndentTwips,
        if (spaceBeforeTwips != null) 'spaceBeforeTwips': spaceBeforeTwips,
        if (spaceAfterTwips != null) 'spaceAfterTwips': spaceAfterTwips,
        if (lineSpacing != null) 'lineSpacing': lineSpacing,
        if (lineRule != null) 'lineRule': lineRule,
        if (rawPPrXml != null) 'rawPPrXml': rawPPrXml,
        if (rawRPrXml != null) 'rawRPrXml': rawRPrXml,
      };

  factory WordParagraphStyleSpec.fromJson(Map<String, dynamic> json) =>
      WordParagraphStyleSpec(
        styleId: json['styleId'] as String?,
        styleName: json['styleName'] as String?,
        basedOn: json['basedOn'] as String?,
        nextStyleId: json['nextStyleId'] as String?,
        outlineLvl: (json['outlineLvl'] as num?)?.toInt(),
        alignment: json['alignment'] as String?,
        fontAscii: json['fontAscii'] as String?,
        fontEastAsia: json['fontEastAsia'] as String?,
        fontHAnsi: json['fontHAnsi'] as String?,
        fontCs: json['fontCs'] as String?,
        fontSizeHalfPt: (json['fontSizeHalfPt'] as num?)?.toInt(),
        bold: json['bold'] as bool?,
        italic: json['italic'] as bool?,
        colorHex: json['colorHex'] as String?,
        firstLineIndentTwips: (json['firstLineIndentTwips'] as num?)?.toInt(),
        firstLineChars: (json['firstLineChars'] as num?)?.toInt(),
        leftIndentTwips: (json['leftIndentTwips'] as num?)?.toInt(),
        rightIndentTwips: (json['rightIndentTwips'] as num?)?.toInt(),
        hangingIndentTwips: (json['hangingIndentTwips'] as num?)?.toInt(),
        spaceBeforeTwips: (json['spaceBeforeTwips'] as num?)?.toInt(),
        spaceAfterTwips: (json['spaceAfterTwips'] as num?)?.toInt(),
        lineSpacing: (json['lineSpacing'] as num?)?.toInt(),
        lineRule: json['lineRule'] as String?,
        rawPPrXml: json['rawPPrXml'] as String?,
        rawRPrXml: json['rawRPrXml'] as String?,
      );
}

class WordTemplateConfig {
  const WordTemplateConfig({
    this.baseDocxCasHash,
    this.sourceFileName,
    this.coverXmlNodes = const [],
    this.coverEndBlockIndex = 0,
    this.roleStyles = const {},
    this.tableSampleXml,
    this.tableStyleId,
    this.defaultTablePresetId,
    this.coreProperties = const DocxCoreProperties(),
  });

  final String? baseDocxCasHash;
  final String? sourceFileName;
  final List<String> coverXmlNodes;
  final int coverEndBlockIndex;
  final Map<String, WordParagraphStyleSpec> roleStyles;
  final String? tableSampleXml;
  final String? tableStyleId;
  final String? defaultTablePresetId;
  final DocxCoreProperties coreProperties;

  Map<String, dynamic> toJson() => {
        if (baseDocxCasHash != null) 'baseDocxCasHash': baseDocxCasHash,
        if (sourceFileName != null) 'sourceFileName': sourceFileName,
        'coverXmlNodes': coverXmlNodes,
        'coverEndBlockIndex': coverEndBlockIndex,
        'roleStyles': roleStyles.map((k, v) => MapEntry(k, v.toJson())),
        if (tableSampleXml != null) 'tableSampleXml': tableSampleXml,
        if (tableStyleId != null) 'tableStyleId': tableStyleId,
        if (defaultTablePresetId != null) 'defaultTablePresetId': defaultTablePresetId,
        'coreProperties': coreProperties.toJson(),
      };

  factory WordTemplateConfig.fromJson(Map<String, dynamic> json) {
    final rawRoles = json['roleStyles'];
    final roles = <String, WordParagraphStyleSpec>{};
    if (rawRoles is Map) {
      rawRoles.forEach((k, v) {
        if (v is Map) {
          roles[k.toString()] =
              WordParagraphStyleSpec.fromJson(Map<String, dynamic>.from(v));
        }
      });
    }
    return WordTemplateConfig(
      baseDocxCasHash: json['baseDocxCasHash'] as String?,
      sourceFileName: json['sourceFileName'] as String?,
      coverXmlNodes: (json['coverXmlNodes'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      coverEndBlockIndex: (json['coverEndBlockIndex'] as num?)?.toInt() ?? 0,
      roleStyles: roles,
      tableSampleXml: json['tableSampleXml'] as String?,
      tableStyleId: json['tableStyleId'] as String?,
      defaultTablePresetId: json['defaultTablePresetId'] as String?,
      coreProperties: DocxCoreProperties.fromJson(
        json['coreProperties'] is Map
            ? Map<String, dynamic>.from(json['coreProperties'] as Map)
            : null,
      ),
    );
  }
}

class LatexTemplateConfig {
  const LatexTemplateConfig({
    required this.mode,
    this.sourceFileName,
    required this.preambleTex,
    this.placeholderToken = '{{BODY}}',
    this.entryTexPath,
    this.bundleZipCasHash,
    this.clsFiles = const [],
  });

  final String mode; // 'single-tex' | 'zip-bundle'
  final String? sourceFileName;
  final String preambleTex;
  final String placeholderToken;
  final String? entryTexPath;
  final String? bundleZipCasHash;
  final List<String> clsFiles;

  Map<String, dynamic> toJson() => {
        'mode': mode,
        if (sourceFileName != null) 'sourceFileName': sourceFileName,
        'preambleTex': preambleTex,
        'placeholderToken': placeholderToken,
        if (entryTexPath != null) 'entryTexPath': entryTexPath,
        if (bundleZipCasHash != null) 'bundleZipCasHash': bundleZipCasHash,
        if (clsFiles.isNotEmpty) 'clsFiles': clsFiles,
      };

  factory LatexTemplateConfig.fromJson(Map<String, dynamic> json) =>
      LatexTemplateConfig(
        mode: json['mode']?.toString() == 'zip-bundle' ? 'zip-bundle' : 'single-tex',
        sourceFileName: json['sourceFileName'] as String?,
        preambleTex: json['preambleTex']?.toString() ?? '',
        placeholderToken: json['placeholderToken']?.toString() ?? '{{BODY}}',
        entryTexPath: json['entryTexPath'] as String?,
        bundleZipCasHash: json['bundleZipCasHash'] as String?,
        clsFiles: (json['clsFiles'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
      );
}

enum ExportCoverPolicy {
  sourceCover('source-cover'),
  templateCover('template-cover'),
  none('none');

  const ExportCoverPolicy(this.wire);
  final String wire;

  static ExportCoverPolicy fromWire(String? raw) =>
      ExportCoverPolicy.values.firstWhere(
        (e) => e.wire == raw,
        orElse: () => ExportCoverPolicy.sourceCover,
      );
}

enum ExportPaperLanguage {
  auto('auto'),
  zh('zh'),
  en('en');

  const ExportPaperLanguage(this.wire);
  final String wire;

  static ExportPaperLanguage fromWire(String? raw) =>
      ExportPaperLanguage.values.firstWhere(
        (e) => e.wire == raw,
        orElse: () => ExportPaperLanguage.auto,
      );
}

class CustomWorkTitleTerm {
  const CustomWorkTitleTerm({
    required this.text,
    required this.style, // 'italic' | 'guillemet'
  });

  final String text;
  final String style;

  Map<String, dynamic> toJson() => {
        'text': text,
        'style': style,
      };

  factory CustomWorkTitleTerm.fromJson(Map<String, dynamic> json) =>
      CustomWorkTitleTerm(
        text: json['text']?.toString() ?? '',
        style: json['style']?.toString() == 'guillemet' ? 'guillemet' : 'italic',
      );
}

class WorkTitleExportDecision {
  const WorkTitleExportDecision({
    required this.blockIndex,
    required this.text,
    required this.style, // 'italic' | 'guillemet'
    this.replaceSurroundingQuotes = false,
  });

  final int blockIndex;
  final String text;
  final String style;
  final bool replaceSurroundingQuotes;
}

class ExportTemplate {
  const ExportTemplate({
    required this.id,
    required this.name,
    required this.kind, // 'word' | 'latex'
    this.description,
    this.isBuiltin = false,
    required this.createdAt,
    required this.updatedAt,
    this.word,
    this.latex,
  });

  final String id;
  final String name;
  final String kind;
  final String? description;
  final bool isBuiltin;
  final String createdAt;
  final String updatedAt;
  final WordTemplateConfig? word;
  final LatexTemplateConfig? latex;

  ExportTemplate copyWith({
    String? id,
    String? name,
    String? kind,
    String? description,
    bool? isBuiltin,
    String? createdAt,
    String? updatedAt,
    WordTemplateConfig? word,
    LatexTemplateConfig? latex,
  }) =>
      ExportTemplate(
        id: id ?? this.id,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        description: description ?? this.description,
        isBuiltin: isBuiltin ?? this.isBuiltin,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        word: word ?? this.word,
        latex: latex ?? this.latex,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind,
        if (description != null) 'description': description,
        if (isBuiltin) 'isBuiltin': isBuiltin,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        if (word != null) 'word': word!.toJson(),
        if (latex != null) 'latex': latex!.toJson(),
      };

  factory ExportTemplate.fromJson(Map<String, dynamic> json) => ExportTemplate(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Template',
        kind: json['kind']?.toString() == 'latex' ? 'latex' : 'word',
        description: json['description'] as String?,
        isBuiltin: json['isBuiltin'] == true,
        createdAt: json['createdAt']?.toString() ?? DateTime.now().toIso8601String(),
        updatedAt: json['updatedAt']?.toString() ?? DateTime.now().toIso8601String(),
        word: json['word'] is Map
            ? WordTemplateConfig.fromJson(Map<String, dynamic>.from(json['word'] as Map))
            : null,
        latex: json['latex'] is Map
            ? LatexTemplateConfig.fromJson(Map<String, dynamic>.from(json['latex'] as Map))
            : null,
      );
}

class TableBorderSpec {
  const TableBorderSpec({
    this.style = 'single', // 'none' | 'single' | 'double' | 'dashed' | 'dotted' | 'thick'
    this.sizeEighthPt = 4,
    this.color = '333333',
  });

  final String style;
  final int sizeEighthPt;
  final String color;

  TableBorderSpec copyWith({
    String? style,
    int? sizeEighthPt,
    String? color,
  }) =>
      TableBorderSpec(
        style: style ?? this.style,
        sizeEighthPt: sizeEighthPt ?? this.sizeEighthPt,
        color: color ?? this.color,
      );

  Map<String, dynamic> toJson() => {
        'style': style,
        'sizeEighthPt': sizeEighthPt,
        'color': color,
      };

  factory TableBorderSpec.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TableBorderSpec();
    return TableBorderSpec(
      style: json['style']?.toString() ?? 'single',
      sizeEighthPt: (json['sizeEighthPt'] as num?)?.toInt() ?? 4,
      color: json['color']?.toString() ?? '333333',
    );
  }
}

class TableStylePreset {
  const TableStylePreset({
    required this.id,
    required this.name,
    this.description,
    this.isBuiltin = false,
    this.source = 'custom',
    this.sourceFileName,
    required this.createdAt,
    required this.updatedAt,
    this.alignment = 'center',
    this.widthType = 'pct',
    this.widthValue = 5000,
    this.cellMarginTopTwips = 80,
    this.cellMarginBottomTwips = 80,
    this.cellMarginLeftTwips = 120,
    this.cellMarginRightTwips = 120,
    this.cellVAlign = 'center',
    this.repeatHeaderRow = true,
    this.cantSplitRows = true,
    this.borderTop = const TableBorderSpec(),
    this.borderBottom = const TableBorderSpec(),
    this.borderLeft = const TableBorderSpec(style: 'none', sizeEighthPt: 0, color: 'auto'),
    this.borderRight = const TableBorderSpec(style: 'none', sizeEighthPt: 0, color: 'auto'),
    this.borderInsideH = const TableBorderSpec(style: 'none', sizeEighthPt: 0, color: 'auto'),
    this.borderInsideV = const TableBorderSpec(style: 'none', sizeEighthPt: 0, color: 'auto'),
    this.headerBottomBorder,
    this.headerFillHex,
    this.bandedRows = false,
    this.bandedRowFillHex,
    this.headerFontEastAsia,
    this.headerFontAscii,
    this.headerFontSizeHalfPt,
    this.headerBold = true,
    this.headerColorHex,
    this.headerAlignment = 'center',
    this.bodyFontEastAsia,
    this.bodyFontAscii,
    this.bodyFontSizeHalfPt,
    this.bodyColorHex,
    this.bodyAlignment = 'center',
    this.lineSpacing,
    this.extractedStyleId,
    this.rawTableStyleXml,
    this.rawTblPrXml,
  });

  final String id;
  final String name;
  final String? description;
  final bool isBuiltin;
  final String source;
  final String? sourceFileName;
  final String createdAt;
  final String updatedAt;
  final String alignment;
  final String widthType;
  final int widthValue;
  final int cellMarginTopTwips;
  final int cellMarginBottomTwips;
  final int cellMarginLeftTwips;
  final int cellMarginRightTwips;
  final String cellVAlign;
  final bool repeatHeaderRow;
  final bool cantSplitRows;
  final TableBorderSpec borderTop;
  final TableBorderSpec borderBottom;
  final TableBorderSpec borderLeft;
  final TableBorderSpec borderRight;
  final TableBorderSpec borderInsideH;
  final TableBorderSpec borderInsideV;
  final TableBorderSpec? headerBottomBorder;
  final String? headerFillHex;
  final bool bandedRows;
  final String? bandedRowFillHex;
  final String? headerFontEastAsia;
  final String? headerFontAscii;
  final int? headerFontSizeHalfPt;
  final bool headerBold;
  final String? headerColorHex;
  final String? headerAlignment;
  final String? bodyFontEastAsia;
  final String? bodyFontAscii;
  final int? bodyFontSizeHalfPt;
  final String? bodyColorHex;
  final String? bodyAlignment;
  final int? lineSpacing;
  final String? extractedStyleId;
  final String? rawTableStyleXml;
  final String? rawTblPrXml;

  TableStylePreset copyWith({
    String? id,
    String? name,
    String? description,
    bool clearDescription = false,
    bool? isBuiltin,
    String? source,
    String? sourceFileName,
    String? createdAt,
    String? updatedAt,
    String? alignment,
    String? widthType,
    int? widthValue,
    int? cellMarginTopTwips,
    int? cellMarginBottomTwips,
    int? cellMarginLeftTwips,
    int? cellMarginRightTwips,
    String? cellVAlign,
    bool? repeatHeaderRow,
    bool? cantSplitRows,
    TableBorderSpec? borderTop,
    TableBorderSpec? borderBottom,
    TableBorderSpec? borderLeft,
    TableBorderSpec? borderRight,
    TableBorderSpec? borderInsideH,
    TableBorderSpec? borderInsideV,
    TableBorderSpec? headerBottomBorder,
    bool clearHeaderBottomBorder = false,
    String? headerFillHex,
    bool clearHeaderFillHex = false,
    bool? bandedRows,
    String? bandedRowFillHex,
    bool clearBandedRowFillHex = false,
    String? headerFontEastAsia,
    String? headerFontAscii,
    int? headerFontSizeHalfPt,
    bool? headerBold,
    String? headerColorHex,
    String? headerAlignment,
    String? bodyFontEastAsia,
    String? bodyFontAscii,
    int? bodyFontSizeHalfPt,
    String? bodyColorHex,
    String? bodyAlignment,
    int? lineSpacing,
    String? extractedStyleId,
    String? rawTableStyleXml,
    String? rawTblPrXml,
  }) =>
      TableStylePreset(
        id: id ?? this.id,
        name: name ?? this.name,
        description: clearDescription ? null : (description ?? this.description),
        isBuiltin: isBuiltin ?? this.isBuiltin,
        source: source ?? this.source,
        sourceFileName: sourceFileName ?? this.sourceFileName,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        alignment: alignment ?? this.alignment,
        widthType: widthType ?? this.widthType,
        widthValue: widthValue ?? this.widthValue,
        cellMarginTopTwips: cellMarginTopTwips ?? this.cellMarginTopTwips,
        cellMarginBottomTwips: cellMarginBottomTwips ?? this.cellMarginBottomTwips,
        cellMarginLeftTwips: cellMarginLeftTwips ?? this.cellMarginLeftTwips,
        cellMarginRightTwips: cellMarginRightTwips ?? this.cellMarginRightTwips,
        cellVAlign: cellVAlign ?? this.cellVAlign,
        repeatHeaderRow: repeatHeaderRow ?? this.repeatHeaderRow,
        cantSplitRows: cantSplitRows ?? this.cantSplitRows,
        borderTop: borderTop ?? this.borderTop,
        borderBottom: borderBottom ?? this.borderBottom,
        borderLeft: borderLeft ?? this.borderLeft,
        borderRight: borderRight ?? this.borderRight,
        borderInsideH: borderInsideH ?? this.borderInsideH,
        borderInsideV: borderInsideV ?? this.borderInsideV,
        headerBottomBorder: clearHeaderBottomBorder
            ? null
            : (headerBottomBorder ?? this.headerBottomBorder),
        headerFillHex: clearHeaderFillHex ? null : (headerFillHex ?? this.headerFillHex),
        bandedRows: bandedRows ?? this.bandedRows,
        bandedRowFillHex:
            clearBandedRowFillHex ? null : (bandedRowFillHex ?? this.bandedRowFillHex),
        headerFontEastAsia: headerFontEastAsia ?? this.headerFontEastAsia,
        headerFontAscii: headerFontAscii ?? this.headerFontAscii,
        headerFontSizeHalfPt: headerFontSizeHalfPt ?? this.headerFontSizeHalfPt,
        headerBold: headerBold ?? this.headerBold,
        headerColorHex: headerColorHex ?? this.headerColorHex,
        headerAlignment: headerAlignment ?? this.headerAlignment,
        bodyFontEastAsia: bodyFontEastAsia ?? this.bodyFontEastAsia,
        bodyFontAscii: bodyFontAscii ?? this.bodyFontAscii,
        bodyFontSizeHalfPt: bodyFontSizeHalfPt ?? this.bodyFontSizeHalfPt,
        bodyColorHex: bodyColorHex ?? this.bodyColorHex,
        bodyAlignment: bodyAlignment ?? this.bodyAlignment,
        lineSpacing: lineSpacing ?? this.lineSpacing,
        extractedStyleId: extractedStyleId ?? this.extractedStyleId,
        rawTableStyleXml: rawTableStyleXml ?? this.rawTableStyleXml,
        rawTblPrXml: rawTblPrXml ?? this.rawTblPrXml,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (description != null) 'description': description,
        if (isBuiltin) 'isBuiltin': isBuiltin,
        'source': source,
        if (sourceFileName != null) 'sourceFileName': sourceFileName,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'alignment': alignment,
        'widthType': widthType,
        'widthValue': widthValue,
        'cellMarginTopTwips': cellMarginTopTwips,
        'cellMarginBottomTwips': cellMarginBottomTwips,
        'cellMarginLeftTwips': cellMarginLeftTwips,
        'cellMarginRightTwips': cellMarginRightTwips,
        'cellVAlign': cellVAlign,
        'repeatHeaderRow': repeatHeaderRow,
        'cantSplitRows': cantSplitRows,
        'borderTop': borderTop.toJson(),
        'borderBottom': borderBottom.toJson(),
        'borderLeft': borderLeft.toJson(),
        'borderRight': borderRight.toJson(),
        'borderInsideH': borderInsideH.toJson(),
        'borderInsideV': borderInsideV.toJson(),
        if (headerBottomBorder != null) 'headerBottomBorder': headerBottomBorder!.toJson(),
        if (headerFillHex != null) 'headerFillHex': headerFillHex,
        'bandedRows': bandedRows,
        if (bandedRowFillHex != null) 'bandedRowFillHex': bandedRowFillHex,
        if (headerFontEastAsia != null) 'headerFontEastAsia': headerFontEastAsia,
        if (headerFontAscii != null) 'headerFontAscii': headerFontAscii,
        if (headerFontSizeHalfPt != null) 'headerFontSizeHalfPt': headerFontSizeHalfPt,
        'headerBold': headerBold,
        if (headerColorHex != null) 'headerColorHex': headerColorHex,
        if (headerAlignment != null) 'headerAlignment': headerAlignment,
        if (bodyFontEastAsia != null) 'bodyFontEastAsia': bodyFontEastAsia,
        if (bodyFontAscii != null) 'bodyFontAscii': bodyFontAscii,
        if (bodyFontSizeHalfPt != null) 'bodyFontSizeHalfPt': bodyFontSizeHalfPt,
        if (bodyColorHex != null) 'bodyColorHex': bodyColorHex,
        if (bodyAlignment != null) 'bodyAlignment': bodyAlignment,
        if (lineSpacing != null) 'lineSpacing': lineSpacing,
        if (extractedStyleId != null) 'extractedStyleId': extractedStyleId,
        if (rawTableStyleXml != null) 'rawTableStyleXml': rawTableStyleXml,
        if (rawTblPrXml != null) 'rawTblPrXml': rawTblPrXml,
      };

  factory TableStylePreset.fromJson(Map<String, dynamic> json) => TableStylePreset(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Table Preset',
        description: json['description'] as String?,
        isBuiltin: json['isBuiltin'] == true,
        source: json['source']?.toString() ?? 'custom',
        sourceFileName: json['sourceFileName'] as String?,
        createdAt: json['createdAt']?.toString() ?? DateTime.now().toIso8601String(),
        updatedAt: json['updatedAt']?.toString() ?? DateTime.now().toIso8601String(),
        alignment: json['alignment']?.toString() ?? 'center',
        widthType: json['widthType']?.toString() ?? 'pct',
        widthValue: (json['widthValue'] as num?)?.toInt() ?? 5000,
        cellMarginTopTwips: (json['cellMarginTopTwips'] as num?)?.toInt() ?? 80,
        cellMarginBottomTwips: (json['cellMarginBottomTwips'] as num?)?.toInt() ?? 80,
        cellMarginLeftTwips: (json['cellMarginLeftTwips'] as num?)?.toInt() ?? 120,
        cellMarginRightTwips: (json['cellMarginRightTwips'] as num?)?.toInt() ?? 120,
        cellVAlign: json['cellVAlign']?.toString() ?? 'center',
        repeatHeaderRow: json['repeatHeaderRow'] != false,
        cantSplitRows: json['cantSplitRows'] != false,
        borderTop: TableBorderSpec.fromJson(
          json['borderTop'] is Map ? Map<String, dynamic>.from(json['borderTop'] as Map) : null,
        ),
        borderBottom: TableBorderSpec.fromJson(
          json['borderBottom'] is Map
              ? Map<String, dynamic>.from(json['borderBottom'] as Map)
              : null,
        ),
        borderLeft: TableBorderSpec.fromJson(
          json['borderLeft'] is Map ? Map<String, dynamic>.from(json['borderLeft'] as Map) : null,
        ),
        borderRight: TableBorderSpec.fromJson(
          json['borderRight'] is Map
              ? Map<String, dynamic>.from(json['borderRight'] as Map)
              : null,
        ),
        borderInsideH: TableBorderSpec.fromJson(
          json['borderInsideH'] is Map
              ? Map<String, dynamic>.from(json['borderInsideH'] as Map)
              : null,
        ),
        borderInsideV: TableBorderSpec.fromJson(
          json['borderInsideV'] is Map
              ? Map<String, dynamic>.from(json['borderInsideV'] as Map)
              : null,
        ),
        headerBottomBorder: json['headerBottomBorder'] is Map
            ? TableBorderSpec.fromJson(
                Map<String, dynamic>.from(json['headerBottomBorder'] as Map),
              )
            : null,
        headerFillHex: json['headerFillHex'] as String?,
        bandedRows: json['bandedRows'] == true,
        bandedRowFillHex: json['bandedRowFillHex'] as String?,
        headerFontEastAsia: json['headerFontEastAsia'] as String?,
        headerFontAscii: json['headerFontAscii'] as String?,
        headerFontSizeHalfPt: (json['headerFontSizeHalfPt'] as num?)?.toInt(),
        headerBold: json['headerBold'] != false,
        headerColorHex: json['headerColorHex'] as String?,
        headerAlignment: json['headerAlignment'] as String?,
        bodyFontEastAsia: json['bodyFontEastAsia'] as String?,
        bodyFontAscii: json['bodyFontAscii'] as String?,
        bodyFontSizeHalfPt: (json['bodyFontSizeHalfPt'] as num?)?.toInt(),
        bodyColorHex: json['bodyColorHex'] as String?,
        bodyAlignment: json['bodyAlignment'] as String?,
        lineSpacing: (json['lineSpacing'] as num?)?.toInt(),
        extractedStyleId: json['extractedStyleId'] as String?,
        rawTableStyleXml: json['rawTableStyleXml'] as String?,
        rawTblPrXml: json['rawTblPrXml'] as String?,
      );
}

class LongQuoteStyleSpec {
  const LongQuoteStyleSpec({
    this.fontEastAsia = '楷体',
    this.fontAscii = 'Times New Roman',
    this.fontSizeHalfPt = 21,
    this.italic = false,
    this.bold = false,
    this.colorHex = '374151',
    this.alignment = 'both',
    this.leftIndentTwips = 720,
    this.rightIndentTwips = 360,
    this.firstLineIndentTwips = 0,
    this.spaceBeforeTwips = 120,
    this.spaceAfterTwips = 120,
    this.lineSpacing = 276,
    this.lineRule = 'auto',
    this.leftBorderColorHex = 'CBD5E1',
    this.leftBorderSizeEighthPt = 12,
    this.shadingFillHex,
  });

  final String? fontEastAsia;
  final String? fontAscii;
  final int? fontSizeHalfPt;
  final bool italic;
  final bool bold;
  final String? colorHex;
  final String? alignment;
  final int? leftIndentTwips;
  final int? rightIndentTwips;
  final int? firstLineIndentTwips;
  final int? spaceBeforeTwips;
  final int? spaceAfterTwips;
  final int? lineSpacing;
  final String? lineRule;
  final String? leftBorderColorHex;
  final int? leftBorderSizeEighthPt;
  final String? shadingFillHex;

  LongQuoteStyleSpec copyWith({
    String? fontEastAsia,
    String? fontAscii,
    int? fontSizeHalfPt,
    bool? italic,
    bool? bold,
    String? colorHex,
    String? alignment,
    int? leftIndentTwips,
    int? rightIndentTwips,
    int? firstLineIndentTwips,
    int? spaceBeforeTwips,
    int? spaceAfterTwips,
    int? lineSpacing,
    String? lineRule,
    String? leftBorderColorHex,
    bool clearLeftBorderColorHex = false,
    int? leftBorderSizeEighthPt,
    String? shadingFillHex,
    bool clearShadingFillHex = false,
  }) =>
      LongQuoteStyleSpec(
        fontEastAsia: fontEastAsia ?? this.fontEastAsia,
        fontAscii: fontAscii ?? this.fontAscii,
        fontSizeHalfPt: fontSizeHalfPt ?? this.fontSizeHalfPt,
        italic: italic ?? this.italic,
        bold: bold ?? this.bold,
        colorHex: colorHex ?? this.colorHex,
        alignment: alignment ?? this.alignment,
        leftIndentTwips: leftIndentTwips ?? this.leftIndentTwips,
        rightIndentTwips: rightIndentTwips ?? this.rightIndentTwips,
        firstLineIndentTwips: firstLineIndentTwips ?? this.firstLineIndentTwips,
        spaceBeforeTwips: spaceBeforeTwips ?? this.spaceBeforeTwips,
        spaceAfterTwips: spaceAfterTwips ?? this.spaceAfterTwips,
        lineSpacing: lineSpacing ?? this.lineSpacing,
        lineRule: lineRule ?? this.lineRule,
        leftBorderColorHex:
            clearLeftBorderColorHex ? null : (leftBorderColorHex ?? this.leftBorderColorHex),
        leftBorderSizeEighthPt: leftBorderSizeEighthPt ?? this.leftBorderSizeEighthPt,
        shadingFillHex: clearShadingFillHex ? null : (shadingFillHex ?? this.shadingFillHex),
      );

  Map<String, dynamic> toJson() => {
        if (fontEastAsia != null) 'fontEastAsia': fontEastAsia,
        if (fontAscii != null) 'fontAscii': fontAscii,
        if (fontSizeHalfPt != null) 'fontSizeHalfPt': fontSizeHalfPt,
        'italic': italic,
        'bold': bold,
        if (colorHex != null) 'colorHex': colorHex,
        if (alignment != null) 'alignment': alignment,
        if (leftIndentTwips != null) 'leftIndentTwips': leftIndentTwips,
        if (rightIndentTwips != null) 'rightIndentTwips': rightIndentTwips,
        if (firstLineIndentTwips != null) 'firstLineIndentTwips': firstLineIndentTwips,
        if (spaceBeforeTwips != null) 'spaceBeforeTwips': spaceBeforeTwips,
        if (spaceAfterTwips != null) 'spaceAfterTwips': spaceAfterTwips,
        if (lineSpacing != null) 'lineSpacing': lineSpacing,
        if (lineRule != null) 'lineRule': lineRule,
        if (leftBorderColorHex != null) 'leftBorderColorHex': leftBorderColorHex,
        if (leftBorderSizeEighthPt != null) 'leftBorderSizeEighthPt': leftBorderSizeEighthPt,
        if (shadingFillHex != null) 'shadingFillHex': shadingFillHex,
      };

  factory LongQuoteStyleSpec.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const LongQuoteStyleSpec();
    return LongQuoteStyleSpec(
      fontEastAsia: json['fontEastAsia'] as String?,
      fontAscii: json['fontAscii'] as String?,
      fontSizeHalfPt: (json['fontSizeHalfPt'] as num?)?.toInt(),
      italic: json['italic'] == true,
      bold: json['bold'] == true,
      colorHex: json['colorHex'] as String?,
      alignment: json['alignment'] as String?,
      leftIndentTwips: (json['leftIndentTwips'] as num?)?.toInt(),
      rightIndentTwips: (json['rightIndentTwips'] as num?)?.toInt(),
      firstLineIndentTwips: (json['firstLineIndentTwips'] as num?)?.toInt(),
      spaceBeforeTwips: (json['spaceBeforeTwips'] as num?)?.toInt(),
      spaceAfterTwips: (json['spaceAfterTwips'] as num?)?.toInt(),
      lineSpacing: (json['lineSpacing'] as num?)?.toInt(),
      lineRule: json['lineRule'] as String?,
      leftBorderColorHex: json['leftBorderColorHex'] as String?,
      leftBorderSizeEighthPt: (json['leftBorderSizeEighthPt'] as num?)?.toInt(),
      shadingFillHex: json['shadingFillHex'] as String?,
    );
  }
}

class LongQuoteConfig {
  const LongQuoteConfig({
    this.enabled = true,
    this.preferTemplateStyle = true,
    this.detectExplicitSyntax = true,
    this.detectDocxQuoteStyle = true,
    this.detectHeuristic = true,
    this.heuristicRequireQuotes = true,
    this.heuristicMinChars = 40,
    this.heuristicMinLines = 3,
    this.estimatedCharsPerLine = 35,
    this.style = const LongQuoteStyleSpec(),
  });

  final bool enabled;
  final bool preferTemplateStyle;
  final bool detectExplicitSyntax;
  final bool detectDocxQuoteStyle;
  final bool detectHeuristic;
  final bool heuristicRequireQuotes;
  final int heuristicMinChars;
  final int heuristicMinLines;
  final int estimatedCharsPerLine;
  final LongQuoteStyleSpec style;

  LongQuoteConfig copyWith({
    bool? enabled,
    bool? preferTemplateStyle,
    bool? detectExplicitSyntax,
    bool? detectDocxQuoteStyle,
    bool? detectHeuristic,
    bool? heuristicRequireQuotes,
    int? heuristicMinChars,
    int? heuristicMinLines,
    int? estimatedCharsPerLine,
    LongQuoteStyleSpec? style,
  }) =>
      LongQuoteConfig(
        enabled: enabled ?? this.enabled,
        preferTemplateStyle: preferTemplateStyle ?? this.preferTemplateStyle,
        detectExplicitSyntax: detectExplicitSyntax ?? this.detectExplicitSyntax,
        detectDocxQuoteStyle: detectDocxQuoteStyle ?? this.detectDocxQuoteStyle,
        detectHeuristic: detectHeuristic ?? this.detectHeuristic,
        heuristicRequireQuotes: heuristicRequireQuotes ?? this.heuristicRequireQuotes,
        heuristicMinChars: heuristicMinChars ?? this.heuristicMinChars,
        heuristicMinLines: heuristicMinLines ?? this.heuristicMinLines,
        estimatedCharsPerLine: estimatedCharsPerLine ?? this.estimatedCharsPerLine,
        style: style ?? this.style,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'preferTemplateStyle': preferTemplateStyle,
        'detectExplicitSyntax': detectExplicitSyntax,
        'detectDocxQuoteStyle': detectDocxQuoteStyle,
        'detectHeuristic': detectHeuristic,
        'heuristicRequireQuotes': heuristicRequireQuotes,
        'heuristicMinChars': heuristicMinChars,
        'heuristicMinLines': heuristicMinLines,
        'estimatedCharsPerLine': estimatedCharsPerLine,
        'style': style.toJson(),
      };

  factory LongQuoteConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const LongQuoteConfig();
    return LongQuoteConfig(
      enabled: json['enabled'] != false,
      preferTemplateStyle: json['preferTemplateStyle'] != false,
      detectExplicitSyntax: json['detectExplicitSyntax'] != false,
      detectDocxQuoteStyle: json['detectDocxQuoteStyle'] != false,
      detectHeuristic: json['detectHeuristic'] != false,
      heuristicRequireQuotes: json['heuristicRequireQuotes'] != false,
      heuristicMinChars: (json['heuristicMinChars'] as num?)?.toInt() ?? 40,
      heuristicMinLines: (json['heuristicMinLines'] as num?)?.toInt() ?? 3,
      estimatedCharsPerLine: (json['estimatedCharsPerLine'] as num?)?.toInt() ?? 35,
      style: LongQuoteStyleSpec.fromJson(
        json['style'] is Map ? Map<String, dynamic>.from(json['style'] as Map) : null,
      ),
    );
  }
}

class MediaAsset {
  const MediaAsset({
    required this.id,
    required this.filename,
    required this.mimeType,
    required this.dataUrl,
  });

  final String id;
  final String filename;
  final String mimeType;
  final String dataUrl;

  Map<String, dynamic> toJson() => {
        'id': id,
        'filename': filename,
        'mimeType': mimeType,
        'dataUrl': dataUrl,
      };

  factory MediaAsset.fromJson(Map<String, dynamic> json) => MediaAsset(
        id: json['id']?.toString() ?? '',
        filename: json['filename']?.toString() ?? '',
        mimeType: json['mimeType']?.toString() ?? 'application/octet-stream',
        dataUrl: json['dataUrl']?.toString() ?? '',
      );
}

class PptxSlideData {
  const PptxSlideData({
    required this.index,
    required this.title,
    required this.bullets,
    this.notes,
  });

  final int index;
  final String title;
  final List<String> bullets;
  final String? notes;

  Map<String, dynamic> toJson() => {
        'index': index,
        'title': title,
        'bullets': bullets,
        if (notes != null) 'notes': notes,
      };

  factory PptxSlideData.fromJson(Map<String, dynamic> json) => PptxSlideData(
        index: (json['index'] as num?)?.toInt() ?? 1,
        title: json['title']?.toString() ?? '',
        bullets: (json['bullets'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
        notes: json['notes'] as String?,
      );
}

class XlsxSheetData {
  const XlsxSheetData({
    required this.name,
    required this.rows,
  });

  final String name;
  final List<List<String>> rows;

  Map<String, dynamic> toJson() => {
        'name': name,
        'rows': rows,
      };

  factory XlsxSheetData.fromJson(Map<String, dynamic> json) => XlsxSheetData(
        name: json['name']?.toString() ?? 'Sheet1',
        rows: (json['rows'] as List<dynamic>?)
                ?.map((r) => (r as List<dynamic>).map((c) => c.toString()).toList())
                .toList() ??
            const [],
      );
}

class OfficePreviewData {
  const OfficePreviewData({
    required this.kind, // 'pptx' | 'xlsx' | 'pdf'
    this.slides = const [],
    this.sheets = const [],
    this.dataUrl,
    this.sizeBytes,
  });

  final String kind;
  final List<PptxSlideData> slides;
  final List<XlsxSheetData> sheets;
  final String? dataUrl;
  final int? sizeBytes;

  Map<String, dynamic> toJson() {
    switch (kind) {
      case 'pptx':
        return {
          'kind': 'pptx',
          'slides': slides.map((s) => s.toJson()).toList(),
        };
      case 'xlsx':
        return {
          'kind': 'xlsx',
          'sheets': sheets.map((s) => s.toJson()).toList(),
        };
      default:
        return {
          'kind': 'pdf',
          if (dataUrl != null) 'dataUrl': dataUrl,
          if (sizeBytes != null) 'sizeBytes': sizeBytes,
        };
    }
  }

  factory OfficePreviewData.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const OfficePreviewData(kind: 'pdf');
    final kind = json['kind']?.toString() ?? 'pdf';
    if (kind == 'pptx') {
      return OfficePreviewData(
        kind: 'pptx',
        slides: (json['slides'] as List<dynamic>?)
                ?.map((e) => PptxSlideData.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
      );
    }
    if (kind == 'xlsx') {
      return OfficePreviewData(
        kind: 'xlsx',
        sheets: (json['sheets'] as List<dynamic>?)
                ?.map((e) => XlsxSheetData.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
      );
    }
    return OfficePreviewData(
      kind: 'pdf',
      dataUrl: json['dataUrl'] as String?,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt(),
    );
  }
}

class ArchiveDocument {
  const ArchiveDocument({
    required this.id,
    required this.spaceId,
    required this.title,
    required this.sourceExt,
    required this.sourceFileName,
    required this.backupFormat,
    required this.activeFormat,
    required this.markdownText,
    required this.latexText,
    this.annotations = const [],
    this.baseDocxBase64,
    this.coverXmlNodes = const [],
    required this.coverRule,
    this.citationsSidecar = const [],
    this.sectionBreaksSidecar = const [],
    this.layoutSidecar,
    this.mediaAssets = const {},
    this.docCoreProperties,
    this.defaultExportTemplateId,
    this.tablePresetOverrides = const {},
    this.longQuoteOverrides = const {},
    this.exportPaperLanguage = ExportPaperLanguage.auto,
    this.workTitleOverrides = const {},
    this.customWorkTitles = const [],
    this.isSealed = false,
    this.sealedHash,
    this.sealedAt,
    this.aiPolicyOverride,
    this.officePreview,
    this.encryptedPayload,
    this.watchPath,
    this.trashedAt,
    this.trashedFromSpaceId,
    required this.updatedAt,
    required this.createdAt,
    required this.currentBranchId,
    this.tags = const [],
  });

  final String id;
  final String spaceId;
  final String title;
  final String sourceExt;
  final String sourceFileName;
  final BackupFormat backupFormat;
  final EditorFormat activeFormat;
  final String markdownText;
  final String latexText;
  final List<AnnotationItem> annotations;
  final String? baseDocxBase64;
  final List<String> coverXmlNodes;
  final CoverRule coverRule;
  final List<CitationSidecarEntry> citationsSidecar;
  final List<DocxSectionBreakEntry> sectionBreaksSidecar;
  final DocumentLayoutSidecar? layoutSidecar;
  final Map<String, MediaAsset> mediaAssets;
  final DocxCoreProperties? docCoreProperties;
  final String? defaultExportTemplateId;
  final Map<String, String> tablePresetOverrides;
  final Map<String, String> longQuoteOverrides;
  final ExportPaperLanguage exportPaperLanguage;
  final Map<String, String> workTitleOverrides;
  final List<CustomWorkTitleTerm> customWorkTitles;
  final bool isSealed;
  final String? sealedHash;
  final String? sealedAt;
  final AiPrivacyPolicy? aiPolicyOverride;
  final OfficePreviewData? officePreview;
  final String? encryptedPayload;
  final String? watchPath;
  final String? trashedAt;
  final String? trashedFromSpaceId;
  final String updatedAt;
  final String createdAt;
  final String currentBranchId;
  final List<String> tags;

  String get activeText => activeFormat == EditorFormat.markdown ? markdownText : latexText;

  bool get isTrashed => trashedAt != null && trashedAt!.isNotEmpty;

  ArchiveDocument copyWith({
    String? id,
    String? spaceId,
    String? title,
    String? sourceExt,
    String? sourceFileName,
    BackupFormat? backupFormat,
    EditorFormat? activeFormat,
    String? markdownText,
    String? latexText,
    List<AnnotationItem>? annotations,
    String? baseDocxBase64,
    List<String>? coverXmlNodes,
    CoverRule? coverRule,
    List<CitationSidecarEntry>? citationsSidecar,
    List<DocxSectionBreakEntry>? sectionBreaksSidecar,
    DocumentLayoutSidecar? layoutSidecar,
    Map<String, MediaAsset>? mediaAssets,
    DocxCoreProperties? docCoreProperties,
    String? defaultExportTemplateId,
    Map<String, String>? tablePresetOverrides,
    Map<String, String>? longQuoteOverrides,
    ExportPaperLanguage? exportPaperLanguage,
    Map<String, String>? workTitleOverrides,
    List<CustomWorkTitleTerm>? customWorkTitles,
    bool? isSealed,
    String? sealedHash,
    bool clearSealedHash = false,
    String? sealedAt,
    bool clearSealedAt = false,
    AiPrivacyPolicy? aiPolicyOverride,
    bool clearAiPolicy = false,
    OfficePreviewData? officePreview,
    String? encryptedPayload,
    bool clearEncryptedPayload = false,
    String? watchPath,
    String? trashedAt,
    bool clearTrashedAt = false,
    String? trashedFromSpaceId,
    bool clearTrashedFromSpaceId = false,
    String? updatedAt,
    String? createdAt,
    String? currentBranchId,
    List<String>? tags,
  }) {
    return ArchiveDocument(
      id: id ?? this.id,
      spaceId: spaceId ?? this.spaceId,
      title: title ?? this.title,
      sourceExt: sourceExt ?? this.sourceExt,
      sourceFileName: sourceFileName ?? this.sourceFileName,
      backupFormat: backupFormat ?? this.backupFormat,
      activeFormat: activeFormat ?? this.activeFormat,
      markdownText: markdownText ?? this.markdownText,
      latexText: latexText ?? this.latexText,
      annotations: annotations ?? this.annotations,
      baseDocxBase64: baseDocxBase64 ?? this.baseDocxBase64,
      coverXmlNodes: coverXmlNodes ?? this.coverXmlNodes,
      coverRule: coverRule ?? this.coverRule,
      citationsSidecar: citationsSidecar ?? this.citationsSidecar,
      sectionBreaksSidecar: sectionBreaksSidecar ?? this.sectionBreaksSidecar,
      layoutSidecar: layoutSidecar ?? this.layoutSidecar,
      mediaAssets: mediaAssets ?? this.mediaAssets,
      docCoreProperties: docCoreProperties ?? this.docCoreProperties,
      defaultExportTemplateId: defaultExportTemplateId ?? this.defaultExportTemplateId,
      tablePresetOverrides: tablePresetOverrides ?? this.tablePresetOverrides,
      longQuoteOverrides: longQuoteOverrides ?? this.longQuoteOverrides,
      exportPaperLanguage: exportPaperLanguage ?? this.exportPaperLanguage,
      workTitleOverrides: workTitleOverrides ?? this.workTitleOverrides,
      customWorkTitles: customWorkTitles ?? this.customWorkTitles,
      isSealed: isSealed ?? this.isSealed,
      sealedHash: clearSealedHash ? null : (sealedHash ?? this.sealedHash),
      sealedAt: clearSealedAt ? null : (sealedAt ?? this.sealedAt),
      aiPolicyOverride: clearAiPolicy ? null : (aiPolicyOverride ?? this.aiPolicyOverride),
      officePreview: officePreview ?? this.officePreview,
      encryptedPayload: clearEncryptedPayload ? null : (encryptedPayload ?? this.encryptedPayload),
      watchPath: watchPath ?? this.watchPath,
      trashedAt: clearTrashedAt ? null : (trashedAt ?? this.trashedAt),
      trashedFromSpaceId:
          clearTrashedFromSpaceId ? null : (trashedFromSpaceId ?? this.trashedFromSpaceId),
      updatedAt: updatedAt ?? this.updatedAt,
      createdAt: createdAt ?? this.createdAt,
      currentBranchId: currentBranchId ?? this.currentBranchId,
      tags: tags ?? this.tags,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'spaceId': spaceId,
        'title': title,
        'sourceExt': sourceExt,
        'sourceFileName': sourceFileName,
        'backupFormat': backupFormat.wire,
        'activeFormat': activeFormat.wire,
        'markdownText': markdownText,
        'latexText': latexText,
        'annotations': annotations.map((a) => a.toJson()).toList(),
        if (baseDocxBase64 != null) 'baseDocxBase64': baseDocxBase64,
        'coverXmlNodes': coverXmlNodes,
        'coverRule': coverRule.toJson(),
        'citationsSidecar': citationsSidecar.map((c) => c.toJson()).toList(),
        if (sectionBreaksSidecar.isNotEmpty)
          'sectionBreaksSidecar': sectionBreaksSidecar.map((s) => s.toJson()).toList(),
        if (layoutSidecar != null) 'layoutSidecar': layoutSidecar!.toJson(),
        'mediaAssets': mediaAssets.map((k, v) => MapEntry(k, v.toJson())),
        if (docCoreProperties != null) 'docCoreProperties': docCoreProperties!.toJson(),
        if (defaultExportTemplateId != null)
          'defaultExportTemplateId': defaultExportTemplateId,
        if (tablePresetOverrides.isNotEmpty) 'tablePresetOverrides': tablePresetOverrides,
        if (longQuoteOverrides.isNotEmpty) 'longQuoteOverrides': longQuoteOverrides,
        if (exportPaperLanguage != ExportPaperLanguage.auto)
          'exportPaperLanguage': exportPaperLanguage.wire,
        if (workTitleOverrides.isNotEmpty) 'workTitleOverrides': workTitleOverrides,
        if (customWorkTitles.isNotEmpty)
          'customWorkTitles': customWorkTitles.map((t) => t.toJson()).toList(),
        'isSealed': isSealed,
        if (sealedHash != null) 'sealedHash': sealedHash,
        if (sealedAt != null) 'sealedAt': sealedAt,
        if (aiPolicyOverride != null) 'aiPolicyOverride': aiPolicyOverride!.wire,
        if (officePreview != null) 'officePreview': officePreview!.toJson(),
        if (encryptedPayload != null) 'encryptedPayload': encryptedPayload,
        if (watchPath != null) 'watchPath': watchPath,
        if (trashedAt != null) 'trashedAt': trashedAt,
        if (trashedFromSpaceId != null) 'trashedFromSpaceId': trashedFromSpaceId,
        'updatedAt': updatedAt,
        'createdAt': createdAt,
        'currentBranchId': currentBranchId,
        'tags': tags,
      };

  factory ArchiveDocument.fromJson(Map<String, dynamic> json) {
    final docId = json['id']?.toString() ?? '';
    final rawMedia = json['mediaAssets'];
    final media = <String, MediaAsset>{};
    if (rawMedia is Map) {
      rawMedia.forEach((key, value) {
        if (value is Map) {
          media[key.toString()] = MediaAsset.fromJson(Map<String, dynamic>.from(value));
        }
      });
    }
    return ArchiveDocument(
      id: docId,
      spaceId: json['spaceId']?.toString() ?? 'sp_paper',
      title: json['title']?.toString() ?? 'Untitled',
      sourceExt: json['sourceExt']?.toString() ?? '.md',
      sourceFileName: json['sourceFileName']?.toString() ?? 'untitled.md',
      backupFormat: BackupFormat.fromWire(json['backupFormat'] as String?),
      activeFormat: EditorFormat.fromWire(json['activeFormat'] as String?),
      markdownText: json['markdownText']?.toString() ?? '',
      latexText: json['latexText']?.toString() ?? '',
      annotations: (json['annotations'] as List<dynamic>?)
              ?.map((e) => AnnotationItem.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      baseDocxBase64: json['baseDocxBase64'] as String?,
      coverXmlNodes:
          (json['coverXmlNodes'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      coverRule: CoverRule.fromJson(
        json['coverRule'] is Map ? Map<String, dynamic>.from(json['coverRule'] as Map) : null,
        docId,
      ),
      citationsSidecar: (json['citationsSidecar'] as List<dynamic>?)
              ?.map((e) => CitationSidecarEntry.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      sectionBreaksSidecar: (json['sectionBreaksSidecar'] as List<dynamic>?)
              ?.map((e) => DocxSectionBreakEntry.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      layoutSidecar: json['layoutSidecar'] is Map
          ? DocumentLayoutSidecar.fromJson(
              Map<String, dynamic>.from(json['layoutSidecar'] as Map),
            )
          : null,
      mediaAssets: media,
      docCoreProperties: json['docCoreProperties'] is Map
          ? DocxCoreProperties.fromJson(
              Map<String, dynamic>.from(json['docCoreProperties'] as Map),
            )
          : null,
      defaultExportTemplateId: json['defaultExportTemplateId'] as String?,
      tablePresetOverrides: json['tablePresetOverrides'] is Map
          ? Map<String, String>.from(
              (json['tablePresetOverrides'] as Map)
                  .map((k, v) => MapEntry(k.toString(), v.toString())),
            )
          : const {},
      longQuoteOverrides: json['longQuoteOverrides'] is Map
          ? Map<String, String>.from(
              (json['longQuoteOverrides'] as Map)
                  .map((k, v) => MapEntry(k.toString(), v.toString())),
            )
          : const {},
      exportPaperLanguage:
          ExportPaperLanguage.fromWire(json['exportPaperLanguage'] as String?),
      workTitleOverrides: json['workTitleOverrides'] is Map
          ? Map<String, String>.from(
              (json['workTitleOverrides'] as Map)
                  .map((k, v) => MapEntry(k.toString(), v.toString())),
            )
          : const {},
      customWorkTitles: (json['customWorkTitles'] as List<dynamic>?)
              ?.map((e) => CustomWorkTitleTerm.fromJson(Map<String, dynamic>.from(e as Map)))
              .where((t) => t.text.trim().isNotEmpty)
              .toList() ??
          const [],
      isSealed: json['isSealed'] == true,
      sealedHash: json['sealedHash'] as String?,
      sealedAt: json['sealedAt'] as String?,
      aiPolicyOverride: json['aiPolicyOverride'] != null
          ? AiPrivacyPolicy.fromWire(json['aiPolicyOverride'] as String?)
          : null,
      officePreview: json['officePreview'] is Map
          ? OfficePreviewData.fromJson(Map<String, dynamic>.from(json['officePreview'] as Map))
          : null,
      encryptedPayload: json['encryptedPayload'] as String?,
      watchPath: json['watchPath'] as String?,
      trashedAt: json['trashedAt'] as String?,
      trashedFromSpaceId: json['trashedFromSpaceId'] as String?,
      updatedAt: json['updatedAt']?.toString() ?? DateTime.now().toIso8601String(),
      createdAt: json['createdAt']?.toString() ?? DateTime.now().toIso8601String(),
      currentBranchId: json['currentBranchId']?.toString() ?? 'branch_main',
      tags: (json['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
    );
  }
}

class Space {
  const Space({
    required this.id,
    required this.kind,
    required this.nameZh,
    required this.nameEn,
    required this.aiPolicy,
    this.locked = false,
  });

  final String id;
  final SpaceKind kind;
  final String nameZh;
  final String nameEn;
  final AiPrivacyPolicy aiPolicy;
  final bool locked;

  String label(LocaleId locale) => locale.isZh ? nameZh : nameEn;
}

class Snapshot {
  const Snapshot({
    required this.id,
    required this.documentId,
    required this.branchId,
    this.parentId,
    required this.createdAt,
    required this.label,
    required this.isMilestone,
    this.tags = const [],
    required this.contentHash,
    required this.markdownHash,
    required this.latexHash,
    required this.wordCount,
    required this.deltaChars,
    required this.aiSummary,
    this.motivationNote,
    this.annotationsCount = 0,
  });

  final String id;
  final String documentId;
  final String branchId;
  final String? parentId;
  final String createdAt;
  final String label;
  final bool isMilestone;
  final List<String> tags;
  final String contentHash;
  final String markdownHash;
  final String latexHash;
  final int wordCount;
  final int deltaChars;
  final String aiSummary;
  final String? motivationNote;
  final int annotationsCount;

  Snapshot copyWith({String? createdAt, String? motivationNote}) => Snapshot(
        id: id,
        documentId: documentId,
        branchId: branchId,
        parentId: parentId,
        createdAt: createdAt ?? this.createdAt,
        label: label,
        isMilestone: isMilestone,
        tags: tags,
        contentHash: contentHash,
        markdownHash: markdownHash,
        latexHash: latexHash,
        wordCount: wordCount,
        deltaChars: deltaChars,
        aiSummary: aiSummary,
        motivationNote: motivationNote ?? this.motivationNote,
        annotationsCount: annotationsCount,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'documentId': documentId,
        'branchId': branchId,
        'parentId': parentId,
        'createdAt': createdAt,
        'label': label,
        'isMilestone': isMilestone,
        'tags': tags,
        'contentHash': contentHash,
        'markdownHash': markdownHash,
        'latexHash': latexHash,
        'wordCount': wordCount,
        'deltaChars': deltaChars,
        'aiSummary': aiSummary,
        if (motivationNote != null) 'motivationNote': motivationNote,
        'annotationsCount': annotationsCount,
      };

  factory Snapshot.fromJson(Map<String, dynamic> json) => Snapshot(
        id: json['id']?.toString() ?? '',
        documentId: json['documentId']?.toString() ?? '',
        branchId: json['branchId']?.toString() ?? '',
        parentId: json['parentId'] as String?,
        createdAt: json['createdAt']?.toString() ?? DateTime.now().toIso8601String(),
        label: json['label']?.toString() ?? '',
        isMilestone: json['isMilestone'] == true,
        tags: (json['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
        contentHash: json['contentHash']?.toString() ?? '',
        markdownHash: json['markdownHash']?.toString() ?? '',
        latexHash: json['latexHash']?.toString() ?? '',
        wordCount: (json['wordCount'] as num?)?.toInt() ?? 0,
        deltaChars: (json['deltaChars'] as num?)?.toInt() ?? 0,
        aiSummary: json['aiSummary']?.toString() ?? '',
        motivationNote: json['motivationNote'] as String?,
        annotationsCount: (json['annotationsCount'] as num?)?.toInt() ?? 0,
      );
}

class Branch {
  const Branch({
    required this.id,
    required this.documentId,
    required this.name,
    required this.isMain,
    required this.createdAt,
    this.headSnapshotId,
  });

  final String id;
  final String documentId;
  final String name;
  final bool isMain;
  final String createdAt;
  final String? headSnapshotId;

  Branch copyWith({String? headSnapshotId}) => Branch(
        id: id,
        documentId: documentId,
        name: name,
        isMain: isMain,
        createdAt: createdAt,
        headSnapshotId: headSnapshotId ?? this.headSnapshotId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'documentId': documentId,
        'name': name,
        'isMain': isMain,
        'createdAt': createdAt,
        'headSnapshotId': headSnapshotId,
      };

  factory Branch.fromJson(Map<String, dynamic> json) => Branch(
        id: json['id']?.toString() ?? '',
        documentId: json['documentId']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        isMain: json['isMain'] == true,
        createdAt: json['createdAt']?.toString() ?? DateTime.now().toIso8601String(),
        headSnapshotId: json['headSnapshotId'] as String?,
      );
}

class DeletedDarling {
  const DeletedDarling({
    required this.id,
    required this.documentId,
    required this.snapshotId,
    required this.deletedAt,
    required this.text,
    required this.charCount,
    this.tags = const [],
  });

  final String id;
  final String documentId;
  final String snapshotId;
  final String deletedAt;
  final String text;
  final int charCount;
  final List<String> tags;

  Map<String, dynamic> toJson() => {
        'id': id,
        'documentId': documentId,
        'snapshotId': snapshotId,
        'deletedAt': deletedAt,
        'text': text,
        'charCount': charCount,
        'tags': tags,
      };

  factory DeletedDarling.fromJson(Map<String, dynamic> json) => DeletedDarling(
        id: json['id']?.toString() ?? '',
        documentId: json['documentId']?.toString() ?? '',
        snapshotId: json['snapshotId']?.toString() ?? '',
        deletedAt: json['deletedAt']?.toString() ?? '',
        text: json['text']?.toString() ?? '',
        charCount: (json['charCount'] as num?)?.toInt() ?? 0,
        tags: (json['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      );
}

class MotivationAttachment {
  const MotivationAttachment({
    required this.id,
    required this.documentId,
    this.snapshotId,
    required this.kind,
    required this.title,
    required this.content,
    this.imageDataUrl,
    required this.createdAt,
  });

  final String id;
  final String documentId;
  final String? snapshotId;
  final String kind; // 'screenshot' | 'email' | 'reviewer-comment' | 'note'
  final String title;
  final String content;
  final String? imageDataUrl;
  final String createdAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'documentId': documentId,
        if (snapshotId != null) 'snapshotId': snapshotId,
        'kind': kind,
        'title': title,
        'content': content,
        if (imageDataUrl != null) 'imageDataUrl': imageDataUrl,
        'createdAt': createdAt,
      };

  factory MotivationAttachment.fromJson(Map<String, dynamic> json) => MotivationAttachment(
        id: json['id']?.toString() ?? '',
        documentId: json['documentId']?.toString() ?? '',
        snapshotId: json['snapshotId'] as String?,
        kind: json['kind']?.toString() ?? 'note',
        title: json['title']?.toString() ?? '',
        content: json['content']?.toString() ?? '',
        imageDataUrl: json['imageDataUrl'] as String?,
        createdAt: json['createdAt']?.toString() ?? '',
      );
}

class LinkedAsset {
  const LinkedAsset({
    required this.id,
    required this.documentId,
    required this.name,
    required this.category,
    required this.relativePath,
    required this.sizeBytes,
    required this.contentHash,
    required this.updatedAt,
    this.snapshotIds = const [],
  });

  final String id;
  final String documentId;
  final String name;
  final String category; // 'figure' | 'data' | 'code' | 'bibliography'
  final String relativePath;
  final int sizeBytes;
  final String contentHash;
  final String updatedAt;
  final List<String> snapshotIds;

  Map<String, dynamic> toJson() => {
        'id': id,
        'documentId': documentId,
        'name': name,
        'category': category,
        'relativePath': relativePath,
        'sizeBytes': sizeBytes,
        'contentHash': contentHash,
        'updatedAt': updatedAt,
        'snapshotIds': snapshotIds,
      };

  factory LinkedAsset.fromJson(Map<String, dynamic> json) => LinkedAsset(
        id: json['id']?.toString() ?? '',
        documentId: json['documentId']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        category: json['category']?.toString() ?? 'figure',
        relativePath: json['relativePath']?.toString() ?? '',
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        contentHash: json['contentHash']?.toString() ?? '',
        updatedAt: json['updatedAt']?.toString() ?? '',
        snapshotIds:
            (json['snapshotIds'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      );
}

class ConsistencyIssue {
  const ConsistencyIssue({
    required this.id,
    required this.severity,
    required this.category,
    required this.title,
    required this.detail,
    required this.snippet,
    this.suggestedFix,
  });

  final String id;
  final String severity; // 'error' | 'warning' | 'info'
  final String category;
  final String title;
  final String detail;
  final String snippet;
  final String? suggestedFix;
}

class WritingActivityDay {
  const WritingActivityDay({
    required this.date,
    required this.charsDelta,
    required this.editSessions,
    required this.peakHour,
  });

  final String date;
  final int charsDelta;
  final int editSessions;
  final int peakHour;

  Map<String, dynamic> toJson() => {
        'date': date,
        'charsDelta': charsDelta,
        'editSessions': editSessions,
        'peakHour': peakHour,
      };

  factory WritingActivityDay.fromJson(Map<String, dynamic> json) => WritingActivityDay(
        date: json['date']?.toString() ?? '',
        charsDelta: (json['charsDelta'] as num?)?.toInt() ?? 0,
        editSessions: (json['editSessions'] as num?)?.toInt() ?? 0,
        peakHour: (json['peakHour'] as num?)?.toInt() ?? 10,
      );
}

enum UiFontPreset {
  systemSans('system-sans'),
  notoSansSc('noto-sans-sc'),
  serif('serif'),
  wenkai('wenkai'),
  xiaowei('xiaowei'),
  pingfang('pingfang'),
  rounded('rounded'),
  custom('custom');

  const UiFontPreset(this.wire);
  final String wire;
  static UiFontPreset fromWire(String? raw) {
    if (raw == 'noto-serif-sc') return UiFontPreset.serif;
    if (raw == 'lxgw-wenkai-tc') return UiFontPreset.wenkai;
    if (raw == 'zcool-xiaowei') return UiFontPreset.xiaowei;
    return UiFontPreset.values.firstWhere(
      (e) => e.wire == raw,
      orElse: () => UiFontPreset.systemSans,
    );
  }
}

enum EditorFontPreset {
  sans('sans'),
  notoSansSc('noto-sans-sc'),
  academicSerif('academic-serif'),
  wenkai('wenkai'),
  xiaowei('xiaowei'),
  mono('mono'),
  custom('custom');

  const EditorFontPreset(this.wire);
  final String wire;
  static EditorFontPreset fromWire(String? raw) {
    if (raw == 'noto-serif-sc') return EditorFontPreset.academicSerif;
    if (raw == 'lxgw-wenkai-tc') return EditorFontPreset.wenkai;
    if (raw == 'zcool-xiaowei') return EditorFontPreset.xiaowei;
    return EditorFontPreset.values.firstWhere(
      (e) => e.wire == raw,
      orElse: () => EditorFontPreset.sans,
    );
  }
}

class TypographySettingsModel {
  const TypographySettingsModel({
    this.uiFontPreset = UiFontPreset.systemSans,
    this.uiFontCustom = '',
    this.editorFontPreset = EditorFontPreset.sans,
    this.editorFontCustom = '',
    this.editorFontSize = 15.0,
    this.editorLineHeight = 1.75,
  });

  final UiFontPreset uiFontPreset;
  final String uiFontCustom;
  final EditorFontPreset editorFontPreset;
  final String editorFontCustom;
  final double editorFontSize;
  final double editorLineHeight;

  TypographySettingsModel copyWith({
    UiFontPreset? uiFontPreset,
    String? uiFontCustom,
    EditorFontPreset? editorFontPreset,
    String? editorFontCustom,
    double? editorFontSize,
    double? editorLineHeight,
  }) =>
      TypographySettingsModel(
        uiFontPreset: uiFontPreset ?? this.uiFontPreset,
        uiFontCustom: uiFontCustom ?? this.uiFontCustom,
        editorFontPreset: editorFontPreset ?? this.editorFontPreset,
        editorFontCustom: editorFontCustom ?? this.editorFontCustom,
        editorFontSize: editorFontSize ?? this.editorFontSize,
        editorLineHeight: editorLineHeight ?? this.editorLineHeight,
      );

  Map<String, dynamic> toJson() => {
        'uiFontPreset': uiFontPreset.wire,
        'uiFontCustom': uiFontCustom,
        'editorFontPreset': editorFontPreset.wire,
        'editorFontCustom': editorFontCustom,
        'editorFontSize': editorFontSize,
        'editorLineHeight': editorLineHeight,
      };

  factory TypographySettingsModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TypographySettingsModel();
    return TypographySettingsModel(
      uiFontPreset: UiFontPreset.fromWire(json['uiFontPreset'] as String?),
      uiFontCustom: json['uiFontCustom']?.toString() ?? '',
      editorFontPreset: EditorFontPreset.fromWire(json['editorFontPreset'] as String?),
      editorFontCustom: json['editorFontCustom']?.toString() ?? '',
      editorFontSize: (json['editorFontSize'] as num?)?.toDouble().clamp(12.0, 24.0) ?? 15.0,
      editorLineHeight: (json['editorLineHeight'] as num?)?.toDouble().clamp(1.2, 2.4) ?? 1.75,
    );
  }
}

enum HapticIntensity {
  off('off'),
  gentle('gentle'),
  standard('standard');

  const HapticIntensity(this.wire);
  final String wire;
  static HapticIntensity fromWire(String? raw) =>
      HapticIntensity.values.firstWhere((e) => e.wire == raw, orElse: () => HapticIntensity.gentle);
}

enum HapticPattern { selection, light, medium, heavy, success, warning, error }

class HapticsSettingsModel {
  const HapticsSettingsModel({
    this.enabled = true,
    this.intensity = HapticIntensity.gentle,
  });

  final bool enabled;
  final HapticIntensity intensity;

  HapticsSettingsModel copyWith({bool? enabled, HapticIntensity? intensity}) =>
      HapticsSettingsModel(
        enabled: enabled ?? this.enabled,
        intensity: intensity ?? this.intensity,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'intensity': intensity.wire,
      };

  factory HapticsSettingsModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const HapticsSettingsModel();
    return HapticsSettingsModel(
      enabled: json['enabled'] != false,
      intensity: HapticIntensity.fromWire(json['intensity'] as String?),
    );
  }
}

enum ScrollScrubberShape {
  auto('auto'),
  orb('orb'),
  squircle('squircle'),
  m3Clover('m3-clover'),
  m3Burst('m3-burst');

  const ScrollScrubberShape(this.wire);
  final String wire;
  static ScrollScrubberShape fromWire(String? raw) =>
      ScrollScrubberShape.values.firstWhere((e) => e.wire == raw, orElse: () => ScrollScrubberShape.auto);
}

class ScrollScrubberSettingsModel {
  const ScrollScrubberSettingsModel({
    this.size = 40,
    this.shape = ScrollScrubberShape.auto,
  });

  final int size; // 28..60
  final ScrollScrubberShape shape;

  ScrollScrubberSettingsModel copyWith({int? size, ScrollScrubberShape? shape}) =>
      ScrollScrubberSettingsModel(
        size: (size ?? this.size).clamp(28, 60),
        shape: shape ?? this.shape,
      );

  Map<String, dynamic> toJson() => {'size': size, 'shape': shape.wire};

  factory ScrollScrubberSettingsModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ScrollScrubberSettingsModel();
    return ScrollScrubberSettingsModel(
      size: ((json['size'] as num?)?.toInt() ?? 40).clamp(28, 60),
      shape: ScrollScrubberShape.fromWire(json['shape'] as String?),
    );
  }
}

class AutoBackupPolicyModel {
  const AutoBackupPolicyModel({
    this.enabled = true,
    this.debounceMinutes = 3,
    this.dailyTime = '23:00',
    this.minCharChangeThreshold = 80,
  });

  final bool enabled;
  final int debounceMinutes;
  final String dailyTime;
  final int minCharChangeThreshold;

  AutoBackupPolicyModel copyWith({
    bool? enabled,
    int? debounceMinutes,
    String? dailyTime,
    int? minCharChangeThreshold,
  }) =>
      AutoBackupPolicyModel(
        enabled: enabled ?? this.enabled,
        debounceMinutes: debounceMinutes ?? this.debounceMinutes,
        dailyTime: dailyTime ?? this.dailyTime,
        minCharChangeThreshold: minCharChangeThreshold ?? this.minCharChangeThreshold,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'debounceMinutes': debounceMinutes,
        'dailyTime': dailyTime,
        'minCharChangeThreshold': minCharChangeThreshold,
      };

  factory AutoBackupPolicyModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AutoBackupPolicyModel();
    return AutoBackupPolicyModel(
      enabled: json['enabled'] != false,
      debounceMinutes: (json['debounceMinutes'] as num?)?.toInt() ?? 3,
      dailyTime: json['dailyTime']?.toString() ?? '23:00',
      minCharChangeThreshold: (json['minCharChangeThreshold'] as num?)?.toInt() ?? 80,
    );
  }
}

enum SyncMode {
  lan('lan'),
  webdav('webdav'),
  s3('s3');

  const SyncMode(this.wire);
  final String wire;
  static SyncMode fromWire(String? raw) =>
      SyncMode.values.firstWhere((e) => e.wire == raw, orElse: () => SyncMode.lan);
}

enum WebdavPresetId {
  jianguoyun('jianguoyun'),
  nextcloud('nextcloud'),
  alist('alist'),
  synology('synology'),
  custom('custom');

  const WebdavPresetId(this.wire);
  final String wire;
  static WebdavPresetId fromWire(String? raw) =>
      WebdavPresetId.values.firstWhere((e) => e.wire == raw, orElse: () => WebdavPresetId.jianguoyun);
}

class HlcTimestamp {
  const HlcTimestamp({
    required this.wallMs,
    required this.logical,
    required this.nodeId,
  });

  final int wallMs;
  final int logical;
  final String nodeId;

  Map<String, dynamic> toJson() => {
        'wallMs': wallMs,
        'logical': logical,
        'nodeId': nodeId,
      };

  factory HlcTimestamp.fromJson(Map<String, dynamic> json) => HlcTimestamp(
        wallMs: (json['wallMs'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
        logical: (json['logical'] as num?)?.toInt() ?? 0,
        nodeId: json['nodeId']?.toString() ?? 'mobile',
      );
}

class SyncOpLogEntry {
  const SyncOpLogEntry({
    required this.id,
    required this.docId,
    required this.docTitle,
    required this.op,
    required this.hlc,
    required this.contentHash,
    required this.deviceId,
    required this.deviceName,
    required this.createdAt,
  });

  final String id;
  final String docId;
  final String docTitle;
  final String op;
  final HlcTimestamp hlc;
  final String contentHash;
  final String deviceId;
  final String deviceName;
  final String createdAt;
}

class SyncConflictItem {
  const SyncConflictItem({
    required this.id,
    required this.docId,
    required this.title,
    required this.localText,
    required this.remoteText,
    required this.baseText,
    required this.localUpdatedAt,
    required this.remoteUpdatedAt,
    required this.remoteDeviceName,
    required this.remoteDoc,
  });

  final String id;
  final String docId;
  final String title;
  final String localText;
  final String remoteText;
  final String baseText;
  final String localUpdatedAt;
  final String remoteUpdatedAt;
  final String remoteDeviceName;
  final ArchiveDocument remoteDoc;
}

class SyncSettingsModel {
  const SyncSettingsModel({
    this.enabled = false,
    this.mode = SyncMode.lan,
    this.deviceId = 'dev_mobile_primary',
    this.deviceName = '我的文溯移动端',
    this.e2eePassphrase = '',
    this.lanPort = 47820,
    this.lanPeerUrl = '',
    this.lanPin = '264780',
    this.webdavUrl = '',
    this.webdavUsername = '',
    this.webdavPassword = '',
    this.webdavBasePath = '/ArcVault',
    this.webdavPreset = WebdavPresetId.jianguoyun,
    this.s3Endpoint = 'https://s3.amazonaws.com',
    this.s3Region = 'auto',
    this.s3Bucket = '',
    this.s3AccessKey = '',
    this.s3SecretKey = '',
    this.s3Prefix = 'arcvault/',
    this.syncMediaAssets = true,
    this.compressImagesToWebp = true,
    this.monthlyTrafficUsedBytes = 0,
    this.monthlyTrafficMonth = '',
    this.monthlyTrafficLimitMb = 1024,
    this.lastSyncedAt,
  });

  final bool enabled;
  final SyncMode mode;
  final String deviceId;
  final String deviceName;
  final String e2eePassphrase;
  final int lanPort;
  final String lanPeerUrl;
  final String lanPin;
  final String webdavUrl;
  final String webdavUsername;
  final String webdavPassword;
  final String webdavBasePath;
  final WebdavPresetId webdavPreset;
  final String s3Endpoint;
  final String s3Region;
  final String s3Bucket;
  final String s3AccessKey;
  final String s3SecretKey;
  final String s3Prefix;
  final bool syncMediaAssets;
  final bool compressImagesToWebp;
  final int monthlyTrafficUsedBytes;
  final String monthlyTrafficMonth;
  final int monthlyTrafficLimitMb;
  final String? lastSyncedAt;

  SyncSettingsModel copyWith({
    bool? enabled,
    SyncMode? mode,
    String? deviceId,
    String? deviceName,
    String? e2eePassphrase,
    int? lanPort,
    String? lanPeerUrl,
    String? lanPin,
    String? webdavUrl,
    String? webdavUsername,
    String? webdavPassword,
    String? webdavBasePath,
    WebdavPresetId? webdavPreset,
    String? s3Endpoint,
    String? s3Region,
    String? s3Bucket,
    String? s3AccessKey,
    String? s3SecretKey,
    String? s3Prefix,
    bool? syncMediaAssets,
    bool? compressImagesToWebp,
    int? monthlyTrafficUsedBytes,
    String? monthlyTrafficMonth,
    int? monthlyTrafficLimitMb,
    String? lastSyncedAt,
  }) {
    return SyncSettingsModel(
      enabled: enabled ?? this.enabled,
      mode: mode ?? this.mode,
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      e2eePassphrase: e2eePassphrase ?? this.e2eePassphrase,
      lanPort: lanPort ?? this.lanPort,
      lanPeerUrl: lanPeerUrl ?? this.lanPeerUrl,
      lanPin: lanPin ?? this.lanPin,
      webdavUrl: webdavUrl ?? this.webdavUrl,
      webdavUsername: webdavUsername ?? this.webdavUsername,
      webdavPassword: webdavPassword ?? this.webdavPassword,
      webdavBasePath: webdavBasePath ?? this.webdavBasePath,
      webdavPreset: webdavPreset ?? this.webdavPreset,
      s3Endpoint: s3Endpoint ?? this.s3Endpoint,
      s3Region: s3Region ?? this.s3Region,
      s3Bucket: s3Bucket ?? this.s3Bucket,
      s3AccessKey: s3AccessKey ?? this.s3AccessKey,
      s3SecretKey: s3SecretKey ?? this.s3SecretKey,
      s3Prefix: s3Prefix ?? this.s3Prefix,
      syncMediaAssets: syncMediaAssets ?? this.syncMediaAssets,
      compressImagesToWebp: compressImagesToWebp ?? this.compressImagesToWebp,
      monthlyTrafficUsedBytes: monthlyTrafficUsedBytes ?? this.monthlyTrafficUsedBytes,
      monthlyTrafficMonth: monthlyTrafficMonth ?? this.monthlyTrafficMonth,
      monthlyTrafficLimitMb: monthlyTrafficLimitMb ?? this.monthlyTrafficLimitMb,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'mode': mode.wire,
        'deviceId': deviceId,
        'deviceName': deviceName,
        'e2eePassphrase': e2eePassphrase,
        'lanPort': lanPort,
        'lanPeerUrl': lanPeerUrl,
        'lanPin': lanPin,
        'webdavUrl': webdavUrl,
        'webdavUsername': webdavUsername,
        'webdavPassword': webdavPassword,
        'webdavBasePath': webdavBasePath,
        'webdavPreset': webdavPreset.wire,
        's3Endpoint': s3Endpoint,
        's3Region': s3Region,
        's3Bucket': s3Bucket,
        's3AccessKey': s3AccessKey,
        's3SecretKey': s3SecretKey,
        's3Prefix': s3Prefix,
        'syncMediaAssets': syncMediaAssets,
        'compressImagesToWebp': compressImagesToWebp,
        'monthlyTrafficUsedBytes': monthlyTrafficUsedBytes,
        'monthlyTrafficMonth': monthlyTrafficMonth,
        'monthlyTrafficLimitMb': monthlyTrafficLimitMb,
        if (lastSyncedAt != null) 'lastSyncedAt': lastSyncedAt,
      };

  factory SyncSettingsModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const SyncSettingsModel();
    return SyncSettingsModel(
      enabled: json['enabled'] == true,
      mode: SyncMode.fromWire(json['mode'] as String?),
      deviceId: json['deviceId']?.toString() ?? 'dev_mobile_primary',
      deviceName: json['deviceName']?.toString() ?? '我的文溯移动端',
      e2eePassphrase: json['e2eePassphrase']?.toString() ?? '',
      lanPort: ((json['lanPort'] as num?)?.toInt() ?? 47820).clamp(1024, 65535),
      lanPeerUrl: json['lanPeerUrl']?.toString() ?? '',
      lanPin: json['lanPin']?.toString() ?? '264780',
      webdavUrl: json['webdavUrl']?.toString() ?? '',
      webdavUsername: json['webdavUsername']?.toString() ?? '',
      webdavPassword: json['webdavPassword']?.toString() ?? '',
      webdavBasePath: json['webdavBasePath']?.toString() ?? '/ArcVault',
      webdavPreset: WebdavPresetId.fromWire(json['webdavPreset'] as String?),
      s3Endpoint: json['s3Endpoint']?.toString() ?? 'https://s3.amazonaws.com',
      s3Region: json['s3Region']?.toString() ?? 'auto',
      s3Bucket: json['s3Bucket']?.toString() ?? '',
      s3AccessKey: json['s3AccessKey']?.toString() ?? '',
      s3SecretKey: json['s3SecretKey']?.toString() ?? '',
      s3Prefix: json['s3Prefix']?.toString() ?? 'arcvault/',
      syncMediaAssets: json['syncMediaAssets'] != false,
      compressImagesToWebp: json['compressImagesToWebp'] != false,
      monthlyTrafficUsedBytes: (json['monthlyTrafficUsedBytes'] as num?)?.toInt() ?? 0,
      monthlyTrafficMonth: json['monthlyTrafficMonth']?.toString() ?? '',
      monthlyTrafficLimitMb: (json['monthlyTrafficLimitMb'] as num?)?.toInt() ?? 1024,
      lastSyncedAt: json['lastSyncedAt'] as String?,
    );
  }
}

class PhrasebankSettingsModel {
  const PhrasebankSettingsModel({
    this.enabled = true,
    this.dismissed = false,
    this.preferPhrasebankForAi = true,
    this.scope = 'all-spaces',
    this.visibleIcons = const [
      'smart',
      'sections',
      'context',
      'lookup',
      'reference',
      'favorites',
      'placeholders',
      'skeleton',
    ],
    this.collapsed = true,
    this.capsuleNormX,
    this.capsuleNormY,
  });

  final bool enabled;
  final bool dismissed;
  final bool preferPhrasebankForAi;
  final String scope; // 'paper-only' | 'all-spaces'
  final List<String> visibleIcons;
  final bool collapsed;
  final double? capsuleNormX;
  final double? capsuleNormY;

  PhrasebankSettingsModel copyWith({
    bool? enabled,
    bool? dismissed,
    bool? preferPhrasebankForAi,
    String? scope,
    List<String>? visibleIcons,
    bool? collapsed,
    double? capsuleNormX,
    double? capsuleNormY,
  }) =>
      PhrasebankSettingsModel(
        enabled: enabled ?? this.enabled,
        dismissed: dismissed ?? this.dismissed,
        preferPhrasebankForAi: preferPhrasebankForAi ?? this.preferPhrasebankForAi,
        scope: scope ?? this.scope,
        visibleIcons: visibleIcons ?? this.visibleIcons,
        collapsed: collapsed ?? this.collapsed,
        capsuleNormX: capsuleNormX ?? this.capsuleNormX,
        capsuleNormY: capsuleNormY ?? this.capsuleNormY,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'dismissed': dismissed,
        'preferPhrasebankForAi': preferPhrasebankForAi,
        'scope': scope,
        'visibleIcons': visibleIcons,
        'collapsed': collapsed,
        if (capsuleNormX != null && capsuleNormY != null)
          'position': {'x': capsuleNormX, 'y': capsuleNormY},
      };

  factory PhrasebankSettingsModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PhrasebankSettingsModel();
    final pos = json['position'];
    double? normX;
    double? normY;
    if (pos is Map) {
      final rawX = (pos['x'] as num?)?.toDouble();
      final rawY = (pos['y'] as num?)?.toDouble();
      if (rawX != null &&
          rawY != null &&
          rawX.isFinite &&
          rawY.isFinite &&
          rawX >= 0.0 &&
          rawX <= 1.0 &&
          rawY >= 0.0 &&
          rawY <= 1.0) {
        normX = rawX;
        normY = rawY;
      }
    }
    return PhrasebankSettingsModel(
      enabled: json['enabled'] != false,
      dismissed: json['dismissed'] == true,
      preferPhrasebankForAi: json['preferPhrasebankForAi'] != false,
      scope: json['scope']?.toString() ?? 'all-spaces',
      visibleIcons: (json['visibleIcons'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
          const [
            'smart',
            'sections',
            'context',
            'lookup',
            'reference',
            'favorites',
            'placeholders',
            'skeleton',
          ],
      collapsed: json['collapsed'] != false,
      capsuleNormX: normX,
      capsuleNormY: normY,
    );
  }
}

class AiSkillModel {
  const AiSkillModel({
    required this.id,
    required this.slug,
    required this.name,
    required this.description,
    required this.category,
    required this.language,
    required this.instructions,
    this.hasFullSource = false,
    required this.enabled,
    required this.source,
    this.origin,
    this.tags = const [],
  });

  final String id;
  final String slug;
  final String name;
  final String description;
  final String category; // 'de-ai' | 'academic' | 'rebuttal' | 'formatting' | 'custom'
  final String language; // 'zh-en' | 'zh' | 'en'
  final String instructions;
  final bool hasFullSource;
  final bool enabled;
  final String source; // 'builtin' | 'imported' | 'custom'
  final String? origin;
  final List<String> tags;

  AiSkillModel copyWith({bool? enabled, String? instructions}) => AiSkillModel(
        id: id,
        slug: slug,
        name: name,
        description: description,
        category: category,
        language: language,
        instructions: instructions ?? this.instructions,
        hasFullSource: hasFullSource,
        enabled: enabled ?? this.enabled,
        source: source,
        origin: origin,
        tags: tags,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'slug': slug,
        'name': name,
        'description': description,
        'category': category,
        'language': language,
        'instructions': instructions,
        if (hasFullSource) 'hasFullSource': true,
        'enabled': enabled,
        'source': source,
        if (origin != null) 'origin': origin,
        'tags': tags,
      };

  factory AiSkillModel.fromJson(Map<String, dynamic> json) => AiSkillModel(
        id: json['id']?.toString() ?? '',
        slug: json['slug']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
        category: json['category']?.toString() ?? 'custom',
        language: json['language']?.toString() ?? 'zh-en',
        instructions: json['instructions']?.toString() ?? '',
        hasFullSource: json['hasFullSource'] == true,
        enabled: json['enabled'] == true,
        source: json['source']?.toString() ?? 'custom',
        origin: json['origin'] as String?,
        tags: (json['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      );
}

enum ReviewEditStrategy {
  smartSplit('smart-split'),
  doubleTap('double-tap');

  const ReviewEditStrategy(this.wire);
  final String wire;
  static ReviewEditStrategy fromWire(String? raw) =>
      ReviewEditStrategy.values.firstWhere((e) => e.wire == raw, orElse: () => ReviewEditStrategy.smartSplit);
}

enum DisplayCornerAdaptationMode {
  auto('auto'),
  standard('standard'),
  largeR('large-r'),
  compact('compact');

  const DisplayCornerAdaptationMode(this.wire);
  final String wire;
  static DisplayCornerAdaptationMode fromWire(String? raw) =>
      DisplayCornerAdaptationMode.values.firstWhere(
        (e) => e.wire == raw,
        orElse: () => DisplayCornerAdaptationMode.auto,
      );
}

class AppSettingsModel {
  const AppSettingsModel({
    this.theme = MobileThemeId.light,
    this.locale = LocaleId.zhCN,
    this.commentColor = '#2563eb',
    this.revisionColor = '#dc2626',
    this.defaultBackupFormat = BackupFormat.both,
    this.autoBackup = const AutoBackupPolicyModel(),
    this.aiProvider = 'offline-smart',
    this.aiEndpoint = 'http://localhost:11434/v1',
    this.aiModel = 'qwen2.5:14b',
    this.aiApiKey = '',
    this.aiLocalModelPath = '',
    this.aiDeepThinking = true,
    this.aiThinkingEffort = 'medium',
    this.aiInlineRevisionEnabled = true,
    this.skills = const [],
    this.phrasebank = const PhrasebankSettingsModel(),
    this.typography = const TypographySettingsModel(),
    this.monet = const MonetSettingsModel(),
    this.haptics = const HapticsSettingsModel(),
    this.scrollScrubber = const ScrollScrubberSettingsModel(),
    this.freeCursorMaxScrollSpeed = 1600.0,
    this.reviewEditStrategy = ReviewEditStrategy.smartSplit,
    this.displayCornerMode = DisplayCornerAdaptationMode.auto,
    this.quickBarWidthFraction = 1.0,
    this.sidebarCornerRadius = 22.0,
    this.cardCornerRadius = 24.0,
    this.sync = const SyncSettingsModel(),
    this.biometricEnabled = false,
    this.customVaultDir = '',
    this.customBackupDir = '',
    this.lastExportDir,
  });

  final MobileThemeId theme;
  final LocaleId locale;
  final String commentColor;
  final String revisionColor;
  final BackupFormat defaultBackupFormat;
  final AutoBackupPolicyModel autoBackup;
  final String aiProvider; // 'offline-smart' | 'openai-compatible' | 'ollama'
  final String aiEndpoint;
  final String aiModel;
  final String aiApiKey;
  final String aiLocalModelPath;
  final bool aiDeepThinking;
  final String aiThinkingEffort; // 'low' | 'medium' | 'high'
  final bool aiInlineRevisionEnabled;
  final List<AiSkillModel> skills;
  final PhrasebankSettingsModel phrasebank;
  final TypographySettingsModel typography;
  final MonetSettingsModel monet;
  final HapticsSettingsModel haptics;
  final ScrollScrubberSettingsModel scrollScrubber;
  final double freeCursorMaxScrollSpeed;
  final ReviewEditStrategy reviewEditStrategy;
  final DisplayCornerAdaptationMode displayCornerMode;
  final double quickBarWidthFraction;
  final double sidebarCornerRadius;
  final double cardCornerRadius;
  final SyncSettingsModel sync;
  final bool biometricEnabled;
  final String customVaultDir;
  final String customBackupDir;
  final String? lastExportDir;

  AppSettingsModel copyWith({
    MobileThemeId? theme,
    LocaleId? locale,
    String? commentColor,
    String? revisionColor,
    BackupFormat? defaultBackupFormat,
    AutoBackupPolicyModel? autoBackup,
    String? aiProvider,
    String? aiEndpoint,
    String? aiModel,
    String? aiApiKey,
    String? aiLocalModelPath,
    bool? aiDeepThinking,
    String? aiThinkingEffort,
    bool? aiInlineRevisionEnabled,
    List<AiSkillModel>? skills,
    PhrasebankSettingsModel? phrasebank,
    TypographySettingsModel? typography,
    MonetSettingsModel? monet,
    HapticsSettingsModel? haptics,
    ScrollScrubberSettingsModel? scrollScrubber,
    double? freeCursorMaxScrollSpeed,
    ReviewEditStrategy? reviewEditStrategy,
    DisplayCornerAdaptationMode? displayCornerMode,
    double? quickBarWidthFraction,
    double? sidebarCornerRadius,
    double? cardCornerRadius,
    SyncSettingsModel? sync,
    bool? biometricEnabled,
    String? customVaultDir,
    String? customBackupDir,
    String? lastExportDir,
    bool clearLastExportDir = false,
  }) {
    return AppSettingsModel(
      theme: theme ?? this.theme,
      locale: locale ?? this.locale,
      commentColor: commentColor ?? this.commentColor,
      revisionColor: revisionColor ?? this.revisionColor,
      defaultBackupFormat: defaultBackupFormat ?? this.defaultBackupFormat,
      autoBackup: autoBackup ?? this.autoBackup,
      aiProvider: aiProvider ?? this.aiProvider,
      aiEndpoint: aiEndpoint ?? this.aiEndpoint,
      aiModel: aiModel ?? this.aiModel,
      aiApiKey: aiApiKey ?? this.aiApiKey,
      aiLocalModelPath: aiLocalModelPath ?? this.aiLocalModelPath,
      aiDeepThinking: aiDeepThinking ?? this.aiDeepThinking,
      aiThinkingEffort: aiThinkingEffort ?? this.aiThinkingEffort,
      aiInlineRevisionEnabled: aiInlineRevisionEnabled ?? this.aiInlineRevisionEnabled,
      skills: skills ?? this.skills,
      phrasebank: phrasebank ?? this.phrasebank,
      typography: typography ?? this.typography,
      monet: monet ?? this.monet,
      haptics: haptics ?? this.haptics,
      scrollScrubber: scrollScrubber ?? this.scrollScrubber,
      freeCursorMaxScrollSpeed:
          (freeCursorMaxScrollSpeed ?? this.freeCursorMaxScrollSpeed)
              .clamp(400.0, 4000.0)
              .roundToDouble(),
      reviewEditStrategy: reviewEditStrategy ?? this.reviewEditStrategy,
      displayCornerMode: displayCornerMode ?? this.displayCornerMode,
      quickBarWidthFraction: (quickBarWidthFraction ?? this.quickBarWidthFraction).clamp(0.55, 1.0),
      sidebarCornerRadius: (sidebarCornerRadius ?? this.sidebarCornerRadius).clamp(0.0, 100.0),
      cardCornerRadius: (cardCornerRadius ?? this.cardCornerRadius).clamp(0.0, 100.0),
      sync: sync ?? this.sync,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      customVaultDir: customVaultDir ?? this.customVaultDir,
      customBackupDir: customBackupDir ?? this.customBackupDir,
      lastExportDir: clearLastExportDir ? null : (lastExportDir ?? this.lastExportDir),
    );
  }

  Map<String, dynamic> toJson() => {
        'theme': theme.wire,
        'locale': locale.wire,
        'commentColor': commentColor,
        'revisionColor': revisionColor,
        'defaultBackupFormat': defaultBackupFormat.wire,
        'autoBackup': autoBackup.toJson(),
        'aiProvider': aiProvider,
        'aiEndpoint': aiEndpoint,
        'aiModel': aiModel,
        'aiApiKey': aiApiKey,
        'aiLocalModelPath': aiLocalModelPath,
        'aiDeepThinking': aiDeepThinking,
        'aiThinkingEffort': aiThinkingEffort,
        'aiInlineRevisionEnabled': aiInlineRevisionEnabled,
        'skills': skills.map((s) => s.toJson()).toList(),
        'phrasebank': phrasebank.toJson(),
        'typography': typography.toJson(),
        'monet': monet.toJson(),
        'haptics': haptics.toJson(),
        'scrollScrubber': scrollScrubber.toJson(),
        'freeCursorMaxScrollSpeed': freeCursorMaxScrollSpeed,
        'reviewEditStrategy': reviewEditStrategy.wire,
        'displayCornerMode': displayCornerMode.wire,
        'quickBarWidthFraction': quickBarWidthFraction,
        'sidebarCornerRadius': sidebarCornerRadius,
        'cardCornerRadius': cardCornerRadius,
        'sync': sync.toJson(),
        'biometricEnabled': biometricEnabled,
        'customVaultDir': customVaultDir,
        'customBackupDir': customBackupDir,
        if (lastExportDir != null && lastExportDir!.isNotEmpty) 'lastExportDir': lastExportDir,
      };

  factory AppSettingsModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AppSettingsModel();
    return AppSettingsModel(
      theme: MobileThemeId.fromWire(json['theme'] as String?),
      locale: LocaleId.fromWire(json['locale'] as String?),
      commentColor: json['commentColor']?.toString() ?? '#2563eb',
      revisionColor: json['revisionColor']?.toString() ?? '#dc2626',
      defaultBackupFormat: BackupFormat.fromWire(json['defaultBackupFormat'] as String?),
      autoBackup: AutoBackupPolicyModel.fromJson(
        json['autoBackup'] is Map ? Map<String, dynamic>.from(json['autoBackup'] as Map) : null,
      ),
      aiProvider: json['aiProvider']?.toString() ?? 'offline-smart',
      aiEndpoint: json['aiEndpoint']?.toString() ?? 'http://localhost:11434/v1',
      aiModel: json['aiModel']?.toString() ?? 'qwen2.5:14b',
      aiApiKey: json['aiApiKey']?.toString() ?? '',
      aiLocalModelPath: json['aiLocalModelPath']?.toString() ?? '',
      aiDeepThinking: json['aiDeepThinking'] is bool ? json['aiDeepThinking'] as bool : true,
      aiThinkingEffort: _normalizeThinkingEffort(json['aiThinkingEffort']?.toString()),
      aiInlineRevisionEnabled:
          json['aiInlineRevisionEnabled'] is bool ? json['aiInlineRevisionEnabled'] as bool : true,
      skills: (json['skills'] as List<dynamic>?)
              ?.map((e) => AiSkillModel.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      phrasebank: PhrasebankSettingsModel.fromJson(
        json['phrasebank'] is Map ? Map<String, dynamic>.from(json['phrasebank'] as Map) : null,
      ),
      typography: TypographySettingsModel.fromJson(
        json['typography'] is Map ? Map<String, dynamic>.from(json['typography'] as Map) : null,
      ),
      monet: MonetSettingsModel.fromJson(
        json['monet'] is Map ? Map<String, dynamic>.from(json['monet'] as Map) : null,
      ),
      haptics: HapticsSettingsModel.fromJson(
        json['haptics'] is Map ? Map<String, dynamic>.from(json['haptics'] as Map) : null,
      ),
      scrollScrubber: ScrollScrubberSettingsModel.fromJson(
        json['scrollScrubber'] is Map
            ? Map<String, dynamic>.from(json['scrollScrubber'] as Map)
            : null,
      ),
      freeCursorMaxScrollSpeed: (json['freeCursorMaxScrollSpeed'] as num?)
              ?.toDouble()
              .clamp(400.0, 4000.0)
              .roundToDouble() ??
          1600.0,
      reviewEditStrategy: ReviewEditStrategy.fromWire(json['reviewEditStrategy'] as String?),
      displayCornerMode: DisplayCornerAdaptationMode.fromWire(json['displayCornerMode'] as String?),
      quickBarWidthFraction:
          (json['quickBarWidthFraction'] as num?)?.toDouble().clamp(0.55, 1.0) ?? 1.0,
      sidebarCornerRadius:
          (json['sidebarCornerRadius'] as num?)?.toDouble().clamp(0.0, 100.0) ?? 22.0,
      cardCornerRadius:
          (json['cardCornerRadius'] as num?)?.toDouble().clamp(0.0, 100.0) ?? 24.0,
      sync: SyncSettingsModel.fromJson(
        json['sync'] is Map ? Map<String, dynamic>.from(json['sync'] as Map) : null,
      ),
      biometricEnabled: json['biometricEnabled'] == true,
      customVaultDir: json['customVaultDir']?.toString() ?? '',
      customBackupDir: json['customBackupDir']?.toString() ?? '',
      lastExportDir: json['lastExportDir'] as String?,
    );
  }

  static String _normalizeThinkingEffort(String? raw) {
    switch (raw) {
      case 'low':
      case 'medium':
      case 'high':
        return raw!;
      default:
        return 'medium';
    }
  }
}

class PersistedWorkspaceState {
  const PersistedWorkspaceState({
    this.version = 2,
    required this.savedAt,
    required this.activeSpaceId,
    this.activeDocId,
    required this.documents,
    required this.branches,
    required this.snapshots,
    required this.darlings,
    required this.motivations,
    required this.linkedAssets,
    required this.writingActivity,
    required this.casObjects,
    this.exportTemplates = const [],
    this.tableStylePresets = const [],
    this.longQuoteConfig,
  });

  final int version;
  final String savedAt;
  final String activeSpaceId;
  final String? activeDocId;
  final List<ArchiveDocument> documents;
  final List<Branch> branches;
  final List<Snapshot> snapshots;
  final List<DeletedDarling> darlings;
  final List<MotivationAttachment> motivations;
  final List<LinkedAsset> linkedAssets;
  final List<WritingActivityDay> writingActivity;
  final Map<String, String> casObjects;
  final List<ExportTemplate> exportTemplates;
  final List<TableStylePreset> tableStylePresets;
  final LongQuoteConfig? longQuoteConfig;

  String toRawJson() => jsonEncode({
        'version': version,
        'savedAt': savedAt,
        'activeSpaceId': activeSpaceId,
        'activeDocId': activeDocId,
        'documents': documents.map((d) => d.toJson()).toList(),
        'branches': branches.map((b) => b.toJson()).toList(),
        'snapshots': snapshots.map((s) => s.toJson()).toList(),
        'darlings': darlings.map((d) => d.toJson()).toList(),
        'motivations': motivations.map((m) => m.toJson()).toList(),
        'linkedAssets': linkedAssets.map((a) => a.toJson()).toList(),
        'writingActivity': writingActivity.map((w) => w.toJson()).toList(),
        'casObjects': casObjects,
        'exportTemplates': exportTemplates.map((t) => t.toJson()).toList(),
        'tableStylePresets': tableStylePresets.map((p) => p.toJson()).toList(),
        if (longQuoteConfig != null) 'longQuoteConfig': longQuoteConfig!.toJson(),
      });

  static PersistedWorkspaceState? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      if (map['documents'] is! List) return null;
      final casRaw = map['casObjects'];
      final cas = <String, String>{};
      if (casRaw is Map) {
        casRaw.forEach((k, v) => cas[k.toString()] = v.toString());
      }
      return PersistedWorkspaceState(
        version: (map['version'] as num?)?.toInt() ?? 2,
        savedAt: map['savedAt']?.toString() ?? DateTime.now().toIso8601String(),
        activeSpaceId: map['activeSpaceId']?.toString() ?? 'sp_paper',
        activeDocId: map['activeDocId'] as String?,
        documents: (map['documents'] as List<dynamic>)
            .map((e) => ArchiveDocument.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        branches: (map['branches'] as List<dynamic>?)
                ?.map((e) => Branch.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        snapshots: (map['snapshots'] as List<dynamic>?)
                ?.map((e) => Snapshot.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        darlings: (map['darlings'] as List<dynamic>?)
                ?.map((e) => DeletedDarling.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        motivations: (map['motivations'] as List<dynamic>?)
                ?.map((e) => MotivationAttachment.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        linkedAssets: (map['linkedAssets'] as List<dynamic>?)
                ?.map((e) => LinkedAsset.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        writingActivity: (map['writingActivity'] as List<dynamic>?)
                ?.map((e) => WritingActivityDay.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        casObjects: cas,
        exportTemplates: (map['exportTemplates'] as List<dynamic>?)
                ?.whereType<Map>()
                .map((e) => ExportTemplate.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
        tableStylePresets: (map['tableStylePresets'] as List<dynamic>?)
                ?.whereType<Map>()
                .map((e) => TableStylePreset.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
        longQuoteConfig: map['longQuoteConfig'] is Map
            ? LongQuoteConfig.fromJson(Map<String, dynamic>.from(map['longQuoteConfig'] as Map))
            : null,
      );
    } catch (_) {
      return null;
    }
  }
}
