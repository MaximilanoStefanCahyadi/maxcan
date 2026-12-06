import 'ui.dart';
import 'tokens.dart';

Color _lighten(Color c, double t) => Color.lerp(c, const Color(0xFFFFFFFF), t)!;

/// The two shadows that make a surface look like clay lit from the top-left:
/// a white highlight up-left and a soft shadow, tinted toward blue, down-right.
List<BoxShadow> clayShadows(Color base, {double depth = 1}) => [
      BoxShadow(
        color: const Color(0xFFFFFFFF),
        offset: Offset(-5 * depth, -5 * depth),
        blurRadius: 12 * depth,
      ),
      BoxShadow(
        color: Color.lerp(base, ClayColors.shadowBase, 0.55)!.withAlpha(62),
        offset: Offset(7 * depth, 9 * depth),
        blurRadius: 22 * depth,
      ),
    ];

/// Big white sheet with a soft upward shadow (Recent panel, nav bar, bottom bars).
BoxDecoration claySheet({double topRadius = 30}) => BoxDecoration(
      color: const Color(0xFFFFFFFF),
      borderRadius: BorderRadius.vertical(top: Radius.circular(topRadius)),
      boxShadow: [
        BoxShadow(
          color: ClayColors.shadowBase.withAlpha(34),
          offset: const Offset(0, -8),
          blurRadius: 26,
        ),
      ],
    );

/// A clay surface. With [onTap] or [onLongPress] it also animates a press (scale + flatter shadow).
class ClayCard extends StatefulWidget {
  const ClayCard({
    super.key,
    required this.child,
    this.color = ClayColors.surface,
    this.radius = 22,
    this.padding,
    this.depth = 1,
    this.lift = 0.6,
    this.border,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final Color color;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double depth;

  /// How much lighter the top-left of the gradient is (0 = flat color).
  final double lift;
  final BoxBorder? border;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<ClayCard> createState() => _ClayCardState();
}

class _ClayCardState extends State<ClayCard> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final interactive = widget.onTap != null || widget.onLongPress != null;
    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      padding: widget.padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_lighten(widget.color, widget.lift), widget.color],
        ),
        borderRadius: BorderRadius.circular(widget.radius),
        border: widget.border,
        boxShadow: clayShadows(
          widget.color,
          depth: _down ? widget.depth * 0.45 : widget.depth,
        ),
      ),
      child: widget.child,
    );
    if (!interactive) return box;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: const Duration(milliseconds: 120),
        child: box,
      ),
    );
  }
}

/// Pastel icon blob (quick actions, sheet options).
class ClayBlob extends StatelessWidget {
  const ClayBlob({
    super.key,
    required this.icon,
    required this.tone,
    this.size = 54,
    this.iconSize = 28,
    this.onTap,
  });
  final IconData icon;
  final ClayTone tone;
  final double size;
  final double iconSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ClayCard(
      onTap: onTap,
      color: _lighten(tone.blob, 0.35),
      radius: size * 0.32,
      depth: 0.55,
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Icon(icon, size: iconSize, color: tone.icon),
        ),
      ),
    );
  }
}

/// Pill button. [filled] = solid blue with white label; otherwise tinted with a blue label.
class ClayButton extends StatelessWidget {
  const ClayButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.filled = false,
    this.compact = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool filled;
  final bool compact;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? const Color(0xFFFFFFFF) : ClayColors.primaryDeep;
    final btn = ClayCard(
      color: filled ? ClayColors.primaryDeep : ClayColors.surface,
      lift: filled ? 0.12 : 0.6,
      radius: 18,
      depth: 0.7,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 16 : 24,
        vertical: compact ? 10 : 13,
      ),
      onTap: onPressed,
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 7),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w700,
              fontSize: 14.5,
            ),
          ),
        ],
      ),
    );
    return Opacity(opacity: onPressed == null ? 0.5 : 1, child: btn);
  }
}

/// Search-style field: a pressed-in pill (soft inner shadow at the top).
class ClayField extends StatelessWidget {
  const ClayField({
    super.key,
    required this.hint,
    this.onChanged,
    this.icon = Icons.search_rounded,
  });
  final String hint;
  final ValueChanged<String>? onChanged;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 50,
      decoration: BoxDecoration(
        color: const Color(0xFFEEF3FB),
        borderRadius: BorderRadius.circular(25),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(25),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, 0.4],
          colors: [Color(0x14000000), Color(0x00000000)],
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 16),
          Icon(icon, color: ClayColors.textSecondary, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              onChanged: onChanged,
              style: const TextStyle(
                fontSize: 15,
                color: ClayColors.textPrimary,
              ),
              decoration: InputDecoration.collapsed(
                hintText: hint,
                hintStyle: const TextStyle(
                  color: ClayColors.textSecondary,
                  fontSize: 15,
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
        ],
      ),
    );
  }
}

/// Round blue camera-style button with a glossy highlight.
class ClayOrb extends StatefulWidget {
  const ClayOrb({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 64,
  });
  final IconData icon;
  final VoidCallback onTap;
  final double size;

  @override
  State<ClayOrb> createState() => _ClayOrbState();
}

class _ClayOrbState extends State<ClayOrb> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.94 : 1,
        duration: const Duration(milliseconds: 110),
        child: Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF5D9BF5), ClayColors.primaryDeep],
            ),
            boxShadow: [
              const BoxShadow(
                color: Color(0xFFFFFFFF),
                offset: Offset(-4, -4),
                blurRadius: 10,
              ),
              BoxShadow(
                color: ClayColors.primary.withAlpha(120),
                offset: const Offset(0, 10),
                blurRadius: 24,
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                left: s * 0.16,
                top: s * 0.12,
                child: Container(
                  width: s * 0.34,
                  height: s * 0.2,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(s),
                    color: const Color(0xFFFFFFFF).withAlpha(55),
                  ),
                ),
              ),
              Icon(widget.icon, color: const Color(0xFFFFFFFF), size: s * 0.44),
            ],
          ),
        ),
      ),
    );
  }
}

class ClayNavItem {
  const ClayNavItem(this.icon, this.activeIcon, this.label);
  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// Bottom navigation: white clay bar, active item sits on a soft blue pill.
class ClayNavBar extends StatelessWidget {
  const ClayNavBar({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
  });
  final List<ClayNavItem> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: claySheet(topRadius: 26),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTap(i),
                      child: Center(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: i == index
                                ? ClayColors.primary.withAlpha(30)
                                : const Color(0x00000000),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                i == index
                                    ? items[i].activeIcon
                                    : items[i].icon,
                                size: 25,
                                color: i == index
                                    ? ClayColors.primaryDeep
                                    : ClayColors.textSecondary,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                items[i].label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: i == index
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: i == index
                                      ? ClayColors.primaryDeep
                                      : ClayColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
