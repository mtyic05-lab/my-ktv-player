
import 'package:flutter/material.dart';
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

  String status = 'Model အခြေအနေကို စစ်ဆေးနေသည်...';
  String? errorMessage;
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
                          onPressed: importing ||
                                  testing ||
                                  deleting
                              ? null
                              : importModel,
                        ),

                        const SizedBox(height: 12),

                        actionButton(
                          label: 'Test ONNX Model',
                          icon: Icons.play_circle_outline,
                          busy: testing,
                          onPressed: modelReady &&
                                  !importing &&
                                  !testing &&
                                  !deleting
                              ? testModel
                              : null,
                        ),

                        const SizedBox(height: 12),

                        actionButton(
                          label: 'Delete Model',
                          icon: Icons.delete_outline,
                          onPressed: modelReady &&
                                  !importing &&
                                  !testing &&
                                  !deleting
                              ? deleteModel
                              : null,
                          busy: deleting,
                        ),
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
                          'the ONNX model only.',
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
