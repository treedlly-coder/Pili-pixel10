import 'package:hive_ce/hive.dart';

/// Read old filter records long enough to migrate the Hive box. No regular
/// expressions are compiled and no user rules are kept in memory.
final class LegacyFilterRecord {
  const LegacyFilterRecord();
}

final class LegacyFilterAdapter extends TypeAdapter<LegacyFilterRecord> {
  @override
  final int typeId = 12;

  @override
  LegacyFilterRecord read(BinaryReader reader) {
    for (var i = 0; i < 3; ++i) {
      reader.readStringList();
    }
    return const LegacyFilterRecord();
  }

  @override
  void write(BinaryWriter writer, LegacyFilterRecord obj) {
    for (var i = 0; i < 3; ++i) {
      writer.writeStringList(const <String>[]);
    }
  }
}
