import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AIModelManager {
  AIModelManager._();

  static final AIModelManager instance = AIModelManager._();

  static const String modelFileName = 'htdemucs_fp16weights.onnx';
  static const String _modelPathKey = 'ai_model_path';

  String? _modelPath;

  String? get modelPath => _modelPath;

  bool get isModelImported =>
      _modelPath != null && File(_modelPath!).existsSync();

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final savedPath = prefs.getString(_modelPathKey);

    if (savedPath != null && await File(savedPath).exists()) {
      _modelPath = savedPath;
    } else {
      _modelPath = null;
      await prefs.remove(_modelPathKey);
    }
  }

  // IMPORT ONNX MODEL
  Future<String?> importModel() async {
    // Android မှာ ONNX extension filter error မဖြစ်စေရန်
    // FileType.any ကို အသုံးပြုထားသည်။
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withData: false,
    );

    if (result == null || result.files.isEmpty) {
      return null;
    }

    final selected = result.files.single;
    final sourcePath = selected.path;

    if (sourcePath == null) {
      throw Exception('ရွေးထားသောဖိုင်ကို ဖတ်၍မရပါ။');
    }

    final selectedName = p.basename(sourcePath);

    if (selectedName.toLowerCase() !=
        modelFileName.toLowerCase()) {
      throw Exception(
        'htdemucs_fp16weights.onnx ဖိုင်ကိုသာ ရွေးပါ။',
      );
    }

    final source = File(sourcePath);

    if (!await source.exists()) {
      throw Exception('Model ဖိုင်ကို ရှာမတွေ့ပါ။');
    }

    final size = await source.length();

    if (size < 100 * 1024 * 1024) {
      throw Exception('Model ဖိုင်အရွယ်အစား မမှန်ပါ။');
    }

    final appDirectory =
        await getApplicationSupportDirectory();

    final modelDirectory = Directory(
      p.join(appDirectory.path, 'ai_models'),
    );

    if (!await modelDirectory.exists()) {
      await modelDirectory.create(recursive: true);
    }

    final destinationPath = p.join(
      modelDirectory.path,
      modelFileName,
    );

    final temporaryPath = '$destinationPath.tmp';
    final temporaryFile = File(temporaryPath);

    if (await temporaryFile.exists()) {
      await temporaryFile.delete();
    }

    await source.copy(temporaryPath);

    final copiedSize = await temporaryFile.length();

    if (copiedSize != size) {
      await temporaryFile.delete();
      throw Exception('Model ကူးယူမှု မပြည့်စုံပါ။');
    }

    final destinationFile = File(destinationPath);

    if (await destinationFile.exists()) {
      await destinationFile.delete();
    }

    await temporaryFile.rename(destinationPath);

    final prefs = await SharedPreferences.getInstance();

    await prefs.setString(
      _modelPathKey,
      destinationPath,
    );

    _modelPath = destinationPath;

    return destinationPath;
  }

  // TEST ONNX MODEL
  
Future<Map<String, dynamic>> testModel() async {
  final path = _modelPath;

  if (path == null || !await File(path).exists()) {
    throw Exception('AI Model ကို အရင် Import လုပ်ပါ။');
  }

  final runtime = OnnxRuntime();

  final session = await runtime.createSession(
    path,
    options: OrtSessionOptions(
      intraOpNumThreads: 2,
      interOpNumThreads: 1,
    ),
  );

  try {
    final inputs = session.inputNames;
    final outputs = session.outputNames;

    final inputInfo = await session.getInputInfo();
    final outputInfo = await session.getOutputInfo();

    return {
      'success': true,
      'file': modelFileName,
      'inputNames': inputs,
      'outputNames': outputs,
      'inputInfo': inputInfo,
      'outputInfo': outputInfo,
      'message': 'ONNX Model ကို ဖွင့်နိုင်ပါပြီ။',
    };
  } finally {
    await session.close();
  }
}

  // DELETE MODEL
  Future<void> removeModel() async {
    final path = _modelPath;

    if (path != null) {
      final file = File(path);

      if (await file.exists()) {
        await file.delete();
      }
    }

    final prefs = await SharedPreferences.getInstance();

    await prefs.remove(_modelPathKey);

    _modelPath = null;
  }
}
