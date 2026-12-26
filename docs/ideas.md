Ideas, not current behaviour. Built features are documented in `docs/topics/`, not here.

# Pointer: unbuilt ideas

## Elective planner (deferred)

Semester timetable auto-fill from enrolled courses (`lib/core/timetable/auto_fill.dart`) is already built; this idea is the elective planner on top of it.

The owner publishes the semester's full timetable. CDCs are added automatically by degree and current
semester; the student sees the electives that clash with nothing and adds them; once they finalise the
semester, the electives list disappears. The week view is designed so this is a state on top of it (same
grid, blocks and class sheet).

## Pickable styles and colour schemes (planned: a UI session plans and builds it)

Design: the owner's "Pointer Colour Schemes" artifact, https://claude.ai/artifact/QMaaFvHDSMhdedMeR64ANi. Two choices stack, each in light and dark:
- **Style**: how every element is drawn: fonts, corners, borders, shadows, texture and small decorations. Standard (today's look), Pixel, Retro, Notebook, Terminal. Retro and Terminal bring their own colours.
- **Colour scheme**: the accent family only (the SGPA card, the selected nav pill, count pills, accent links). Five picked from 18; Mint is today's.

Standard with Mint must look exactly like today: ui_check shows no change.

What the code needs, built by the UI session in the modular architecture:
- Tokens in `shared/theme`: colour roles per scheme and mode, and style settings (fonts, corners, borders, shadows, textures, decorations).
- Built so far (Wave 1): `AppScheme` (`shared/theme/scheme.dart`, accent family per mode, `mint` only) and `AppStyle` (`shared/theme/style.dart`, corner radii, text styles, density, `standard` only); not yet read by the kit. Since then: `AppStyle.of(context)` in 36 of 44 kit widgets, `AppPalette.of(context)` in 41 of 44, and `test/shared/skin_test.dart`, `test/ui/gallery_test.dart` and `test/shared/theme_contrast_test.dart` (`pointer-dev`) exist; `AppScheme` wiring and the runtime picker remain.
- Skins: each shared widget asks the active style how to draw itself.
- Screens built only from `shared/` widgets. A ratchet fails hard-coded colours, fonts and shapes in features (UI-07; built in W1f as `test/shared/kit_ratchet_test.dart`).
- A widget gallery: ui_check cards for every shared widget in every style, light and dark.
- Fonts load only when their style is picked. A contrast test checks every scheme in light and dark.
- Screens affected: every screen, through the kit. New: an Appearance picker in Settings, drawn first on the Pointer-UI directions page.
- Backend, with the modular structure and not before: an `appearance` feature module. Its choice (`style`, `scheme`) syncs where the plan puts feature data (`users/{uid}/state/appearance`), with its own rules part. Unknown ids fall back to Standard and Mint, so older and newer apps can share one account.
