import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:erfassung_format/erfassung_format.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'kamera.dart';
import 'stand.dart';
import 'zuschnitt.dart';

/// Das Ergebnis als Datei: was darin steht, die Bytes zum Speichern und
/// wie viele Fotos fehlen, weil ihr Bild nicht mehr auf dem Handy liegt.
typedef ErgebnisDatei = ({
  ErfassungsErgebnis ergebnis,
  Uint8List bytes,
  int fotosFehlen,

  /// Verschlüsselt mit dem Schlüssel aus dem Paket — nur der Planer, der
  /// das Paket geschrieben hat, kann es öffnen.
  bool geschuetzt,
});

/// Der Stand der Erfassung für die Oberfläche: Jede Änderung wird sofort
/// im Ordner der App gespeichert — die App darf jederzeit zugehen. Die
/// Fotos liegen als einzelne Dateien im Ordner `fotos` daneben.
class ErfassungsModell extends ChangeNotifier {
  ErfassungsModell({
    File? datei,
    Erfassungsstand? stand,
    Directory? fotoOrdner,
    Kamera? kamera,
    Random? zufall,
  })  : _datei = datei,
        _stand = stand ?? Erfassungsstand(),
        _fotoOrdner = fotoOrdner,
        _kamera = kamera,
        _zufall = zufall ?? Random.secure();

  final File? _datei;
  final Directory? _fotoOrdner;
  final Kamera? _kamera;
  final Random _zufall;
  Erfassungsstand _stand;

  Erfassungsstand get stand => _stand;

  /// Was beim Speichern zuletzt schiefging — null: alles gut.
  String? speicherFehler;

  /// Ein Satz, den die Startseite einmal zeigt — etwa nach einem Foto,
  /// während dessen Aufnahme Android die App geschlossen hatte.
  String? meldung;

  /// Lädt den gespeicherten Stand aus dem Ordner der App.
  static Future<ErfassungsModell> laden() async {
    try {
      final ordner = await getApplicationDocumentsDirectory();
      final datei = File('${ordner.path}/erfassung_stand.json');
      final text = datei.existsSync() ? await datei.readAsString() : null;
      final modell = ErfassungsModell(
        datei: datei,
        stand: Erfassungsstand.ausText(text),
        fotoOrdner: Directory('${ordner.path}/fotos'),
        kamera: GeraeteKamera(),
      );
      await modell.fotosAufraeumen();
      return modell;
    } catch (e) {
      return ErfassungsModell()
        ..speicherFehler = 'Der Speicher der App ist nicht erreichbar: $e';
    }
  }

  /// Nach jeder Änderung: speichern und die Oberfläche neu zeichnen.
  Future<void> _geaendert() async {
    notifyListeners();
    final datei = _datei;
    if (datei == null) return;
    try {
      // Erst daneben schreiben, dann umbenennen — so bleibt bei einem
      // Abbruch der alte Stand heil.
      final neu = File('${datei.path}.neu');
      await neu.writeAsString(_stand.alsText(), flush: true);
      await neu.rename(datei.path);
      if (speicherFehler != null) {
        speicherFehler = null;
        notifyListeners();
      }
    } catch (e) {
      speicherFehler = 'Der Stand ließ sich nicht speichern: $e';
      notifyListeners();
    }
  }

  /// Ob [paket] das geöffnete ist.
  bool istGeoeffnet(ErfassungsPaket paket) => _stand.paket?.id == paket.id;

  Future<void> paketOeffnen(ErfassungsPaket paket) async {
    if (!_stand.paketOeffnen(paket)) return;
    await _geaendert();
    await _fotoDateienAbgleichen();
  }

  Future<void> kuerzelSetzen(String kuerzel) async {
    _stand.kuerzel = kuerzel.trim();
    await _geaendert();
  }

  Future<void> mailAnSetzen(String adresse) async {
    _stand.mailAn = adresse.trim();
    await _geaendert();
  }

  Future<void> produktionErfassen(ErfassteProduktion e) async {
    _stand.produktionErfassen(e);
    await _geaendert();
  }

  /// Speichert eine begonnene Erfassung zwischen — siehe
  /// [ProduktionsEntwurf].
  Future<void> entwurfMerken(ProduktionsEntwurf e) async {
    if (_stand.entwurfMerken(e)) await _geaendert();
  }

  Future<void> entwurfLoeschen(String produktionId) async {
    if (_stand.entwurfLoeschen(produktionId)) await _geaendert();
  }

