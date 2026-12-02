export type SpaceKind = 'paper' | 'office' | 'writing' | 'vault';

export type BackupFormat = 'markdown' | 'latex' | 'both';

export type EditorFormat = 'markdown' | 'latex';

export type ThemeId =
  | 'light'
  | 'dark'
  | 'paper'
  | 'm3-expressive'
  | 'celestial-optics'
  | 'weather-live';

export type RenderBackendMode = 'auto' | 'gpu' | 'cpu';

export type ActiveRenderBackend = 'gpu' | 'cpu';

export type RenderQualityTier = 'ultra' | 'balanced' | 'eco';

export interface RenderBackendStatus {
  mode: RenderBackendMode;
  active: ActiveRenderBackend;
  reason: string;
}

export type CelestialQuality = RenderQualityTier;

export type CelestialMood = 'venus-dusk' | 'parhelion-night' | 'dawn-rays' | 'auto-solar';

export interface CelestialSettings {
  renderMode?: RenderBackendMode;
  quality: CelestialQuality;
  mood: CelestialMood;
  particleDensity: number;
  glassOpacity: number;
  darkMaskOpacity: number;
  enableConstellations: boolean;
}

export type WeatherEffectId =
  | 'clear-sun'
  | 'clouds'
  | 'rain'
  | 'thunder'
  | 'snow'
  | 'fog'
  | 'rainbow'
  | 'aurora'
  | 'wind-petals';

export type WeatherControlMode = 'live' | 'custom' | 'random';

export type WeatherTimeOfDay = 'auto' | 'day' | 'dusk' | 'night';

export interface LiveWeatherSnapshot {
  cityName: string;
  regionLabel: string;
  latitude: number;
  longitude: number;
  temperatureC: number;
  apparentTempC: number;
  humidity: number;
  windSpeedKmh: number;
  cloudCover: number;
  weatherCode: number;
  descriptionZh: string;
  isDay: boolean;
  mappedEffects: WeatherEffectId[];
  fetchedAt: string;
  sourceName?: string;
}

export interface WeatherSettings {
  mode: WeatherControlMode;
  renderMode?: RenderBackendMode;
  quality?: RenderQualityTier;
  locationQuery: string;
  latitude: number;
  longitude: number;
  regionLabel: string;
  province?: string;
  city?: string;
  county?: string;
  liveSnapshot?: LiveWeatherSnapshot;
  customEffects: WeatherEffectId[];
  timeOfDay: WeatherTimeOfDay;
  randomIntervalSeconds: number;
  effectIntensity: number;
  rainStreakOpacity: number;
  glassOpacity: number;
  darkMaskOpacity: number;
  adaptColorByTime?: boolean;
}

export type OfficePreviewData =
  | {
      kind: 'pptx';
      slides: Array<{ index: number; title: string; bullets: string[]; notes?: string }>;
    }
  | {
      kind: 'xlsx';
      sheets: Array<{ name: string; rows: string[][] }>;
    }
  | {
      kind: 'pdf';
      dataUrl: string;
      sizeBytes: number;
    };

export type Locale = 'zh-CN' | 'en-US';

export type AnnotationType = 'comment' | 'revision';

export type RevisionKind = 'delete' | 'insert' | 'replace';

export type AnnotationStatus = 'open' | 'accepted' | 'rejected' | 'resolved';

export interface AnnotationReply {
  id: string;
  author: string;
  date: string;
  text: string;
}

export interface AnnotationItem {
  id: string;
  type: AnnotationType;
  revisionKind?: RevisionKind;
  author: string;
  date: string;
  commentText?: string;
  originalText: string;
  suggestedText?: string;
  /** Character offset in the current editor document string (inclusive) */
  anchorStart: number;
  /** Character offset in the current editor document string (exclusive) */
  anchorEnd: number;
  status: AnnotationStatus;
  replies: AnnotationReply[];
}

