import 'package:shared_preferences/shared_preferences.dart';

/// Encoder choice, shared by casting and export.
///
/// Wire codes match the Rust seam: 0 = auto (hardware, falling back),
/// 1 = software only, 2 = hardware or fail. One preference for both paths so
/// the TV and the exported file are produced the same way unless the user
/// says otherwise.
const _key = 'encoder.mode';

Future<int> loadEncoderMode() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getInt(_key) ?? 0;
}

Future<void> saveEncoderMode(int mode) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setInt(_key, mode);
}
