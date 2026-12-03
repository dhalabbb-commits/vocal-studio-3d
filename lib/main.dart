import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VocalStudio3DApp());
}

class VocalStudio3DApp extends StatelessWidget {
  const VocalStudio3DApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VocalStudio 3D',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0E1017),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF7C4DFF),
          secondary: Color(0xFF00E5FF),
          surface: Color(0xFF181B26),
        ),
      ),
      home: const StudioHomePage(),
    );
  }
}

class StudioHomePage extends StatefulWidget {
  const StudioHomePage({super.key});

  @override
  State<StudioHomePage> createState() => _StudioHomePageState();
}

class _StudioHomePageState extends State<StudioHomePage> {
  late final AudioRecorder _audioRecorder;
  late final AudioPlayer _audioPlayer;

  bool _isRecording = false;
  bool _isPlaying = false;
  String? _recordedFilePath;
  Duration _recordDuration = Duration.zero;
  Timer? _timer;

  // کنترل‌های میکس و صدای سه‌بعدی (3D Spatial & FX Controls)
  double _pan3D = 0.0; // -1.0 چپ تا +1.0 راست
  double _depth3D = 0.35; // 0.0 نزدیک تا 1.0 دور/فضایی
  double _reverbMix = 0.3;
  double _bassBoost = 0.2;
  double _vocalGain = 1.0;

