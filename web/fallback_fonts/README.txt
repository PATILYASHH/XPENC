Roboto Regular (Apache License 2.0, Google), from the Flutter SDK's
material_fonts artifacts. It sits under the path Flutter's web engine asks
for its default fallback font, so XPENC web never fetches it from
fonts.gstatic.com (see ../flutter_bootstrap.js). The file is TrueType despite
the .woff2 name the engine requests; the renderer reads it by content.

Noto Color Emoji (SIL Open Font License 1.1, Google): part 0 has the country
flags, part 2 the plus sign on Add. Noto Sans (same licence): Devanagari, for
Hindi. Noto Sans Symbols, Noto Sans Ethiopic and one part of Noto Sans SC (same
licence): the arrows and signs in paths like "Settings > Language".
All from fonts.gstatic.com/s/, at the paths the engine asks for, and only
loaded once a page needs them.
