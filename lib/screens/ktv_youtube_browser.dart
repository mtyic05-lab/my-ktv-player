import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

const Color _ktvBg = Color(0xFF080B12);
const Color _ktvPanel = Color(0xFF111B2B);
const Color _ktvPanelBorder = Color(0xFF29364A);
const Color _ktvGold = Color(0xFFFFB547);
const Color _ktvGoldSoft = Color(0xFFFFD28A);
const Color _ktvGreen = Color(0xFF65D6A5);

/// YouTube browser + first-stage real-time DSP prototype.
///
/// This deliberately uses the official YouTube mobile website. It does not
/// extract YouTube media URLs or download streams. DSP can only attach when the
/// WebView exposes a capturable HTMLMediaElement (for example a blob: source).
class KtvYoutubeBrowserScreen extends StatefulWidget {
  const KtvYoutubeBrowserScreen({super.key, this.onClose});

  final VoidCallback? onClose;

  @override
  State<KtvYoutubeBrowserScreen> createState() =>
      _KtvYoutubeBrowserScreenState();
}

class _KtvYoutubeBrowserScreenState extends State<KtvYoutubeBrowserScreen> {
  late final WebViewController _webController;
  bool _pageLoading = true;
  bool _dspReady = false;
  bool _ktvMode = false;
  bool _hasMedia = false;
  bool _isPlaying = false;
  String _pageTitle = 'YouTube';
  String _dspStatus = 'Waiting for YouTube audio';
  double _vocalReduction = 0.0;
  double _bass = 0.5;
  double _treble = 0.5;
  double _master = 0.85;

  @override
  void initState() {
    super.initState();
    _webController = WebViewController();
    _initializeWebView();
  }

