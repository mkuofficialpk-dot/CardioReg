import 'package:flutter_test/flutter_test.dart';
import 'package:cardioreg/data/backup_codec.dart';

void main() {
  final snap = <String, Object?>{
    'app': 'CardioReg',
    'version': 1,
    'cases': [
      {'id': 'a1', 'data': {'mrn': 'TEST-0001', 'name': 'Test Patient Aslam', 'age': 62}},
    ],
  };

  test('backup opens with the right password and gives back the same data', () async {
    final bytes = await BackupCodec.encode(snap, 'correct horse 42');
    final back = await BackupCodec.decode(bytes, 'correct horse 42');
    expect((back['cases'] as List).first['data']['name'], 'Test Patient Aslam');
  });

  test('wrong password is refused', () async {
    final bytes = await BackupCodec.encode(snap, 'correct horse 42');
    expect(() => BackupCodec.decode(bytes, 'wrong password'), throwsA(isA<BackupError>()));
  });

  test('a changed byte is detected', () async {
    final bytes = await BackupCodec.encode(snap, 'pw-12345678');
    bytes[40] ^= 0xFF;
    expect(() => BackupCodec.decode(bytes, 'pw-12345678'), throwsA(isA<BackupError>()));
  });

  test('patient names are not readable inside the file', () async {
    final bytes = await BackupCodec.encode(snap, 'pw-12345678');
    expect(String.fromCharCodes(bytes).contains('Aslam'), isFalse);
  });

  test('other files are refused', () {
    expect(() => BackupCodec.decode([1, 2, 3, 4, 5, 6], 'x'), throwsA(isA<BackupError>()));
  });
}
