import 'screens/ai_vocal_screen.dart';
import 'screens/ktv_youtube_browser.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  String name;
  String path;
  String artist;
  String type;

  KTVSong({
    required this.name,
    required this.path,
    this.artist = '',
    this.type = 'audio',
  });
}

class LyricLine {
  final Duration time;
  final String text;

  LyricLine(this.time, this.text);
}

class YouTubeSong {
  final String id;
  final String title;
  final String channel;
  final String thumbnail;

  YouTubeSong({
    required this.id,
    required this.title,
    required this.channel,
    required this.thumbnail,
  });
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
  // ============================================================
  // PLAYER ARCHITECTURE
  // Local Audio : just_audio
  // Local MP4   : video_player
  // YouTube     : youtube_player_iframe
  //
  // These three controllers are independent.
  // Local controls never call YouTube controller methods.
  // ============================================================

  final AudioPlayer player = AudioPlayer();

  final List<KTVSong> library = [];
  final List<YouTubeSong> youtubeResults = [];
  final List<LyricLine> lyrics = [];

  VideoPlayerController? videoController;
  YoutubePlayerController? youtubeController;

  // Indicates whether the local audio player currently owns
  // the selected local playback source.
  bool localAudioSelected = false;

  int selectedIndex = 0;
  int pageIndex = 0;
  int activeLyricIndex = -1;

  bool loading = false;
  bool searching = false;
  bool repeatOne = false;
  bool repeatAll = false;
  bool landscape = false;
  bool ktvMode = false;
  bool returnToKtvAfterYoutubeSearch = false;
  bool youtubeUiPlaying = false;

  String currentTitle = 'No song selected';
  String currentArtist = '';

  // YouTube information is kept separately from local information.
  String youtubeTitle = '';
  String youtubeChannel = '';
  String youtubeQuery = '';
  String youtubeId = '';
  String youtubeApiKey = '';

  StreamSubscription<ProcessingState>? processingSubscription;
  StreamSubscription<Duration>? positionSubscription;

  double musicVolume = 0.8;
  double micVolume = 0.7;
  double echoValue = 0.3;
  double reverbValue = 0.3;

  @override
  void initState() {
    super.initState();

    _loadSettings();

    processingSubscription =
        player.processingStateStream.listen((state) {
      // Auto Next applies only to local audio.
      // It must never be triggered by YouTube or local video.
      if (state == ProcessingState.completed && localAudioSelected) {
        _playNext();
      }
    });

    positionSubscription = player.positionStream.listen((position) {
      if (lyrics.isEmpty) return;

      int active = -1;

      for (int i = 0; i < lyrics.length; i++) {
        if (position >= lyrics[i].time) {
          active = i;
        } else {
          break;
        }
      }

      if (active != activeLyricIndex && mounted) {
        setState(() => activeLyricIndex = active);
      }
    });
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();

    if (!mounted) return;

    setState(() {
      youtubeApiKey = prefs.getString('youtube_api_key') ?? '';
    });
  }

  @override
  void dispose() {
    processingSubscription?.cancel();
    positionSubscription?.cancel();

    player.dispose();
    videoController?.dispose();
    youtubeController?.close();

    super.dispose();
  }

  // ============================================================
  // SETTINGS
  // ============================================================

  Future<void> _saveApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('youtube_api_key', key.trim());

    if (!mounted) return;