export interface CoverRule {
  documentId: string;
  coverEndBlockIndex: number;
  remember: boolean;
  coverBlockCount: number;
}

export interface CitationSidecarEntry {
  placeholder: string;
  provider: 'zotero' | 'endnote' | 'word-field';
  rawXml: string;
  displayText: string;
}

export interface DocxStyleDef {
  styleId: string;
  name: string;
  type: 'paragraph' | 'character' | 'table' | 'numbering';
  basedOn?: string;
  next?: string;
  outlineLvl?: number;
  isDefault?: boolean;
  pPrXml?: string;
  rPrXml?: string;
}

export interface DocxCoreProperties {
  title?: string;
  subject?: string;
  creator?: string;
  keywords?: string;
  description?: string;
  lastModifiedBy?: string;
  revision?: string;
  category?: string;
  created?: string;
  modified?: string;
}

export interface WordParagraphStyleSpec {
  styleId?: string;
  styleName?: string;
  basedOn?: string;
  nextStyleId?: string;
  outlineLvl?: number;
  alignment?: 'left' | 'center' | 'right' | 'both' | 'distribute';
  fontAscii?: string;
  fontEastAsia?: string;
  fontHAnsi?: string;
  fontCs?: string;
  fontSizeHalfPt?: number;
  bold?: boolean;
  italic?: boolean;
  colorHex?: string;
  firstLineIndentTwips?: number;
  firstLineChars?: number;
  leftIndentTwips?: number;
  rightIndentTwips?: number;
  hangingIndentTwips?: number;
  spaceBeforeTwips?: number;
  spaceAfterTwips?: number;
  lineSpacing?: number;
  lineRule?: 'auto' | 'exact' | 'atLeast';
  rawPPrXml?: string;
  rawRPrXml?: string;
}

export type WordParagraphRoleKey =
  | 'h1'
  | 'h2'
  | 'h3'
  | 'h4'
  | 'h5'
  | 'body'
  | 'bodyIndent'
  | 'longQuote'
  | 'zhAbstractTitle'
  | 'zhAbstractBody'
  | 'zhAbstractKeywords'
  | 'enAbstractTitle'
  | 'enAbstractBody'
  | 'enAbstractKeywords'
  | 'refAckTitle'
  | 'refBody';

export type TemplateRoleKey = WordParagraphRoleKey | 'table';

export interface WordTemplateConfig {
  baseDocxCasHash?: string;
  sourceFileName?: string;
  coverXmlNodes: string[];
  coverEndBlockIndex: number;
  roleStyles: Partial<Record<WordParagraphRoleKey, WordParagraphStyleSpec>>;
  tableSampleXml?: string;
  tableStyleId?: string;
  defaultTablePresetId?: string;
  coreProperties: DocxCoreProperties;
}

export type LatexTemplateMode = 'single-tex' | 'zip-bundle';

export interface LatexTemplateConfig {
  mode: LatexTemplateMode;
  sourceFileName?: string;
  preambleTex: string;
  placeholderToken?: string;
  entryTexPath?: string;
  bundleZipCasHash?: string;
  clsFiles?: string[];
}

export interface ExportTemplate {
  id: string;
  name: string;
  kind: 'word' | 'latex';
  description?: string;
  isBuiltin?: boolean;
  createdAt: string;
  updatedAt: string;
  word?: WordTemplateConfig;
  latex?: LatexTemplateConfig;
}

export type WordBorderStyle = 'none' | 'single' | 'double' | 'dashed' | 'dotted' | 'thick';

export interface TableBorderSpec {
  style: WordBorderStyle;
  /** Border thickness in eighths of a point (e.g., 4 = 0.5pt, 12 = 1.5pt) */
  sizeEighthPt: number;
  color: string;
}

export type TableWidthType = 'pct' | 'dxa' | 'auto';
export type TableAlignment = 'left' | 'center' | 'right';
export type TableCellVAlign = 'top' | 'center' | 'bottom';

