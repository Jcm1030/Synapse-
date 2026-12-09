// Generated file. Do not edit. CodeAssist writes it from the app's Flutter plugins, as the Flutter tool does.
// ignore_for_file: type=lint

import 'dart:io'; // flutter_ignore: dart_io_import.
import 'package:sqflite_android/sqflite_android.dart' as sqflite_android;

@pragma('vm:entry-point')
class _PluginRegistrant {

  @pragma('vm:entry-point')
  static void register() {
    if (Platform.isAndroid) {
      try {
        sqflite_android.SqfliteAndroid.registerWith();
      } catch (err) {
        print('`sqflite_android` threw an error: $err. The app may not function as expected until you remove this plugin from pubspec.yaml');
      }
    }
  }
}