    setState(() => youtubeApiKey = key.trim());
  }

  Future<void> _editApiKey() async {
    final controller = TextEditingController(text: youtubeApiKey);

    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: panel,
        title: const Text('YouTube API Key'),
        content: TextField(
          controller: controller,
          obscureText: true,
          decoration: const InputDecoration(
            hintText: 'Enter YouTube Data API v3 Key',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (result == null) return;

    await _saveApiKey(result);

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('YouTube API Key saved on this device.'),
      ),
    );
  }

  // ============================================================
  // LOCAL AUDIO
  // ============================================================

  Future<void> _pickAudio() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: [
        'mp3','wav','m4a','aac','flac','ogg'
      ],
      allowMultiple: true,
    );

    if (result == null) return;

    final artistController = TextEditingController();

    final artist = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: panel,
        title: const Text('Artist Name'),
        content: TextField(
          controller: artistController,
          decoration: const InputDecoration(
            hintText: 'Enter singer name (optional)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Skip'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              artistController.text.trim(),
            ),
            child: const Text('Add Songs'),
          ),
        ],
      ),
    );

    artistController.dispose();

    if (artist == null) return;

    final added = <KTVSong>[];

    for (final file in result.files) {
      if (file.path == null) continue;

      added.add(
        KTVSong(
          name: file.name,
          path: file.path!,
          artist: artist,
        ),
      );
    }

    if (!mounted) return;

    setState(() {
      library.addAll(added);
      pageIndex = 1;
    });

    if (library.isNotEmpty &&
        player.processingState == ProcessingState.idle &&
        videoController == null &&
        !localAudioSelected) {
      await _playSong(0);
    }
  }

  Future<void> _editArtist(int index) async {
    if (index < 0 || index >= library.length) return;

    final controller = TextEditingController(
      text: library[index].artist,
    );

    final artist = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: panel,
        title: const Text('Edit Artist'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            hintText: 'Singer name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              controller.text.trim(),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (artist == null) return;

    setState(() {
      library[index].artist = artist;
    });
  }

  // Dispose only the local video controller.
  // This method never touches YouTube.
  Future<void> _disposeLocalVideo() async {
    final oldVideo = videoController;
    videoController = null;

    if (oldVideo == null) return;

    try {
      await oldVideo.pause();
      await oldVideo.dispose();
    } catch (_) {}
  }

  Future<void> _playSong(int index) async {
    if (index < 0 || index >= library.length) return;

    // Switching local media from MP4 to audio.
    // YouTube remains completely untouched.
    await _disposeLocalVideo();

    if (!mounted) return;

    setState(() {
      localAudioSelected = true;
      selectedIndex = index;
      currentTitle = library[index].name;
      currentArtist = library[index].artist;
      loading = true;
      pageIndex = 0;
    });

    try {
      await player.setFilePath(library[index].path);
      await player.setVolume(musicVolume);

      if (!mounted) return;

      await player.play();
    } catch (e) {
      _message('Cannot play file: $e');
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  // Local Player Play/Pause.
  // This method intentionally does not access youtubeController.
  Future<void> _togglePlay() async {
    final video = videoController;

    if (video != null && video.value.isInitialized) {
      if (video.value.isPlaying) {
        await video.pause();
      } else {
        await video.play();
      }

      if (mounted) setState(() {});
      return;
    }

    if (player.playing) {
      await player.pause();
      return;
    }

    if (localAudioSelected) {
      if (player.processingState == ProcessingState.idle) {
        await _playSong(selectedIndex);
      } else {
        await player.play();
      }
      return;
    }

    if (library.isNotEmpty) {
      await _playSong(selectedIndex);
    }
  }

  Future<void> _playNext() async {
    // Queue Next is for local audio only.
    // For local MP4, the bottom player uses seek forward.
    if (!localAudioSelected || library.isEmpty) return;

    if (repeatOne) {
      await _playSong(selectedIndex);
      return;
    }

    int next = selectedIndex + 1;

    if (next >= library.length) {
      if (repeatAll) {
        next = 0;
      } else {
        return;
      }
    }

    await _playSong(next);
  }

  Future<void> _playPrevious() async {
    if (!localAudioSelected || library.isEmpty) return;

    if (player.position.inSeconds > 3) {
      await player.seek(Duration.zero);
      return;
    }

    int previous = selectedIndex - 1;

    if (previous < 0) {
      previous = repeatAll ? library.length - 1 : 0;
    }

    await _playSong(previous);
  }

  void _playNextInQueue(int index) {
    if (index < 0 ||
        index >= library.length ||
        index == selectedIndex) {
      return;
    }

    setState(() {
      final song = library.removeAt(index);
      final insertAt = selectedIndex + 1;

      library.insert(
        insertAt.clamp(0, library.length).toInt(),
        song,
      );
    });
  }

  Future<void> _removeSong(int index) async {
    if (index < 0 || index >= library.length) return;

    final bool removingCurrent =
        index == selectedIndex && localAudioSelected;

    if (removingCurrent) {
      await player.stop();
      localAudioSelected = false;
    }

    if (!mounted) return;

    setState(() {
      library.removeAt(index);

      if (library.isEmpty) {
        selectedIndex = 0;

        if (removingCurrent) {
          currentTitle = 'No song selected';
          currentArtist = '';
        }
      } else if (index < selectedIndex) {
        selectedIndex--;
      } else if (removingCurrent) {
        selectedIndex = selectedIndex
            .clamp(0, library.length - 1)
            .toInt();
      }
    });

    if (library.isNotEmpty && removingCurrent) {
      await _playSong(selectedIndex);
    }
  }

  Future<void> _clearQueue() async {
    // Clear local audio queue only.
    // Local video and YouTube remain independent.
    await player.stop();

    if (!mounted) return;

    setState(() {
      library.clear();
      selectedIndex = 0;
      localAudioSelected = false;
      currentTitle = 'No song selected';
      currentArtist = '';
    });
  }

  // ============================================================
  // LOCAL VIDEO
  // ============================================================

  Future<void> _pickVideo() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp4','mkv','mov','avi'],
    );

    if (result == null || result.files.single.path == null) return;

    final file = result.files.single;
    await _playVideo(file.path!, file.name);
  }

  Future<void> _playVideo(String path, String title) async {
    // Switching local media from audio to video.
    // YouTube is not paused or closed.
    await player.stop();
    localAudioSelected = false;

    await _disposeLocalVideo();

    final controller = VideoPlayerController.file(File(path));

    if (!mounted) {
      await controller.dispose();
      return;
    }

    setState(() {
      videoController = controller;
      currentTitle = title;
      currentArtist = 'Local Video';
      pageIndex = 0;
      loading = true;
    });

    try {
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(musicVolume);
      await controller.play();

      if (mounted) setState(() {});
    } catch (e) {
      _message('Video error: $e');

      if (identical(videoController, controller)) {
        videoController = null;
      }

      await controller.dispose();
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  // ============================================================
  // LYRICS
  // ============================================================

  Future<void> _pickLyrics() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['lrc','txt'],
      withData: true,
    );

    if (result == null) return;

    final file = result.files.single;
    String content = '';

    try {
      if (file.bytes != null) {
        content = utf8.decode(
          file.bytes!,
          allowMalformed: true,
        );
      } else if (file.path != null) {
        content = await File(file.path!).readAsString();
      }
    } catch (e) {
      _message('Cannot read lyrics: $e');
      return;
    }

    _parseLyrics(content);

    if (!mounted) return;

    _message(
      lyrics.isEmpty
          ? 'No valid timestamped lyrics found.'
          : 'Loaded ${lyrics.length} lyric lines.',
    );
  }

  void _parseLyrics(String content) {
    final parsed = <LyricLine>[];

    final regex = RegExp(
      r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\](.*)',
    );

    for (final line in content.split('\n')) {
      final match = regex.firstMatch(line.trim());
      if (match == null) continue;

      final minutes = int.tryParse(match.group(1) ?? '') ?? 0;
      final seconds = int.tryParse(match.group(2) ?? '') ?? 0;
      final fraction = match.group(3) ?? '0';

      final milliseconds = int.parse(
        fraction.padRight(3, '0').substring(0, 3),
      );

      parsed.add(
        LyricLine(
          Duration(
            minutes: minutes,
            seconds: seconds,
            milliseconds: milliseconds,
          ),
          match.group(4)?.trim() ?? '',
        ),
      );
    }

    parsed.sort((a, b) => a.time.compareTo(b.time));

    setState(() {
      lyrics
        ..clear()
        ..addAll(parsed);
      activeLyricIndex = -1;
    });
  }

  // ============================================================
  // YOUTUBE
  // ============================================================

  Future<void> _searchYouTube() async {
    final query = youtubeQuery.trim();

    if (query.isEmpty) {
      _message('Enter a song or singer name.');
      return;
    }

    if (youtubeApiKey.isEmpty) {
      await _editApiKey();
      if (youtubeApiKey.isEmpty) return;
    }

    setState(() {
      searching = true;
      youtubeResults.clear();
    });

    try {
      final uri = Uri.https(
        'www.googleapis.com',
        '/youtube/v3/search',
        {
          'part': 'snippet',
          'type': 'video',
          'maxResults': '20',
          'q': query,
          'regionCode': 'MM',
          'relevanceLanguage': 'my',
          'safeSearch': 'moderate',
          'key': youtubeApiKey,
        },
      );

      final response = await http.get(uri).timeout(
        const Duration(seconds: 25),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode != 200) {
        final error = data['error']?['message'] ??
            'YouTube API request failed.';
        throw Exception(error);
      }

      final items = data['items'] as List? ?? [];
      final results = <YouTubeSong>[];

      for (final item in items) {
        final id = item['id']?['videoId'];
        final snippet = item['snippet'];

        if (id == null || snippet == null) continue;

        final thumbnails = snippet['thumbnails'];
        final thumbnail = thumbnails?['medium']?['url'] ??
            thumbnails?['default']?['url'] ??
            '';

        results.add(
          YouTubeSong(
            id: id.toString(),
            title: snippet['title']?.toString() ?? 'Unknown',
            channel: snippet['channelTitle']?.toString() ?? '',
            thumbnail: thumbnail.toString(),
          ),
        );
      }

      if (!mounted) return;

      setState(() {
        youtubeResults.addAll(results);
        pageIndex = 7;
      });

      if (results.isEmpty) {
        _message('No YouTube videos found.');
      }
    } catch (e) {
      _message('YouTube Search Error: $e');
    } finally {
      if (mounted) {
        setState(() => searching = false);
      }
    }
  }

  Future<void> _toggleYouTubePlayback() async {
    final controller = youtubeController;
    if (controller == null) return;
    final shouldPlay = !youtubeUiPlaying;
    if (mounted) setState(() => youtubeUiPlaying = shouldPlay);
    try {
      if (shouldPlay) {
        await controller.playVideo();
      } else {
        await controller.pauseVideo();
      }
    } catch (_) {
      // Restore a usable button state; never display a permanent spinner.
      if (mounted) setState(() => youtubeUiPlaying = false);
    }
  }

  Future<void> _closeYouTube() async {
    final old = youtubeController;
    if (old == null) return;
    setState(() {
      youtubeController = null;
      youtubeId = '';
      youtubeTitle = '';
      youtubeChannel = '';
      pageIndex = 0;
    });
    try {
      await old.pauseVideo();
      await old.close();
    } catch (_) {}
  }

  Future<void> _openYoutubeBrowser() async {
    // YouTube is now the active source. Pause local playback without clearing
    // the selected song or queue, and keep the app's current orientation.
    try { await player.pause(); } catch (_) {}
    final localVideo = videoController;
    if (localVideo != null) {
      try { await localVideo.pause(); } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      loading = false;
      pageIndex = 7;
    });
  }

  Future<void> _closeYoutubeBrowser() async {
    if (!mounted) return;
    setState(() {
      pageIndex = 0;
      if (returnToKtvAfterYoutubeSearch) {
        ktvMode = true;
        returnToKtvAfterYoutubeSearch = false;
      }
    });
    if (landscape) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  Future<void> _openYoutubeSearchFromKtv() async {
    // Keep landscape locked while searching; selecting a result returns to KTV.
    setState(() {
      ktvMode = false;
      landscape = true;
      returnToKtvAfterYoutubeSearch = true;
      pageIndex = 7;
    });
    try { await player.pause(); } catch (_) {}
    try { await videoController?.pause(); } catch (_) {}
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _playYouTube(YouTubeSong song) async {
    // YouTube becomes the active source. Pause (but retain) local playback.
    try { await player.pause(); } catch (_) {}
    final localVideo = videoController;
    if (localVideo != null) {
      try { await localVideo.pause(); } catch (_) {}
    }

    final oldYouTube = youtubeController;
    youtubeController = null;

    if (oldYouTube != null) {
      try {
        await oldYouTube.close();
      } catch (_) {}
    }

    final controller = YoutubePlayerController.fromVideoId(
      videoId: song.id,
      autoPlay: false,
      params: const YoutubePlayerParams(
        origin: 'https://www.youtube-nocookie.com',
        showControls: true,
        showFullscreenButton: true,
        playsInline: true,
        strictRelatedVideos: true,
      ),
    );

    if (!mounted) {
      await controller.close();
      return;
    }

    setState(() {
      youtubeController = controller;
      youtubeId = song.id;
      youtubeTitle = song.title;
      youtubeChannel = song.channel;
      youtubeUiPlaying = false;
      pageIndex = 0;
      if (returnToKtvAfterYoutubeSearch) {
        ktvMode = true;
        returnToKtvAfterYoutubeSearch = false;
      }
    });
  }

  // ============================================================
  // DISPLAY / NAVIGATION
  // ============================================================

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

  void _message(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  List<KTVSong> get filteredSongs {
    return library.where((song) {
      final query = searchText.toLowerCase().trim();

      final matchesText = query.isEmpty ||
          song.name.toLowerCase().contains(query) ||
          song.artist.toLowerCase().contains(query);

      return matchesText;
    }).toList();
  }

  String searchText = '';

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

              if (ktvMode) return _ktvModePage();
              return Column(
                children: [
                  _topBar(),
                  Expanded(child: Row(children: [
                    if (wide) _sidebar(),
                    Expanded(child: _pageContent(wide)),
                    if (wide) _queuePanel(),
                  ])),
                  if (pageIndex != 7) _bottomPlayer(),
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
      height: 62,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: panel,
      child: Row(
        children: [
          const Icon(Icons.graphic_eq, color: blue, size: 30),
          const SizedBox(width: 8),
          const Text(
            'MY KTV PLAYER',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              letterSpacing: 1.1,
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Open YouTube KTV Browser',
            onPressed: _openYoutubeBrowser,
            icon: const Icon(Icons.search, color: Colors.red),
          ),
          IconButton(
            tooltip: 'Import Video',
            onPressed: _pickVideo,
            icon: const Icon(Icons.video_library_outlined),
          ),
          IconButton(
            tooltip: 'Enter Professional KTV Mode',
            onPressed: _enterKtvMode,
            icon: const Icon(Icons.tv, color: Color(0xFFFFB547)),
          ),
          IconButton(
            tooltip: 'TV Fullscreen',
            onPressed: _toggleLandscape,
            icon: const Icon(Icons.screen_rotation_alt),
          ),
        ],
      ),
    );
  }

  Widget _sidebar() {
    return Container(
      width: 185,
      color: panel,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _navItem(Icons.home, 'Home', 0),
          _navItem(Icons.library_music, 'Local Library', 1),
          _navItem(Icons.queue_music, 'Queue', 2),
          _navItem(Icons.lyrics, 'Lyrics', 3),
          _navItem(Icons.mic, 'Mic Control', 4),
          _navItem(Icons.auto_awesome, 'AI Vocal', 5),
          _navItem(Icons.smart_display, 'YouTube KTV', 7),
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
      padding: const EdgeInsets.symmetric(vertical: 3),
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
            fontSize: 12,
          ),
        ),
        onTap: () {
          if (index == 7) {
            _openYoutubeBrowser();
          } else {
            setState(() => pageIndex = index);
          }
        },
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
      case 7:
        return KtvYoutubeBrowserScreen(onClose: _closeYoutubeBrowser);
      default:
        return _homePage(wide);
    }
  }

  // ============================================================
  // PROFESSIONAL KTV MODE - independent stage layout
  // ============================================================

  Future<void> _enterKtvMode() async {
    setState(() => ktvMode = true);
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _exitKtvMode() async {
    setState(() => ktvMode = false);
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Widget _ktvModePage() {
    final isYoutube = youtubeController != null;
    final title = isYoutube ? youtubeTitle : currentTitle;
    final artist = isYoutube ? youtubeChannel : currentArtist;
    return Container(
      color: const Color(0xFF070A12),
      child: Column(children: [
        Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          color: const Color(0xFF101827),
          child: Row(children: [
            const Icon(Icons.graphic_eq, color: Color(0xFFFFB547), size: 27),
            const SizedBox(width: 9),
            const Text('MY KTV', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 2)),
            const SizedBox(width: 14),
            Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF173D32), borderRadius: BorderRadius.circular(20)), child: const Text('● LIVE KTV', style: TextStyle(color: Color(0xFF75E5B4), fontSize: 10, fontWeight: FontWeight.bold))),
            const Spacer(),
            IconButton(onPressed: _openYoutubeSearchFromKtv, tooltip: 'Find YouTube Song', icon: const Icon(Icons.search, color: Colors.white70)),
            IconButton(onPressed: _exitKtvMode, tooltip: 'Exit KTV Mode', icon: const Icon(Icons.close_fullscreen, color: Color(0xFFFFB547))),
          ]),
        ),
        Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(flex: 7, child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
            Expanded(child: Container(width: double.infinity, decoration: BoxDecoration(color: const Color(0xFF101827), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFF26334A))), clipBehavior: Clip.antiAlias,
              child: isYoutube
                ? YoutubePlayer(controller: youtubeController!, aspectRatio: 16 / 9)
                : videoController != null && videoController!.value.isInitialized
                  ? AspectRatio(aspectRatio: videoController!.value.aspectRatio, child: VideoPlayer(videoController!))
                  : localAudioSelected
                    ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.music_note, size: 52, color: Color(0xFFFFB547)), const SizedBox(height: 10), Text(currentTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)), const SizedBox(height: 8), IconButton.filled(onPressed: _togglePlay, iconSize: 34, icon: Icon(player.playing ? Icons.pause : Icons.play_arrow))]))
                    : Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.music_video, size: 48, color: Color(0xFF52617A)), const SizedBox(height: 8), const Text('Choose a song to start KTV', style: TextStyle(color: Colors.white70)), const SizedBox(height: 10), FilledButton.icon(onPressed: _openYoutubeSearchFromKtv, icon: const Icon(Icons.search), label: const Text('Find YouTube Song'))])))),
            const SizedBox(height: 10),
            Container(width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), decoration: BoxDecoration(color: const Color(0xFF141E30), borderRadius: BorderRadius.circular(11)), child: Row(children: [const Icon(Icons.music_note, color: Color(0xFFFFB547)), const SizedBox(width: 9), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title.isEmpty ? 'No song selected' : title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)), Text(artist.isEmpty ? 'Ready for karaoke' : artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 10))])), if (isYoutube) IconButton(onPressed: _toggleYouTubePlayback, tooltip: 'Play / Pause YouTube', icon: const Icon(Icons.play_arrow, color: Color(0xFFFFB547), size: 29)), if (isYoutube) IconButton(onPressed: _closeYouTube, tooltip: 'Close YouTube', icon: const Icon(Icons.close, color: Colors.white70))])),
          ]))),
          Expanded(flex: 4, child: Container(margin: const EdgeInsets.fromLTRB(0, 12, 12, 12), padding: const EdgeInsets.all(13), decoration: BoxDecoration(color: const Color(0xFF101827), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFF26334A))), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [Icon(Icons.tune, color: Color(0xFFFFB547)), SizedBox(width: 8), Text('SOUND CONTROL', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.1, fontSize: 12))]),
            const SizedBox(height: 12),
            _ktvSlider('MUSIC', musicVolume, (v) { setState(() => musicVolume = v); player.setVolume(v); videoController?.setVolume(v); }, Icons.music_note),
            _ktvSlider('MIC', micVolume, (v) => setState(() => micVolume = v), Icons.mic),
            _ktvSlider('ECHO', echoValue, (v) => setState(() => echoValue = v), Icons.graphic_eq),
            _ktvSlider('REVERB', reverbValue, (v) => setState(() => reverbValue = v), Icons.surround_sound),
            const Spacer(),
            Container(width: double.infinity, padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: const Color(0xFF352719), borderRadius: BorderRadius.circular(8)), child: const Text('Vocal DSP engine is not connected yet. MIC / ECHO / REVERB are currently visual controls.', style: TextStyle(color: Color(0xFFFFC982), fontSize: 10))),
          ]))),
        ])),
      ]),
    );
  }

  Widget _ktvSlider(String label, double value, ValueChanged<double> onChanged, IconData icon) {
    return Padding(padding: const EdgeInsets.only(bottom: 7), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(icon, size: 16, color: const Color(0xFFFFB547)), const SizedBox(width: 7), Expanded(child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1))), Text('${(value * 100).round()}%', style: const TextStyle(fontSize: 11, color: Colors.white70))]),
      SliderTheme(data: SliderThemeData(trackHeight: 3, activeTrackColor: const Color(0xFFFFB547), thumbColor: const Color(0xFFFFD28A), inactiveTrackColor: Colors.white12, overlayColor: const Color(0x33FFB547)), child: Slider(value: value, onChanged: onChanged)),
    ]));
  }

  // ============================================================
  // HOME
  // ============================================================

  Widget _homePage(bool wide) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _nowPlayingArea(),
          const SizedBox(height: 16),
          const Text(
            'KARAOKE SOURCES',
            style: TextStyle(
              color: blue,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: wide ? 3 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.55,
            children: [
              _featureCard(
                Icons.library_music,
                'Local Music',
                'Import audio files',
                _pickAudio,
              ),
              _featureCard(
                Icons.video_library,
                'Local Video',
                'Import karaoke video',
                _pickVideo,
              ),
              _featureCard(
                Icons.smart_display,
                'YouTube KTV',
                'Built-in browser + Live DSP',
                _openYoutubeBrowser,
              ),
              _featureCard(
                Icons.lyrics,
                'Lyrics',
                'Load LRC file',
                _pickLyrics,
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            'Recently Added',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 17,
            ),
          ),
          const SizedBox(height: 8),
          if (library.isEmpty)
            const Text(
              'No local songs imported yet.',
              style: TextStyle(color: Colors.white54),
            )
          else
            ...library.take(5).toList().asMap().entries.map((entry) {
              final index = entry.key;
              return _songTile(entry.value, index);
            }),
        ],
      ),
    );
  }

  Widget _nowPlayingArea() {
    // YouTube is displayed in its own embedded player.
    // Its built-in controls are the only YouTube controls.
    if (youtubeController != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: const BoxDecoration(
              color: panel,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(12),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  youtubeTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                if (youtubeChannel.isNotEmpty)
                  Text(
                    youtubeChannel,
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ),
          ClipRRect(
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(12),
            ),
            child: YoutubePlayer(
              controller: youtubeController!,
              aspectRatio: 16 / 9,
            ),
          ),
        ],
      );
    }

    final controller = videoController;

    if (controller != null) {
      if (!controller.value.isInitialized) {
        return const SizedBox(
          height: 180,
          child: Center(child: CircularProgressIndicator()),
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
                iconSize: 34,
                onPressed: () async {
                  if (controller.value.isPlaying) {
                    await controller.pause();
                  } else {
                    await controller.play();
                  }
                  if (mounted) setState(() {});
                },
                icon: Icon(
                  controller.value.isPlaying
                      ? Icons.pause
                      : Icons.play_arrow,
                ),
              ),
              Positioned(
                bottom: 0,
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

    // No decorative hero banner: keep the home screen compact.
    return const SizedBox.shrink();
  }

  Widget _featureCard(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback action,
  ) {
    return InkWell(
      onTap: action,
      borderRadius: BorderRadius.circular(14),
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
            const SizedBox(height: 8),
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

  // ============================================================
  // LOCAL LIBRARY
  // ============================================================

  Widget _libraryPage() {
    final filtered = filteredSongs;

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Local Music Library',
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton.filled(
                onPressed: _pickAudio,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          TextField(
            onChanged: (value) => setState(() => searchText = value),
            decoration: InputDecoration(
              hintText: 'Search song or singer',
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
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '${filtered.length} songs',
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('No songs found'))
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final song = filtered[index];
                      final originalIndex = library.indexOf(song);
                      return _songTile(song, originalIndex);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _songTile(KTVSong song, int index) {
    final active = index == selectedIndex && localAudioSelected;

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: active
            ? blue.withValues(alpha: 0.12)
            : panel,
        borderRadius: BorderRadius.circular(11),
      ),
      child: ListTile(
        leading: Icon(
          Icons.music_note,
          color: active ? blue : Colors.white60,
        ),
        title: Text(
          song.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: active ? blue : Colors.white,
            fontWeight: active
                ? FontWeight.bold
                : FontWeight.normal,
          ),
        ),
        subtitle: Text(
          song.artist.isEmpty
              ? 'Artist not assigned'
              : song.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: () => _playSong(index),
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'play') _playSong(index);
            if (value == 'next') _playNextInQueue(index);
            if (value == 'artist') _editArtist(index);
            if (value == 'remove') _removeSong(index);
          },
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: 'play',
              child: Text('Play Now'),
            ),
            PopupMenuItem(
              value: 'next',
              child: Text('Play Next'),
            ),
            PopupMenuItem(
              value: 'artist',
              child: Text('Edit Artist'),
            ),
            PopupMenuItem(
              value: 'remove',
              child: Text('Remove'),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // YOUTUBE SEARCH PAGE
  // ============================================================

  Widget _youtubePage() {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          const Row(
            children: [
              Icon(
                Icons.smart_display,
                color: Colors.red,
                size: 27,
              ),
              SizedBox(width: 8),
              Text(
                'YouTube Karaoke Search',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            onChanged: (value) => youtubeQuery = value,
            onSubmitted: (_) => _searchYouTube(),
            decoration: InputDecoration(
              hintText: 'Song name or singer name',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: panel,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              suffixIcon: IconButton(
                onPressed: searching ? null : _searchYouTube,
                icon: const Icon(Icons.arrow_forward),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Icons.info_outline,
                size: 15,
                color: Colors.white54,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  youtubeApiKey.isEmpty
                      ? 'API Key required. Add it in Settings.'
                      : 'Search using your YouTube Data API v3 key.',
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (searching) const LinearProgressIndicator(),
          Expanded(
            child: youtubeResults.isEmpty
                ? const Center(
                    child: Text(
                      'Search for a song or artist.\n'
                      'Select a result to open it in the player.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white54),
                    ),
                  )
                : ListView.builder(
                    itemCount: youtubeResults.length,
                    itemBuilder: (context, index) {
                      final song = youtubeResults[index];

                      return Card(
                        color: panel,
                        margin: const EdgeInsets.only(bottom: 9),
                        child: ListTile(
                          contentPadding: const EdgeInsets.all(8),
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(7),
                            child: SizedBox(
                              width: 105,
                              height: 65,
                              child: song.thumbnail.isEmpty
                                  ? const Icon(Icons.music_video)
                                  : Image.network(
                                      song.thumbnail,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) =>
                                          const Icon(Icons.music_video),
                                    ),
                            ),
                          ),
                          title: Text(
                            song.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                          subtitle: Text(
                            song.channel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(
                            Icons.play_circle_fill,
                            color: blue,
                            size: 30,
                          ),
                          onTap: () => _playYouTube(song),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // QUEUE
  // ============================================================

  Widget _queuePage() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(15),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Play Queue',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: library.isEmpty ? null : _clearQueue,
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
          child: library.isEmpty
              ? const Center(child: Text('Queue is empty'))
              : ReorderableListView.builder(
                  itemCount: library.length,
                  onReorder: (oldIndex, newIndex) {
                    setState(() {
                      if (newIndex > oldIndex) newIndex--;

                      final item = library.removeAt(oldIndex);
                      library.insert(newIndex, item);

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
                      key: ValueKey(
                        '${library[index].path}-$index',
                      ),
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: index == selectedIndex &&
                                localAudioSelected
                            ? panel2
                            : panel,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ListTile(
                        leading: Text('${index + 1}'),
                        title: Text(
                          library[index].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(library[index].artist),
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

  // ============================================================
  // LYRICS PAGE
  // ============================================================

  Widget _lyricsPage() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(15),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Karaoke Lyrics',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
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
                    'No lyrics loaded.\n'
                    'Import an .lrc file to sync lyrics.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  itemCount: lyrics.length,
                  itemBuilder: (context, index) {
                    final active = index == activeLyricIndex;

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
                ),
        ),
      ],
    );
  }

  // ============================================================
  // MIC CONTROL
  // ============================================================

  Widget _micPage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Mic & Sound Control',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 15),
          _sliderPanel(
            'Music Volume',
            musicVolume,
            (value) {
              setState(() => musicVolume = value);

              // Apply volume to local audio and local video.
              // YouTube volume remains controlled by YouTube.
              player.setVolume(value);
              videoController?.setVolume(value);
            },
            Icons.volume_up,
          ),
          _sliderPanel(
            'Mic Volume (UI only)',
            micVolume,
            (value) => setState(() => micVolume = value),
            Icons.mic,
          ),
          _sliderPanel(
            'Echo (UI only)',
            echoValue,
            (value) => setState(() => echoValue = value),
            Icons.graphic_eq,
          ),
          _sliderPanel(
            'Reverb (UI only)',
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
              'Music Volume controls local audio and local video. '
              'YouTube volume is controlled inside the YouTube player. '
              'Mic Volume, Echo and Reverb are display controls only.',
              style: TextStyle(
                color: Colors.orangeAccent,
                fontSize: 12,
              ),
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
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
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

  // ============================================================
  // AI VOCAL PAGE
  // ============================================================

// ============================================================
// AI VOCAL PAGE
// HT-Demucs Model Management Screen
// ============================================================

Widget _aiPage() {
  return const AIVocalScreen();
}

  // ============================================================
  // SETTINGS PAGE
  // ============================================================

  Widget _settingsPage() {
    return ListView(
      padding: const EdgeInsets.all(17),
      children: [
        const Text(
          'Settings',
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        ListTile(
          tileColor: panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          leading: const Icon(Icons.key, color: blue),
          title: const Text('YouTube Data API v3 Key'),
          subtitle: Text(
            youtubeApiKey.isEmpty
                ? 'Not configured'
                : 'Saved on this device',
          ),
          trailing: const Icon(Icons.edit),
          onTap: _editApiKey,
        ),
        const SizedBox(height: 10),
        ListTile(
          tileColor: panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          leading: const Icon(
            Icons.screen_rotation,
            color: blue,
          ),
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
            repeatOne
                ? 'Repeat One'
                : repeatAll
                    ? 'Repeat All'
                    : 'Off',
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

  // ============================================================
  // LOCAL PLAYER CONTROL BAR
  //
  // This bar controls ONLY local audio or local MP4.
  // It is always visible, even when YouTube is open.
  // ============================================================

  Widget _bottomPlayer() {
    final activeYouTube = youtubeController;
    if (activeYouTube != null) {
      return Container(
        color: panel,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(children: [
          const Icon(Icons.smart_display, color: blue),
          const SizedBox(width: 8),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(youtubeTitle.isEmpty ? 'YouTube KTV' : youtubeTitle,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(youtubeChannel.isEmpty ? 'YouTube playback' : youtubeChannel,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white54, fontSize: 10)),
            ],
          )),
          IconButton(
            tooltip: 'Play / Pause YouTube',
            onPressed: _toggleYouTubePlayback,
            icon: const Icon(Icons.play_arrow, color: blue, size: 30),
          ),
          IconButton(
            tooltip: 'Close YouTube',
            onPressed: _closeYouTube,
            icon: const Icon(Icons.close, color: Colors.white70),
          ),
        ]),
      );
    }

    final controller = videoController;

    // Local MP4 control bar.
    if (controller != null) {
      final initialized = controller.value.isInitialized;
      final playing = initialized && controller.value.isPlaying;
      final duration = initialized
          ? controller.value.duration
          : Duration.zero;
      final position = initialized
          ? controller.value.position
          : Duration.zero;

      return Container(
        color: panel,
        padding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (initialized)
              VideoProgressIndicator(
                controller,
                allowScrubbing: true,
                padding: const EdgeInsets.symmetric(vertical: 5),
              ),
            Row(
              children: [
                const Icon(Icons.video_file, color: blue),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        currentTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        initialized
                            ? '${_formatTime(position)} / '
                                '${_formatTime(duration)}'
                            : 'Loading local video...',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: !initialized
                      ? null
                      : () async {
                          await controller.seekTo(Duration.zero);
                          await controller.play();
                          if (mounted) setState(() {});
                        },
                  icon: const Icon(Icons.skip_previous),
                ),
                IconButton.filled(
                  onPressed: !initialized
                      ? null
                      : () async {
                          if (controller.value.isPlaying) {
                            await controller.pause();
                          } else {
                            await controller.play();
                          }
                          if (mounted) setState(() {});
                        },
                  icon: Icon(
                    playing ? Icons.pause : Icons.play_arrow,
                  ),
                ),
                IconButton(
                  onPressed: !initialized
                      ? null
                      : () async {
                          final target = controller.value.position +
                              const Duration(seconds: 10);

                          final total = controller.value.duration;

                          await controller.seekTo(
                            target > total ? total : target,
                          );

                          if (mounted) setState(() {});
                        },
                  icon: const Icon(Icons.skip_next),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // Local audio control bar.
    return Container(
      color: panel,
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),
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
                        .clamp(0.0, maxValue)
                        .toDouble(),
                    max: maxValue,
                    onChanged: !localAudioSelected ||
                            total.inMilliseconds <= 0
                        ? null
                        : (value) {
                            player.seek(
                              Duration(
                                milliseconds: value.round(),
                              ),
                            );
                          },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                    ),
                    child: Row(
                      mainAxisAlignment:
                          MainAxisAlignment.spaceBetween,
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
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      currentTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      currentArtist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: localAudioSelected ? _playPrevious : null,
                icon: const Icon(Icons.skip_previous),
              ),
              StreamBuilder<PlayerState>(
                stream: player.playerStateStream,
                builder: (context, snapshot) {
                  final playing =
                      localAudioSelected &&
                      (snapshot.data?.playing ?? false);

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
                            playing
                                ? Icons.pause
                                : Icons.play_arrow,
                          ),
                  );
                },
              ),
              IconButton(
                onPressed: localAudioSelected ? _playNext : null,
                icon: const Icon(Icons.skip_next),
              ),
              IconButton(
                onPressed: _cycleRepeat,
                icon: Icon(
                  Icons.repeat,
                  color: repeatOne || repeatAll
                      ? blue
                      : Colors.white54,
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
    final seconds = duration.inSeconds
        .remainder(60)
        .toString()
        .padLeft(2, '0');

    return '$minutes:$seconds';
  }

  // ============================================================
  // BOTTOM NAVIGATION
  // ============================================================

  Widget _bottomNavigation() {
    const destinations = [
      NavigationDestination(
        icon: Icon(Icons.home),
        label: 'Home',
      ),
      NavigationDestination(
        icon: Icon(Icons.library_music),
        label: 'Music',
      ),
      NavigationDestination(
        icon: Icon(Icons.queue_music),
        label: 'Queue',
      ),
      NavigationDestination(
        icon: Icon(Icons.lyrics),
        label: 'Lyrics',
      ),
      NavigationDestination(
        icon: Icon(Icons.mic),
        label: 'Mic',
      ),
      NavigationDestination(
        icon: Icon(Icons.auto_awesome),
        label: 'AI',
      ),
      NavigationDestination(
        icon: Icon(Icons.settings),
        label: 'Settings',
      ),
      NavigationDestination(
        icon: Icon(Icons.smart_display),
        label: 'YouTube KTV',
      ),
    ];

    return NavigationBar(
      selectedIndex: pageIndex,
      onDestinationSelected: (index) {
        if (index == 7) {
          _openYoutubeBrowser();
        } else {
          setState(() => pageIndex = index);
        }
      },
      destinations: destinations,
    );
  }

  // ============================================================
  // DESKTOP QUEUE PANEL
  // ============================================================

  Widget _queuePanel() {
    return Container(
      width: 245,
      decoration: const BoxDecoration(
        color: panel,
        border: Border(
          left: BorderSide(color: Colors.white10),
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(13),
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
                Text('${library.length} songs'),
              ],
            ),
          ),
          Expanded(
            child: library.isEmpty
                ? const Center(
                    child: Text(
                      'Queue is empty',
                      style: TextStyle(color: Colors.white38),
                    ),
                  )
                : ListView.builder(
                    itemCount: library.length,
                    itemBuilder: (context, index) {
                      return ListTile(
                        dense: true,
                        selected: index == selectedIndex &&
                            localAudioSelected,
                        title: Text(
                          library[index].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: index == selectedIndex &&
                                    localAudioSelected
                                ? blue
                                : null,
                            fontSize: 12,
                          ),
                        ),
                        onTap: () => _playSong(index),
                      );
                    },
                  ),
          ),
          TextButton(
            onPressed: library.isEmpty ? null : _clearQueue,
            child: const Text('Clear Queue'),
          ),
        ],
      ),
    );
  }
}