export interface TableStylePreset {
  id: string;
  name: string;
  description?: string;
  isBuiltin?: boolean;
  source?: 'builtin' | 'custom' | 'docx-extracted';
  sourceFileName?: string;
  createdAt: string;
  updatedAt: string;
  alignment: TableAlignment;
  widthType: TableWidthType;
  /** Percentage in fiftieths of a percent (5000 = 100%) or twips when widthType === 'dxa' */
  widthValue: number;
  cellMarginTopTwips: number;
  cellMarginBottomTwips: number;
  cellMarginLeftTwips: number;
  cellMarginRightTwips: number;
  cellVAlign: TableCellVAlign;
  repeatHeaderRow: boolean;
  cantSplitRows: boolean;
  borderTop: TableBorderSpec;
  borderBottom: TableBorderSpec;
  borderLeft: TableBorderSpec;
  borderRight: TableBorderSpec;
  borderInsideH: TableBorderSpec;
  borderInsideV: TableBorderSpec;
  headerBottomBorder?: TableBorderSpec;
  headerFillHex?: string;
  bandedRows: boolean;
  bandedRowFillHex?: string;
  headerFontEastAsia?: string;
  headerFontAscii?: string;
  headerFontSizeHalfPt?: number;
  headerBold: boolean;
  headerColorHex?: string;
  headerAlignment?: 'left' | 'center' | 'right' | 'both';
  bodyFontEastAsia?: string;
  bodyFontAscii?: string;
  bodyFontSizeHalfPt?: number;
  bodyColorHex?: string;
  bodyAlignment?: 'left' | 'center' | 'right' | 'both';
  lineSpacing?: number;
  extractedStyleId?: string;
  rawTableStyleXml?: string;
  rawTblPrXml?: string;
}

export interface LongQuoteStyleSpec {
  fontEastAsia?: string;
  fontAscii?: string;
  fontSizeHalfPt?: number;
  italic?: boolean;
  bold?: boolean;
  colorHex?: string;
  alignment?: 'left' | 'center' | 'right' | 'both';
  leftIndentTwips?: number;
  rightIndentTwips?: number;
  firstLineIndentTwips?: number;
  spaceBeforeTwips?: number;
  spaceAfterTwips?: number;
  lineSpacing?: number;
  lineRule?: 'auto' | 'exact' | 'atLeast';
  leftBorderColorHex?: string;
  leftBorderSizeEighthPt?: number;
  shadingFillHex?: string;
}

export interface LongQuoteConfig {
  enabled: boolean;
  preferTemplateStyle: boolean;
  detectExplicitSyntax: boolean;
  detectDocxQuoteStyle: boolean;
  detectHeuristic: boolean;
  heuristicRequireQuotes: boolean;
  heuristicMinChars: number;
  heuristicMinLines: number;
  estimatedCharsPerLine: number;
  style: LongQuoteStyleSpec;
}

export type LongQuoteOverrideDecision = 'include' | 'exclude';

export type ExportCoverPolicy = 'source-cover' | 'template-cover' | 'none';

export type ExportPaperLanguage = 'auto' | 'zh' | 'en';
export type ResolvedPaperLanguage = 'zh' | 'en';

export type WorkTitleFormatStyle = 'italic' | 'guillemet';
export type WorkTitleOverrideDecision = 'italic' | 'guillemet' | 'ignore';

export interface CustomWorkTitleTerm {
  text: string;
  style: WorkTitleFormatStyle;
}

export interface WorkTitleExportDecision {
  blockIndex: number;
  text: string;
  style: WorkTitleFormatStyle;
  replaceSurroundingQuotes?: boolean;
}

export interface DocxStyledRun {
  text: string;
  rPrXml?: string;
}

export type DocxSectionBreakType = 'nextPage' | 'continuous' | 'evenPage' | 'oddPage';

