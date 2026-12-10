import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gwent_counter/nfc.dart';
import 'package:nfc_manager/ndef_record.dart';

void main() {
  NdefMessage roundTrip(Map<String, dynamic> a) => NdefMessage.decode(CardTags.encode(a).encode());

  test('a unit card survives the trip through a tag', () {
    final a = {'type': 'add', 'side': 1, 'from': 1, 'row': 'siege', 'str': 6, 'ab': 'medic', 'hero': false, 'name': ''};
    final back = CardTags.decode(roundTrip(a))!;
    expect(back, {'type': 'add', 'ab': 'medic', 'hero': false, 'name': '', 'row': 'siege', 'str': 6});
  });

  test('special cards keep their type', () {
    expect(CardTags.decode(roundTrip({'type': 'weather', 'k': 'melee'})), {'type': 'weather', 'k': 'melee'});
    expect(CardTags.decode(roundTrip({'type': 'horn'})), {'type': 'horn'});
  });

  test('a long card still fits an NTAG213 (137 bytes of NDEF)', () {
    final a = {
      'type': 'add',
      'row': 'ranged',
      'str': 15,
      'ab': 'berserker',
      'hero': true,
      'name': 'Hjalmar an Craite',
      'ts': 14,
      'ta': 'morale',
    };
    expect(CardTags.encode(a).byteLength, lessThanOrEqualTo(137));
  });

  test('tags from other apps are ignored', () {
    final other = NdefMessage(records: [NdefRecord(typeNameFormat: TypeNameFormat.wellKnown, type: Uint8List.fromList([0x55]), identifier: Uint8List(0), payload: Uint8List.fromList([4, ...'example.com'.codeUnits]))]);
    expect(CardTags.decode(other), isNull);
  });
}
