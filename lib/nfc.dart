// Card tags: NFC stickers on physical cards that hold the card's data, so a
// card is added by holding it to the phone. Android only.
//
// A tag stores one NDEF record of type application/x-gwent-card whose
// payload is a small JSON object: the same action the add-card panel builds
// ({"type":"add","str":6,"ab":"medic","row":"siege",...} or
// {"type":"weather","k":"melee"}, ...), without the side it is played on.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/ndef_record.dart';
import 'package:nfc_manager/nfc_manager_android.dart';

class CardTags {
  static const mime = 'application/x-gwent-card';

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Future<bool> enabled() async {
    if (!supported) return false;
    try {
      return await NfcManager.instance.checkAvailability() == NfcAvailability.enabled;
    } catch (_) {
      return false;
    }
  }

  /// The part of an action worth storing on a card: everything except where
  /// and by whom it is played, and one-off extras.
  /// Defaults are left out to fit small tags (NTAG213 holds ~137 bytes).
  static Map<String, dynamic> forTag(Map<String, dynamic> a) => {
        for (final e in a.entries)
          if (!const {'side', 'from', 'id', 'extra', 'count'}.contains(e.key) &&
              e.value != null &&
              e.value != '' &&
              e.value != false &&
              !(e.key == 'ab' && e.value == 'none') &&
              !(e.key == 'type' && e.value == 'add'))
            e.key: e.value,
      };

  static NdefMessage encode(Map<String, dynamic> card) => NdefMessage(records: [
        NdefRecord(
          typeNameFormat: TypeNameFormat.media,
          type: Uint8List.fromList(utf8.encode(mime)),
          identifier: Uint8List(0),
          payload: Uint8List.fromList(utf8.encode(jsonEncode(forTag(card)))),
        ),
      ]);

  static Map<String, dynamic>? decode(NdefMessage? m) {
    for (final r in m?.records ?? const <NdefRecord>[]) {
      if (r.typeNameFormat != TypeNameFormat.media || utf8.decode(r.type, allowMalformed: true) != mime) continue;
      try {
        final j = jsonDecode(utf8.decode(r.payload)) as Map<String, dynamic>;
        // Fill in what forTag left out.
        final type = (j['type'] ?? 'add') as String;
        return {
          'type': type,
          if (type == 'add') ...{'ab': 'none', 'hero': false, 'name': ''},
          ...j,
        };
      } catch (_) {}
    }
    return null;
  }

  static String _id(NfcTag tag) =>
      (NfcTagAndroid.from(tag)?.id ?? Uint8List(0)).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static String? _lastId;
  static DateTime _lastAt = DateTime(0);

  /// Reads tags until [stop]. [onCard] gets the stored card, or null for a
  /// tag without one (blank or written by something else). The same tag is
  /// ignored for a few seconds, so resting a card on the phone adds it once.
  static Future<void> listen(void Function(Map<String, dynamic>? card) onCard) async {
    if (!await enabled()) return;
    try {
      await NfcManager.instance.startSession(
        pollingOptions: {NfcPollingOption.iso14443},
        onDiscovered: (tag) async {
          final id = _id(tag);
          final now = DateTime.now();
          if (id == _lastId && now.difference(_lastAt) < const Duration(seconds: 3)) {
            _lastAt = now;
            return;
          }
          _lastId = id;
          _lastAt = now;
          final ndef = NdefAndroid.from(tag);
          NdefMessage? msg;
          try {
            msg = ndef?.cachedNdefMessage ?? await ndef?.getNdefMessage();
          } catch (_) {}
          onCard(decode(msg));
        },
      );
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      await NfcManager.instance.stopSession();
    } catch (_) {}
  }

  /// Writes [card] to the next tag held to the phone. Returns null when it
  /// worked, otherwise an i18n key with the reason.
  static Future<String?> write(Map<String, dynamic> card) async {
    if (!await enabled()) return 'nfcOff';
    final done = _pending = Completer<String?>();
    final msg = encode(card);
    try {
      await NfcManager.instance.startSession(
        pollingOptions: {NfcPollingOption.iso14443},
        onDiscovered: (tag) async {
          if (done.isCompleted) return;
          String? err;
          try {
            final ndef = NdefAndroid.from(tag);
            if (ndef != null) {
              if (!ndef.isWritable) {
                err = 'nfcReadOnly';
              } else if (msg.byteLength > ndef.maxSize) {
                err = 'nfcTooBig';
              } else {
                await ndef.writeNdefMessage(msg);
              }
            } else {
              // A brand-new tag that was never formatted.
              final f = NdefFormatableAndroid.from(tag);
              if (f == null) {
                err = 'nfcUnsupported';
              } else {
                await f.format(msg);
              }
            }
          } catch (_) {
            err = 'nfcWriteFail';
          }
          if (!done.isCompleted) done.complete(err);
        },
      );
    } catch (_) {
      return 'nfcOff';
    }
    final r = await done.future;
    await stop();
    return r;
  }

  static Completer<String?>? _pending;

  /// Gives up a pending [write]; it returns 'nfcCancelled'.
  static Future<void> cancelWrite() async {
    final p = _pending;
    if (p != null && !p.isCompleted) p.complete('nfcCancelled');
    await stop();
  }
}
