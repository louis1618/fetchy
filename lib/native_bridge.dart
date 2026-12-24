import 'package:flutter/services.dart';

/// Mirrors the Android channel contract. Maps preserve native engine metadata.
class NativeBridge {
  static const methods = MethodChannel('com.luverse.fetchy/native');
  static const events = EventChannel('com.luverse.fetchy/events');

  Future<dynamic> call(String method, [Map<String, dynamic>? arguments]) =>
      methods.invokeMethod<dynamic>(method, arguments);

  /// Another link arrived in the share window that is already open.
  void onShared(void Function(String text) handle) =>
      methods.setMethodCallHandler((call) async {
        if (call.method == 'shared') handle('${call.arguments}');
      });

  Stream<Map<String, dynamic>> get snapshots =>
      events.receiveBroadcastStream().map(asMap);
}

Map<String, dynamic> asMap(dynamic value) => value is Map
    ? value.map((key, value) => MapEntry(key.toString(), value))
    : <String, dynamic>{};

List<Map<String, dynamic>> asMaps(dynamic value) => value is List
    ? value.whereType<Map>().map(asMap).toList()
    : <Map<String, dynamic>>[];

const defaultSettings = <String, dynamic>{
  'quality': 1080,
  'audioFormat': 'm4a',
  'videoFormat': 'mp4',
  'platformFolders': true,
  'nameRule': 'title_id',
  'duplicates': 'rename',
  'wifiOnly': false,
  'mobileData': true,
  'concurrency': 2,
  'retries': 3,
  'resume': true,
  'notifications': true,
  'theme': 'system',
  'audioMetadata': true,
  'audioCover': true,
};