export interface DocxSectionBreakEntry {
  id: string;
  breakType: DocxSectionBreakType;
  sectPrXml: string;
}

export type PageOrientation = 'portrait' | 'landscape';
export type PagePaperSize = 'A4' | 'Letter' | 'B5' | 'custom';
export type PageNumberFormat =
  | 'decimal'
  | 'lowerRoman'
  | 'upperRoman'
  | 'lowerLetter'
  | 'upperLetter'
  | 'none';
export type PageNumberPosition =
  | 'footer-center'
  | 'footer-right'
  | 'footer-left'
  | 'header-right'
  | 'header-center'
  | 'custom';
export type TocTabLeader = 'dot' | 'hyphen' | 'underscore' | 'none';

export interface HeaderFooterSlotConfig {
  left: string;
  center: string;
  right: string;
  showRule?: boolean;
}

export interface PageMarginsMm {
  top: number;
  bottom: number;
  left: number;
  right: number;
  header: number;
  footer: number;
}

export interface PageNumberConfig {
  enabled: boolean;
  format: PageNumberFormat;
  restartNumbering: boolean;
  startAt: number;
  position: PageNumberPosition;
  template?: string;
}

export interface DocumentSectionConfig {
  id: string;
  label?: string;
  breakType: DocxSectionBreakType;
  orientation: PageOrientation;
  paperSize: PagePaperSize;
  customWidthMm?: number;
  customHeightMm?: number;
  marginsMm: PageMarginsMm;
  linkToPrevious: boolean;
  differentFirstPage: boolean;
  differentOddEven: boolean;
  headerDefault: HeaderFooterSlotConfig;
  footerDefault: HeaderFooterSlotConfig;
  headerFirst?: HeaderFooterSlotConfig;
  footerFirst?: HeaderFooterSlotConfig;
  headerEven?: HeaderFooterSlotConfig;
  footerEven?: HeaderFooterSlotConfig;
  pageNumber: PageNumberConfig;
  customized?: boolean;
}

export interface DocumentTocConfig {
  id: string;
  title: string;
  minLevel: number;
  maxLevel: number;
  showPageNumbers: boolean;
  hyperlinks: boolean;
  tabLeader?: TocTabLeader;
}

export interface DocumentLayoutSidecar {
  sections: DocumentSectionConfig[];
  tocBlocks: DocumentTocConfig[];
}

export interface DocxBlockStyleEntry {
  originalBlockText: string;
  plainText: string;
  kind: 'heading' | 'paragraph' | 'table' | 'math-block' | 'page-break' | 'section-break' | 'toc';
  headingLevel?: number;
  pStyleId?: string;
  pPrXml?: string;
  dominantRPrXml?: string;
  runs: DocxStyledRun[];
  rawXml: string;
  hasReviewMarkup?: boolean;
  sectionId?: string;
  sectionBreakType?: DocxSectionBreakType;
}

export interface DocxStyleSidecar {
  stylesMap: Record<string, DocxStyleDef>;
  headingTemplates: Record<number, { styleId: string; pPrXml: string; rPrXml?: string }>;
  bodyTemplate?: { styleId?: string; pPrXml?: string; rPrXml?: string };
  blocks: DocxBlockStyleEntry[];
}

export interface MediaAsset {
  id: string;
  filename: string;
  mimeType: string;
  dataUrl: string;
}

export interface Snapshot {
  id: string;
  documentId: string;
  branchId: string;
  parentId: string | null;
  createdAt: string;
  label: string;
  isMilestone: boolean;
  tags: string[];
  contentHash: string;
  markdownHash: string;
  latexHash: string;
  wordCount: number;
  deltaChars: number;
  aiSummary: string;
  /** Optional motivation note (e.g., advisor feedback summary) */
  motivationNote?: string;
  /** Snapshot copy of annotations at the time of snapshot */
  annotationsCount: number;
}