  Future<void> _initializeWebView() async {
    await _webController.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _webController.setBackgroundColor(_ktvBg);
    await _webController.addJavaScriptChannel(
      'MyKtvBridge',
      onMessageReceived: _onBridgeMessage,
    );
    await _webController.setNavigationDelegate(
      NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) {
            setState(() {
              _pageLoading = true;
              _dspReady = false;
            });
          }
        },
        onPageFinished: (url) async {
          if (!mounted) return;
          setState(() {
            _pageLoading = false;
            _pageTitle = Uri.tryParse(url)?.host ?? 'YouTube';
          });
          await _installDsp();
        },
        onWebResourceError: (error) {
          if (!mounted) return;
          setState(() => _dspStatus = 'Page load error: ${error.description}');
        },
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (uri == null || uri.scheme != 'https') {
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ),
    );
    await _webController.loadRequest(Uri.parse('https://m.youtube.com'));
  }

  Future<void> _installDsp() async {
    try {
      final script = await rootBundle.loadString('assets/dsp/ktv_dsp.js');
      await _webController.runJavaScript(script);
      if (mounted) setState(() => _dspReady = true);
      await _applyFx();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _dspReady = false;
        _dspStatus = 'DSP setup failed: $error';
      });
    }
  }

  void _onBridgeMessage(JavaScriptMessage message) {
    try {
      final data = jsonDecode(message.message) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _hasMedia = data['hasMedia'] == true;
        _isPlaying = data['playing'] == true;
        final title = (data['title'] as String?)?.trim();
        if (title != null && title.isNotEmpty) _pageTitle = title;
        final mode = data['dspMode'] as String? ?? 'idle';
        switch (mode) {
          case 'active':
            _dspStatus = 'LIVE DSP ACTIVE';
            break;
          case 'cors_unsupported':
            _dspStatus = 'This YouTube audio stream cannot be tapped by WebView';
            break;
          case 'unsupported':
            _dspStatus = 'Web Audio is not supported in this browser';
            break;
          case 'idle':
            _dspStatus = 'Waiting for YouTube audio';
            break;
          default:
            _dspStatus = mode.toUpperCase();
        }
      });
    } catch (_) {
      // Ignore malformed or stale page messages.
    }
  }

  Future<void> _toggleMediaPlayback() async {
    if (_pageLoading || !_hasMedia) return;
    try {
      await _webController.runJavaScript('''
        (() => {
          const media = document.querySelector('video, audio');
          if (!media) return;
          if (media.paused || media.ended) {
            const result = media.play();
            if (result && result.catch) result.catch(() => {});
          } else {
            media.pause();
          }
        })();
      ''');
    } catch (_) {
      if (!mounted) return;
      setState(() => _dspStatus = 'Playback control unavailable; use YouTube controls');
    }
  }

  Future<void> _applyFx() async {
    if (!_dspReady) return;
    final config = <String, dynamic>{
      'vocal': _vocalReduction,
      'bass': _bass,
      'treble': _treble,
      'master': _master,
    };
    try {
      await _webController.runJavaScript(
        'window.MyKTVDSP && window.MyKTVDSP.setConfig(${jsonEncode(config)});',
      );
    } catch (_) {
      // A navigation may replace the document while a slider is moving.
    }
  }

  Future<void> _setValue(String key, double value) async {
    setState(() {
      switch (key) {
        case 'vocal':
          _vocalReduction = value;
          break;
        case 'bass':
          _bass = value;
          break;
        case 'treble':
          _treble = value;
          break;
        case 'master':
          _master = value;
          break;
      }
    });
    await _applyFx();
  }

  void _closeBrowser() {
    // Prevent dispose() from restoring portrait after the parent has asked
    // to return to the landscape KTV stage.
    _ktvMode = false;
    widget.onClose?.call();
  }

  Future<void> _toggleKtvMode() async {
    final next = !_ktvMode;
    setState(() => _ktvMode = next);
    if (next) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await _restoreSystemUi();
    }
  }

  Future<void> _restoreSystemUi() async {
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _reload() async {
    setState(() {
      _pageLoading = true;
      _dspReady = false;
      _dspStatus = 'Reloading YouTube';
    });
    await _webController.reload();
  }

  @override
  void dispose() {
    if (_ktvMode) {
      _restoreSystemUi();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_ktvMode,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _ktvMode) _toggleKtvMode();
      },
      child: Scaffold(
        backgroundColor: _ktvBg,
        body: SafeArea(
          child: Column(
            children: [
              if (!_ktvMode) _normalHeader(),
              if (_ktvMode) _ktvHeader(),
              Expanded(
                child: _ktvMode
                    ? _ktvLayout()
                    : _normalLayout(),
              ),
              if (!_ktvMode) _normalFxStrip(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _normalHeader() {
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(
        color: _ktvPanel,
        border: Border(bottom: BorderSide(color: _ktvPanelBorder)),
      ),
      child: Row(
        children: [
          const Icon(Icons.graphic_eq, color: _ktvGold, size: 27),
          const SizedBox(width: 9),
          const Expanded(
            child: Text(
              'MY KTV  /  YOUTUBE',
              style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.1),
            ),
          ),
          IconButton(
            tooltip: 'Close YouTube',
            onPressed: _closeBrowser,
            icon: const Icon(Icons.close, color: Colors.white70),
          ),
          IconButton(
            tooltip: 'Reload YouTube',
            onPressed: _reload,
            icon: const Icon(Icons.refresh, color: Colors.white70),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _ktvGold,
              foregroundColor: const Color(0xFF211707),
            ),
            onPressed: _toggleKtvMode,
            icon: const Icon(Icons.tv),
            label: const Text('KTV MODE'),
          ),
        ],
      ),
    );
  }

  Widget _ktvHeader() {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      color: _ktvPanel,
      child: Row(
        children: [
          const Icon(Icons.graphic_eq, color: _ktvGold),
          const SizedBox(width: 8),
          const Text('MY KTV', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5)),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF173D32),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text('● KTV LIVE', style: TextStyle(color: _ktvGreen, fontSize: 10, fontWeight: FontWeight.bold)),
          ),
          const Spacer(),
          IconButton(
            tooltip: _isPlaying ? 'Pause YouTube' : 'Play YouTube',
            onPressed: (_pageLoading || !_hasMedia) ? null : _toggleMediaPlayback,
            icon: Icon(
              _isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
              color: _ktvGold,
            ),
          ),
          IconButton(
            tooltip: 'Close YouTube',
            onPressed: _closeBrowser,
            icon: const Icon(Icons.close, color: Colors.white70),
          ),
          IconButton(
            tooltip: 'Exit KTV Mode',
            onPressed: _toggleKtvMode,
            icon: const Icon(Icons.close_fullscreen, color: _ktvGold),
          ),
        ],
      ),
    );
  }

  Widget _normalLayout() {
    return Column(
      children: [
        Expanded(child: _webView()),
        _statusBar(),
      ],
    );
  }

  Widget _ktvLayout() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 7,
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: _webView(),
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 9, 9, 9),
            child: _fxConsole(compact: true),
          ),
        ),
      ],
    );
  }

  Widget _webView() {
    return Stack(
      children: [
        Positioned.fill(child: WebViewWidget(controller: _webController)),
        if (_pageLoading)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              minHeight: 2,
              color: _ktvGold,
              backgroundColor: Colors.transparent,
            ),
          ),
      ],
    );
  }

  Widget _statusBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      decoration: const BoxDecoration(
        color: _ktvPanel,
        border: Border(top: BorderSide(color: _ktvPanelBorder)),
      ),
      child: Row(
        children: [
          Icon(
            _dspStatus == 'LIVE DSP ACTIVE' ? Icons.graphic_eq : Icons.info_outline,
            color: _dspStatus == 'LIVE DSP ACTIVE' ? _ktvGreen : _ktvGold,
            size: 17,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              _dspStatus,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
          ),
          IconButton(
            tooltip: _isPlaying ? 'Pause YouTube' : 'Play YouTube',
            visualDensity: VisualDensity.compact,
            onPressed: (_pageLoading || !_hasMedia) ? null : _toggleMediaPlayback,
            icon: Icon(
              _isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
              color: _ktvGold,
            ),
          ),
          Text(
            _hasMedia ? (_isPlaying ? 'PLAYING' : 'PAUSED') : 'NO MEDIA',
            style: const TextStyle(color: Colors.white38, fontSize: 10, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _normalFxStrip() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 5, 12, 9),
      decoration: const BoxDecoration(
        color: _ktvPanel,
        border: Border(top: BorderSide(color: _ktvPanelBorder)),
      ),
      child: Row(
        children: [
          const Icon(Icons.graphic_eq, color: _ktvGold, size: 18),
          const SizedBox(width: 7),
          const Expanded(child: Text('VOCAL REDUCTION', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 0.8))),
          SizedBox(
            width: 150,
            child: Slider(
              value: _vocalReduction,
              onChanged: (value) => _setValue('vocal', value),
              activeColor: _ktvGold,
            ),
          ),
          Text('${(_vocalReduction * 100).round()}%', style: const TextStyle(fontSize: 11, color: Colors.white70)),
        ],
      ),
    );
  }

  Widget _fxConsole({required bool compact}) {
    return Container(
      padding: EdgeInsets.all(compact ? 11 : 14),
      decoration: BoxDecoration(
        color: _ktvPanel,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _ktvPanelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.tune, color: _ktvGold, size: 18),
              SizedBox(width: 7),
              Text('SOUND CONSOLE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.8)),
            ],
          ),
          const SizedBox(height: 8),
          _fxSlider('VOCAL REDUCE', _vocalReduction, (v) => _setValue('vocal', v), compact),
          _fxSlider('BASS', _bass, (v) => _setValue('bass', v), compact),
          _fxSlider('TREBLE', _treble, (v) => _setValue('treble', v), compact),
          _fxSlider('MUSIC LEVEL', _master, (v) => _setValue('master', v), compact),
          const Spacer(),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF172D29),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(_dspReady ? Icons.check_circle : Icons.hourglass_top, color: _dspReady ? _ktvGreen : _ktvGold, size: 15),
                const SizedBox(width: 6),
                Expanded(child: Text(_dspStatus, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9, color: Colors.white70))),
              ],
            ),
          ),
          if (!compact) const SizedBox(height: 8),
          if (!compact)
            Text(_pageTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Colors.white38)),
        ],
      ),
    );
  }

  Widget _fxSlider(String label, double value, ValueChanged<double> onChanged, bool compact) {
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 2 : 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: TextStyle(fontSize: compact ? 9 : 10, fontWeight: FontWeight.bold, color: Colors.white70))),
              Text('${(value * 100).round()}%', style: TextStyle(fontSize: compact ? 9 : 10, color: _ktvGoldSoft)),
            ],
          ),
          SizedBox(
            height: compact ? 26 : 30,
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                activeTrackColor: _ktvGold,
                inactiveTrackColor: Colors.white12,
                thumbColor: _ktvGoldSoft,
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(value: value, onChanged: onChanged),
            ),
          ),
        ],
      ),
    );
  }
}
