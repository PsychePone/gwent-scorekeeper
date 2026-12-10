# Card icons (optional)

Drop PNG or WebP files into this folder to replace the built-in Material
icons in the app and in the browser guest page. Commit them and push: CI
bundles everything in this folder automatically, no code changes needed.
Any icon without a file keeps the built-in one.

Files are matched by keywords in their names (case-insensitive), so a set
named like `Tw3_gwent_close_combat.webp` works as-is:

| Icon | Keyword in the file name |
| --- | --- |
| Close combat row | `close_combat` or `melee` |
| Ranged row | `ranged_combat` or `ranged` |
| Siege row | `siege` |
| Agile | `agile` or `close-ranged` |
| Berserker | `berserker` |
| Tight Bond | `tight_bond` or `bond` |
| Commander's Horn | `horn` |
| Mardroeme | `mardroeme` |
| Medic | `medic` |
| Morale Boost | `morale` |
| Muster | `muster` |
| Scorch, unit ability (horned skull, row scorch at 10+) | `scorch_unit`, `scorch_row`, `row_scorch` or `scorch_close` / `scorch_ranged` / `scorch_siege`; falls back to `scorch` |
| Scorch, special card (plain skull) | `scorch_special` or `scorch_card`, else a `scorch` file without the unit keywords |
| Spy | `spy` |
| Summon | `summon` or `avenger` |
| Decoy | `decoy`, `training_dummy` or `dummy` |
| Hero | `hero` |
| Biting Frost | `biting_frost` or `frost` |
| Impenetrable Fog | `impenetrable_fog` or `fog` |
| Torrential Rain | `torrential_rain` |
| Skellige Storm | `skellige_rain`, `skellige_storm` or `storm` |
| Clear Weather | `clear_weather` or `clear` |
| Factions | `northern_realms`, `nilfgaard`, `scoiatael`, `monsters`, `deck_skellige` |

The bundled icons are artwork from The Witcher 3: Wild Hunt and are the
property of CD PROJEKT S.A. (CD PROJEKT RED). They are used in this free,
non-commercial fan project for personal use only.
