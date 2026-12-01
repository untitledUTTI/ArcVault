import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../models/archive_models.dart';

enum DeviceFormFactor {
  phone,
  tabletPortrait,
  tabletLandscape,
}

class DisplayCornerRadii {
  const DisplayCornerRadii({
    this.topLeft = 0.0,
    this.topRight = 0.0,
    this.bottomLeft = 0.0,
    this.bottomRight = 0.0,
  });

  const DisplayCornerRadii.uniform(double radius)
      : topLeft = radius,
        topRight = radius,
        bottomLeft = radius,
        bottomRight = radius;

  static const DisplayCornerRadii zero = DisplayCornerRadii();

  final double topLeft;
  final double topRight;
  final double bottomLeft;
  final double bottomRight;

  double get maxTop => math.max(topLeft, topRight);
  double get maxBottom => math.max(bottomLeft, bottomRight);
  double get maxLeft => math.max(topLeft, bottomLeft);
  double get maxRight => math.max(topRight, bottomRight);
  double get maxAll => math.max(maxTop, maxBottom);
  bool get hasAny => maxAll > 0.0;

  factory DisplayCornerRadii.fromMap(Map<Object?, Object?>? raw) {
    if (raw == null) return zero;
    double read(String key) {
      final v = raw[key];
      if (v is num && v.isFinite && v > 0) return v.toDouble();
      return 0.0;
    }

    return DisplayCornerRadii(
      topLeft: read('topLeft'),
      topRight: read('topRight'),
      bottomLeft: read('bottomLeft'),
      bottomRight: read('bottomRight'),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DisplayCornerRadii &&
          topLeft == other.topLeft &&
          topRight == other.topRight &&
          bottomLeft == other.bottomLeft &&
          bottomRight == other.bottomRight;

  @override
  int get hashCode => Object.hash(topLeft, topRight, bottomLeft, bottomRight);
}

class DisplayCornerMetricsStore {
  DisplayCornerMetricsStore._();

  static final DisplayCornerMetricsStore instance = DisplayCornerMetricsStore._();

  final ValueNotifier<DisplayCornerRadii> radii =
      ValueNotifier<DisplayCornerRadii>(DisplayCornerRadii.zero);

  void update(DisplayCornerRadii next) {
    if (radii.value != next) {
      radii.value = next;
    }
  }

  void reset() {
    update(DisplayCornerRadii.zero);
  }
}

class DeviceLayoutInfo {
  const DeviceLayoutInfo({
    required this.formFactor,
    required this.width,
    required this.height,
    required this.topPadding,
    required this.bottomPadding,
    required this.keyboardInset,
    this.leftPadding = 0.0,
    this.rightPadding = 0.0,
    this.cornerRadii = DisplayCornerRadii.zero,
    this.cornerMode = DisplayCornerAdaptationMode.auto,
  });

  final DeviceFormFactor formFactor;
  final double width;
  final double height;
  final double topPadding;
  final double bottomPadding;
  final double keyboardInset;
  final double leftPadding;
  final double rightPadding;
  final DisplayCornerRadii cornerRadii;
  final DisplayCornerAdaptationMode cornerMode;

  bool get isPhone => formFactor == DeviceFormFactor.phone;
  bool get isTablet => !isPhone;
  bool get isTabletPortrait => formFactor == DeviceFormFactor.tabletPortrait;
  bool get isTabletLandscape => formFactor == DeviceFormFactor.tabletLandscape;
  bool get isCompact => isPhone || isTabletPortrait;

  bool get hasLargeCorners => cornerRadii.maxAll >= 18.0;

  static double chordInset(double radius, double distFromEdge) {
    if (radius <= 0 || distFromEdge >= radius) return 0.0;
    final d = (radius - distFromEdge).clamp(0.0, radius);
    final root = math.sqrt(math.max(0.0, radius * radius - d * d));
    return (radius - root).clamp(0.0, radius);
  }

  static DisplayCornerRadii resolveEffectiveCornerRadii({
    required DeviceFormFactor formFactor,
    required double topPadding,
    required double bottomPadding,
    required double leftPadding,
    required double rightPadding,
    required DisplayCornerAdaptationMode mode,
    DisplayCornerRadii nativeRadii = DisplayCornerRadii.zero,
    TargetPlatform? platform,
  }) {
    final isPhone = formFactor == DeviceFormFactor.phone;
    switch (mode) {
      case DisplayCornerAdaptationMode.compact:
        return DisplayCornerRadii.zero;
      case DisplayCornerAdaptationMode.standard:
        final floor = isPhone ? 24.0 : 18.0;
        return DisplayCornerRadii(
          topLeft: math.max(nativeRadii.topLeft, floor),
          topRight: math.max(nativeRadii.topRight, floor),
          bottomLeft: math.max(nativeRadii.bottomLeft, floor),
          bottomRight: math.max(nativeRadii.bottomRight, floor),
        );
      case DisplayCornerAdaptationMode.largeR:
        final floor = isPhone ? 46.0 : 30.0;
        return DisplayCornerRadii(
          topLeft: math.max(nativeRadii.topLeft, floor),
          topRight: math.max(nativeRadii.topRight, floor),
          bottomLeft: math.max(nativeRadii.bottomLeft, floor),
          bottomRight: math.max(nativeRadii.bottomRight, floor),
        );
      case DisplayCornerAdaptationMode.auto:
        if (nativeRadii.hasAny) {
          return nativeRadii;
        }
        if (isPhone &&
            (topPadding >= 28.0 ||
                bottomPadding >= 16.0 ||
                leftPadding >= 24.0 ||
                rightPadding >= 24.0)) {
          final resolved =
              platform == TargetPlatform.iOS && bottomPadding >= 28.0 ? 44.0 : 38.0;
          return DisplayCornerRadii.uniform(resolved);
        }
        if (!isPhone && (bottomPadding >= 14.0 || topPadding >= 24.0)) {
          return const DisplayCornerRadii.uniform(22.0);
        }
        return DisplayCornerRadii.zero;
    }
  }

  double concentricRadiusForInset(
    double inset, {
    double minRadius = 14.0,
    double maxRadius = 36.0,
  }) {
    if (!hasLargeCorners) return minRadius;
    if (minRadius >= maxRadius) return minRadius;
    return (cornerRadii.maxAll - inset).clamp(minRadius, maxRadius);
  }

  // TopBar adaptive geometry
  double get topBarTopPadding => math.max(
        topPadding + 4.0,
        cornerRadii.maxTop > 0 ? cornerRadii.maxTop * 0.28 : 4.0,
      );

  double get topBarLeftInset => math.max(
        10.0,
        leftPadding +
            chordInset(cornerRadii.topLeft, topBarTopPadding) +
            (cornerRadii.topLeft >= 18.0
                ? (cornerRadii.topLeft * 0.22).clamp(6.0, 14.0)
                : 0.0),
      );

  double get topBarRightInset => math.max(
        10.0,
        rightPadding +
            chordInset(cornerRadii.topRight, topBarTopPadding) +
            (cornerRadii.topRight >= 18.0
                ? (cornerRadii.topRight * 0.22).clamp(6.0, 14.0)
                : 0.0),
      );

  // Bottom clearance & QuickFormatBar adaptive geometry
  double get bottomContentClearance => math.max(
        bottomPadding,
        cornerRadii.maxBottom > 0 ? cornerRadii.maxBottom * 0.34 : 0.0,
      );

  double get bottomBarExtraBottomPadding => math.max(
        8.0,
        (bottomContentClearance - bottomPadding) +
            (cornerRadii.maxBottom >= 18.0 ? 4.0 : 0.0),
      );

  double get bottomBarLeftInset => math.max(
        10.0,
        leftPadding +
            chordInset(cornerRadii.bottomLeft, math.max(bottomPadding, 8.0) + 8.0) +
            (cornerRadii.bottomLeft >= 18.0
                ? (cornerRadii.bottomLeft * 0.22).clamp(6.0, 14.0)
                : 0.0),
      );

  double get bottomBarRightInset => math.max(
        10.0,
        rightPadding +
            chordInset(cornerRadii.bottomRight, math.max(bottomPadding, 8.0) + 8.0) +
            (cornerRadii.bottomRight >= 18.0
                ? (cornerRadii.bottomRight * 0.22).clamp(6.0, 14.0)
                : 0.0),
      );

  double get bottomBarCornerRadius => hasLargeCorners
      ? concentricRadiusForInset(
          math.min(bottomBarLeftInset, bottomBarRightInset),
          minRadius: 24.0,
          maxRadius: 32.0,
        )
      : 24.0;

  // Floating Left Drawer adaptive geometry
  double get drawerLeftInset => math.max(
        8.0,
        leftPadding + (cornerRadii.maxLeft >= 18.0 ? 6.0 : 0.0),
      );

  double get drawerTopInset => math.max(
        topPadding > 0 ? topPadding + 4.0 : 8.0,
        cornerRadii.topLeft >= 24.0 ? cornerRadii.topLeft * 0.32 : 8.0,
      );

  double get drawerBottomInset => math.max(
        bottomPadding > 0 ? bottomPadding + 6.0 : 8.0,
        cornerRadii.bottomLeft >= 24.0 ? cornerRadii.bottomLeft * 0.32 : 8.0,
      );

  double drawerCornerRadius(double preferred) {
    if (!hasLargeCorners) return preferred;
    return math.max(
      preferred,
      concentricRadiusForInset(
        drawerLeftInset,
        minRadius: preferred,
        maxRadius: math.max(34.0, preferred),
      ),
    );
  }

  // Glass Modals / Bottom Sheets adaptive geometry
  double get modalLeftInset => math.max(10.0, bottomBarLeftInset);
  double get modalRightInset => math.max(10.0, bottomBarRightInset);
  double get modalTopInset => math.max(
        24.0,
        topPadding + (cornerRadii.maxTop >= 24.0 ? 14.0 : 12.0),
      );

  double modalBottomInset(double kbInset) => kbInset > 0
      ? kbInset + 10.0
      : math.max(bottomPadding + 10.0, cornerRadii.maxBottom * 0.38);

  // Settings / Content / Review Orb / Scrubber / Tutorial adaptive geometry
  double get horizontalContentInset => math.max(
        14.0,
        math.max(leftPadding, rightPadding) + (hasLargeCorners ? 4.0 : 0.0),
      );

  double get reviewOrbTop => math.max(
        topPadding + 10.0,
        cornerRadii.topRight >= 24.0 ? cornerRadii.topRight * 0.42 : 10.0,
      );

  double get reviewOrbRight =>
      isCompact ? rightPadding : math.max(12.0, topBarRightInset);

  double get scrubberRightInset => 4.0 + rightPadding;

  double get scrubberVerticalInset => math.max(
        10.0,
        math.max(cornerRadii.topRight, cornerRadii.bottomRight) * 0.32,
      );

  double get tutorialTopInset => math.max(topPadding, cornerRadii.maxTop * 0.32);

  double get tutorialBottomInset => bottomContentClearance;

  double get tutorialHorizontalMargin => math.max(
        isCompact ? 10.0 : 14.0,
        math.max(bottomBarLeftInset, bottomBarRightInset),
      );

  static DeviceLayoutInfo fromContext(
    BuildContext context, {
    DisplayCornerAdaptationMode cornerMode = DisplayCornerAdaptationMode.auto,
    DisplayCornerRadii? nativeRadiiOverride,
  }) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final shortest = size.shortestSide;
    final DeviceFormFactor factor;
    if (shortest < 600) {
      factor = DeviceFormFactor.phone;
    } else if (size.height >= size.width) {
      factor = DeviceFormFactor.tabletPortrait;
    } else {
      factor = DeviceFormFactor.tabletLandscape;
    }

    final nativeRadii =
        nativeRadiiOverride ?? DisplayCornerMetricsStore.instance.radii.value;
    final resolvedCorners = resolveEffectiveCornerRadii(
      formFactor: factor,
      topPadding: mq.padding.top,
      bottomPadding: mq.padding.bottom,
      leftPadding: mq.padding.left,
      rightPadding: mq.padding.right,
      mode: cornerMode,
      nativeRadii: nativeRadii,
      platform: defaultTargetPlatform,
    );

    return DeviceLayoutInfo(
      formFactor: factor,
      width: size.width,
      height: size.height,
      topPadding: mq.padding.top,
      bottomPadding: mq.padding.bottom,
      leftPadding: mq.padding.left,
      rightPadding: mq.padding.right,
      keyboardInset: mq.viewInsets.bottom,
      cornerRadii: resolvedCorners,
      cornerMode: cornerMode,
    );
  }
}
