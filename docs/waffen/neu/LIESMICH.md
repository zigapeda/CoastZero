# Waffen, Utilitys und Anbauteile

Maße in Metern, Lauf nach -z, Ursprung am Abzug, Visierlinie auf 0,096 (wie `SIGHT_HEIGHT` in `models.gd`).
Die Dateinamen entsprechen `client/models/waffen`. `tools/make_weapons.py` ist für diese Modelle nicht nötig (es würde sie mit den alten überschreiben).
Die Texturen im Spiel malt `python tools/detail_weapons.py` aus diesen Vorlagen; welche Waffe welches Material hat, steht dort in `LOOKS`.

## Umbauen
1. Standardteil der Waffe ausblenden (`visible = false`).
2. Anbauteil als Kind an den Befestigungspunkt hängen, ohne Verschiebung oder Drehung.

| Anbauteile | Punkt an der Waffe | ersetzt |
|---|---|---|
| `visier_*` | `Punkt_Visier` | `Visier_Standard` |
| `schalldaempfer_*`, `muendungsbremse`, `kompensator` | `Punkt_Muendung` | `Muendung_Standard` |
| `zweibein`, `vordergriff`, `winkelgriff`, `granatwerfer` | `Punkt_Unterlauf` | `Unterlauf_Standard` (falls vorhanden) |
| `taschenlampe`, `laser` | `Punkt_Seite` | nichts |
| `magazin_lang`, `magazin_trommel` (Sturmgewehr, Karabiner), `magazin_mp_lang` (Maschinenpistole) | `Punkt_Magazin` | `Magazin_Standard` |

Mündungsteile und Granatwerfer haben einen Punkt `Spitze`: dort sitzt die neue Mündung.
Die Pistole hat nur `Punkt_Muendung` und `Punkt_Unterlauf` (keine Standardteile).
