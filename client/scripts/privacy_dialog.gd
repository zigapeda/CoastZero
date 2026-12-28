extends AcceptDialog
## Datenschutzhinweise im Hauptmenü. Ändert sich, was das Spiel speichert oder sendet, muss auch dieser Text mit.

const TEXT := """Coast Zero braucht kein Konto und enthält keine Werbung und keine Nutzungsstatistik. Die Entwickler erhalten vom Spiel keine Daten. Hier steht, was es speichert und wohin es etwas sendet.

[b]Auf deinem Gerät[/b]
Das Spiel speichert deinen Spielernamen, deine Einstellungen und die zuletzt eingegebene Serveradresse. Merkst du dir ein Passwort, liegt statt des Passworts ein daraus berechnetes Siegel zusammen mit der Serveradresse in einer Datei. „Gemerkte Passwörter löschen“ in den Einstellungen des Hauptmenüs entfernt diese Datei. Hast du die Datenschutzerklärung eines Servers gelesen, merkt sich das Spiel deren Prüfsumme ohne die Serveradresse. Technische Protokolle der Spiel-Engine bleiben ebenfalls auf deinem Gerät. Alles liegt in diesem Ordner, den du jederzeit löschen kannst:
%s

[b]Im lokalen Netz[/b]
Solange das Hauptmenü offen ist, fragt das Spiel im lokalen Netz nach Servern. Dein Name wird dabei nicht gesendet, deine IP-Adresse ist im Netz aber sichtbar.

[b]Auf dem Server, dem du beitrittst[/b]
Hat der Betreiber eine eigene Datenschutzerklärung hinterlegt, zeigt das Spiel sie vor dem ersten Beitritt und nach jeder Änderung. Bis dahin kennt der Server nur deine IP-Adresse. Trittst du bei, erhält er auch deinen Spielernamen und deine Eingaben im Spiel. Er braucht diese Daten, um das Spiel zu übertragen. Deinen Namen sehen alle Mitspieler, du kannst einen beliebigen wählen. Name und IP-Adresse hält der Server nur im Arbeitsspeicher und schreibt sie nicht in seine Ausgabe. Sperrt ein Admin deine IP-Adresse, bleibt sie gespeichert, bis die Sperre aufgehoben wird oder der Server endet.

[b]Feedback zum Spiel (F12)[/b]
Ein Bericht entsteht nur, wenn du ihn abschickst. Er geht an den Server, auf dem du spielst, und enthält deine Beschreibung, eine Aufzeichnung der letzten höchstens fünf Minuten, Uhrzeit, Spielernummer, Team, Karte, Spielversion, Betriebssystem, Grafikkarte und Messwerte. Spielernamen, IP-Adressen und Bilder sind nicht dabei. Namen von Mitspielern in deiner Beschreibung ersetzt das Spiel durch Nummern; andere persönliche Angaben erkennt es nicht, schreib also keine hinein. Der Server löscht Berichte nach 30 Tagen, solange er läuft. Nimmt er einen Bericht nicht an, bleibt die Datei auf deinem Gerät, bis du sie löschst.

Ein Serverbetreiber kann Berichte mit einem KI-Assistenten auswerten. Frage den Betreiber, wenn du wissen möchtest, welche Auswertung er für seinen Server eingerichtet hat.

[b]Updates[/b]
Suchst du nach Updates, fragt das Spiel bei GitHub nach und lädt neue Versionen von dort. GitHub erfährt dabei deine IP-Adresse. Von selbst geschieht das nur, wenn du die Suche beim Start eingeschaltet hast. Es gilt die Datenschutzerklärung von GitHub.

[b]Wer verantwortlich ist[/b]
Für einen Server ist verantwortlich, wer ihn betreibt. Diese Hinweise beschreiben die unveränderte Software. Ein Betreiber kann sie anpassen oder zusätzlich Daten erfassen, etwa im Netzwerk. Wende dich mit Fragen oder Löschwünschen an ihn."""


func _ready() -> void:
	title = "Datenschutz"
	ok_button_text = "Schließen"
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.selection_enabled = true
	text.text = TEXT % OS.get_user_data_dir().replace("[", "[lb]")
	add_child(text)
