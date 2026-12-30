
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AIModelManager {
  AIModelManager._();

  static final AIModelManager instance = AIModelManager._();

  static const String modelFileName = 'htdemucs_fp16weights.onnx';

  static const String modelDownloadUrl =
      'https://github.com/mtyic05-lab/my-ktv-player/releases/download/V1.0.0/htdemucs_fp16weights.onnx';

  static const int expectedModelSize = 165612636;

  static const String _modelPathKey = 'ai_model_path';

  String? _modelPath;

  String? get modelPath => _modelPath;

  bool get isModelImported =>
      _modelPath != null && File(_modelPath!).existsSync();

  Future<Directory> _getModelDirectory() async {
    final appDirectory = await getApplicationSupportDirectory();

    final directory = Directory(
      p.join(appDirectory.path, 'ai_models'),
    );

    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    return directory;
  }

  Future<bool> _isValidModel(String path) async {
    final file = File(path);

    if (!await file.exists()) return false;

    return await file.length() == expectedModelSize;
  }

  Future<void> initialize({
    void Function(int received, int total)? onDownloadProgress,
  }) async {
    final prefs = await SharedPreferences.getInstance();

    final savedPath = prefs.getString(_modelPathKey);

    if (savedPath != null && await _isValidModel(savedPath)) {
      _modelPath = savedPath;
      return;
    }

    final directory = await _getModelDirectory();

    final destinationPath = p.join(
      directory.path,
      modelFileName,
    );

    if (await _isValidModel(destinationPath)) {
      _modelPath = destinationPath;

      await prefs.setString(
        _modelPathKey,
        destinationPath,
      );

      return;
    }

    _modelPath = null;
    await prefs.remove(_modelPathKey);

    await downloadModel(
      onProgress: onDownloadProgress,
    );
  }

  Future<String> downloadModel({
    void Function(int received, int total)? onProgress,
  }) async {
    final directory = await _getModelDirectory();

    final destinationPath = p.join(
      directory.path,
      modelFileName,
    );

    final temporaryPath = '$destinationPath.download';

    final temporaryFile = File(temporaryPath);

    if (await temporaryFile.exists()) {
      await temporaryFile.delete();
    }

    final client = http.Client();

    try {
      final request = http.Request(
        'GET',
        Uri.parse(modelDownloadUrl),
      );

      final response = await client.send(request);

      if (response.statusCode != 200) {
        throw Exception(
          'Model Download မအောင်မြင်ပါ။ '
          'HTTP: ${response.statusCode}',
        );
      }

      final total = response.contentLength ?? expectedModelSize;

      if (total != expectedModelSize) {
        throw Exception(
          'Model File Size မမှန်ပါ။ '
          'Expected: $expectedModelSize bytes, '
          'Received: $total bytes',
        );
      }

      final sink = temporaryFile.openWrite();

      int received = 0;

      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);

          received += chunk.length;

          onProgress?.call(received, total);
        }

        await sink.flush();
      } finally {
        await sink.close();
      }

      if (received != expectedModelSize) {
        throw Exception(
          'Download မပြည့်စုံပါ။ '
          'Received: $received bytes',
        );
      }

      final downloadedSize = await temporaryFile.length();

      if (downloadedSize != expectedModelSize) {
        throw Exception('Downloaded Model Size မမှန်ပါ။');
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
    } catch (_) {
      if (await temporaryFile.exists()) {
        await temporaryFile.delete();
      }

      rethrow;
    } finally {
      client.close();
    }
  }

  // IMPORT MODEL MANUALLY

  Future<String?> importModel() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withData: false,
    );

    if (result == null || result.files.isEmpty) {
      return null;
    }

    final sourcePath = result.files.single.path;

    if (sourcePath == null) {
      throw Exception('ရွေးထားသောဖိုင်ကို ဖတ်၍မရပါ။');
    }

    if (p.basename(sourcePath).toLowerCase() !=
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

    if (size != expectedModelSize) {
      throw Exception(
        'Model File Size မမှန်ပါ။ '
        'Expected: $expectedModelSize bytes, '
        'Received: $size bytes',
      );
    }

    final directory = await _getModelDirectory();

    final destinationPath = p.join(
      directory.path,
      modelFileName,
    );

    final temporaryFile = File('$destinationPath.tmp');

    if (await temporaryFile.exists()) {
      await temporaryFile.delete();
    }

    await source.copy(temporaryFile.path);

    if (await temporaryFile.length() != expectedModelSize) {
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

    if (path == null || !await _isValidModel(path)) {
      throw Exception('AI Model ကို အရင် Download သို့မဟုတ် Import လုပ်ပါ။');
    }

    final runtime = OnnxRuntime();

    final session = await runtime.createSession(
      path,
      options: OrtSessionOptions(
        intraOpNumThreads: 1,
        interOpNumThreads: 1,
      ),
    );

    try {
      return {
        'success': true,
        'file': modelFileName,
        'inputNames': session.inputNames,
        'outputNames': session.outputNames,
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

    final directory = await _getModelDirectory();

    final temporaryFile = File(
      p.join(directory.path, '$modelFileName.download'),
    );

    if (await temporaryFile.exists()) {
      await temporaryFile.delete();
    }

    final prefs = await SharedPreferences.getInstance();

    await prefs.remove(_modelPathKey);

    _modelPath = null;
  }
}

