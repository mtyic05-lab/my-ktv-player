import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:audio_decode/audio_decode.dart' as ad;
import 'package:lame/lame.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/ai_model_manager.dart';

class AIVocalScreen extends StatefulWidget {
  const AIVocalScreen({super.key});

  @override
  State<AIVocalScreen> createState() => _AIVocalScreenState();
}

class _AIVocalScreenState extends State<AIVocalScreen> {
  final AIModelManager manager = AIModelManager.instance;

  bool loading = true;
  bool importing = false;
  bool testing = false;
  bool deleting = false;
  bool codecTesting = false;

  String status = 'Model အခြေအနေကို စစ်ဆေးနေသည်...';
  String codecStatus = 'MP3 Codec Test မစရသေးပါ။';

  String? errorMessage;
  String? codecError;
  String? codecOutputPath;

  Map<String, dynamic>? testResult;

  @override
  void initState() {
    super.initState();
    initializeModel();
  }

  Future<void> initializeModel() async {
    try {
      await manager.initialize();

      if (!mounted) return;

      setState(() {
        loading = false;
        status = manager.isModelImported
            ? 'AI Model ထည့်သွင်းပြီးပါပြီ'
            : 'AI Model မထည့်သွင်းရသေးပါ';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        errorMessage = e.toString();
        status = 'Model စစ်ဆေးမှု မအောင်မြင်ပါ';
      });
    }
  }

