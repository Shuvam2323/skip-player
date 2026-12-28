import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

const _step = 0.1238; // seconds per fingerprint item

File get _fpcalc => File('${File(Platform.resolvedExecutable).parent.path}\\fpcalc.exe');
bool get canDetect => Platform.isWindows && _fpcalc.existsSync();

final _cache = <String, List<int>>{};

Future<List<int>> _print(String path) async {
  final cached = _cache[path];
  if (cached != null) return cached;
  final r = await Process.run(_fpcalc.path, ['-raw', '-json', '-length', '600', path]);
  if (r.exitCode != 0) throw Exception('fpcalc failed: ${r.stderr}');
  return _cache[path] = (jsonDecode(r.stdout as String)['fingerprint'] as List)
      .map((x) => (x as num).toInt() & 0xFFFFFFFF)
      .toList();
}

int _bits(int v) {
  v = v - ((v >> 1) & 0x55555555);
  v = (v & 0x33333333) + ((v >> 2) & 0x33333333);
  return ((((v + (v >> 4)) & 0x0F0F0F0F) * 0x01010101) & 0xFFFFFFFF) >> 24;
}

// Longest stretch of near-identical audio: [length, start in a].
List<int> _common(List<int> a, List<int> b) {
  var best = 0, at = 0;
  for (var shift = -b.length + 1; shift < a.length; shift++) {
    var first = -1, last = -1;
    final stop = a.length < b.length + shift ? a.length : b.length + shift;
    for (var i = shift > 0 ? shift : 0; i < stop; i++) {
      if (_bits(a[i] ^ b[i - shift]) <= 6) {
        if (first < 0 || i - last > 25) first = i;
        last = i;
        if (last - first > best) {
          best = last - first;
          at = first;
        }
      }
    }
  }
  return [best, at];
}

/// Compares an episode with its neighbours. Returns null if no intro is found.
Future<List<Duration>?> detectIntro(String path, List<String> episodes) async {
  final n = episodes.indexOf(path);
  if (n < 0) return null;
  for (final other in [n + 1, n - 1]) {
    if (other < 0 || other >= episodes.length) continue;
    final a = await _print(path);
    final b = await _print(episodes[other]);
    final m = await Isolate.run(() => _common(a, b));
    final length = m[0] * _step;
    if (length >= 8 && length <= 150) {
      Duration at(int items) => Duration(milliseconds: (items * _step * 1000).round());
      return [at(m[1]), at(m[1] + m[0])];
    }
  }
  return null;
}
