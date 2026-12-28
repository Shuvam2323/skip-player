import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import 'intro.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(MaterialApp(theme: ThemeData.dark(useMaterial3: true), home: const Library()));
}

const exts = ['.mp4', '.mkv', '.avi', '.mov', '.webm', '.m4v', '.ts'];
String baseName(String p) => p.split(Platform.pathSeparator).last;

class Library extends StatefulWidget {
  const Library({super.key});
  @override
  State<Library> createState() => _LibraryState();
}

class _LibraryState extends State<Library> {
  List<String> videos = [];
  String? message;

  Future<void> pick() async {
    if (Platform.isAndroid) {
      final v = await Permission.videos.request();
      if (!v.isGranted) await Permission.storage.request();
    }
    final dir = await FilePicker.platform.getDirectoryPath();
    if (dir == null) return;
    try {
      final found = Directory(dir)
          .listSync()
          .whereType<File>()
          .map((f) => f.path)
          .where((p) => exts.any(p.toLowerCase().endsWith))
          .toList()
        ..sort();
      setState(() {
        videos = found;
        message = found.isEmpty ? 'No videos found in this folder.' : null;
      });
    } catch (e) {
      setState(() => message = 'Could not read this folder: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Skip Player')),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: pick, icon: const Icon(Icons.folder_open), label: const Text('Open folder')),
        body: videos.isEmpty
            ? Center(child: Text(message ?? 'Open a folder of videos to start.'))
            : ListView.builder(
                itemCount: videos.length,
                itemBuilder: (c, i) => ListTile(
                  leading: const Icon(Icons.movie),
                  title: Text(baseName(videos[i])),
                  onTap: () => Navigator.push(
                      c, MaterialPageRoute(builder: (_) => PlayerPage(videos[i]))),
                ),
              ),
      );
}

class PlayerPage extends StatefulWidget {
  final String path;
  const PlayerPage(this.path, {super.key});
  @override
  State<PlayerPage> createState() => _PlayerState();
}

class _PlayerState extends State<PlayerPage> {
  final player = Player();
  late final video = VideoController(player);
  final skipTo = ValueNotifier<Duration?>(null);
  final subs = <StreamSubscription>[];
  SharedPreferences? prefs;
  Duration? start, end, markStart;
  int lastSaved = 0;
  bool ready = false;

  String get introKey => 'intro:${widget.path}';
  String get posKey => 'pos:${widget.path}';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final loaded = player.stream.duration.firstWhere((d) => d > Duration.zero);
    await player.open(Media(widget.path));
    final total = await loaded;
    if (!mounted) return;
    final saved = Duration(seconds: prefs!.getInt(posKey) ?? 0);
    if (saved.inSeconds > 10 && saved < total - const Duration(seconds: 30)) {
      await player.seek(saved);
    }
    ready = true;
    subs.add(player.stream.position.listen((p) {
      final inside = start != null && p >= start! && p < end!;
      skipTo.value = inside ? end : null;
      if ((p.inSeconds - lastSaved).abs() >= 5) {
        lastSaved = p.inSeconds;
        prefs!.setInt(posKey, lastSaved);
      }
    }));
    await findIntro();
  }

  // Chapter markers win; otherwise use the times marked for this folder.
  Future<void> findIntro() async {
    final native = player.platform as NativePlayer;
    final count = int.tryParse(await native.getProperty('chapter-list/count')) ?? 0;
    final intro = RegExp(r'\b(intro|opening|op)\b', caseSensitive: false);
    for (var i = 0; i < count - 1; i++) {
      if (intro.hasMatch(await native.getProperty('chapter-list/$i/title'))) {
        Future<Duration> at(int n) async => Duration(
            milliseconds: (double.parse(await native.getProperty('chapter-list/$n/time')) * 1000).round());
        start = await at(i);
        end = await at(i + 1);
        return;
      }
    }
    var m = prefs!.getStringList(introKey);
    if (m == null && canDetect) {
      if (!mounted) return;
      say('Looking for the intro...');
      try {
        final dir = File(widget.path).parent;
        final episodes = dir
            .listSync()
            .whereType<File>()
            .map((f) => f.path)
            .where((p) => exts.any(p.toLowerCase().endsWith))
            .toList()
          ..sort();
        final found = await detectIntro(widget.path, episodes);
        if (!mounted) return;
        // A manual mark made while we were searching wins.
        m = prefs!.getStringList(introKey);
        if (m == null && found != null) {
          m = [for (final d in found) '${d.inMilliseconds}'];
          prefs!.setStringList(introKey, m);
        }
        say(m == null ? 'No intro found.' : 'Intro found.');
      } catch (e) {
        if (mounted) say('Intro detection failed: $e');
        return;
      }
    }
    if (m != null) {
      start = Duration(milliseconds: int.parse(m[0]));
      end = Duration(milliseconds: int.parse(m[1]));
    }
  }

  void say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void mark(bool isStart) {
    if (!ready) return;
    final now = player.state.position;
    if (isStart) {
      markStart = now;
      say('Intro start marked. Now mark the end.');
    } else if (markStart != null && now > markStart!) {
      start = markStart;
      end = now;
      prefs!.setStringList(introKey, ['${start!.inMilliseconds}', '${end!.inMilliseconds}']);
      say('Intro saved for this episode.');
    } else {
      say('Mark the start first.');
    }
  }

  @override
  void dispose() {
    for (final s in subs) {
      s.cancel();
    }
    player.dispose();
    skipTo.dispose();
    super.dispose();
  }

  PopupMenuButton<T> menu<T>(IconData icon, List<T> items, String Function(T) label, void Function(T) pick) =>
      PopupMenuButton<T>(
        icon: Icon(icon),
        onSelected: pick,
        itemBuilder: (_) => [for (final t in items) PopupMenuItem(value: t, child: Text(label(t)))],
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(baseName(widget.path)), actions: [
          IconButton(tooltip: 'Mark intro start', icon: const Icon(Icons.first_page), onPressed: () => mark(true)),
          IconButton(tooltip: 'Mark intro end', icon: const Icon(Icons.last_page), onPressed: () => mark(false)),
          StreamBuilder(
            stream: player.stream.tracks,
            builder: (_, __) => Row(children: [
              menu<AudioTrack>(Icons.audiotrack, player.state.tracks.audio,
                  (t) => t.title ?? t.language ?? t.id, player.setAudioTrack),
              menu<SubtitleTrack>(Icons.subtitles, player.state.tracks.subtitle,
                  (t) => t.title ?? t.language ?? t.id, player.setSubtitleTrack),
            ]),
          ),
          menu<double>(Icons.speed, [0.75, 1.0, 1.25, 1.5, 2.0], (r) => '${r}x', player.setRate),
        ]),
        body: Video(
          controller: video,
          controls: (state) => Stack(children: [
            AdaptiveVideoControls(state),
            Positioned(
              right: 24,
              bottom: 96,
              child: ValueListenableBuilder<Duration?>(
                valueListenable: skipTo,
                builder: (_, to, __) => to == null
                    ? const SizedBox.shrink()
                    : FilledButton(onPressed: () => player.seek(to), child: const Text('Skip Intro')),
              ),
            ),
          ]),
        ),
      );
}
