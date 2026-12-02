# Linux- und Windows-Exporte erstellen

Diese Anleitung beschreibt reproduzierbare **Linux-x86_64-** und **Windows-x86_64-Release-Exporte** für den Rush-Protocol-Prototyp. Sie erklärt das Projekt nicht für releasefertig. Solange die Lizenzentscheidung in [Issue #44](https://github.com/Mr1Err0r1/rush_protocol/issues/44) offen ist, dürfen keine Spiel-Binaries veröffentlicht oder weitergegeben werden.

## Voraussetzungen

- Godot **4.7.2.stable** (die exakte Projekt-/CI-Version).
- Die dazu passenden **Godot-4.7.2.stable-Exportvorlagen**. Verwende das offizielle [Godot-4.7.2-Archiv](https://godotengine.org/download/archive/4.7.2-stable/) und lade dort die Exportvorlagen herunter. Vorlagen anderer Godot-Versionen dürfen nicht gemischt werden.
- Ein Linux-x86_64-System kann beide Ziele erstellen. Unter Windows funktionieren die Befehle in PowerShell, wenn Godot im `PATH` liegt; alternativ kann über den Godot-Editor exportiert werden.

## Exportvorlagen installieren

Im Godot-Editor **Editor → Exportvorlagen verwalten → Herunterladen und installieren** für 4.7.2.stable wählen. Alternativ das offizielle `.tpz`-Archiv herunterladen und über **Editor → Exportvorlagen verwalten → Aus Datei installieren** auswählen. Prüfe, dass der Editor Vorlagen für genau diese Engine-Version meldet.

## Export mit einem Befehl

Unter Linux im Repository-Hauptverzeichnis:

```sh
GODOT_BIN=godot bash scripts/release/export-linux-windows.sh
```

`GODOT_BIN` kann auf den absoluten Pfad zur Godot-Datei gesetzt werden. Das Skript prüft die Engine-Version, importiert das Projekt headless im Editor und exportiert beide Release-Presets. Die von Git ignorierten Ergebnisse liegen hier:

- Linux-Paket: `.export/linux/Rush_Protocol.x86_64` **und** `.export/linux/Rush_Protocol.pck`
- Windows-Paket: `.export/windows/Rush_Protocol.exe` **und** `.export/windows/Rush_Protocol.pck`

Beim Kopieren oder Packen muss jede ausführbare Datei neben ihrer passenden `.pck`-Datei bleiben; die PCK enthält die Spielressourcen. Das Linux-Preset zielt auf x86_64. Ein headless Start erfordert daher einen Linux-x86_64-Rechner (oder einen geeigneten Emulator).

Unter Windows PowerShell können die Schritte einzeln ausgeführt werden (die Ausgabeordner müssen existieren):

```powershell
New-Item -ItemType Directory -Force .export/linux, .export/windows | Out-Null
godot --headless --editor --path . --quit
godot --headless --path . --export-release "Linux/X11" ".export/linux/Rush_Protocol.x86_64"
godot --headless --path . --export-release "Windows Desktop" ".export/windows/Rush_Protocol.exe"
```

Die Presets befinden sich in `export_presets.cfg`. Sie verwenden x86_64-Releasevorlagen und binden Projektressourcen ein. Die Pfade sind relativ zum Repository; generierte Dateien unter `.export/` werden absichtlich nicht committet.

## Dateien prüfen

Unter Linux sicherstellen, dass alle vier Paketdateien nicht leer sind und die Binärdateien die erwarteten Formate haben:

```sh
test -s .export/linux/Rush_Protocol.x86_64 && test -s .export/linux/Rush_Protocol.pck
test -s .export/windows/Rush_Protocol.exe && test -s .export/windows/Rush_Protocol.pck
file .export/linux/Rush_Protocol.x86_64 .export/windows/Rush_Protocol.exe
```

Auf einem Linux-x86_64-Rechner den Linux-Build als einfache Paket-Smoke-Prüfung headless starten (die passende PCK muss danebenliegen):

```sh
.export/linux/Rush_Protocol.x86_64 --headless --quit
```

Ein erfolgreicher Export und headless Start ersetzen weder interaktive Spieltests noch Grafik-/Audio-QA oder einen nativen Windows-Test. Windows-Builds müssen vor einer eventuellen Weitergabe unter Windows gestartet werden. Regressionstests und Szenen-Smoke-Tests stehen in der [Haupt-README](../README.md).

## Hinweise zur Reproduzierbarkeit

Godot und Exportvorlagen müssen exakt dieselbe Version haben. Verwende die committeten Presets und das Skript aus einem sauberen Git-Checkout. Das macht die Schritte wiederholbar, garantiert aber keine byte-identischen Binärdateien zwischen Betriebssystemen, Engine-Builds oder Umgebungen. Bei einem genehmigten Testpaket sollten Git-Commit, Godot-Version, Plattform und SHA-256-Prüfsummen festgehalten werden. Ein Testartefakt ist keine öffentliche Release-Version; Issue #44 und Release-QA müssen vorher abgeschlossen sein.