export interface Branch {
  id: string;
  documentId: string;
  name: string;
  isMain: boolean;
  createdAt: string;
  headSnapshotId: string | null;
}

export interface DeletedDarling {
  id: string;
  documentId: string;
  snapshotId: string;
  deletedAt: string;
  text: string;
  charCount: number;
  tags: string[];
}

export type AiPrivacyPolicy = 'cloud-or-local' | 'local-only' | 'disabled';

export interface MotivationAttachment {
  id: string;
  documentId: string;
  snapshotId?: string;
  kind: 'screenshot' | 'email' | 'reviewer-comment' | 'note';
  title: string;
  content: string;
  imageDataUrl?: string;
  createdAt: string;
}

export interface LinkedAsset {
  id: string;
  documentId: string;
  name: string;
  category: 'figure' | 'data' | 'code' | 'bibliography';
  relativePath: string;
  sizeBytes: number;
  contentHash: string;
  updatedAt: string;
  snapshotIds: string[];
}

export interface ConsistencyIssue {
  id: string;
  severity: 'error' | 'warning' | 'info';
  category: 'numeric-mismatch' | 'broken-ref' | 'math-syntax' | 'citation-integrity' | 'terminology';
  title: string;
  detail: string;
  snippet: string;
  suggestedFix?: string;
}

export interface WritingActivityDay {
  date: string;
  charsDelta: number;
  editSessions: number;
  peakHour: number;
}

export interface ArchiveDocument {
  id: string;
  spaceId: string;
  title: string;
  sourceExt: '.doc' | '.docx' | '.md' | '.tex' | '.pdf' | '.pptx' | '.xlsx' | '.txt' | '.other';
  sourceFileName: string;
  backupFormat: BackupFormat;
  activeFormat: EditorFormat;
  markdownText: string;
  latexText: string;
  annotations: AnnotationItem[];
  /** Base64 encoded original .docx binary for lossless export & cover re-attachment */
  baseDocxBase64?: string;
  /** Raw XML strings of cover blocks stripped from the body */
  coverXmlNodes: string[];
  /** Plain preview labels of cover blocks for CoverSplitModal */
  coverRule: CoverRule;
  citationsSidecar: CitationSidecarEntry[];
  sectionBreaksSidecar?: DocxSectionBreakEntry[];
  layoutSidecar?: DocumentLayoutSidecar;
  styleSidecar?: DocxStyleSidecar;
  mediaAssets: Record<string, MediaAsset>;
  docCoreProperties?: DocxCoreProperties;
  defaultExportTemplateId?: string;
  /** Per-table preset overrides keyed by 'tbl-0', 'tbl-1', ... ('__source__' preserves original table) */
  tablePresetOverrides?: Record<string, string>;
  /** Per-paragraph long-quote confirmation overrides keyed by deterministic FNV-1a paragraph key */
  longQuoteOverrides?: Record<string, LongQuoteOverrideDecision>;
  /** Export paper language preference ('auto' | 'zh' | 'en') for quote & typography rules */
  exportPaperLanguage?: ExportPaperLanguage;
  /** Per-work-title formatting overrides keyed by deterministic FNV-1a candidate key */
  workTitleOverrides?: Record<string, WorkTitleOverrideDecision>;
  /** User-added custom book/work title terms to format on export */
  customWorkTitles?: CustomWorkTitleTerm[];
  /** Integrity & seal state */
  isSealed: boolean;
  sealedHash?: string;
  sealedAt?: string;
  /** Optional document-level AI privacy override */
  aiPolicyOverride?: AiPrivacyPolicy;
  /** Structured preview data for PPTX / XLSX / PDF documents */
  officePreview?: OfficePreviewData;
  /** AES-256-GCM encrypted envelope when document is locked in Private Vault */
  encryptedPayload?: string;
  /** Watch folder path on desktop (optional) */
  watchPath?: string;
  /** ISO timestamp when moved into built-in Trash (permanently retained, never auto-purged) */
  trashedAt?: string;
  /** Original spaceId before moving into Trash for lossless restoration */
  trashedFromSpaceId?: string;
  updatedAt: string;
  createdAt: string;
  currentBranchId: string;
  tags: string[];
}

