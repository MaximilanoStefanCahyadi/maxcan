import 'dart:math';

enum DocKind { scan, polaroid, idCard }

class ScanDoc {
  ScanDoc({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    this.kind = DocKind.scan,
    this.polaroidSettings,
    List<DocPage>? pages,
  }) : pages = pages ?? [];

  final String id;
  String title;
  final DateTime createdAt;
  DateTime updatedAt;
  DocKind kind;
  PolaroidSettings? polaroidSettings;
  final List<DocPage> pages;
}

class PolaroidSettings {
  const PolaroidSettings({
    required this.frameId,
    required this.filmId,
    required this.intensity,
    required this.caption,
    required this.dateStamp,
    required this.tiltDegrees,
    required this.background,
  });

  final String frameId;
  final String filmId;
  final double intensity;
  final String caption;
  final bool dateStamp;
  final double tiltDegrees;
  final String background;

  Map<String, Object> toJson() => {
        'frameId': frameId,
        'filmId': filmId,
        'intensity': intensity,
        'caption': caption,
        'dateStamp': dateStamp,
        'tiltDegrees': tiltDegrees,
        'background': background,
      };

  factory PolaroidSettings.fromJson(Map<String, dynamic> json) =>
      PolaroidSettings(
        frameId: json['frameId'] as String,
        filmId: json['filmId'] as String,
        intensity: (json['intensity'] as num).toDouble(),
        caption: json['caption'] as String? ?? '',
        dateStamp: json['dateStamp'] as bool? ?? false,
        tiltDegrees: (json['tiltDegrees'] as num?)?.toDouble() ?? 0,
        background: json['background'] as String? ?? 'transparent',
      );
}

class DocPage {
  DocPage({
    required this.id,
    required this.renderedPath,
    this.rawPath,
    List<double>? quad,
    this.filter,
    this.turns = 0,
    this.adjust = const PageAdjustments(),
    List<PageAnnotation>? annotations,
  })  : quad = quad == null ? null : List.unmodifiable(quad),
        annotations = List.unmodifiable(annotations ?? const []);

  final String id;
  final String? rawPath;
  final List<double>? quad;
  final String? filter;
  final int turns;
  final PageAdjustments adjust;
  final List<PageAnnotation> annotations;
  final String renderedPath;
}

class PageAdjustments {
  const PageAdjustments({
    this.brightness = 0,
    this.contrast = 1,
    this.sharpness = 0,
  });

  final double brightness;
  final double contrast;
  final double sharpness;
}

class PageAnnotation {
  PageAnnotation({
    required this.type,
    List<double>? points,
    this.text,
    this.color = 0xFF000000,
    this.strokeWidth = 2,
  }) : points = List.unmodifiable(points ?? const []);

  final String type;
  final List<double> points;
  final String? text;
  final int color;
  final double strokeWidth;
}

class PageEditResult {
  PageEditResult({
    required this.renderedPath,
    required List<double> quad,
    required this.filter,
    required this.turns,
    required this.adjust,
  }) : quad = List.unmodifiable(quad);

  final String renderedPath;
  final List<double> quad;
  final String filter;
  final int turns;
  final PageAdjustments adjust;
}

String newStableId() {
  final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
  bytes[6] = (bytes[6] & 0x0F) | 0x40;
  bytes[8] = (bytes[8] & 0x3F) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
