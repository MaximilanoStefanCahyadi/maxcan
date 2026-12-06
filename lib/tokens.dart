import 'ui.dart';

/// Design tokens. Surface and accent colors are sampled from the reference screenshot.
/// The text colors are deliberately darker than the sampled ones: the sampled grays measured
/// 3.2-3.6:1 on white, below the 4.5:1 needed for small text. These all pass.
class ClayColors {
  ClayColors._();

  static const primary = Color(
    0xFF337EEE,
  ); // sampled; orb, active states, decoration
  static const primaryDeep = Color(
    0xFF2A69D3,
  ); // fills that carry white text (5.0:1)
  static const background = Color(0xFFFFFFFF);
  static const surface = Color(0xFFF5F9FE); // cool clay tint (sampled)
  static const surfaceWarm = Color(0xFFFDF8F3); // warm clay tint (sampled)
  static const accent = Color(0xFFE06F09); // sampled; dots, decoration only
  static const accentDark = Color(
    0xFFB85500,
  ); // accent when it carries text (4.6:1)

  static const textPrimary = Color(0xFF111111); // sampled
  static const textSecondary = Color(0xFF5F6785); // 5.3:1 on tints
  static const textTertiary = Color(0xFF6F6B67); // 4.9:1 on tints

  static const danger = Color(0xFFD93A40);
  static const shadowBase = Color(
    0xFF2F4A86,
  ); // clay shadows are tinted toward this
}

/// A pastel family: blob fill, the deeper icon color that sits on it, and a card tint.
class ClayTone {
  const ClayTone(this.blob, this.icon, this.tint);
  final Color blob;
  final Color icon;
  final Color tint;

  static const blue = ClayTone(
    Color(0xFFA6C6F6),
    Color(0xFF2A5FC0),
    Color(0xFFF5F9FE),
  );
  static const peach = ClayTone(
    Color(0xFFF1C092),
    Color(0xFFA8541A),
    Color(0xFFFDF8F3),
  );
  static const mint = ClayTone(
    Color(0xFFBFEBDA),
    Color(0xFF1F7F5C),
    Color(0xFFF3FBF8),
  );
  static const lavender = ClayTone(
    Color(0xFFD9CFF8),
    Color(0xFF6A4FC9),
    Color(0xFFF8F6FE),
  );
  static const rose = ClayTone(
    Color(0xFFF7C9CE),
    Color(0xFFC2415B),
    Color(0xFFFEF6F7),
  );
}
