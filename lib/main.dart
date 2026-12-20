
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart'
    hide PlayerState;


void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyKTVPlayer());
}

const Color bg = Color(0xFF080B16);
const Color panel = Color(0xFF11182A);
const Color panel2 = Color(0xFF19233B);
const Color blue = Color(0xFF27C5FF);
const Color purple = Color(0xFF9B65FF);

class KTVSong {
  final String name;
  final String path;
  final String type;

  KTVSong({
    required this.name,
    required this.path,
    this.type = 'audio',
  });
}

class LyricLine {
  final Duration time;
  final String text;

  LyricLine(this.time, this.text);
}

class MyKTVPlayer extends StatelessWidget {
  const MyKTVPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'My KTV Player',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: blue,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const KTVHome(),
    );
  }
}

class KTVHome extends StatefulWidget {
  const KTVHome({super.key});

  @override
  State<KTVHome> createState() => _KTVHomeState();
}

class _KTVHomeState extends State<KTVHome> {
  final AudioPlayer player = AudioPlayer();

  final List<KTVSong> queue = [];
  final List<KTVSong> videos = [];
  final List<LyricLine> lyrics = [];

  int selectedIndex = 0;
  int pageIndex = 0;

  bool loading = false;
  bool repeatOne = false;
  bool repeatAll = false;
  bool landscape = false;

  String? currentVideo;
  String youtubeId = '';
  String searchText = '';
  String currentTitle = 'No song selected';

  VideoPlayerController? videoController;
  YoutubePlayerController? youtubeController;

  StreamSubscription<ProcessingState>? processingSubscription;

  double musicVolume = 0.8;
  double micVolume = 0.7;
  double echoValue = 0.3;
  double reverbValue = 0.3;

