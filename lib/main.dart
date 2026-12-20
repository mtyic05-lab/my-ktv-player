
import 'package:flutter/material.dart';

void main() {
  runApp(const MyKTVPlayer());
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
  int selectedIndex = 0;

  final List<Widget> pages = const [
    HomePage(),
    AIPage(),
    LibraryPage(),
    SettingsPage(),
  ];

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

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (await confirmExit() && mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: pages[selectedIndex],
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

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          const Row(
            children: [
              Icon(Icons.mic, color: Color(0xFFB388FF), size: 34),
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
              Icon(Icons.bluetooth, color: Colors.lightBlueAccent),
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
            style: TextStyle(color: Colors.white.withValues(alpha: 0.6)),
          ),
          const SizedBox(height: 28),
          _featureCard(
            icon: Icons.music_note,
            title: 'Music Player',
            subtitle: 'Play your local music files',
            color: const Color(0xFF7954D6),
          ),
          _featureCard(
            icon: Icons.auto_awesome,
            title: 'AI Vocal Remover',
            subtitle: 'Create karaoke instrumental tracks offline',
            color: const Color(0xFF008F83),
          ),
          _featureCard(
            icon: Icons.smart_display,
            title: 'YouTube Video',
            subtitle: 'Search and play videos using the official player',
            color: const Color(0xFFB9364D),
          ),
          _featureCard(
            icon: Icons.speaker,
            title: 'JBL Speaker',
            subtitle: 'Connect your PartyBox using Bluetooth or AUX',
            color: const Color(0xFF346CB5),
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
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF242432),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Column(
              children: [
                Icon(Icons.album, size: 65, color: Color(0xFFB388FF)),
                SizedBox(height: 10),
                Text(
                  'No song selected',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 5),
                Text(
                  'Choose a song from your library',
                  style: TextStyle(color: Colors.white54),
                ),
                SizedBox(height: 15),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.skip_previous, size: 32),
                    SizedBox(width: 25),
                    Icon(Icons.play_circle_fill, size: 48),
                    SizedBox(width: 25),
                    Icon(Icons.skip_next, size: 32),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
          const Center(
            child: Text(
              'Developed by Moe Tain Yan',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _featureCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: const Color(0xFF20202C),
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
          const Icon(Icons.chevron_right, color: Colors.white54),
        ],
      ),
    );
  }
}

class AIPage extends StatelessWidget {
  const AIPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 15),
          const Icon(
            Icons.auto_awesome,
            size: 45,
            color: Color(0xFFB388FF),
          ),
          const SizedBox(height: 15),
          const Text(
            'AI Vocal Remover',
            style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Separate vocals from music using an on-device AI model.',
            style: TextStyle(color: Colors.white60),
          ),
          const SizedBox(height: 28),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF20202C),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Column(
              children: [
                Icon(
                  Icons.psychology,
                  size: 65,
                  color: Color(0xFFB388FF),
                ),
                SizedBox(height: 12),
                Text(
                  'Offline AI Model',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 8),
                Text(
                  'Model not installed yet',
                  style: TextStyle(color: Colors.orangeAccent),
                ),
                SizedBox(height: 15),
                Text(
                  'The AI engine and model downloader will be connected in the next development step.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Text(
            'Saved Output',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          _outputCard(Icons.music_note, 'Original.mp3'),
          _outputCard(Icons.graphic_eq, 'Instrumental.mp3'),
          const SizedBox(height: 10),
          const Text(
            'Vocal.mp3 will not be retained.',
            style: TextStyle(color: Colors.greenAccent, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _outputCard(IconData icon, String name) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF20202C),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFFB388FF)),
          const SizedBox(width: 12),
          Text(name),
          const Spacer(),
          const Icon(Icons.folder_outlined, color: Colors.white54),
        ],
      ),
    );
  }
}

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(25),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.library_music, size: 65, color: Color(0xFFB388FF)),
            SizedBox(height: 15),
            Text(
              'Music Library',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            Text(
              'Your imported music files will appear here.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54),
            ),
          ],
        ),
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: const [
        SizedBox(height: 12),
        Text(
          'Settings',
          style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
        ),
        SizedBox(height: 25),
        ListTile(
          leading: Icon(Icons.bluetooth),
          title: Text('Bluetooth Speaker'),
          subtitle: Text('Connect to JBL PartyBox'),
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
}