export interface Space {
  id: string;
  kind: SpaceKind;
  nameZh: string;
  nameEn: string;
  aiPolicy: AiPrivacyPolicy;
  locked?: boolean;
}

export interface AutoBackupPolicy {
  enabled: boolean;
  debounceMinutes: number;
  dailyTime: string;
  minCharChangeThreshold: number;
}

export type UiFontPreset = 'system-sans' | 'noto-sans-sc' | 'pingfang' | 'serif' | 'rounded' | 'custom';

export type EditorFontPreset =
  | 'sans'
  | 'noto-sans-sc'
  | 'academic-serif'
  | 'wenkai'
  | 'xiaowei'
  | 'mono'
  | 'custom';

export interface TypographySettings {
  uiFontPreset: UiFontPreset;
  uiFontCustom: string;
  editorFontPreset: EditorFontPreset;
  editorFontCustom: string;
  editorFontSize: number;
  editorLineHeight: number;
}

export type MonetStyle =
  | 'tonal-spot'
  | 'neutral'
  | 'monochrome'
  | 'vibrant'
  | 'rainbow'
  | 'expressive'
  | 'fantasy'
  | 'content'
  | 'fruit-salad'
  | 'fidelity';

export interface MonetSettings {
  seedColor: string;
  style: MonetStyle;
  isDark: boolean;
  contrastLevel: number;
  extractedSeeds?: string[];
  wallpaperThumbDataUrl?: string;
}

export type SkillCategory = 'de-ai' | 'academic' | 'rebuttal' | 'formatting' | 'custom';

export type SkillTaskType = 'rewrite' | 'rebuttal' | 'consistency' | 'summary' | 'general';

export interface AiSkill {
  id: string;
  slug: string;
  name: string;
  description: string;
  category: SkillCategory;
  language: 'zh-en' | 'zh' | 'en';
  /** Lightweight summary in registry; full source is loaded on demand when hasFullSource is true */
  instructions: string;
  hasFullSource?: boolean;
  enabled: boolean;
  source: 'builtin' | 'imported' | 'custom';
  origin?: string;
  tags?: string[];
  fileName?: string;
  createdAt?: string;
}

export type PhrasebankCapsuleIconId =
  | 'smart'
  | 'sections'
  | 'context'
  | 'lookup'
  | 'reference'
  | 'favorites'
  | 'placeholders'
  | 'skeleton';

export type PhrasebankActivationScope = 'paper-only' | 'all-spaces';

export interface PhrasebankSettings {
  enabled: boolean;
  dismissed?: boolean;
  preferPhrasebankForAi?: boolean;
  scope: PhrasebankActivationScope;
  visibleIcons: PhrasebankCapsuleIconId[];
  collapsed: boolean;
  position?: { x: number; y: number } | null;
  fullscreenPosition?: { x: number; y: number } | null;
  fabPosition?: { x: number; y: number } | null;
}

export type PlatformOS = 'windows' | 'macos' | 'ios' | 'ipados' | 'android' | 'web';

export type DeviceFormFactor = 'phone' | 'tablet-portrait' | 'tablet-landscape' | 'desktop';

export type DevicePreviewOverride = 'auto' | DeviceFormFactor;

export type DisplayCornerMode = 'auto' | 'standard' | 'large-r' | 'compact';

export type HapticIntensity = 'off' | 'gentle' | 'standard';

export type HapticPattern =
  | 'selection'
  | 'light'
  | 'medium'
  | 'heavy'
  | 'success'
  | 'warning'
  | 'error';

export interface HapticsSettings {
  enabled: boolean;
  intensity: HapticIntensity;
}