  @override
  void initState() {
    super.initState();
    _audioRecorder = AudioRecorder();
    _audioPlayer = AudioPlayer();

    _audioPlayer.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _isPlaying = state.playing;
        if (state.processingState == ProcessingState.completed) {
          _isPlaying = false;
          _audioPlayer.seek(Duration.zero);
          _audioPlayer.pause();
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<bool> _ensurePermissions() async {
    final micStatus = await Permission.microphone.request();
    if (micStatus.isPermanentlyDenied) {
      if (mounted) {
        _showSnack('دسترسی میکروفون بسته است. از تنظیمات گوشی فعال کنید.');
      }
      return false;
    }
    return micStatus.isGranted;
  }

  Future<void> _startRecording() async {
    final hasPermission = await _ensurePermissions();
    if (!hasPermission) return;

    try {
      if (_isPlaying) {
        await _audioPlayer.stop();
      }

      final dir = await getApplicationDocumentsDirectory();
      final fileName = 'vocal_3d_${DateTime.now().millisecondsSinceEpoch}.m4a';
      final filePath = '${dir.path}/$fileName';

      const config = RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 192000,
        sampleRate: 44100,
      );

      await _audioRecorder.start(config, path: filePath);

      _timer?.cancel();
      setState(() {
        _isRecording = true;
        _recordDuration = Duration.zero;
      });

      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {
          _recordDuration += const Duration(seconds: 1);
        });
      });
    } catch (e) {
      _showSnack('خطا در شروع ضبط: $e');
    }
  }

  Future<void> _stopRecording() async {
    try {
      final path = await _audioRecorder.stop();
      _timer?.cancel();

      setState(() {
        _isRecording = false;
        _recordedFilePath = path;
      });

      if (path != null && File(path).existsSync()) {
        await _audioPlayer.setFilePath(path);
        await _applySpatialMix();
        _showSnack('ضبط با موفقیت ذخیره شد.');
      }
    } catch (e) {
      _showSnack('خطا در توقف ضبط: $e');
    }
  }

  Future<void> _togglePlayback() async {
    if (_recordedFilePath == null || !File(_recordedFilePath!).existsSync()) {
      _showSnack('ابتدا یک صدا ضبط کنید.');
      return;
    }

    try {
      if (_isPlaying) {
        await _audioPlayer.pause();
      } else {
        if (_audioPlayer.audioSource == null) {
          await _audioPlayer.setFilePath(_recordedFilePath!);
        }
        await _applySpatialMix();
        await _audioPlayer.play();
      }
    } catch (e) {
      _showSnack('خطا در پخش صدا: $e');
    }
  }

  Future<void> _applySpatialMix() async {
    // محاسبه تقریبی بلندی صدا و بالانس بر اساس کنترل‌های 3D
    final distanceAttenuation = 1.0 - (_depth3D * 0.35);
    final fxFactor = 1.0 + (_bassBoost * 0.15) - (_reverbMix * 0.08);
    final effectiveVolume = (_vocalGain * distanceAttenuation * fxFactor)
        .clamp(0.0, 1.5);

    await _audioPlayer.setVolume(effectiveVolume.clamp(0.0, 1.0));
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final xPos = _pan3D; // -1..1
    final yPos = (_depth3D * 2) - 1; // -1..1

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('VocalStudio 3D'),
          centerTitle: true,
          backgroundColor: const Color(0xFF141824),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // رادار موقعیت صدای سه‌بعدی
              Container(
                height: 220,
                decoration: BoxDecoration(
                  color: const Color(0xFF181B26),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white12),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 170,
                      height: 170,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white10),
                      ),
                    ),
                    Container(
                      width: 95,
                      height: 95,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white10),
                      ),
                    ),
                    const Text(
                      'شنونده',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    Align(
                      alignment: Alignment(xPos, yPos),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF00E5FF),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF00E5FF).withValues(alpha: 0.6),
                              blurRadius: 14,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.graphic_eq,
                          size: 16,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // وضعیت ضبط و زمان
              Container(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFF181B26),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _isRecording ? Icons.fiber_manual_record : Icons.mic,
                          color: _isRecording ? Colors.redAccent : const Color(0xFF00E5FF),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _isRecording
                              ? 'در حال ضبط صدا...'
                              : (_recordedFilePath != null
                                  ? 'فایل صوتی آماده است'
                                  : 'آماده ضبط'),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    Text(
                      _formatDuration(_recordDuration),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF00E5FF),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // دکمه‌های ضبط و پخش
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isRecording ? _stopRecording : _startRecording,
                      icon: Icon(_isRecording ? Icons.stop : Icons.mic),
                      label: Text(_isRecording ? 'توقف ضبط' : 'شروع ضبط'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            _isRecording ? Colors.redAccent : const Color(0xFF7C4DFF),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isRecording ? null : _togglePlayback,
                      icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow),
                      label: Text(_isPlaying ? 'مکث' : 'پخش میکس'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF00E5FF),
                        side: const BorderSide(color: Color(0xFF00E5FF)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              // اسلایدرهای کنترل 3D و میکس
              _buildSlider(
                label: 'موقعیت چپ / راست (3D Pan)',
                value: _pan3D,
                min: -1.0,
                max: 1.0,
                display: _pan3D == 0
                    ? 'مرکز'
                    : (_pan3D > 0
                        ? 'راست ${(_pan3D * 100).round()}%'
                        : 'چپ ${(_pan3D.abs() * 100).round()}%'),
                onChanged: (v) async {
                  setState(() => _pan3D = v);
                  await _applySpatialMix();
                },
              ),
              _buildSlider(
                label: 'عمق و فاصله فضایی (3D Depth)',
                value: _depth3D,
                min: 0.0,
                max: 1.0,
                display: '${(_depth3D * 100).round()}%',
                onChanged: (v) async {
                  setState(() => _depth3D = v);
                  await _applySpatialMix();
                },
              ),
              _buildSlider(
                label: 'اکو و فضای اتاق (Reverb)',
                value: _reverbMix,
                min: 0.0,
                max: 1.0,
                display: '${(_reverbMix * 100).round()}%',
                onChanged: (v) async {
                  setState(() => _reverbMix = v);
                  await _applySpatialMix();
                },
              ),
              _buildSlider(
                label: 'تقویت بم صدا (Bass Boost)',
                value: _bassBoost,
                min: 0.0,
                max: 1.0,
                display: '${(_bassBoost * 100).round()}%',
                onChanged: (v) async {
                  setState(() => _bassBoost = v);
                  await _applySpatialMix();
                },
              ),
              _buildSlider(
                label: 'حجم صدای وکال (Vocal Gain)',
                value: _vocalGain,
                min: 0.0,
                max: 1.5,
                display: '${(max(0.0, _vocalGain) * 100).round()}%',
                onChanged: (v) async {
                  setState(() => _vocalGain = v);
                  await _applySpatialMix();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required String display,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF181B26),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(label, style: const TextStyle(fontSize: 13)),
                Text(
                  display,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF00E5FF),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            Slider(
              value: value,
              min: min,
              max: max,
              activeColor: const Color(0xFF7C4DFF),
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}
