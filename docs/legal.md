# Legal and repository boundaries

This project requires users to supply their own copy of the game.

## What stays out of the repository

Do not commit or redistribute:

- the ISO, the executable or a patched image;
- extracted assets, the publisher script or save data;
- redrawn pictures (`.CMP` and `.MRG` files), which are mostly the publisher's;
- generated recompiled source, or a VU1 capture made while playing; or
- the raw publisher export, the original Japanese source column, or a locally
  imported third-party fan CSV.

Setup and the tools write these to ignored paths.

## What a release includes

- The project's sources and scripts.
- The project-created multilingual translation CSV, the runtime translation
  functions, and the 47-string `en-system` table.
- Runtime font packs with glyphs drawn from Noto Sans and Noto Sans SC.
- The translated words of the menu pictures and title cards, drawn from the same
  fonts, without any of the pictures. Setup puts the two together on the player's PC.

[Included mods](localization.md#included-mods) says which language tables are
which.

## Licenses

- The generated port scaffold is derived from the GPL-3.0 `ps-recomp`
  framework; this repository includes the corresponding
  [LICENSE](../LICENSE). It does not grant permission to redistribute
  publisher assets.
- The font packs and the drawn words (`font.bin` and `ui.bin`) are under the
  SIL Open Font License 1.1, not the GPL. The
  license is in
  [NotoSans-OFL.txt](../localization/multilingual-mt/NotoSans-OFL.txt) for
  every language but Simplified Chinese, and in
  [NotoSansSC-OFL.txt](../localization/multilingual-mt/NotoSansSC-OFL.txt)
  for that one.
- The third-party translation project is invoked from an external checkout
  because its pinned revision does not declare a license.
- Reverse-engineering notes describe formats and interoperability findings;
  they do not include game assets or substantial copyrighted script text.

[Copyright and attribution](sources.md#copyright-and-attribution) lists the
research sources.
