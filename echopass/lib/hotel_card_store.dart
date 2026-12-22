import 'dart:convert';
import 'dart:io';

import 'package:echo_ui/port.dart';
import 'package:path_provider/path_provider.dart';

class LocalHotelCards implements HotelCardStore {
  Future<File> _file() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}/hotel_card.json');
  }

  @override
  Future<HotelCard?> read() async {
    final file = await _file();
    if (!await file.exists()) return null;
    final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return (name: data['name'] as String, address: data['address'] as String);
  }

  @override
  Future<void> save(HotelCard card) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.part');
    try {
      await temporary.writeAsString(
        jsonEncode({'name': card.name, 'address': card.address}),
        flush: true,
      );
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
}