export interface GyroscopeSettings {
  enabled: boolean;
  sensitivity: number;
}

export type ScrollScrubberShape =
  | 'auto'
  | 'orb'
  | 'squircle'
  | 'm3-clover'
  | 'm3-burst';

export interface ScrollScrubberSettings {
  /** Base handle size in px (28..60, default 40) */
  size: number;
  /** 'auto' matches active theme's signature shape */
  shape: ScrollScrubberShape;
}

export type SyncMode = 'lan' | 'webdav' | 's3';

export type WebdavPresetId =
  | 'jianguoyun'
  | 'nextcloud'
  | 'alist'
  | 'synology'
  | 'custom';

export interface HlcTimestamp {
  wallMs: number;
  logical: number;
  nodeId: string;
}

export interface SyncOpLogEntry {
  id: string;
  docId: string;
  docTitle: string;
  op: 'upsert' | 'seal' | 'merge';
  hlc: HlcTimestamp;
  contentHash: string;
  deviceId: string;
  deviceName: string;
  createdAt: string;
}

export interface SyncConflictItem {
  id: string;
  docId: string;
  title: string;
  localText: string;
  remoteText: string;
  baseText: string;
  localUpdatedAt: string;
  remoteUpdatedAt: string;
  remoteDeviceName: string;
  remoteDoc: ArchiveDocument;
}

export interface SyncSettings {
  enabled: boolean;
  mode: SyncMode;
  deviceId: string;
  deviceName: string;
  e2eePassphrase: string;
  lanPort: number;
  lanPeerUrl: string;
  lanPin: string;
  webdavUrl: string;
  webdavUsername: string;
  webdavPassword: string;
  webdavBasePath: string;
  webdavPreset?: WebdavPresetId;
  s3Endpoint: string;
  s3Region: string;
  s3Bucket: string;
  s3AccessKey: string;
  s3SecretKey: string;
  s3Prefix: string;
  syncMediaAssets?: boolean;
  compressImagesToWebp?: boolean;
  monthlyTrafficUsedBytes?: number;
  monthlyTrafficMonth?: string;
  monthlyTrafficLimitMb?: number;
  circuitBreakerUntil?: string;
  circuitBreakerReason?: string;
  lastSyncedAt?: string;
}

export type AiThinkingEffort = 'low' | 'medium' | 'high';

export type ReviewEditStrategy = 'smart-split' | 'double-tap';

export interface AppSettings {
  theme: ThemeId;
  locale: Locale;
  commentColor: string;
  revisionColor: string;
  defaultBackupFormat: BackupFormat;
  autoBackup: AutoBackupPolicy;
  aiProvider: 'offline-smart' | 'openai-compatible' | 'ollama';
  aiEndpoint: string;
  aiModel: string;
  aiApiKey: string;
  aiLocalModelPath?: string;
  aiDeepThinking?: boolean;
  aiThinkingEffort?: AiThinkingEffort;
  /** Enable AI smart word/sentence/paragraph inline revision (default: true) */
  aiInlineRevisionEnabled?: boolean;
  skills?: AiSkill[];
  phrasebank?: PhrasebankSettings;
  watchDirectory: string;
  watchActive: boolean;
  typography?: TypographySettings;
  monet?: MonetSettings;
  celestial?: CelestialSettings;
  weather?: WeatherSettings;
  haptics?: HapticsSettings;
  gyroscope?: GyroscopeSettings;
  scrollScrubber?: ScrollScrubberSettings;
  freeCursorMaxScrollSpeed?: number;
  reviewEditStrategy?: ReviewEditStrategy;
  devicePreview?: DevicePreviewOverride;
  displayCornerMode?: DisplayCornerMode;
  sync?: SyncSettings;
  biometricEnabled?: boolean;
  lastExportDir?: string;
}

export interface DocEditableState {
  markdownText: string;
  latexText: string;
  annotations: AnnotationItem[];
  activeFormat: EditorFormat;
}
