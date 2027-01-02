# Coast Zero

**Ab 16 Jahren** · Gewalt, Kriegsthematik (Einstufung durch Anbieter)

Coast Zero ist ein LAN-Egoshooter im Prototypstadium. Erkämpft euch als Team die Ziele auf zwölf Karten, vom Flugzeugträger vor der Küste bis zum Tempel im Dschungel. Auf einem Server ist Platz für bis zu 64, und Bots füllen auf, was frei ist. Ihr könnt [gemeinsam gegen Bots oder in zwei Teams](#teams-und-bots) gegeneinander spielen, auch allein.

![Jäger im Anflug auf den Strand, links der Flugzeugträger](docs/screenshots/kueste-anflug.png)

**[Herunterladen](https://github.com/zigapeda/CoastZero/releases)** · [Trailer](#trailer) · [Spielen](#spielen) · [Maps](#maps) · [Fahrzeuge](#fahrzeuge) · [Klassen](#klassen) · [Im Gefecht](#im-gefecht) · [Steuerung](#steuerung) · [Dedicated Server](#dedicated-server)

## Trailer

[![Trailer zur Map Insel: Landung, Luftkampf und einstürzende Gebäude](docs/trailer/insel-vorschau.webp)](docs/trailer/insel.mp4)

48 Sekunden auf der Map Insel, gestellt mit den Modellen und Effekten aus dem Spiel. Klicke auf das Bild, um das [Video mit Ton](docs/trailer/insel.mp4) zu öffnen.

## Spielen

Lade unter [Releases](https://github.com/zigapeda/CoastZero/releases) das Client-Archiv für macOS, Windows x64 oder Linux x64 herunter. Entpacke es vollständig und starte das Spiel. Alle verwenden dieselbe Version.

- **Hosten.** Wähle im Hauptmenü unter **Spiel hosten** Karten, Startseite, Wetter (klar, Nebel, Regen oder zufällig), Schwierigkeit, Nachschub und Zeit und klicke auf **Server starten & beitreten**. Die Sitzung läuft, solange der Host im Spiel bleibt. Fragt die Windows-Firewall nach `coastzero-server.exe`, wähle **Zugriff zulassen**. Wenn du bereits `cz-server.exe` freigegeben hast, kann die Abfrage beim Namenswechsel erneut erscheinen. Die Freigabe für den neuen Pfad gilt auch nach Updates.
- **Passwort und Verwaltung.** Das Serverpasswort beim Hosten ist freiwillig. Damit kommt nur herein, wer es kennt. Wer selbst hostet, ist immer und als Einziger Admin. Als Admin hast du im Spiel unter **Esc → Serververwaltung** Knöpfe zum Hinauswerfen und Sperren von Spielern, für Mapwechsel und Rundenneustart sowie für Plätze, Verhältnis und Schwierigkeit der Bots; Nachschub und Zeit gelten ab der nächsten Runde. Bei einem Dedicated Server meldest du dich dort mit dessen Adminpasswort an. Hat er keins, fehlt die Verwaltung. Mit **Auf diesem Gerät merken** musst du ein Passwort je Server-IP nur einmal eingeben. Gespeichert wird nicht das Passwort, sondern ein daraus berechnetes Siegel nur für diesen Server; **Gemerkte Passwörter löschen** im Startmenü entfernt alle.
- **Beitreten.** Wähle den Server in der LAN-Liste oder gib unter **Direkt beitreten** seine IP-Adresse oder seinen Hostnamen ein, zum Beispiel `192.168.1.20:47800`.
- **Einsteigen.** Nach dem Beitritt wählst du dein Team, dann auf der Karte Klasse und Einstiegspunkt. Die zuletzt gespielte Klasse ist vorausgewählt. Beides kannst du später über die Karte (**M**) ändern, das Team mit **T**; wer schon im Einsatz ist, steigt dafür gegen einen Nachschub neu ein. Eingestiegen wird bei jedem Punkt möglichst dort, wo kein Gegner in der Nähe hinsieht. Eine Basis an Land ist für die Gegner gesperrt: Wer sie betritt, hat acht Sekunden, um wieder zu gehen. Beide Karten zeigen die gesperrte Fläche.
- **Updates.** Im Hauptmenü unter **Einstellungen** sucht **Update suchen** auf GitHub nach einer neuen Version, lädt sie herunter und bereitet sie vor. Stellst du **Updates** auf **Beim Start automatisch suchen**, geschieht das bei jedem Start; ab Werk ist das aus. Bei der Suche erfährt GitHub deine IP-Adresse.
- **Datenschutz.** Im Hauptmenü unter **Einstellungen** zeigt **Datenschutz**, was das Spiel speichert und wohin es etwas sendet. Hat ein Server eine eigene Datenschutzerklärung, erscheint sie vor dem ersten Beitritt und nach jeder Änderung, noch bevor dein Name gesendet wird. Im Spiel steht sie im Esc-Menü.

Im LAN kannst du offline und ohne Konto spielen. Die Tasten stehen unter [Steuerung](#steuerung) und im Hauptmenü unter **Einstellungen**. Mausempfindlichkeit, Sichtfeld, Effektlautstärke und umgekehrte Maus (getrennt fürs Flugzeug) und ob sich das Flugzeug nach der Kurve selbst aufrichtet, kannst du dort und während der Runde im Esc-Menü ändern.

<table>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/menue.jpg" alt="Hauptmenü mit Serverliste und eigenem Spiel"><br><b>Hauptmenü</b><br>Server suchen, beitreten oder selbst hosten.</td>
<td width="50%" valign="top"><img src="docs/screenshots/verwaltung.jpg" alt="Serververwaltung im Spiel"><br><b>Serververwaltung</b><br>Spieler, Map, Bots, Nachschub und Zeit mitten im Spiel ändern.</td>
</tr>
</table>

## Maps

Jede Map lässt sich von beiden Seiten spielen. Auf den Karten ist die erste Startseite blau, die Gegenseite orange und jedes Ziel rot. Welchen Modus ihr spielt, gibt die Map vor.

### Modi

**Angriff und Verteidigung** (Küste, Insel, Letztes Signal, Hafen, Staudamm, Bunker): Von der ersten Startseite aus greift ihr an, von der zweiten verteidigt ihr. Den Verteidigern gehören anfangs alle Ziele. Sie sind in Abschnitte geteilt: In einem Abschnitt ist die Reihenfolge frei, der nächste öffnet sich, wenn alle seine Ziele gefallen sind. Im laufenden Abschnitt lässt sich ein Ziel zurückerobern, ein gefallener Abschnitt ist endgültig.

- **Angreifer** gewinnen, wenn alle Abschnitte gefallen sind. Sie verlieren, wenn die Zeit um ist oder wenn der Nachschub aufgebraucht ist und keiner mehr steht. Jeder Abschnitt bringt neuen Nachschub, aber keine neue Zeit.
- **Verteidiger** haben unbegrenzt Nachschub, egal ob Menschen oder Bots. Sie gewinnen, wenn die Zeit um ist oder der letzte Angreifer ohne Nachschub fällt.
- Steht bei Zeitablauf noch ein Angreifer in einem offenen Ziel, gibt es Verlängerung, bis es genommen oder geräumt ist.

**Gefecht** (Flusstal, Flugplatz, Stadt, Ölfeld, Polarstation, Dschungel): Beide Seiten starten gleichzeitig an ihrer Basis, alle Ziele sind neutral und offen. Wer alle 30 Sekunden lang hält, gewinnt sofort. Sonst gewinnt nach Ablauf der Zeit, wer mehr Ziele hält, bei Gleichstand wer länger vorn lag. Nachschub ist unbegrenzt.

### Teams und Bots

Ein Server hat drei Einstellungen dafür:

- **Plätze**, 2 bis 64 (Standard 32): Menschen und Bots zusammen. Voll ist er erst, wenn so viele Menschen mitspielen.
- **Bots** an oder aus.
- **Verhältnis**, etwa 16 : 16 oder 8 : 24: So groß werden die beiden Teams mit Bots. Menschen halten sich nicht daran, sie wählen ihr Team frei.

Kommt jemand dazu, geht dafür ein Bot, spätestens wenn er das nächste Mal fällt. Mit 0 : 32 spielt Team 1 ohne Bots, also ihr gemeinsam gegen alle. Team 1 beginnt auf der gewählten Startseite, Team 2 gegenüber. Ist kein Mensch auf dem Server, ruht das Gefecht, und wer als Erster kommt, beginnt eine neue Runde.

Bots sehen etwa so viel wie ihr: rund 110° nach vorn, und wer nur um die Ecke schaut, fällt später auf als jemand auf freiem Feld. Rennende hören sie auf 8 m, Gehende auf 5 m, Schüsse weiter weg nur ungefähr, mit Schalldämpfer nur auf 20 m. Auf Küste und Insel beginnen angreifende Bots auf den Schiffen und setzen gemeinsam in Landungsbooten über. Ein Platz bleibt für euch frei; sind alle Bots an Bord, legt das Boot nach etwa 5 Sekunden ab.

**Landung auf Küste und Insel:** Erstes Ziel ist der Strand **S**. Die Verteidiger halten ihn nur mit einer Handvoll Leute, denn er liegt offen vor den Schiffsgeschützen und ist nur zum Land hin gedeckt. Ist er gefallen, gehört er den Angreifern für den Rest der Runde, und sie steigen hinter der Mauer oder den Felsen am Ufer ein. Bots kommen danach am vordersten eigenen Ziel nach; auf die Schiffe gehen nur noch Piloten und der Kapitän. Sitzt kein Mensch am Steuer eines Kreuzers, beschießt ein Bot von dort die Küste. Steigst du ein, macht er sofort Platz. Scharfschützen unter den Bots geben bis dahin vom Deck aus Feuerschutz. Auf Dauer bleibt kein Bot an Bord: Auch der Kapitän wird nach anderthalb Minuten abgelöst und rückt nach.

Auf allen Maps mit Angriff und Verteidigung **wechseln die angreifenden Bots ihre Taktik**: breit auf mehrere Ziele, in Wellen auf eines, von den Flanken und aus dem Rücken zugleich oder, bei einer Landung, gleich nach einer Salve des Kreuzers. Was auf der Map Erfolg hat, nehmen sie öfter.

Wie viel Schaden eine Kugel macht, hängt vom **getroffenen Körperteil** ab: am Kopf das 1,6-Fache, am Oberkörper der volle Wert, an Armen und Beinen 60 %. Mit dem Scharfschützengewehr schaltet aus der Nähe wie auf mittlere Entfernung nur ein Kopftreffer sofort aus. Am Oberkörper braucht es zwei Treffer, an Armen und Beinen drei.

Ein Scharfschützengewehr trifft bis 140 m mit voller Wirkung, am Ende seiner Reichweite von 300 m noch mit einem Drittel. Im Landungsboot fangen Bordwand und Schild die Hälfte jeder Kugel ab.

Der **Nachschub** der Angreifer richtet sich nach der Hälfte aller Kämpfer beider Teams, gerechnet wird mindestens mit 6. Bei 32 Kämpfern und 5 je Kopf sind das 80, egal ob 16 : 16 oder 4 : 28.

Das **Zeitlimit** ist für alle Modi gleich und gilt für die ganze Runde.

### Küste

Vom Flugzeugträger geht es mit Landungsbooten an den Strand, dann den Hang hinauf und 200 m weiter zum zerstörten Bauernhof. Das Funklager liegt noch einmal 200 m dahinter, hinter einem Fluss mit drei Brücken: Zwei sind eingestürzt und nur zu Fuß passierbar, Panzer müssen über die östliche. Auch der linke Weg zum Bauernhof ist für Panzer versperrt.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-coast.jpg" alt="Landungsboote erreichen den Strand, darüber ein Jäger"></td>
<td width="36%"><img src="docs/screenshots/karte-coast.jpg" alt="Übersichtskarte Küste mit allen Zielen"></td>
</tr>
</table>

**Abschnitte:** Strand → Strandkopf → Bauernhof → Funklager<br>
**Angriff ab:** Flugzeugträger (dazu das Kriegsschiff als zweiter Einstieg) · **Verteidigung ab:** Festland<br>
**Gerät:** Landungsboote, Kreuzer, Panzer, Hubschrauber, Jäger, Festgeschütze, Flak, MG

### Flusstal

Ein Fluss teilt das Tal. Drei Brücken führen hinüber, die mittlere ist selbst ein Ziel.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-flusstal.jpg" alt="Hubschrauber vor der Steinbrücke"></td>
<td width="36%"><img src="docs/screenshots/karte-flusstal.jpg" alt="Übersichtskarte Flusstal mit allen Zielen"></td>
</tr>
</table>

**Ziele:** Dorf, Steinbrücke, Burgruine, Waldlager, Depot<br>
**Gefecht ab:** Südwestbasis oder Nordostbasis<br>
**Gerät:** Panzer, Hubschrauber, Flak, MG

### Flugplatz

Offenes Gelände rund um Startbahn und Hangars. Wer das Rollfeld hält, darf die Jäger fliegen. Diese Map gibt es wie den Bunker auch **bei Nacht**: Nur die Ziele, Basen und Hangars sind beleuchtet, dazu habt ihr Taschenlampen und Leuchtraketen. Bots sehen im Dunkeln schlechter, bemerken aber Licht und Mündungsfeuer.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-flugplatz.jpg" alt="Jäger auf der Startbahn, dahinter Hangars und Tower"></td>
<td width="36%"><img src="docs/screenshots/karte-flugplatz.jpg" alt="Übersichtskarte Flugplatz mit allen Zielen"></td>
</tr>
</table>

**Ziele:** Flakstellung, Lager, Rollfeld, Höhenposten<br>
**Gefecht ab:** Südwestbasis oder Nordostbasis<br>
**Gerät:** Panzer, Hubschrauber, Jäger, Flak, MG

### Insel

Die größte Map: ein Vulkan, mehrere Flugfelder und ein Steinbruch, rundherum Meer. Mit den Flugfeldern erobert ihr auch deren Jäger.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-insel.jpg" alt="Jäger fliegt auf den Vulkan zu"></td>
<td width="36%"><img src="docs/screenshots/karte-insel.jpg" alt="Übersichtskarte Insel mit allen Zielen"></td>
</tr>
</table>

**Abschnitte:** Strand → Vulkangipfel, Flugfeld Süd, Steinbruch → Motoyama, Reservefeld<br>
**Angriff ab:** Flugzeugträger (dazu der Kreuzer als zweiter Einstieg) · **Verteidigung ab:** Nordplateau<br>
**Gerät:** Landungsboote, zwei Kreuzer, Panzer, Hubschrauber, Jäger, Flak, MG

### Stadt

Häuserkampf zwischen Ruinen. Viele Gebäude sind über mehrere Etagen begehbar.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-stadt.jpg" alt="Trupp auf dem Platz vor zerschossenen Häusern"></td>
<td width="36%"><img src="docs/screenshots/karte-stadt.jpg" alt="Übersichtskarte Stadt mit allen Zielen"></td>
</tr>
</table>

**Ziele:** Markthalle, Platz, Kirche<br>
**Gefecht ab:** Stützpunkt Süd oder Stützpunkt Nord<br>
**Gerät:** MG, keine Fahrzeuge

### Letztes Signal

Zwei Serpentinen einen steilen Berg hinauf, unter den Augen der Schützen auf dem Bunkerdach, dazu ein Hubschrauber gegen Luftabwehr. Ab dem Bunkertor geht es nur noch zu Fuß weiter: durch drei Tore oder über das Dach hinein und drei Ebenen hinunter bis zum Fuß der Rakete.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-silo.jpg" alt="Trupp vor dem Bunkertor"></td>
<td width="36%"><img src="docs/screenshots/karte-silo.jpg" alt="Übersichtskarte Letztes Signal mit allen Zielen"></td>
</tr>
</table>

**Abschnitte:** Ostkehre → Bunkertor → Leitstand → Raketenschacht<br>
**Angriff ab:** Westkehre · **Verteidigung ab:** Silokammer<br>
**Gerät:** Hubschrauber, Luftabwehr, MG

### Hafen

Zwischen Containerstapeln und Lagerhallen kämpft ihr euch zum Kai vor und auf den großen Frachter. Das letzte Ziel ist seine Brücke, und dorthin führen viele Wege: über drei Landgänge aufs Deck, durch zwei Seitenpforten in Laderaum und Maschinenraum, über die Containerdächer oder die Außentreppen. Es zählt nur, wer oben auf der Brücke steht.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-hafen.jpg" alt="Panzer und Trupp zwischen Containern, dahinter die Hafenkräne"></td>
<td width="36%"><img src="docs/screenshots/karte-hafen.jpg" alt="Übersichtskarte Hafen mit allen Zielen"></td>
</tr>
</table>

**Abschnitte:** Zolltor → Containerlager, Lagerhalle → Krankai → Frachterbrücke<br>
**Angriff ab:** Landseite · **Verteidigung ab:** Hafenamt<br>
**Gerät:** Panzer, Hubschrauber, Flak, MG

### Ölfeld

Weite Wüste mit wenig Deckung. In der Mitte liegt die ummauerte Karawanserei.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-oelfeld.jpg" alt="Panzer vor dem Tor der Karawanserei, hinten der Bohrturm"></td>
<td width="36%"><img src="docs/screenshots/karte-oelfeld.jpg" alt="Übersichtskarte Ölfeld mit allen Zielen"></td>
</tr>
</table>

**Ziele:** Wadi, Pumpenfeld, Karawanserei, Raffinerie, Bohrturm<br>
**Gefecht ab:** Südlager oder Nordlager<br>
**Gerät:** Panzer, Hubschrauber, Flak, MG

### Polarstation

Schnee, ein zugefrorener See mit Flugzeugwrack und eine Gletscherspalte auf dem Weg zur Forschungsstation.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-polar.jpg" alt="Panzer und Trupp vor der Forschungsstation"></td>
<td width="36%"><img src="docs/screenshots/karte-polar.jpg" alt="Übersichtskarte Polarstation mit allen Zielen"></td>
</tr>
</table>

**Ziele:** Depot, Flugzeugwrack, Gletscherspalte, Forschungsstation<br>
**Gefecht ab:** Südlager oder Nordlager<br>
**Gerät:** Panzer, Hubschrauber, Flak, MG

### Staudamm

Aus dem Tal am Kraftwerk vorbei, die Serpentine hinauf und über die Dammkrone.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-staudamm.jpg" alt="Panzer auf der Brücke im Tal, dahinter Kraftwerk und Staumauer"></td>
<td width="36%"><img src="docs/screenshots/karte-staudamm.jpg" alt="Übersichtskarte Staudamm mit allen Zielen"></td>
</tr>
</table>

**Abschnitte:** Dorf, Kraftwerk → Kehre → Dammkrone → Leitwarte<br>
**Angriff ab:** Tal · **Verteidigung ab:** Westplateau<br>
**Gerät:** Panzer, Flak, MG

### Dschungel

Dichter Wald nimmt die Sicht. Holzbrücken führen über den Fluss, in der Mitte steht der Stufentempel.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-dschungel.jpg" alt="Trupp vor der Treppe des Tempels"></td>
<td width="36%"><img src="docs/screenshots/karte-dschungel.jpg" alt="Übersichtskarte Dschungel mit allen Zielen"></td>
</tr>
</table>

**Ziele:** Fischerdorf, Holzbrücke, Tempel, Flugzeugwrack, Funklager<br>
**Gefecht ab:** Südwestbasis oder Nordostbasis<br>
**Gerät:** Panzer, Hubschrauber, Flak, MG

### Bunker

Eine Militärbasis mit drei Toren, darunter ein offener Bunker auf drei Ebenen. Die Angreifer kommen aus dem Süden oder springen mit dem Fallschirm aus dem Transportflugzeug ab, das über der Basis kreist. Der Bunker ist von Anfang an offen, einnehmen lässt er sich erst nach den Toren. Seine unterste Ebene ist Sperrzone: Dort startet die Verteidigung und erreicht von da beide Ebenen darüber. Diese Map gibt es auch **bei Nacht**.

<table>
<tr>
<td width="64%"><img src="docs/screenshots/map-bunker.jpg" alt="Fallschirmjäger über der Militärbasis"></td>
<td width="36%"><img src="docs/screenshots/karte-bunker.jpg" alt="Übersichtskarte Bunker mit allen Zielen"></td>
</tr>
</table>

**Abschnitte:** Westtor, Nordtor, Osttor → Bunkerhalle<br>
**Angriff ab:** Südlager oder Transportflugzeug · **Verteidigung ab:** Sperrzone im Bunker<br>
**Gerät:** Panzer, Hubschrauber, Flak, MG, Transportflugzeug

## Fahrzeuge

<table>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/panzer.jpg" alt="Zwei Panzer mit Infanterie auf einer Straße"><br><b>Panzer</b><br>Kanone und MG, Platz für drei. Fährt Bäume einfach um.</td>
<td width="50%" valign="top"><img src="docs/screenshots/jaeger.jpg" alt="Jäger in der Kurve über der Insel"><br><b>Jäger</b><br>Bordwaffen und fünf Bomben. Hebt mit genug Tempo von selbst ab. Ohne Gas wird er langsamer und sinkt: So landet ihr flach auf Land oder Träger, S bremst, A/D lenkt am Boden. Steile Kurven, Steig- und Sturzflüge sind drin; soll er in der Kurve bleiben, schaltet in den Einstellungen **Flugzeug richtet sich selbst auf** aus. Rund um die Karte ist Platz zum Wenden und Anfliegen, und bis 150 m Höhe auch für Bomben von weit oben. Mit V zielt ihr aus dem Cockpit durch das Reflexvisier. Steht er auf dem eigenen Träger oder einem eroberten Flugplatz, wird er von selbst repariert und bekommt neue Bomben, in etwa 10 s ganz; Treffer unterbrechen das.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/hubschrauber.jpg" alt="Hubschrauber mit Besatzung über der Steinbrücke"><br><b>Hubschrauber</b><br>Der Pilot fliegt und feuert das Bord-MG; das Fadenkreuz zeigt, wo es einschlägt, mit V auch durch das Visier in der Glaskanzel. Zwei Mitfahrer schießen mit ihrer eigenen Waffe. Auf dem eigenen Träger oder Flugplatz wird er im Stand repariert, wie der Jäger.</td>
<td width="50%" valign="top"><img src="docs/screenshots/landungsboot.jpg" alt="Voll besetztes Landungsboot vor dem Strand"><br><b>Landungsboot</b><br>Bringt acht Leute an Land. Der zweite Platz bedient das Buggeschütz. Am Kreuzer hängt ein eigenes: Es fährt mit und fällt ins Wasser, sobald jemand am Steuer Gas gibt.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/kreuzer.jpg" alt="Kreuzer auf See, dahinter der Flugzeugträger"><br><b>Kreuzer</b><br>Schwimmende Artillerie mit zwei Geschütztürmen. Ein Volltreffer zerstört jeden Panzer. Die Zielkarte (rechte Maustaste) lenkt Granaten auch hinter Hügel und Häuser; je weiter weg, desto mehr streuen sie. Die gegnerische Basis ist gesperrt. Fehlt ein Mensch am Steuer, schießt ein Bot vom Liegeplatz aus; fahren können ihn nur Menschen. An die Bordflak gehen Bots nur, wenn ein Gegner fliegt.</td>
<td width="50%" valign="top"><img src="docs/screenshots/fallschirm.jpg" alt="Drei Soldaten am Fallschirm über dem Flugplatz"><br><b>Fallschirm</b><br>Wer in der Luft aussteigt, landet am Schirm und lenkt mit WASD. Er öffnet sich erst kurz über dem Boden, bis dahin fallt ihr frei und seid schwer zu treffen. Mit E öffnet ihr ihn schon früher.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/transportflugzeug.jpg" alt="Transportflugzeug mit zwei Bordschützen über der Militärbasis"><br><b>Transportflugzeug</b><br>Nur auf der Map Bunker. Es kreist von selbst über der Basis, ist unzerstörbar und dient den Angreifern als zweiter Einstiegspunkt. Zwei Leute feuern aus den Türgeschützen, bis zu sechs springen aus der Kabine ab. Wer am Geschütz steht, ist von unten zu treffen.</td>
<td width="50%"></td>
</tr>
</table>

### Geschütze

<table>
<tr>
<td width="33%" valign="top"><img src="docs/screenshots/festgeschuetz.jpg" alt="Festgeschütz auf dem Deck des Flugzeugträgers"><br><b>Festgeschütz</b><br>Schwere Kanone gegen Fahrzeuge und Stellungen.</td>
<td width="33%" valign="top"><img src="docs/screenshots/flak.jpg" alt="Bemannte Flak auf dem Flugplatz"><br><b>Flak</b><br>Holt Jäger und Hubschrauber vom Himmel.</td>
<td width="33%" valign="top"><img src="docs/screenshots/mg.jpg" alt="Bemanntes MG hinter Sandsäcken in der Stadt"><br><b>MG-Stellung</b><br>Dauerfeuer aus der Deckung, auf jeder Map.</td>
</tr>
</table>

## Klassen

Alle tragen zusätzlich eine Pistole. Ist die Munition leer, könnt ihr die Waffe eines Gefallenen aufheben oder sie am Munitionsschrank auffüllen.

An den Zielen stehen **Munitionsschränke** (olivgrün) und **Sanitätsschränke** (weiß mit grünem Kreuz). Auf Insel, Insel (Konzept) und Flugplatz sind es wenige, immer an oder in Gebäuden, dazu ein Paar in jedem Hauptquartier, das nur dem eigenen Team dient. Stellt euch davor und drückt **E**: Der eine füllt eure Ersatzmunition auf und gibt alle paar Sekunden ein Stück Ausrüstung dazu, der andere heilt euch ganz. Beides dauert 2,5 Sekunden; wer schießt, sich abwendet oder weggeht, bricht ab. Das Magazin füllt der Schrank nicht: Ladet vorher mit R nach, dann nehmt ihr am meisten mit. Beide gehen nur, solange das Ziel eurem Team gehört und kein Gegner im Kreis steht; dann leuchtet ihre Lampe grün, sonst rot.

<table>
<tr>
<td width="25%" valign="top"><img src="docs/screenshots/klasse-schuetze.jpg" alt="Schütze"><br><b>Schütze</b><br>Sturmgewehr<br>Splittergranaten, Munitionskiste</td>
<td width="25%" valign="top"><img src="docs/screenshots/klasse-scharfschuetze.jpg" alt="Scharfschütze"><br><b>Scharfschütze</b><br>Scharfschützengewehr mit Zielfernrohr<br>Claymores, Bewegungssensor, Mörser</td>
<td width="25%" valign="top"><img src="docs/screenshots/klasse-sanitaeter.jpg" alt="Sanitäter"><br><b>Sanitäter</b><br>Maschinenpistole<br>Defibrillator, Rauchgranaten; heilt mit F alle im Umkreis; Heilen und Wiederbeleben dauern je 2,5 Sekunden</td>
<td width="25%" valign="top"><img src="docs/screenshots/klasse-mechaniker.jpg" alt="Mechaniker"><br><b>Mechaniker</b><br>Karabiner mit Zielfernrohr<br>Schweißgerät für Fahrzeuge, Panzerfaust, Panzerminen</td>
</tr>
</table>

**Klassen anpassen.** Im Hauptmenü unter „Klassen“ oder im Spiel mit Esc baust du die Waffe jeder Klasse um: Visier, Mündung, Unterlauf, Magazin und Seite.
Jedes Teil ist von Anfang an frei, die meisten haben Vor- und Nachteile. Schalldämpfer etwa schießen leise und ohne Leuchtspur, tragen aber nicht so weit.
Je Klasse gibt es drei Loadouts, zwischen denen du auf der Karte (M) mit 1, 2 und 3 auf der Klassenkarte wählst.

## Im Gefecht

<table>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/spiel-strand.jpg" alt="Angriff auf den Strandkopf aus der Egoansicht"><br><b>Ziele einnehmen</b><br>Bringt mehr Leute in den Kreis als der Gegner. Ein erobertes Ziel ist euer nächster Einstiegspunkt.</td>
<td width="50%" valign="top"><img src="docs/screenshots/spiel-haus.jpg" alt="Blick aus einem oberen Stockwerk auf den Platz"><br><b>Häuser</b><br>Treppen, Etagen und Fenster, durch die ihr springen könnt. Granaten, Raketen und Geschütze sprengen Löcher in die Wände; fehlt einem einstöckigen Haus die halbe Wand, stürzt es ein. Schiffsgranaten bringen es mit einem Treffer aufs Dach oder zwei an die Wand zum Einsturz. Auch Wachtürme, Kontrolltürme und Hangars lassen sich zum Einsturz bringen. Die Bunker der Insel haben Schießscharten und halten rund zehn Panzergranaten aus. Auf die hölzernen Wachtürme führt eine Leiter: davorstellen und **W** halten; hinunter geht es, indem ihr von oben auf die Leiter hinauslauft. Zur nächsten Runde steht alles wieder.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/rauch.jpg" alt="Trupp rückt hinter einer Rauchwolke vor"><br><b>Rauch</b><br>Nimmt den Bots die Sicht, wenn ihr über offenes Gelände müsst.</td>
<td width="50%" valign="top"><img src="docs/screenshots/spiel-baum.jpg" alt="Panzer walzt einen Baum um"><br><b>Bäume umfahren</b><br>Umgestürzte Bäume geben die Sicht frei und stehen erst zur nächsten Runde wieder.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/schwimmen.jpg" alt="Drei Soldaten schwimmen durch den Fluss"><br><b>Schwimmen</b><br>Flüsse und Meer sind kein Hindernis, aber im Wasser bleiben die Waffen weg. An den gelben Leitern der Schiffe geht es zurück an Deck.</td>
<td width="50%" valign="top"><img src="docs/screenshots/spiel-zielfernrohr.jpg" alt="Blick durch das Zielfernrohr"><br><b>Zielfernrohr</b><br>Für Scharfschütze und Mechaniker. Die Kamera schwankt beim Laufen.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/spiel-karte.jpg" alt="Übersichtskarte im laufenden Spiel"><br><b>Übersichtskarte und Klassenwahl</b><br>M zeigt Ziele, Team, Fahrzeuge und entdeckte Gegner. Hier wechselt ihr auch die Klasse, der Wiedereinstieg kostet 1 Nachschub.</td>
<td width="50%" valign="top"><img src="docs/screenshots/spiel-sieg.jpg" alt="Siegbildschirm mit Rangliste"><br><b>Runde gewonnen</b><br>Nach der Rangliste geht es mit der Gegenseite oder der nächsten Map weiter.</td>
</tr>
</table>

<sub>Bilder ohne Anzeigen im Bild sind mit den Maps und Modellen des Spiels gestellt (<code>client/tests/readme_shots.gd</code>), die übrigen stammen aus laufenden Runden.</sub>

## Steuerung

Das sind die Standardtasten. Unter **Einstellungen → Tasten belegen …** (im Hauptmenü und im Esc-Menü) legst du jede Aktion auf eine andere Taste oder Maustaste, auf Wunsch auf zwei. Doppelt belegte Tasten sind rot; zu Fuß und im Fahrzeug darf dieselbe Taste Verschiedenes tun. **Standard wiederherstellen** setzt alles zurück. Esc, Enter, F11, F12 und die Ziffern auf der Einstiegskarte sind fest.

| Taste | Zu Fuß |
| --- | --- |
| WASD, Shift, Leertaste | Laufen, sprinten, springen |
| Strg, C | Ducken, hinlegen |
| Linksklick, Rechtsklick | Schießen, zielen |
| 1 bis 5 oder Mausrad | Hauptwaffe, Pistole, Ausrüstung (5: Panzermine des Mechanikers, Mörser des Scharfschützen) |
| Linksklick halten mit Granate | Weiter werfen: Losgelassen fliegt sie, nach einer Sekunde Halten am weitesten |
| R, F | Nachladen, heilen (Sanitäter) |
| E | Ein- und aussteigen, Waffe aufheben, Schrank benutzen |
| M | Karte und Klassenwahl; die Minimap oben links ist immer da und zeigt Ziele, Team, Fahrzeuge und entdeckte Gegner |
| T halten | Rundes Menü: Munition oder Heilung zu dir rufen, oder Zielmarken setzen und Luft-, Panzer- oder Artillerieunterstützung dorthin rufen, wohin du zielst. Maus zum Feld bewegen und loslassen, Rechtsklick bricht ab |
| L, N | Bei Nacht: Taschenlampe, Leuchtrakete (zwei je Einsatz, die Munitionskiste füllt auf) |
| F1 bis F8 | Sitzplatz im Fahrzeug wechseln (Kreuzer: F1 Steuer, F2 und F3 Flak) |
| V im Fahrzeug | Zwischen Außen- und Innenansicht wechseln (Mitfahrer in Boot und Hubschrauber sehen immer aus den eigenen Augen) |
| Mausrad im Fahrzeug | Kamera näher heran oder weiter weg; in der Zieloptik des Panzers Vergrößerung bis 4× |
| Tab, Esc, F11 | Rangliste, Menü, Vollbild |
| F12 (am Mac meist fn+F12) | Fehler melden, auch im Menü unter Esc |

Die Steuerung des jeweiligen Fahrzeugs steht beim Einsteigen unten rechts.

**Hilfe rufen:** Mit „Brauche Munition“ oder „Brauche Heilung“ im runden Menü (**T**) kommt ein Bot deines Teams aus der Nähe, immer nur einer und der mit dem kürzesten Weg. Der Schütze stellt dir eine Munitionskiste hin, der Sanitäter heilt dich. Eine Marke zeigt, wo er gerade ist; fällt er unterwegs, kommt der nächste. Mitspieler mit der passenden Klasse sehen deinen Ruf auch. Geht dir die Munition aus, bringt ein Schütze in der Nähe auch ungefragt eine Kiste.

**Minen:** Claymores treffen Fußsoldaten, Panzerminen nur besetzte Fahrzeuge der Gegner. Eine Panzermine nimmt zwei Drittel des Zustands, die zweite zerstört jedes Fahrzeug. Beide lassen sich aus sicherer Entfernung abschießen oder mit einer Explosion sprengen.

**Wenn das Spiel ruckelt:** Unter **Einstellungen → Grafikqualität** „Mittel“ oder „Niedrig“ wählen, auch mitten im Spiel. Das spart Schatten, Kantenglättung und Details in der Ferne.

**Mörser:** Mit **5** sieht der Scharfschütze die Gegend von oben und wählt mit der Maus den Einschlag, 20 bis 150 m entfernt. Linksklick schießt; dafür muss er stehen bleiben und freien Himmel über sich haben. Er trägt 3 Granaten, alle 30 Sekunden kommt eine dazu, Munitionskisten und Schränke füllen sie nicht auf.

**Panzer erkennen:** Ein blauer Rand heißt verbündet, ein roter feindlich. Über besetzten verbündeten Panzern steht dazu ein blaues Dreieck.

**Punkte:** Die Rangliste (**Tab**) zählt jeden Beitrag einzeln und ordnet nach der Summe.

| Beitrag | Punkte |
| --- | --- |
| Abschuss | 100 |
| Hilfe beim Abschuss (mindestens ein Viertel der Trefferpunkte) | 50 |
| Kreuzer zerstört | 500 |
| Panzer, Hubschrauber oder Flugzeug zerstört | 300 |
| Landungsboot zerstört | 200 |
| Geschütz zerstört | 150 |
| Hilfe bei einem Fahrzeug | halber Wert des Fahrzeugs |
| Je 50 geheilte Trefferpunkte bei anderen | 50 |
| Je 20 % reparierter Gegnerschaden an einem Fahrzeug | 50 |
| Wiederbelebung | 100 |
| Ziel erobert, für alle, die spürbar mitgeholfen haben | 200 |
| Ausfall | −25 |

Unter null fällt niemand. Heilen ohne Verletzte, sich selbst heilen und unbenutzte Fahrzeuge der eigenen Seite zerstören bringt nichts.

**Zerstörte Fahrzeuge** fehlen ihrem Team eine Weile: Panzer und Hubschrauber 60 Sekunden, Flugzeuge 45, Kreuzer 90, Geschütze 30, Landungsboote 20.

**Zielmarken** sehen nur du und die Verbündeten am passenden Steuer: Piloten, Panzerfahrer oder der Kapitän des Kreuzers. Sie stehen 40 Sekunden; je Art hat jeder eine. Im Menü steht, wie viele Mitspieler die Marke gerade erreicht, Bots beachten sie nicht. Der Kapitän kann mit **T** eine Marke anvisieren: Zielkarte und Türme folgen ihr auch in Fahrt, im Bogen über Hügel hinweg, und die Karte zeigt, ob der Schuss ankommt. Gefeuert wird von Hand, Rechtsklick löst die Marke.

**Am Boden** ruft jeder Mitspieler von selbst nach einem Sanitäter. Den Ruf sehen nur Sanitäter, bis er wiederbelebt ist oder neu einsteigt. Wer liegt, kann sich mit der Maus um seine Figur herum umschauen.

Am Rundenende laufen bis zu drei kurze Szenen: der weiteste Treffer, ein zerstörtes Fahrzeug und die entscheidende Eroberung. Die Leertaste überspringt eine Szene, Enter startet gleich die nächste Runde.

**Fahrzeuge** sind neutral, bis jemand einsteigt: So lange können beide Seiten sie zerstören, auch die an der eigenen Basis. Danach sind sie vor den Leuten der letzten Besatzung sicher.

## Dedicated Server

Lade unter [Releases](https://github.com/zigapeda/CoastZero/releases) das passende **CoastZero-Server**-Archiv und entpacke es. Die Serverpakete gibt es für Linux und macOS (jeweils x64 und ARM64) sowie Windows x64. Auf dem Raspberry Pi brauchst du 64-Bit-Linux. Der Server läuft eigenständig ohne Spielclient.

Öffne im entpackten Ordner ein Terminal. Das Beispiel startet eine Rotation mit zwei Karten und 32 Plätzen, halb und halb mit Bots aufgefüllt.

```sh
./coastzero-server --map coast:once,flusstal:once
```

Unter Windows in PowerShell führst du denselben Befehl mit `.\coastzero-server.exe` aus. Ohne `--map` fragt der Server im Terminal nach der Kartenrotation. Mit **Strg+C** beendest du ihn.

- **Karten.** `--map` erwartet Karten-IDs mit Komma getrennt. `front` und `back` wählen die Startseite. `once` spielt eine Richtung, `both` beide. `night` spielt bei Nacht, bisher auf Flugplatz und Bunker: `flugplatz:night`, `bunker:night`. `fog` bringt Nebel, `rain` Regen, auf jeder Karte und auch bei Nacht: `insel:fog`, `flugplatz:night:rain`. `random` würfelt das Wetter bei jedem Start der Karte neu aus. Standard ist `front:both` bei Tag und klarem Wetter. Auf Karten mit Angriff und Verteidigung heißt `front` angreifen und `back` verteidigen.
- **Nachschub und Zeit.** Beides gilt für den ganzen Server, nicht je Karte. `--supply` ist der Nachschub der Angreifer je Kopf (Standard 5), gerechnet mit der Hälfte aller Kämpfer beider Teams, mindestens mit 6. `--time` ist das Zeitlimit je Runde in Minuten (Standard 15).
- **Fehlerberichte.** Was Spieler mit F12 melden, landet als ZIP im Ordner `bugreports` im Startverzeichnis des Servers, höchstens 100 Dateien. Nach 30 Tagen löscht der laufende Server sie. `--bug-reports` wählt einen anderen Ordner. Wer selbst hostet, findet sie im Datenordner des Spiels unter `bugreports`. Im Projekt zeigt `tools/bugreport.sh DATEI.zip` zu jedem Schuss, was ihn aufhielt, und `tools/bugreport.sh --play DATEI.zip` spielt die Szene ab.
- **Datenschutz.** Der Server verarbeitet IP-Adressen und Spielernamen im Arbeitsspeicher und gibt sie nicht aus. Betreibst du ihn öffentlich, bist du dafür verantwortlich und brauchst in der Regel eine eigene Datenschutzerklärung. Mit `--privacy datenschutz.txt` zeigt der Client sie vor dem Beitritt. Die Datei ist reiner Text in UTF-8, höchstens 32 KiB. Änderungen gelten nach einem Neustart des Servers.
- **Verbindung.** Gib eingehenden UDP-Verkehr für Port 47800 in der Server-Firewall frei. Die Gäste treten über die LAN-Liste oder die im Terminal ausgegebene Verbindungsadresse bei. Bei einem abweichenden `--port` geben sie den Port beim Direktbeitritt mit an oder stellen den LAN-Suchport darauf ein.
- **Plätze und Bots.** `--players 32` setzt die Plätze für Menschen und Bots zusammen (2 bis 64), `--bots off` schaltet die Bots ab, und `--ratio 1:3` teilt sie auf Team 1 und Team 2 auf (Standard 1:1). `--ratio 0:1` heißt alle Menschen gemeinsam gegen Bots. Ist niemand da, braucht der Server kaum Rechenzeit.
- **Einstellungen.** `--difficulty` geht von `0` bis `5`: `0` Dummys (Bots bleiben auf ihren Posten, kein Schaden), `1` Übung (volle Bot-KI, kein Schaden), `2` Einfach, `3` Normal (Standard), `4` Schwer und `5` Extrem. `--help` listet alle Karten-IDs und Optionen.
- **Verbindungsabbruch.** Reißt eine Verbindung ab, bleibt der Platz eine Minute lang reserviert, höchstens bis zum Rundenende. Das Spiel verbindet sich von selbst neu; Klasse und Punkte bleiben erhalten.
- **Passwörter.** `--password` verlangt ein Passwort zum Beitreten, `--admin-password` schaltet die Serververwaltung im Client frei. Damit sie nicht in der Prozessliste stehen, kannst du sie stattdessen als `COASTZERO_PASSWORD` und `COASTZERO_ADMIN_PASSWORD` in die Umgebung setzen. Übertragen werden sie nie, nur ein einmaliger Nachweis (HMAC-SHA256). Wer im Netz mitliest, kann kurze Passwörter damit trotzdem durchprobieren, nimm also lange und keine, die du anderswo benutzt.
- **Updates.** Lade das neue Server-Archiv separat herunter und starte daraus dieselbe Version, die die Gäste verwenden.

## Lizenz

© 2026 Coast Zero contributors. Code, Karten und Modelle stehen unter der [GNU GPL Version 3](LICENSE). Die Soundeffekte entstanden mit MOSS-SoundEffect v2.0 (Apache 2.0), der Flugzeugmotor ist berechnet (`tools/soundmodell/flugmotor.py`); für die Titelmusik gelten die Bedingungen von Suno.

Die Client-Pakete enthalten die MIT-Lizenz von Godot, Hinweise zu Drittkomponenten und die Namensnennung für das Godot-Symbol (CC BY 4.0). Die Hinweise sind im Hauptmenü unter **Einstellungen → Lizenzen** und im Quellbaum verfügbar. Den Server-Binärdateien liegen die Lizenzhinweise der Rust-Standardbibliothek bei. [Lizenzhinweise des Clients](client/licenses/NOTICE.txt)