  /// Startet eine Produktion mit der Uhrzeit des Handys — siehe
  /// [Erfassungsstand.produktionStarten].
  Future<void> produktionStarten({
    required String produktionId,
    required String artikelId,
    required String artikel,
  }) async {
    final neu = _stand.produktionStarten(
      produktionId: produktionId,
      artikelId: artikelId,
      artikel: artikel,
      jetzt: DateTime.now(),
    );
    if (neu) await _geaendert();
  }

  /// Merkt den Artikel als zuletzt geöffnet.
  Future<void> artikelGeoeffnet(String artikelId) async {
    if (_stand.artikelGeoeffnet(artikelId)) await _geaendert();
  }

  Future<void> produktionLoeschen(String produktionId) async {
    _stand.produktionLoeschen(produktionId);
    await _geaendert();
  }

  Future<void> wertSetzen({
    required PaketArtikel artikel,
    required PaketSchritt schritt,
    required PaketFeld feld,
    required String? neu,
  }) async {
    _stand.wertSetzen(
      artikel: artikel,
      schritt: schritt,
      feld: feld,
      neu: neu,
      jetzt: DateTime.now(),
    );
    await _geaendert();
  }

  /// Holt [maschine] in die Kette von [artikel] — hinter [nachSchrittId],
  /// ohne ganz nach vorn. Gibt die ID des neuen Schritts zurück.
  Future<String> maschineHinzu({
    required PaketArtikel artikel,
    required PaketMaschine maschine,
    required String? nachSchrittId,
  }) async {
    final jetzt = DateTime.now();
    final id = neueSchrittId(jetzt, _zufall.nextInt(1 << 32));
    _stand.maschineHinzu(
      id: id,
      artikel: artikel,
      maschine: maschine,
      nachSchrittId: nachSchrittId,
      jetzt: jetzt,
    );
    await _geaendert();
    return id;
  }

  Future<void> schrittEntfernen({
    required PaketArtikel artikel,
    required PaketSchritt schritt,
  }) async {
    _stand.schrittEntfernen(
      artikel: artikel,
      schritt: schritt,
      jetzt: DateTime.now(),
    );
    await _geaendert();
  }

  Future<void> schrittBehalten(String schrittId) async {
    if (_stand.schrittBehalten(schrittId)) await _geaendert();
  }

  /// Merkt, dass das Ergebnis als Datei gespeichert ist.
  Future<void> ergebnisGespeichert(DateTime am) async {
    _stand.gespeichertAm = am;
    await _geaendert();
  }

  /// Verwirft Paket und Erfasstes — Kürzel und E-Mail-Adresse bleiben.
  Future<void> leeren() async {
    _stand = Erfassungsstand(kuerzel: _stand.kuerzel, mailAn: _stand.mailAn);
    await _geaendert();
    await _fotoDateienAbgleichen();
  }

  // ── Fotos ───────────────────────────────────────────────────────────

  /// Die Datei mit dem Bild des Fotos [id] — null ohne Speicher.
  File? fotoDatei(String id) {
    final ordner = _fotoOrdner;
    return ordner == null ? null : File('${ordner.path}/$id.jpg');
  }

  /// Öffnet die Kamera und hält das Foto fest: mit [artikelId] als Foto
  /// aus der Produktion dieses Artikels, ohne als Musterfoto mit
  /// [bezeichnung]. Gibt zurück, ob ein Foto dazugekommen ist — false,
  /// wenn an der Kamera abgebrochen wurde. Wirft einen [FotoFehler], wenn
  /// es nicht geht.
  ///
  /// [nachAufnahme] bekommt den Pfad des Bilds, bevor es abgelegt wird —
  /// etwa zum Zuschneiden — und gibt den Pfad des Bilds zurück, das bleibt;
  /// null: verwerfen.
  Future<bool> fotoAufnehmen({
    String? artikelId,
    String? artikel,
    String? produktionId,
    String? bezeichnung,
    Future<String?> Function(String pfad)? nachAufnahme,
  }) async {
    final kamera = _kamera;
    if (kamera == null || _fotoOrdner == null) {
      throw const FotoFehler('Der Speicher der App ist nicht erreichbar.');
    }
    final jetzt = DateTime.now();
    final foto = _stand.fotoAnlegen(
      id: neueFotoId(jetzt, _zufall.nextInt(1 << 32)),
      jetzt: jetzt,
      artikelId: artikelId,
      artikel: artikel,
      produktionId: produktionId,
      bezeichnung: bezeichnung,
    );
    // Vor der Kamera merken, wozu das Bild gehört: Schließt Android die
    // App, solange die Kamera vorn ist, findet der nächste Start es so
    // wieder (fotosAufraeumen).
    _stand.fotoWartend = foto;
    await _geaendert();
    String? pfad;
    try {
      pfad = await kamera.aufnehmen();
    } catch (_) {
      _stand.fotoWartend = null;
      await _geaendert();
      rethrow;
    }
    if (pfad != null && nachAufnahme != null) pfad = await nachAufnahme(pfad);
    return _fotoAblegen(foto, pfad);
  }

