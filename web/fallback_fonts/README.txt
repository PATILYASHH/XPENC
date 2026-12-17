Roboto Regular (Apache License 2.0, Google), from the Flutter SDK's
material_fonts artifacts. It sits under the path Flutter's web engine asks
for its default fallback font, so XPENC web never fetches it from
fonts.gstatic.com (see ../flutter_bootstrap.js). The file is TrueType despite
the .woff2 name the engine requests; the renderer reads it by content.

Noto Color Emoji, part 0 (SIL Open Font License 1.1, Google): the country
flags. Noto Sans (SIL Open Font License 1.1, Google): Devanagari, for Hindi.
Both from fonts.gstatic.com/s/, at the paths the engine asks for, and only
loaded once a page needs them.