  Future<void> importModel() async {
    setState(() {
      importing = true;
      errorMessage = null;
      testResult = null;
      status = 'Model Import လုပ်နေသည်...';
    });

    try {
      final path = await manager.importModel();

      if (!mounted) return;

      setState(() {
        status = path == null
            ? 'Model Import ကို ပယ်ဖျက်လိုက်သည်'
            : 'Model Import အောင်မြင်ပါပြီ';
      });

      if (path != null) {
        showMessage('HT-Demucs Model Import အောင်မြင်ပါပြီ');
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        errorMessage = e.toString();
        status = 'Model Import မအောင်မြင်ပါ';
      });
    } finally {
      if (mounted) {
        setState(() => importing = false);
      }
    }
  }

  Future<void> testModel() async {
    setState(() {
      testing = true;
      errorMessage = null;
      testResult = null;
      status = 'ONNX Runtime ဖြင့် Model စမ်းသပ်နေသည်...';
    });

    try {
      final result = await manager.testModel();

      if (!mounted) return;

      setState(() {
        testResult = result;
        status = 'ONNX Model ဖွင့်နိုင်ပါပြီ';
      });

      showMessage('Model Test အောင်မြင်ပါပြီ');
    } catch (e) {
      if (!mounted) return;

      setState(() {
        errorMessage = e.toString();
        status = 'Model Test မအောင်မြင်ပါ';
      });
    } finally {
      if (mounted) {
        setState(() => testing = false);
      }
    }
  }

  Future<void> deleteModel() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF20202D),
        title: const Text(
          'Delete AI Model?',
          style: TextStyle(color: Colors.white),
        ),
        content: const Text(
          'HT-Demucs Model ကို ဖုန်းထဲမှ ဖျက်မှာ သေချာပါသလား။',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() {
      deleting = true;
      errorMessage = null;
      testResult = null;
    });

    try {
      await manager.removeModel();

      if (!mounted) return;

      setState(() {
        status = 'AI Model ဖျက်ပြီးပါပြီ';
      });

      showMessage('Model ဖျက်ပြီးပါပြီ');
    } catch (e) {
      if (!mounted) return;

      setState(() {
        errorMessage = e.toString();
        status = 'Model ဖျက်၍မရပါ';
      });
    } finally {
      if (mounted) {
        setState(() => deleting = false);
      }
    }
  }

  // MP3 Decode -> PCM -> MP3 Encode
  Future<void> testAudioCodec() async {
    setState(() {
      codecTesting = true;
      codecError = null;
      codecOutputPath = null;
      codecStatus = 'MP3 ဖိုင်ရွေးချယ်ရန် စောင့်နေသည်...';
    });

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
        withData: false,
      );

      if (result == null || result.files.isEmpty) {
        if (!mounted) return;

        setState(() {
          codecStatus = 'MP3 ရွေးချယ်မှု ပယ်ဖျက်လိုက်သည်။';
        });
        return;
      }

      final selected = result.files.single;
      final sourcePath = selected.path;

      if (sourcePath == null) {
        throw Exception('ရွေးထားသော MP3 ဖိုင်ကို ဖတ်၍မရပါ။');
      }

      if (p.extension(sourcePath).toLowerCase() != '.mp3') {
        throw Exception('MP3 ဖိုင်ကိုသာ ရွေးချယ်ပါ။');
      }

      final sourceFile = File(sourcePath);

      if (!await sourceFile.exists()) {
        throw Exception('MP3 ဖိုင်ကို ရှာမတွေ့ပါ။');
      }

      final fileSize = await sourceFile.length();

      if (fileSize == 0) {
        throw Exception('MP3 ဖိုင်သည် အလွတ်ဖြစ်နေပါသည်။');
      }

      if (!mounted) return;

      setState(() {
        codecStatus = 'MP3 ကို PCM ပြောင်းနေသည်...';
      });

      final bytes = await sourceFile.readAsBytes();

      // MP3 decoding
      final pcm = ad.decodeMp3(bytes);

      if (pcm.channels != 1 && pcm.channels != 2) {
        throw Exception(
          'Channel အရေအတွက် မထောက်ပံ့ပါ။ '
          'Channels: ${pcm.channels}',
        );
      }

      if (pcm.samples.isEmpty) {
        throw Exception('PCM Audio Data မရရှိပါ။');
      }

      if (!mounted) return;

      setState(() {
        codecStatus =
            'PCM ရရှိပါပြီ။ MP3 ပြန် Encode လုပ်နေသည်...';
      });

      // PCM -> MP3 encoding
      final encoded = await Lame.encode(
        pcm.samples,
        sampleRate: pcm.sampleRate,
        channels: pcm.channels,
        bitrate: const Mp3Bitrate.constant(128),
      );

      if (encoded.isEmpty) {
        throw Exception('MP3 Encode လုပ်ရာတွင် Data မရရှိပါ။');
      }

      if (!mounted) return;

      setState(() {
        codecStatus = 'Output MP3 ဖိုင် သိမ်းနေသည်...';
      });

      final directory = await getApplicationDocumentsDirectory();

      final outputName =
          'codec_test_${DateTime.now().microsecondsSinceEpoch}.mp3';

      final outputPath = p.join(directory.path, outputName);

      final outputFile = File(outputPath);

      await outputFile.writeAsBytes(
        encoded,
        flush: true,
      );

      if (!await outputFile.exists()) {
        throw Exception('Output MP3 ဖိုင် မတွေ့ပါ။');
      }

      final outputSize = await outputFile.length();

      if (outputSize <= 0) {
        throw Exception('Output MP3 ဖိုင် အလွတ်ဖြစ်နေပါသည်။');
      }

      if (!mounted) return;

      setState(() {
        codecOutputPath = outputPath;
        codecStatus =
            'MP3 Decode / Encode အောင်မြင်ပါပြီ။\n'
            'Sample Rate: ${pcm.sampleRate} Hz\n'
            'Channels: ${pcm.channels}\n'
            'Output Size: ${(outputSize / 1024).toStringAsFixed(2)} KB';
      });

      showMessage('Audio Codec Test အောင်မြင်ပါပြီ');
    } catch (e) {
      if (!mounted) return;

      setState(() {
        codecError = e.toString();
        codecStatus = 'Audio Codec Test မအောင်မြင်ပါ။';
      });
    } finally {
      if (mounted) {
        setState(() => codecTesting = false);
      }
    }
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Widget sectionCard({
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C29),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Colors.white.withOpacity(0.07),
        ),
      ),
      child: child,
    );
  }

  Widget actionButton({
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
    bool primary = false,
    bool busy = false,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton.icon(
        onPressed: busy ? null : onPressed,
        icon: busy
            ? const SizedBox(
                width: 19,
                height: 19,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                ),
              )
            : Icon(icon),
        label: Text(
          busy ? 'Please wait...' : label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: primary
              ? const Color(0xFF8B5CF6)
              : const Color(0xFF303044),
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.white12,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final modelReady = manager.isModelImported;

    final anyBusy = importing ||
        testing ||
        deleting ||
        codecTesting;

    return Scaffold(
      backgroundColor: const Color(0xFF101018),
      appBar: AppBar(
        backgroundColor: const Color(0xFF101018),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'AI Vocal Engine',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: loading
          ? const Center(
              child: CircularProgressIndicator(),
            )
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  sectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.graphic_eq,
                              size: 35,
                              color: Color(0xFFB69CFF),
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'HT-Demucs AI Model',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 19,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'Offline Vocal Separation Engine',
                          style: TextStyle(
                            color: Colors.white70,
                          ),
                        ),
                        const SizedBox(height: 15),
                        Row(
                          children: [
                            Icon(
                              modelReady
                                  ? Icons.check_circle
                                  : Icons.info_outline,
                              color: modelReady
                                  ? Colors.greenAccent
                                  : Colors.orangeAccent,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                status,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Model: htdemucs_fp16weights.onnx',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  sectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'MODEL MANAGEMENT',
                          style: TextStyle(
                            color: Colors.white70,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: 18),

                        actionButton(
                          label: modelReady
                              ? 'Replace AI Model'
                              : 'Import AI Model',
                          icon: Icons.folder_open,
                          primary: true,
                          busy: importing,
                          onPressed: anyBusy
                              ? null
                              : importModel,
                        ),

                        const SizedBox(height: 12),

                        actionButton(
                          label: 'Test ONNX Model',
                          icon: Icons.play_circle_outline,
                          busy: testing,
                          onPressed: modelReady && !anyBusy
                              ? testModel
                              : null,
                        ),

                        const SizedBox(height: 12),

                        actionButton(
                          label: 'Delete Model',
                          icon: Icons.delete_outline,
                          onPressed: modelReady && !anyBusy
                              ? deleteModel
                              : null,
                          busy: deleting,
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Audio Codec Test
                  sectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.audio_file,
                              color: Color(0xFFB69CFF),
                              size: 27,
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'AUDIO CODEC TEST',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'MP3 → PCM → MP3',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'MP3 Decode နှင့် Encode စနစ်ကို '
                          'စမ်းသပ်ပါမည်။ ပထမဆုံးအကြိမ်တွင် '
                          '၁၀–၃၀ စက္ကန့်ခန့်ရှိသော MP3 ဖိုင်ကိုသာ '
                          'အသုံးပြုပါ။',
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 16),
                        actionButton(
                          label: 'Run MP3 Codec Test',
                          icon: Icons.science_outlined,
                          primary: true,
                          busy: codecTesting,
                          onPressed: anyBusy
                              ? null
                              : testAudioCodec,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          codecStatus,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                        if (codecError != null) ...[
                          const SizedBox(height: 12),
                          SelectableText(
                            codecError!,
                            style: const TextStyle(
                              color: Colors.redAccent,
                              fontSize: 12,
                            ),
                          ),
                        ],
                        if (codecOutputPath != null) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'OUTPUT FILE',
                            style: TextStyle(
                              color: Colors.greenAccent,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            codecOutputPath!,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Output ကို App Documents Folder ထဲတွင် '
                            'သိမ်းထားပါသည်။',
                            style: TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  if (errorMessage != null) ...[
                    const SizedBox(height: 16),
                    sectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ERROR',
                            style: TextStyle(
                              color: Colors.redAccent,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SelectableText(
                            errorMessage!,
                            style: const TextStyle(
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (testResult != null) ...[
                    const SizedBox(height: 16),
                    sectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'MODEL TEST RESULT',
                            style: TextStyle(
                              color: Colors.greenAccent,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 15),
                          const Text(
                            'Input Tensors',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${testResult!['inputNames']}',
                            style: const TextStyle(
                              color: Colors.white70,
                            ),
                          ),
                          const SizedBox(height: 15),
                          const Text(
                            'Output Tensors',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${testResult!['outputNames']}',
                            style: const TextStyle(
                              color: Colors.white70,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Session creation successful.',
                            style: TextStyle(
                              color: Colors.greenAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),

                  sectionCard(
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'NEXT ENGINE STAGE',
                          style: TextStyle(
                            color: Colors.white70,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 12),
                        _FeatureRow(
                          text: 'Audio decoding and PCM processing',
                        ),
                        _FeatureRow(
                          text: 'HT-Demucs ONNX inference',
                        ),
                        _FeatureRow(
                          text: 'Vocal / Instrumental separation',
                        ),
                        _FeatureRow(
                          text: 'Karaoke audio export',
                        ),
                        SizedBox(height: 12),
                        Text(
                          'Audio separation is not activated yet. '
                          'This screen currently manages and tests '
                          'the ONNX model and MP3 codec.',
                          style: TextStyle(
                            color: Colors.orangeAccent,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  final String text;

  const _FeatureRow({required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          const Icon(
            Icons.radio_button_unchecked,
            color: Color(0xFFB69CFF),
            size: 17,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white70,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