  /// Schneidet das Bild des Fotos [id] nach [zuschnitt] zu und ersetzt es.
  /// Wirft einen [FotoFehler], wenn es nicht geht.
  Future<void> fotoZuschneiden(String id, Zuschnitt zuschnitt) async {
    final foto = _stand.fotos[id];
    final datei = fotoDatei(id);
    if (foto == null || datei == null || zuschnitt.unveraendert) return;
    final neu = File('${datei.path}.neu');
    try {
      await bildZuschneiden(datei.path, neu.path, zuschnitt);
      await neu.rename(datei.path);
    } on FileSystemException catch (e) {
      throw FotoFehler('Das Foto ließ sich nicht speichern: ${e.message}');
    } on FormatException catch (e) {
      throw FotoFehler(e.message);
    }
    _stand.fotoHinzu(foto, groesse: await datei.length());
    await _geaendert();
  }

  /// Legt das Bild unter [pfad] als Datei des Fotos ab.
  Future<bool> _fotoAblegen(ErfasstesFoto foto, String? pfad) async {
    _stand.fotoWartend = null;
    if (pfad == null) {
      await _geaendert();
      return false;
    }
    try {
      final quelle = File(pfad);
      final ziel = fotoDatei(foto.id)!;
      await ziel.parent.create(recursive: true);
      await quelle.copy(ziel.path);
      _stand.fotoHinzu(foto, groesse: await ziel.length());
      try {
        // Die Kopie der Kamera im Zwischenspeicher braucht niemand mehr.
        await quelle.delete();
      } on FileSystemException {
        // Android räumt den Zwischenspeicher selbst auf.
      }
      return true;
    } on FileSystemException catch (e) {
      throw FotoFehler('Das Foto ließ sich nicht speichern: ${e.message}');
    } finally {
      await _geaendert();
    }
  }

  Future<void> fotoLoeschen(String id) async {
    _stand.fotoLoeschen(id);
    await _geaendert();
    try {
      final datei = fotoDatei(id);
      if (datei != null && await datei.exists()) await datei.delete();
    } on FileSystemException {
      // Bleibt liegen — der nächste Start räumt auf.
    }
  }

  /// Beim Start: Holt ein Foto nach, während dessen Aufnahme Android die
  /// App geschlossen hat, und löscht Bilder, die zu keinem Foto gehören.
  Future<void> fotosAufraeumen() async {
    final wartend = _stand.fotoWartend;
    if (wartend != null) {
      try {
        final pfad = await _kamera?.verlorenes();
        if (await _fotoAblegen(wartend, pfad)) {
          meldung = 'Das Foto von eben ist gespeichert.';
        }
      } catch (_) {
        _stand.fotoWartend = null;
        await _geaendert();
      }
    }
    await _fotoDateienAbgleichen();
  }

  /// Löscht die Bilder im Foto-Ordner, die zu keinem Foto des Stands
  /// gehören.
  Future<void> _fotoDateienAbgleichen() async {
    final ordner = _fotoOrdner;
    try {
      if (ordner == null || !await ordner.exists()) return;
      final behalten = {
        for (final id in _stand.fotos.keys) fotoDatei(id)!.path,
      };
      await for (final e in ordner.list()) {
        if (e is File && !behalten.contains(e.path)) await e.delete();
      }
    } on FileSystemException {
      // Beim nächsten Mal.
    }
  }