  @override
  void initState() {
    super.initState();

    processingSubscription =
        player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        _playNext();
      }
    });
  }

  @override
  void dispose() {
    processingSubscription?.cancel();
    player.dispose();
    videoController?.dispose();
    youtubeController?.close();
    super.dispose();
  }

  Future<void> _pickAudio() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp3', 'wav', 'm4a', 'aac', 'flac', 'ogg'],
      allowMultiple: true,
    );

    if (result == null) return;

    final added = <KTVSong>[];

    for (final file in result.files) {
      if (file.path == null) continue;

      added.add(KTVSong(
        name: file.name,
        path: file.path!,
      ));
    }

    if (!mounted) return;

    setState(() {
      queue.addAll(added);
    });

    if (queue.isNotEmpty && player.processingState == ProcessingState.idle) {
      await _playSong(0);
    }
  }

  Future<void> _pickVideo() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp4', 'mkv', 'mov', 'avi'],
    );

    if (result == null || result.files.single.path == null) return;

    final file = result.files.single;

    setState(() {
      videos.add(KTVSong(
        name: file.name,
        path: file.path!,
        type: 'video',
      ));
    });

    await _playVideo(file.path!, file.name);
  }

  Future<void> _pickLyrics() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['lrc', 'txt'],
      withData: true,
    );

    if (result == null) return;

    final file = result.files.single;
    String content = '';

    if (file.bytes != null) {
      content = String.fromCharCodes(file.bytes!);
    } else if (file.path != null) {
      content = await File(file.path!).readAsString();
    }

    _parseLyrics(content);

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Lyrics loaded')),
    );
  }

  void _parseLyrics(String content) {
    final parsed = <LyricLine>[];
    final regex = RegExp(r'\[(\d{2}):(\d{2})(?:\.(\d{1,3}))?\](.*)');

    for (final line in content.split('\n')) {
      final match = regex.firstMatch(line.trim());
      if (match == null) continue;

      final minutes = int.parse(match.group(1)!);
      final seconds = int.parse(match.group(2)!);
      final fraction = match.group(3) ?? '0';

      final milliseconds =
          int.parse(fraction.padRight(3, '0').substring(0, 3));

      parsed.add(LyricLine(
        Duration(
          minutes: minutes,
          seconds: seconds,
          milliseconds: milliseconds,
        ),
        match.group(4)?.trim() ?? '',
      ));
    }

    parsed.sort((a, b) => a.time.compareTo(b.time));

    setState(() {
      lyrics
        ..clear()
        ..addAll(parsed);
    });
  }

  Future<void> _playSong(int index) async {
    if (index < 0 || index >= queue.length) return;

    setState(() {
      selectedIndex = index;
      currentTitle = queue[index].name;
      loading = true;
    });

    try {
      await player.setFilePath(queue[index].path);
      await player.setVolume(musicVolume);
      await player.play();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Cannot play file: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _playNext() async {
    if (queue.isEmpty) return;

    if (repeatOne) {
      await _playSong(selectedIndex);
      return;
    }

    int next = selectedIndex + 1;

    if (next >= queue.length) {
      if (repeatAll) {
        next = 0;
      } else {
        return;
      }
    }

    await _playSong(next);
  }

  Future<void> _playPrevious() async {
    if (queue.isEmpty) return;

    final position = player.position;

    if (position.inSeconds > 3) {
      await player.seek(Duration.zero);
      return;
    }

    int previous = selectedIndex - 1;

    if (previous < 0) {
      if (repeatAll) {
        previous = queue.length - 1;
      } else {
        previous = 0;
      }
    }

    await _playSong(previous);
  }

  Future<void> _togglePlay() async {
    if (player.playing) {
      await player.pause();
    } else if (queue.isNotEmpty) {
      if (player.processingState == ProcessingState.idle) {
        await _playSong(selectedIndex);
      } else {
        await player.play();
      }
    }
  }

  Future<void> _playNextInQueue(int index) async {
    if (index == selectedIndex || index >= queue.length) return;

    final song = queue.removeAt(index);
    final insertAt = selectedIndex + 1;

    queue.insert(
      insertAt > queue.length ? queue.length : insertAt,
      song,
    );

    setState(() {});
  }

  void _removeSong(int index) {
    if (index < 0 || index >= queue.length) return;

    setState(() {
      queue.removeAt(index);

      if (queue.isEmpty) {
        selectedIndex = 0;
        currentTitle = 'No song selected';
        player.stop();
      } else if (index < selectedIndex) {
        selectedIndex--;
      } else if (index == selectedIndex) {
        if (selectedIndex >= queue.length) {
          selectedIndex = queue.length - 1;
        }
        _playSong(selectedIndex);
      }
    });
  }

  void _clearQueue() {
    player.stop();

    setState(() {
      queue.clear();
      selectedIndex = 0;
      currentTitle = 'No song selected';
    });
  }

  Future<void> _playVideo(String path, String title) async {
    await videoController?.dispose();

    final controller = VideoPlayerController.file(File(path));

    setState(() {
      currentVideo = path;
      currentTitle = title;
      pageIndex = 0;
      videoController = controller;
    });

    try {
      await controller.initialize();
      await controller.setLooping(false);
      await controller.play();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Video error: $e')),
        );
      }
    }
  }

  String? _extractYoutubeId(String input) {
    final value = input.trim();

    if (RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(value)) {
      return value;
    }

    final uri = Uri.tryParse(value);
    if (uri == null) return null;

    if (uri.host.contains('youtu.be')) {
      return uri.pathSegments.isNotEmpty ? uri.pathSegments.first : null;
    }

    if (uri.host.contains('youtube.com')) {
      if (uri.queryParameters['v'] != null) {
        return uri.queryParameters['v'];
      }

      final parts = uri.pathSegments;
      final index = parts.indexOf('embed');

      if (index >= 0 && index + 1 < parts.length) {
        return parts[index + 1];
      }
    }

    return null;
  }

  Future<void> _openYoutube() async {
    final input = await showDialog<String>(
      context: context,
      builder: (context) {
        final controller = TextEditingController();

        return AlertDialog(
          backgroundColor: panel,
          title: const Text('YouTube Video'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(
              hintText: 'Paste YouTube URL or Video ID',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Open'),
            ),
          ],
        );
      },
    );

    if (input == null || input.isEmpty) return;

    final id = _extractYoutubeId(input);

    if (id == null || id.length != 11) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid YouTube URL or Video ID')),
      );
      return;
    }

    await youtubeController?.close();

    youtubeController = YoutubePlayerController.fromVideoId(
      videoId: id,
      autoPlay: true,
      params: const YoutubePlayerParams(
        showControls: true,
        showFullscreenButton: true,
        playsInline: true,
      ),
    );

    setState(() {
      youtubeId = id;
      currentTitle = 'YouTube Video';
      pageIndex = 0;
    });
  }

  Future<void> _toggleLandscape() async {
    landscape = !landscape;

    if (landscape) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);

      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.immersiveSticky,
      );
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);

      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.edgeToEdge,
      );
    }

    if (mounted) setState(() {});
  }

  Future<void> _confirmExit() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: panel,
        title: const Text('Exit My KTV Player?'),
        content: const Text('Are you sure you want to exit?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Exit'),
          ),
        ],
      ),
    );

    if (result == true) {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth > 750;

              return Column(
                children: [
                  _topBar(),
                  Expanded(
                    child: Row(
                      children: [
                        if (wide) _sidebar(),
                        Expanded(
                          child: _pageContent(wide),
                        ),
                        if (wide) _queuePanel(),
                      ],
                    ),
                  ),
                  _bottomPlayer(),
                  if (!wide) _bottomNavigation(),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: panel,
        border: Border(
          bottom: BorderSide(color: Colors.white10),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.graphic_eq, color: blue, size: 30),
          const SizedBox(width: 10),
          const Text(
            'MY KTV PLAYER',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              letterSpacing: 1.3,
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'TV Fullscreen',
            onPressed: _toggleLandscape,
            icon: const Icon(Icons.screen_rotation_alt),
          ),
          IconButton(
            tooltip: 'YouTube',
            onPressed: _openYoutube,
            icon: const Icon(Icons.smart_display, color: Colors.red),
          ),
          IconButton(
            tooltip: 'Import Video',
            onPressed: _pickVideo,
            icon: const Icon(Icons.video_library_outlined),
          ),
        ],
      ),
    );
  }

  Widget _sidebar() {
    return Container(
      width: 190,
      color: panel,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          _navItem(Icons.home_rounded, 'Home', 0),
          _navItem(Icons.library_music, 'Music Library', 1),
          _navItem(Icons.queue_music, 'Queue', 2),
          _navItem(Icons.lyrics, 'Lyrics', 3),
          _navItem(Icons.mic, 'Mic Control', 4),
          _navItem(Icons.auto_awesome, 'AI Vocal', 5),
          _navItem(Icons.settings, 'Settings', 6),
          const Spacer(),
          const Text(
            'Developed by\nMoe Tain Yan',
            style: TextStyle(color: Colors.white38, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _navItem(IconData icon, String label, int index) {
    final active = pageIndex == index;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        dense: true,
        selected: active,
        selectedTileColor: blue.withValues(alpha: 0.14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        leading: Icon(
          icon,
          color: active ? blue : Colors.white60,
        ),
        title: Text(
          label,
          style: TextStyle(
            color: active ? blue : Colors.white70,
            fontSize: 13,
          ),
        ),
        onTap: () => setState(() => pageIndex = index),
      ),
    );
  }

  Widget _pageContent(bool wide) {
    switch (pageIndex) {
      case 1:
        return _libraryPage();
      case 2:
        return _queuePage();
      case 3:
        return _lyricsPage();
      case 4:
        return _micPage();
      case 5:
        return _aiPage();
      case 6:
        return _settingsPage();
      default:
        return _homePage(wide);
    }
  }

  Widget _homePage(bool wide) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Welcome to My KTV',
            style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 5),
          const Text(
            'Your personal karaoke entertainment system',
            style: TextStyle(color: Colors.white54),
          ),
          const SizedBox(height: 22),
          if (currentVideo != null || youtubeId.isNotEmpty)
            _videoArea()
          else
            _heroCard(),
          const SizedBox(height: 22),
          const Text(
            'KARAOKE SOURCES',
            style: TextStyle(
              color: blue,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: wide ? 3 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 1.5,
            children: [
              _featureCard(
                Icons.library_music,
                'Local Music',
                'Import MP3 / Audio',
                _pickAudio,
              ),
              _featureCard(
                Icons.video_library,
                'Local Video',
                'Import MP4 Karaoke',
                _pickVideo,
              ),
              _featureCard(
                Icons.smart_display,
                'YouTube',
                'Official Embedded Player',
                _openYoutube,
              ),
              _featureCard(
                Icons.lyrics,
                'Lyrics',
                'Load LRC file',
                _pickLyrics,
              ),
            ],
          ),
          const SizedBox(height: 22),
          _sectionTitle('Recently Added'),
          if (queue.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'No songs yet. Import local music to get started.',
                style: TextStyle(color: Colors.white54),
              ),
            )
          else
            ...queue.take(5).toList().asMap().entries.map(
              (entry) => _songTile(
                entry.value,
                entry.key,
                compact: true,
              ),
            ),
        ],
      ),
    );
  }

  Widget _heroCard() {
    return Container(
      width: double.infinity,
      height: 155,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [Color(0xFF123A68), Color(0xFF43246D)],
        ),
      ),
      padding: const EdgeInsets.all(20),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.graphic_eq, size: 35, color: blue),
          SizedBox(height: 10),
          Text(
            'SING YOUR FAVORITE SONGS',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          Text(
            'Music • Video • Lyrics • Karaoke',
            style: TextStyle(color: Colors.white70),
          ),
        ],
      ),
    );
  }

  Widget _featureCard(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback action,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: action,
      child: Container(
        decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white10),
        ),
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: blue, size: 27),
            const SizedBox(height: 9),
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              subtitle,
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 10,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _videoArea() {
    if (youtubeController != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: YoutubePlayer(
          controller: youtubeController!,
          aspectRatio: 16 / 9,
        ),
      );
    }

    final controller = videoController;

    if (controller == null || !controller.value.isInitialized) {
      return Container(
        height: 180,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(14),
        ),
        child: const CircularProgressIndicator(),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: controller.value.aspectRatio,
        child: Stack(
          alignment: Alignment.center,
          children: [
            VideoPlayer(controller),
            IconButton.filled(
              onPressed: () {
                setState(() {
                  controller.value.isPlaying
                      ? controller.pause()
                      : controller.play();
                });
              },
              icon: Icon(
                controller.value.isPlaying
                    ? Icons.pause
                    : Icons.play_arrow,
              ),
            ),
            Positioned(
              bottom: 4,
              left: 8,
              right: 8,
              child: VideoProgressIndicator(
                controller,
                allowScrubbing: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _libraryPage() {
    final filtered = queue.where((song) {
      return song.name.toLowerCase().contains(searchText.toLowerCase());
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Music Library',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton.filled(
                onPressed: _pickAudio,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            onChanged: (value) => setState(() => searchText = value),
            decoration: InputDecoration(
              hintText: 'Search song or singer name',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: panel,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text(
                      'No songs found',
                      style: TextStyle(color: Colors.white54),
                    ),
                  )
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final song = filtered[index];
                      final originalIndex = queue.indexOf(song);
                      return _songTile(song, originalIndex);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _songTile(
    KTVSong song,
    int index, {
    bool compact = false,
  }) {
    final active = index == selectedIndex;

    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      decoration: BoxDecoration(
        color: active ? blue.withValues(alpha: 0.12) : panel,
        borderRadius: BorderRadius.circular(11),
      ),
      child: ListTile(
        dense: compact,
        leading: Icon(
          song.type == 'video' ? Icons.video_file : Icons.music_note,
          color: active ? blue : Colors.white60,
        ),
        title: Text(
          song.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: active ? blue : Colors.white,
            fontWeight: active ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        onTap: () => _playSong(index),
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'play') _playSong(index);
            if (value == 'next') _playNextInQueue(index);
            if (value == 'remove') _removeSong(index);
          },
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'play', child: Text('Play Now')),
            PopupMenuItem(value: 'next', child: Text('Play Next')),
            PopupMenuItem(value: 'remove', child: Text('Remove')),
          ],
        ),
      ),
    );
  }

  Widget _queuePage() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Play Queue',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
                ),
              ),
              TextButton(
                onPressed: queue.isEmpty ? null : _clearQueue,
                child: const Text('Clear All'),
              ),
              IconButton(
                onPressed: _pickAudio,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        Expanded(
          child: queue.isEmpty
              ? const Center(child: Text('Queue is empty'))
              : ReorderableListView.builder(
                  itemCount: queue.length,
                  onReorder: (oldIndex, newIndex) {
                    setState(() {
                      if (newIndex > oldIndex) newIndex--;
                      final item = queue.removeAt(oldIndex);
                      queue.insert(newIndex, item);

                      if (selectedIndex == oldIndex) {
                        selectedIndex = newIndex;
                      } else if (oldIndex < selectedIndex &&
                          newIndex >= selectedIndex) {
                        selectedIndex--;
                      } else if (oldIndex > selectedIndex &&
                          newIndex <= selectedIndex) {
                        selectedIndex++;
                      }
                    });
                  },
                  itemBuilder: (context, index) {
                    return Container(
                      key: ValueKey('${queue[index].path}-$index'),
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: index == selectedIndex ? panel2 : panel,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ListTile(
                        leading: Text('${index + 1}'),
                        title: Text(
                          queue[index].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => _playSong(index),
                        trailing: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => _removeSong(index),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _lyricsPage() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Karaoke Lyrics',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: _pickLyrics,
                icon: const Icon(Icons.upload_file),
                label: const Text('Load LRC'),
              ),
            ],
          ),
        ),
        Expanded(
          child: lyrics.isEmpty
              ? const Center(
                  child: Text(
                    'No lyrics loaded.\nImport an .lrc file to sync lyrics.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54),
                  ),
                )
              : StreamBuilder<Duration>(
                  stream: player.positionStream,
                  initialData: player.position,
                  builder: (context, snapshot) {
                    final position = snapshot.data ?? Duration.zero;

                    int activeIndex = -1;

                    for (int i = 0; i < lyrics.length; i++) {
                      if (position >= lyrics[i].time) {
                        activeIndex = i;
                      } else {
                        break;
                      }
                    }

                    return ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      itemCount: lyrics.length,
                      itemBuilder: (context, index) {
                        final active = index == activeIndex;

                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          child: Text(
                            lyrics[index].text,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: active ? 23 : 16,
                              fontWeight: active
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: active ? blue : Colors.white38,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _micPage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Mic & Sound Control',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'App sound controls and mixer preview',
            style: TextStyle(color: Colors.white54),
          ),
          const SizedBox(height: 20),
          _sliderPanel(
            'Music Volume',
            musicVolume,
            (value) {
              setState(() => musicVolume = value);
              player.setVolume(value);
            },
            Icons.volume_up,
          ),
          _sliderPanel(
            'Mic Volume',
            micVolume,
            (value) => setState(() => micVolume = value),
            Icons.mic,
          ),
          _sliderPanel(
            'Echo',
            echoValue,
            (value) => setState(() => echoValue = value),
            Icons.graphic_eq,
          ),
          _sliderPanel(
            'Reverb',
            reverbValue,
            (value) => setState(() => reverbValue = value),
            Icons.surround_sound,
          ),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: panel,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'Note: Mic Volume, Echo and Reverb are preview controls only. '
              'They do not control the JBL PartyBox Encore 2 wireless mic. '
              'The microphone connects directly to the JBL speaker.',
              style: TextStyle(color: Colors.orangeAccent, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sliderPanel(
    String title,
    double value,
    ValueChanged<double> onChanged,
    IconData icon,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, color: blue),
              const SizedBox(width: 10),
              Expanded(child: Text(title)),
              Text('${(value * 100).round()}%'),
            ],
          ),
          Slider(
            value: value,
            onChanged: onChanged,
            min: 0,
            max: 1,
          ),
        ],
      ),
    );
  }

  Widget _aiPage() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.auto_awesome,
              size: 65,
              color: purple,
            ),
            const SizedBox(height: 16),
            const Text(
              'AI Vocal Remover',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            const Text(
              'Online / Offline vocal separation is planned.\n'
              'AI model and processing engine are not connected yet.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54),
            ),
            const SizedBox(height: 18),
            const Chip(
              label: Text('Coming Soon'),
              avatar: Icon(Icons.hourglass_empty),
            ),
            const SizedBox(height: 12),
            const Text(
              'Planned output: Original audio + Instrumental/Karaoke.\n'
              'Temporary vocal stem will be discarded.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _settingsPage() {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'Settings',
          style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 15),
        ListTile(
          tileColor: panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          leading: const Icon(Icons.screen_rotation, color: blue),
          title: const Text('TV Landscape Mode'),
          trailing: Switch(
            value: landscape,
            onChanged: (_) => _toggleLandscape(),
          ),
        ),
        const SizedBox(height: 10),
        ListTile(
          tileColor: panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          leading: const Icon(Icons.repeat, color: blue),
          title: const Text('Repeat Mode'),
          subtitle: Text(
            repeatOne ? 'Repeat One' : repeatAll ? 'Repeat All' : 'Off',
          ),
          trailing: IconButton(
            onPressed: _cycleRepeat,
            icon: const Icon(Icons.change_circle),
          ),
        ),
        const SizedBox(height: 10),
        const ListTile(
          tileColor: panel,
          leading: Icon(Icons.info_outline, color: blue),
          title: Text('My KTV Player'),
          subtitle: Text('Developed by Moe Tain Yan'),
        ),
        const SizedBox(height: 10),
        const ListTile(
          tileColor: panel,
          leading: Icon(Icons.speaker, color: blue),
          title: Text('DJ Mode'),
          subtitle: Text('Coming Soon - UI only'),
        ),
      ],
    );
  }

  void _cycleRepeat() {
    setState(() {
      if (!repeatOne && !repeatAll) {
        repeatOne = true;
        repeatAll = false;
      } else if (repeatOne) {
        repeatOne = false;
        repeatAll = true;
      } else {
        repeatOne = false;
        repeatAll = false;
      }
    });
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _bottomPlayer() {
    return Container(
      color: panel,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StreamBuilder<Duration>(
            stream: player.positionStream,
            initialData: player.position,
            builder: (context, snapshot) {
              final position = snapshot.data ?? Duration.zero;
              final total = player.duration ?? Duration.zero;

              final maxValue = total.inMilliseconds > 0
                  ? total.inMilliseconds.toDouble()
                  : 1.0;

              return Column(
                children: [
                  Slider(
                    value: position.inMilliseconds
                        .toDouble()
                        .clamp(0, maxValue),
                    max: maxValue,
                    onChanged: (value) {
                      player.seek(
                        Duration(milliseconds: value.round()),
                      );
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(_formatTime(position)),
                        Text(_formatTime(total)),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          Row(
            children: [
              const Icon(Icons.music_note, color: blue),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  currentTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                onPressed: _playPrevious,
                icon: const Icon(Icons.skip_previous),
              ),
              StreamBuilder<PlayerState>(
                stream: player.playerStateStream,
                builder: (context, snapshot) {
                  final playing = snapshot.data?.playing ?? false;

                  return IconButton.filled(
                    onPressed: loading ? null : _togglePlay,
                    icon: loading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        : Icon(
                            playing ? Icons.pause : Icons.play_arrow,
                          ),
                  );
                },
              ),
              IconButton(
                onPressed: _playNext,
                icon: const Icon(Icons.skip_next),
              ),
              IconButton(
                onPressed: _cycleRepeat,
                icon: Icon(
                  Icons.repeat,
                  color: repeatOne || repeatAll ? blue : Colors.white54,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatTime(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString();
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Widget _bottomNavigation() {
    const items = [
      Icons.home,
      Icons.library_music,
      Icons.queue_music,
      Icons.lyrics,
      Icons.mic,
      Icons.auto_awesome,
      Icons.settings,
    ];

    return NavigationBar(
      selectedIndex: pageIndex,
      onDestinationSelected: (index) {
        setState(() => pageIndex = index);
      },
      destinations: const [
        NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
        NavigationDestination(icon: Icon(Icons.library_music), label: 'Music'),
        NavigationDestination(icon: Icon(Icons.queue_music), label: 'Queue'),
        NavigationDestination(icon: Icon(Icons.lyrics), label: 'Lyrics'),
        NavigationDestination(icon: Icon(Icons.mic), label: 'Mic'),
        NavigationDestination(icon: Icon(Icons.auto_awesome), label: 'AI'),
        NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
      ],
    );
  }

  Widget _queuePanel() {
    return Container(
      width: 250,
      decoration: const BoxDecoration(
        color: panel,
        border: Border(left: BorderSide(color: Colors.white10)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'UP NEXT',
                    style: TextStyle(
                      color: blue,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text('${queue.length} songs'),
              ],
            ),
          ),
          Expanded(
            child: queue.isEmpty
                ? const Center(
                    child: Text(
                      'Queue is empty',
                      style: TextStyle(color: Colors.white38),
                    ),
                  )
                : ListView.builder(
                    itemCount: queue.length,
                    itemBuilder: (context, index) {
                      return ListTile(
                        dense: true,
                        selected: index == selectedIndex,
                        title: Text(
                          queue[index].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: index == selectedIndex ? blue : null,
                            fontSize: 12,
                          ),
                        ),
                        onTap: () => _playSong(index),
                      );
                    },
                  ),
          ),
          TextButton(
            onPressed: queue.isEmpty ? null : _clearQueue,
            child: const Text('Clear Queue'),
          ),
        ],
      ),
    );
  }
}
