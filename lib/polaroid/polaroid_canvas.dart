import 'package:material_ui/material_ui.dart';

import 'frame.dart';

class PolaroidCanvas extends StatelessWidget {
  const PolaroidCanvas({
    super.key,
    required this.photo,
    required this.frame,
    required this.caption,
    required this.dateStamp,
  });

  final ImageProvider<Object> photo;
  final PolaroidFrame frame;
  final String caption;
  final String? dateStamp;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: frame.outerAspectRatio,
      child: Container(
        decoration: BoxDecoration(
          color: frame.paper,
          borderRadius: BorderRadius.circular(4),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            Rect pixels(Rect normalized) => Rect.fromLTWH(
                  normalized.left * constraints.maxWidth,
                  normalized.top * constraints.maxHeight,
                  normalized.width * constraints.maxWidth,
                  normalized.height * constraints.maxHeight,
                );

            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fromRect(
                  rect: pixels(frame.window),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(1.5),
                    child: Image(
                      image: photo,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                ),
                if (dateStamp != null)
                  Positioned(
                    left: pixels(frame.window).left + 6,
                    top: pixels(frame.window).top + 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xCCF8E8D0),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        child: Text(
                          dateStamp!,
                          style: const TextStyle(
                            color: Color(0xFFC65316),
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned.fromRect(
                  rect: pixels(frame.caption),
                  child: Center(
                    child: Text(
                      caption,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: frame.captionInk,
                        fontFamily: 'DMSans',
                        fontSize: constraints.maxWidth * 0.065,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (frame.texture > 0)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Colors.white.withAlpha(
                                (frame.texture * 170).round(),
                              ),
                              Colors.transparent,
                              frame.captionInk.withAlpha(
                                (frame.texture * 32).round(),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
