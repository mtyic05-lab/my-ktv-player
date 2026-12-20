
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyKTVPlayer());
}

class KTVTrack {
  final String name;
  final String path;

  const KTVTrack({
    required this.name,
    required this.path,
  });
}

class MyKTVPlayer extends StatelessWidget {
  const MyKTVPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My KTV Player',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF101018),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB388FF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const MainScreen(),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final AudioPlayer player = AudioPlayer();
  final List<KTVTrack> queue = [];

  int selectedIndex = 0;
  bool isPicking = false;
  bool isShuffle = false;
  LoopMode loopMode = LoopMode.off;

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  Future<bool> confirmExit() async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: const Color(0xFF242432),
            title: const Text('Exit My KTV Player?'),
            content: const Text(
              'Are you sure you want to close the application?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('CANCEL'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('EXIT'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> pickSongs() async {
    if (isPicking) return;

    setState(() => isPicking = true);

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: true,
      );

      if (result == null || result.files.isEmpty) return;

      final newTracks = <KTVTrack>[];

      for (final file in result.files) {
        final path = file.path;
        if (path == null || !File(path).existsSync()) continue;

        final alreadyAdded = queue.any((track) => track.path == path);
        final alreadyInNew = newTracks.any((track) => track.path == path);

        if (alreadyAdded || alreadyInNew) continue;

        newTracks.add(
          KTVTrack(
            name: file.name,
            path: path,
          ),
        );
      }

