import 'dart:convert';

import 'package:material_ui/material_ui.dart';

class PolaroidFrame {
  const PolaroidFrame({
    required this.id,
    required this.name,
    required this.outerAspectRatio,
    required this.photoAspectRatio,
    required this.window,
    required this.caption,
    required this.paper,
    required this.captionInk,
    required this.texture,
  });

  final String id;
  final String name;
  final double outerAspectRatio;
  final double photoAspectRatio;
  final Rect window;
  final Rect caption;
  final Color paper;
  final Color captionInk;
  final double texture;

  factory PolaroidFrame.fromJson(Map<String, dynamic> json) {
    List<double> rect(String key) {
      final values = json[key];
      if (values is! List || values.length != 4) {
        throw FormatException(
            'Frame "${json['id']}" has an invalid $key rect.');
      }
      return values.map((value) => (value as num).toDouble()).toList();
    }

    final window = rect('window');
    final caption = rect('caption');
    return PolaroidFrame(
      id: json['id'] as String,
      name: json['name'] as String,
      outerAspectRatio: (json['outerAspectRatio'] as num).toDouble(),
      photoAspectRatio: (json['photoAspectRatio'] as num).toDouble(),
      window: Rect.fromLTWH(window[0], window[1], window[2], window[3]),
      caption: Rect.fromLTWH(caption[0], caption[1], caption[2], caption[3]),
      paper: _color(json['paper'] as String),
      captionInk: _color(json['captionInk'] as String),
      texture: (json['texture'] as num).toDouble(),
    );
  }

  static List<PolaroidFrame> decodeCatalog(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! List) {
      throw const FormatException('Frame catalog must be a JSON list.');
    }
    return [
      for (final entry in decoded)
        PolaroidFrame.fromJson(Map<String, dynamic>.from(entry as Map)),
    ];
  }

  static Color _color(String value) {
    final hex = value.replaceFirst('#', '');
    if (hex.length != 6) {
      throw FormatException(
          'Frame color "$value" must be a 6-digit hex value.');
    }
    return Color(int.parse('FF$hex', radix: 16));
  }
}