  /// Das Ergebnis für den Planer samt der Bilder der Fotos — null ohne
  /// Paket.
  Future<ErgebnisDatei?> ergebnisDatei(DateTime jetzt) async {
    final bilder = <String, Uint8List>{};
    for (final id in _stand.fotos.keys) {
      try {
        final datei = fotoDatei(id);
        if (datei != null && await datei.exists()) {
          bilder[id] = await datei.readAsBytes();
        }
      } on FileSystemException {
        // Zählt unten als fehlend.
      }
    }
    final ergebnis = _stand.ergebnis(jetzt, bilder: bilder);
    if (ergebnis == null) return null;
    final schluessel = _stand.paket?.ergebnisSchluesselBytes;
    return (
      ergebnis: ergebnis,
      // Mit Fotos sind das schnell einige Megabyte — verschlüsselt wird
      // im Hintergrund, damit die Oberfläche nicht steht.
      bytes: schluessel == null
          ? utf8.encode(ergebnis.alsText())
          : await compute(_schuetzen, (ergebnis, schluessel)),
      fotosFehlen: _stand.fotos.length - bilder.length,
      geschuetzt: schluessel != null,
    );
  }
}

/// Das Ergebnis verschlüsselt als Bytes der Datei.
Uint8List _schuetzen((ErfassungsErgebnis, Uint8List) a) =>
    utf8.encode(ergebnisGeschuetzt(a.$1, a.$2));

/// Liest ein Paket aus den Bytes einer Datei — oder wirft einen
/// [FormatFehler] mit dem Grund.
ErfassungsPaket paketAusBytes(List<int> bytes) =>
    ErfassungsPaket.ausText(utf8.decode(bytes, allowMalformed: true));

/// Die Datei, mit der die App über „Öffnen mit" gestartet wurde.
class GeoeffneteDatei {
  GeoeffneteDatei._();

  static const _kanal = MethodChannel('planer_erfassung/datei');

  /// Der Text der Datei, die auf das Öffnen wartet — null: keine.
  static Future<String?> holen() async {
    try {
      return await _kanal.invokeMethod<String>('geoeffneteDatei');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Ruft [beiDatei], wenn bei laufender App eine Datei geöffnet wird.
  static void lauschen(VoidCallback beiDatei) {
    _kanal.setMethodCallHandler((aufruf) async {
      if (aufruf.method == 'dateiGeoeffnet') beiDatei();
    });
  }
}

/// Wie das Öffnen der E-Mail-App ausging.
enum MailErgebnis {
  /// Die E-Mail-App ist offen — ob die Nachricht rausgeht, weiß nur sie.
  geoeffnet,

  /// Auf dem Handy gibt es keine E-Mail-App.
  keineApp,

  /// Etwas anderes ging schief.
  fehler,
}

/// Öffnet die E-Mail-App des Handys mit fertiger Nachricht: Empfänger,
/// Betreff, Text und die Ergebnis-Datei als Anhang. Abgeschickt wird
/// dort — die App selbst braucht dafür kein Netz.
class MailVersand {
  MailVersand._();

  static const _kanal = MethodChannel('planer_erfassung/datei');

  /// Legt [bytes] als [dateiname] in den Zwischenspeicher der App und
  /// öffnet damit die E-Mail-App.
  static Future<MailErgebnis> senden({
    required String an,
    required String betreff,
    required String text,
    required String dateiname,
    required List<int> bytes,
  }) async {
    try {
      // Nur in diesem Ordner gibt Android die Datei an die E-Mail-App
      // weiter (res/xml/dateien.xml). Alte Anhänge räumen wir weg.
      final ordner = Directory('${(await getTemporaryDirectory()).path}'
          '/ergebnis');
      if (await ordner.exists()) await ordner.delete(recursive: true);
      await ordner.create(recursive: true);
      final datei = File('${ordner.path}/$dateiname');
      await datei.writeAsBytes(bytes, flush: true);
      final antwort = await _kanal.invokeMethod<String>('perMail', {
        'pfad': datei.path,
        'an': an,
        'betreff': betreff,
        'text': text,
      });
      return switch (antwort) {
        'ok' => MailErgebnis.geoeffnet,
        'keineApp' => MailErgebnis.keineApp,
        _ => MailErgebnis.fehler,
      };
    } on PlatformException {
      return MailErgebnis.fehler;
    } on MissingPluginException {
      return MailErgebnis.fehler;
    } on FileSystemException {
      return MailErgebnis.fehler;
    }
  }
}

/// Ob [adresse] wie eine E-Mail-Adresse aussieht — mehr prüft erst der
/// Versand.
bool istMailAdresse(String adresse) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(adresse.trim());
