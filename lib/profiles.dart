import 'film.dart';

/// The looks. All values are tuned by eye against sample photos, not measured from real film.
/// Tuning a look is an edit to these numbers; nothing else needs to change.
const filmProfiles = <FilmProfile>[
  FilmProfile(
    id: 'polaroid600',
    name: 'Polaroid 600',
    // lifted blacks, creamy highlights, slightly cool shadows
    curveR: [0, .07, .25, .27, .5, .52, .75, .78, 1, .97],
    curveG: [0, .06, .25, .26, .5, .51, .75, .76, 1, .95],
    curveB: [0, .11, .25, .27, .5, .47, .75, .70, 1, .87],
    saturation: .9,
    fade: .35,
    bloom: .28,
    softness: .55,
    grain: .22,
    vignette: .35,
  ),
  FilmProfile(
    id: 'sx70',
    name: 'SX-70',
    curveR: [0, .04, .3, .30, .6, .64, 1, 1],
    curveG: [0, .03, .3, .27, .6, .58, 1, .97],
    curveB: [0, .06, .3, .22, .6, .48, 1, .85],
    saturation: 1.12,
    bloom: .22,
    softness: .4,
    grain: .18,
    vignette: .45,
    leaks: [
      LightLeak(0.0, 0.35, 0.55, [1, .55, .22], .30),
    ],
  ),
  FilmProfile(
    id: 'timezero',
    name: 'Time-Zero',
    curveR: [0, .10, .5, .50, 1, .95],
    curveG: [0, .11, .5, .54, 1, .96],
    curveB: [0, .13, .5, .42, 1, .78],
    saturation: .62,
    fade: .5,
    fadeColor: [.52, .58, .40],
    bloom: .2,
    softness: .6,
    grain: .30,
    vignette: .5,
  ),
  FilmProfile(
    id: 'p669',
    name: '669 Peel-apart',
    curveR: [0, .03, .5, .46, 1, .95],
    curveG: [0, .05, .5, .53, 1, 1],
    curveB: [0, .11, .5, .56, 1, .98],
    saturation: 1.1,
    bloom: .3,
    softness: .35,
    grain: .15,
    vignette: .3,
  ),
  FilmProfile(
    id: 'bw600',
    name: 'B&W 600',
    curveR: [0, .08, .3, .29, .7, .74, 1, .95],
    curveG: [0, .08, .3, .29, .7, .74, 1, .95],
    curveB: [0, .08, .3, .29, .7, .74, 1, .95],
    mono: true,
    monoTint: [.99, 1, 1.01],
    bloom: .2,
    softness: .5,
    grain: .35,
    vignette: .4,
  ),
  FilmProfile(
    id: 'instaxmini',
    name: 'Instax Mini',
    curveR: [0, .02, .5, .47, 1, .98],
    curveG: [0, .03, .5, .53, 1, 1],
    curveB: [0, .05, .5, .54, 1, 1],
    saturation: 1.2,
    bloom: .15,
    softness: .3,
    grain: .12,
    vignette: .2,
  ),
  FilmProfile(
    id: 'expired',
    name: 'Expired',
    curveR: [0, .12, .5, .43, 1, .88],
    curveG: [0, .14, .5, .50, 1, .90],
    curveB: [0, .20, .5, .56, 1, .93],
    matrix: [1, 0, .05, 0, .96, 0, .04, 0, 1.0],
    saturation: .8,
    fade: .55,
    fadeColor: [.30, .55, .58],
    bloom: .25,
    softness: .6,
    grain: .4,
    vignette: .6,
    leaks: [
      LightLeak(1.0, 0.0, 0.6, [1, .25, .55], .38),
      LightLeak(0.0, 0.75, 0.5, [1, .7, .2], .30),
    ],
  ),
];

FilmProfile? filmById(String id) {
  for (final p in filmProfiles) {
    if (p.id == id) return p;
  }
  return null;
}