      if (newTracks.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No new audio files were selected.'),
            ),
          );
        }
        return;
      }

      final wasEmpty = queue.isEmpty;
      final sources = newTracks
          .map((track) => AudioSource.file(track.path))
          .toList();

      if (wasEmpty) {
        await player.setAudioSources(
          sources,
          initialIndex: 0,
          initialPosition: Duration.zero,
          useLazyPreparation: true,
        );
      } else {
        await player.addAudioSources(sources);
      }

      if (!mounted) return;

      setState(() {
        queue.addAll(newTracks);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${newTracks.length} song(s) added to Queue.'),
        ),
      );

      if (wasEmpty) {
        await playSong(0);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not add songs: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => isPicking = false);
      }
    }
  }

  Future<void> playSong(int index) async {
    if (index < 0 || index >= queue.length) return;

    try {
      await player.seek(
        Duration.zero,
        index: index,
      );
      await player.play();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Playback error: $e')),
        );
      }
    }
  }

  Future<void> togglePlayPause() async {
    if (queue.isEmpty) {
      await pickSongs();
      return;
    }

    if (player.playing) {
      await player.pause();
    } else {
      if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero, index: 0);
      }
      await player.play();
    }
  }

  Future<void> playNext() async {
    if (player.hasNext) {
      await player.seekToNext();
    } else if (queue.isNotEmpty) {
      await player.seek(Duration.zero, index: 0);
      await player.play();
    }
  }

  Future<void> playPrevious() async {
    if (player.hasPrevious) {
      await player.seekToPrevious();
    } else if (queue.isNotEmpty) {
      await player.seek(Duration.zero, index: 0);
    }
  }

  Future<void> removeSong(int index) async {
    if (index < 0 || index >= queue.length) return;

    try {
      final currentIndex = player.currentIndex ?? 0;
      final wasPlaying = player.playing;
      final updatedQueue = List<KTVTrack>.from(queue)
        ..removeAt(index);

      if (updatedQueue.isEmpty) {
        await player.stop();
        await player.clearAudioSources();
        setState(() => queue.clear());
        return;
      }

      int nextIndex = currentIndex;

      if (index < currentIndex) {
        nextIndex--;
      } else if (index == currentIndex && nextIndex >= updatedQueue.length) {
        nextIndex = updatedQueue.length - 1;
      }

      await player.setAudioSources(
        updatedQueue
            .map((track) => AudioSource.file(track.path))
            .toList(),
        initialIndex: nextIndex.clamp(0, updatedQueue.length - 1),
        initialPosition: Duration.zero,
        useLazyPreparation: true,
      );

      setState(() {
        queue
          ..clear()
          ..addAll(updatedQueue);
      });

      if (wasPlaying || index == currentIndex) {
        await player.play();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not remove song: $e')),
        );
      }
    }
  }

  Future<void> reorderSongs(int oldIndex, int newIndex) async {
    if (oldIndex == newIndex) return;

    if (newIndex > oldIndex) {
      newIndex--;
    }

    setState(() {
      final item = queue.removeAt(oldIndex);
      queue.insert(newIndex, item);
    });

    try {
      await player.moveAudioSource(oldIndex, newIndex);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Queue reorder error: $e')),
        );
      }
    }
  }

  Future<void> toggleShuffle() async {
    isShuffle = !isShuffle;
    await player.setShuffleModeEnabled(isShuffle);
    if (mounted) setState(() {});
  }

  Future<void> changeRepeatMode() async {
    if (loopMode == LoopMode.off) {
      loopMode = LoopMode.all;
    } else if (loopMode == LoopMode.all) {
      loopMode = LoopMode.one;
    } else {
      loopMode = LoopMode.off;
    }

    await player.setLoopMode(loopMode);
    if (mounted) setState(() {});
  }

  String formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60);
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  Widget buildNowPlaying() {
    return StreamBuilder<int?>(
      stream: player.currentIndexStream,
      builder: (context, indexSnapshot) {
        final index = indexSnapshot.data;
        final currentTrack =
            index != null && index >= 0 && index < queue.length
                ? queue[index]
                : null;

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF242432),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            children: [
              const Icon(
                Icons.album,
                size: 65,
                color: Color(0xFFB388FF),
              ),
              const SizedBox(height: 10),
              Text(
                currentTrack?.name ?? 'No song selected',
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                currentTrack == null
                    ? 'Choose songs from your library'
                    : 'Track ${(index ?? 0) + 1} of ${queue.length}',
                style: const TextStyle(color: Colors.white54),
              ),
              const SizedBox(height: 18),
              StreamBuilder<Duration>(
                stream: player.positionStream,
                builder: (context, positionSnapshot) {
                  final position =
                      positionSnapshot.data ?? Duration.zero;
                  final duration = player.duration ?? Duration.zero;
                  final maxValue =
                      duration.inMilliseconds.toDouble();
                  final currentValue = position.inMilliseconds
                      .toDouble()
                      .clamp(0.0, maxValue > 0 ? maxValue : 1.0);

                  return Column(
                    children: [
                      Slider(
                        value: currentTrack == null ? 0 : currentValue,
                        min: 0,
                        max: maxValue > 0 ? maxValue : 1,
                        onChanged: currentTrack == null
                            ? null
                            : (value) {
                                player.seek(
                                  Duration(
                                    milliseconds: value.round(),
                                  ),
                                );
                              },
                      ),
                      Row(
                        mainAxisAlignment:
                            MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            formatDuration(position),
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            formatDuration(duration),
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Shuffle',
                    onPressed: toggleShuffle,
                    icon: Icon(
                      Icons.shuffle,
                      color: isShuffle
                          ? const Color(0xFFB388FF)
                          : Colors.white54,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Previous',
                    onPressed: playPrevious,
                    icon: const Icon(
                      Icons.skip_previous,
                      size: 35,
                    ),
                  ),
                  StreamBuilder<PlayerState>(
                    stream: player.playerStateStream,
                    builder: (context, snapshot) {
                      final playing =
                          snapshot.data?.playing ?? false;

                      return IconButton(
                        tooltip: playing ? 'Pause' : 'Play',
                        onPressed: togglePlayPause,
                        icon: Icon(
                          playing
                              ? Icons.pause_circle_filled
                              : Icons.play_circle_fill,
                          size: 55,
                          color: const Color(0xFFB388FF),
                        ),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: 'Next',
                    onPressed: playNext,
                    icon: const Icon(
                      Icons.skip_next,
                      size: 35,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Repeat',
                    onPressed: changeRepeatMode,
                    icon: Icon(
                      loopMode == LoopMode.one
                          ? Icons.repeat_one
                          : Icons.repeat,
                      color: loopMode == LoopMode.off
                          ? Colors.white54
                          : const Color(0xFFB388FF),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget buildHomePage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          const Row(
            children: [
              Icon(
                Icons.mic,
                color: Color(0xFFB388FF),
                size: 34,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'MY KTV PLAYER',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              Icon(
                Icons.bluetooth,
                color: Colors.lightBlueAccent,
              ),
            ],
          ),
          const SizedBox(height: 28),
          const Text(
            'Welcome Back!',
            style: TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your personal karaoke music system',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 28),
          featureCard(
            icon: Icons.music_note,
            title: 'Music Player',
            subtitle: 'Choose songs and play your Queue',
            color: const Color(0xFF7954D6),
            onTap: () async {
              setState(() => selectedIndex = 2);
              if (queue.isEmpty) await pickSongs();
            },
          ),
          featureCard(
            icon: Icons.auto_awesome,
            title: 'AI Vocal Remover',
            subtitle: 'Create karaoke instrumental tracks',
            color: const Color(0xFF008F83),
            onTap: () => setState(() => selectedIndex = 1),
          ),
          featureCard(
            icon: Icons.smart_display,
            title: 'YouTube Video',
            subtitle: 'Official YouTube player integration',
            color: const Color(0xFFB9364D),
            onTap: () {
              showInfo('YouTube integration will be connected later.');
            },
          ),
          featureCard(
            icon: Icons.speaker,
            title: 'JBL Speaker',
            subtitle: 'Connect your PartyBox using Bluetooth or AUX',
            color: const Color(0xFF346CB5),
            onTap: () {
              showInfo(
                'Connect your phone to JBL PartyBox from Android Bluetooth settings.',
              );
            },
          ),
          const SizedBox(height: 25),
          const Text(
            'NOW PLAYING',
            style: TextStyle(
              color: Colors.white54,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          buildNowPlaying(),
          const SizedBox(height: 25),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'PLAY QUEUE',
                style: TextStyle(
                  color: Colors.white54,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                ),
              ),
              TextButton(
                onPressed: () => setState(() => selectedIndex = 2),
                child: const Text('View Queue'),
              ),
            ],
          ),
          Text(
            '${queue.length} song(s) in Queue',
            style: const TextStyle(color: Colors.white60),
          ),
          const SizedBox(height: 20),
          const Center(
            child: Text(
              'Developed by Moe Tain Yan',
              style: TextStyle(
                color: Colors.white38,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget featureCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      child: Material(
        color: const Color(0xFF20202C),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(17),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, color: color, size: 27),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right,
                  color: Colors.white54,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget buildAIPage() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: const [
        SizedBox(height: 15),
        Icon(
          Icons.auto_awesome,
          size: 45,
          color: Color(0xFFB388FF),
        ),
        SizedBox(height: 15),
        Text(
          'AI Vocal Remover',
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.bold,
          ),
        ),
        SizedBox(height: 8),
        Text(
          'Separate vocals from music using an AI model.',
          style: TextStyle(color: Colors.white60),
        ),
        SizedBox(height: 28),
        Card(
          color: Color(0xFF20202C),
          child: Padding(
            padding: EdgeInsets.all(22),
            child: Column(
              children: [
                Icon(
                  Icons.psychology,
                  size: 65,
                  color: Color(0xFFB388FF),
                ),
                SizedBox(height: 12),
                Text(
                  'Offline AI Model',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Model not installed yet',
                  style: TextStyle(color: Colors.orangeAccent),
                ),
                SizedBox(height: 15),
                Text(
                  'The AI engine and model downloader will be connected in a later development step.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 22),
        Text(
          'Saved Output',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        SizedBox(height: 12),
        ListTile(
          leading: Icon(Icons.music_note),
          title: Text('Original.mp3'),
          tileColor: Color(0xFF20202C),
        ),
        SizedBox(height: 8),
        ListTile(
          leading: Icon(Icons.graphic_eq),
          title: Text('Instrumental.mp3'),
          tileColor: Color(0xFF20202C),
        ),
        SizedBox(height: 10),
        Text(
          'Vocal.mp3 will not be retained.',
          style: TextStyle(
            color: Colors.greenAccent,
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  Widget buildLibraryPage() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Music Library / Queue',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Add songs',
                onPressed: isPicking ? null : pickSongs,
                icon: isPicking
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(
                        Icons.add_circle,
                        color: Color(0xFFB388FF),
                        size: 30,
                      ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Text(
                '${queue.length} song(s)',
                style: const TextStyle(color: Colors.white54),
              ),
              const Spacer(),
              const Text(
                'Drag to reorder',
                style: TextStyle(
                  color: Colors.white38,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: queue.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.library_music,
                        size: 65,
                        color: Color(0xFFB388FF),
                      ),
                      const SizedBox(height: 15),
                      const Text(
                        'Your Queue is empty',
                        style: TextStyle(fontSize: 18),
                      ),
                      const SizedBox(height: 15),
                      FilledButton.icon(
                        onPressed: isPicking ? null : pickSongs,
                        icon: const Icon(Icons.add),
                        label: const Text('Add Music'),
                      ),
                    ],
                  ),
                )
              : ReorderableListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                  itemCount: queue.length,
                  onReorder: reorderSongs,
                  itemBuilder: (context, index) {
                    final track = queue[index];

                    return ListTile(
                      key: ValueKey(track.path),
                      onTap: () => playSong(index),
                      leading: StreamBuilder<int?>(
                        stream: player.currentIndexStream,
                        builder: (context, snapshot) {
                          final isCurrent = snapshot.data == index;
                          return Icon(
                            isCurrent
                                ? Icons.graphic_eq
                                : Icons.music_note,
                            color: isCurrent
                                ? const Color(0xFFB388FF)
                                : Colors.white54,
                          );
                        },
                      ),
                      title: Text(
                        track.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        'Track ${index + 1}',
                        style: const TextStyle(
                          color: Colors.white38,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove from Queue',
                        onPressed: () => removeSong(index),
                        icon: const Icon(
                          Icons.close,
                          color: Colors.white54,
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (queue.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: isPicking ? null : pickSongs,
                    icon: const Icon(Icons.add),
                    label: const Text('Add Songs'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => playSong(0),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Play Queue'),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget buildSettingsPage() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: const [
        SizedBox(height: 12),
        Text(
          'Settings',
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.bold,
          ),
        ),
        SizedBox(height: 25),
        ListTile(
          leading: Icon(Icons.bluetooth),
          title: Text('Bluetooth Speaker'),
          subtitle: Text('Connect to JBL PartyBox in Android settings'),
        ),
        Divider(color: Colors.white12),
        ListTile(
          leading: Icon(Icons.storage),
          title: Text('Storage Management'),
          subtitle: Text('Manage original and instrumental files'),
        ),
        Divider(color: Colors.white12),
        ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('About My KTV Player'),
          subtitle: Text('Version 1.0.0'),
        ),
        Divider(color: Colors.white12),
        ListTile(
          leading: Icon(Icons.person_outline),
          title: Text('Developer'),
          subtitle: Text('Moe Tain Yan'),
        ),
      ],
    );
  }

  void showInfo(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      buildHomePage(),
      buildAIPage(),
      buildLibraryPage(),
      buildSettingsPage(),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        if (await confirmExit() && mounted) {
          await player.pause();
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: IndexedStack(
            index: selectedIndex,
            children: pages,
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: (index) {
            setState(() => selectedIndex = index);
          },
          backgroundColor: const Color(0xFF191923),
          indicatorColor: const Color(0xFF6542A6),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.auto_awesome_outlined),
              selectedIcon: Icon(Icons.auto_awesome),
              label: 'AI Vocal',
            ),
            NavigationDestination(
              icon: Icon(Icons.library_music_outlined),
              selectedIcon: Icon(Icons.library_music),
              label: 'Library',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
