// ignore_for_file: deprecated_member_use, prefer_interpolation_to_compose_strings

import 'dart:io';
import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pro_image_editor/pro_image_editor.dart';
import 'package:pro_video_editor/pro_video_editor.dart';
import 'package:video_player/video_player.dart' hide VideoAudioTrack;

import 'local_downloads.dart';

const _editorAccent = Color(0xFFFFD479);
const _editorPanel = Color(0xFF111F2B);

class KineMasterVideoEditorScreen extends StatefulWidget {
  const KineMasterVideoEditorScreen({super.key});

  @override
  State<KineMasterVideoEditorScreen> createState() =>
      _KineMasterVideoEditorScreenState();
}

class _KineMasterVideoEditorScreenState
    extends State<KineMasterVideoEditorScreen> {
  final _picker = ImagePicker();
  final _audioPlayer = AudioPlayer();
  final List<AudioTrack> _audioTracks = [];
  List<ImageProvider<Object>>? _thumbnails;
  final _editorKey = GlobalKey<ProImageEditorState>();
  final _engine = ProVideoEditor.instance;
  final _taskId = DateTime.now().microsecondsSinceEpoch.toString();
  final _effects = ValueNotifier<List<VideoEffect>>([]);
  final _playhead = ValueNotifier<Duration>(Duration.zero);
  final Map<String, Uint8List> _keyFrameCache = {};
  final Map<String, List<Uint8List>> _keyFramesCache = {};

  VideoPlayerController? _videoController;
  ProVideoController? _proController;
  VideoMetadata? _metadata;
  EditorVideo? _video;
  ProImageEditorConfigs? _configs;
  String? _sourcePath;
  String? _outputPath;
  bool _busy = false;
  String? _error;
  ClipTransitionType _transitionType = ClipTransitionType.dissolve;
  Duration _transitionDuration = const Duration(milliseconds: 650);
  String? _overlayVideoPath;
  bool _useGreenScreen = false;
  double _overlaySizeFactor = 0.30;
  _OverlayCorner _overlayCorner = _OverlayCorner.topRight;
  double _playbackSpeed = 1.0;
  VideoSpeedRamp? _speedRamp;
  bool _reverseVideo = false;

  static const _intensityLevels = [0.2, 0.4, 0.6, 0.8, 1.0];

  List<_EffectPreset> get _effectPresets => [
        for (final type in VideoEffectType.values)
          for (final intensity in _intensityLevels)
            _EffectPreset(type: type, intensity: intensity),
      ];

  @override
  void dispose() {
    _videoController?.removeListener(_onPlayerTick);
    _videoController?.dispose();
    _audioPlayer.dispose();
    _effects.dispose();
    _playhead.dispose();
    super.dispose();
  }

  Future<void> _chooseVideo() async {
    final picked = await _picker.pickVideo(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _sourcePath = picked.path;
      _video = EditorVideo.file(picked.path);
    });
    try {
      await _loadSource(createConfigs: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'वीडियो खुल नहीं पाया: ' + e.toString();
        });
      }
    }
  }

  Future<void> _loadSource({required bool createConfigs}) async {
    final path = _sourcePath;
    final video = _video;
    if (path == null || video == null) return;

    final metadata = await _engine.getMetadata(video);
    final nextController = VideoPlayerController.file(File(path));
    await nextController.initialize();
    await nextController.setLooping(false);
    await nextController.setVolume(1);

    _videoController?.removeListener(_onPlayerTick);
    await _videoController?.dispose();
    _videoController = nextController;
    _metadata = metadata;
    _videoController!.addListener(_onPlayerTick);

    final count = 8;
    final segmentMs = metadata.duration.inMilliseconds / count;
    final thumbs = await _engine.getThumbnails(
      ThumbnailConfigs(
        video: video,
        outputSize: const Size(112, 112),
        boxFit: ThumbnailBoxFit.cover,
        timestamps: List.generate(
          count,
          (i) => Duration(milliseconds: ((i + 0.5) * segmentMs).round()),
        ),
        outputFormat: ThumbnailFormat.jpeg,
      ),
    );
    final providers = thumbs.map((bytes) => MemoryImage(bytes)).toList();
    _thumbnails = providers;

    if (createConfigs) {
      final initialClip = VideoClip(
        id: 'clip-' + DateTime.now().microsecondsSinceEpoch.toString(),
        title: path.split(Platform.pathSeparator).last,
        duration: metadata.duration,
        clip: EditorVideoClip.file(path),
        thumbnails: providers,
      );
      _configs = _buildConfigs(initialClip);
    }

    _proController = ProVideoController(
      videoPlayer: _buildVideoPlayer(),
      initialResolution: metadata.resolution,
      videoDuration: metadata.duration,
      fileSize: metadata.fileSize,
      thumbnails: providers,
    );

    _playhead.value = Duration.zero;
    if (mounted) setState(() => _busy = false);
  }

  ProImageEditorConfigs _buildConfigs(VideoClip initialClip) {
    return ProImageEditorConfigs(
      mainEditor: MainEditorConfigs(
        tools: [
          SubEditorMode.videoClips,
          SubEditorMode.audio,
          SubEditorMode.paint,
          SubEditorMode.text,
          SubEditorMode.cropRotate,
          SubEditorMode.tune,
          SubEditorMode.filter,
          SubEditorMode.blur,
          SubEditorMode.emoji,
          SubEditorMode.sticker,
        ],
      ),
      paintEditor: const PaintEditorConfigs(
        tools: [
          PaintMode.freeStyle,
          PaintMode.arrow,
          PaintMode.line,
          PaintMode.rect,
          PaintMode.circle,
          PaintMode.dashLine,
          PaintMode.polygon,
          PaintMode.eraser,
        ],
      ),
      audioEditor: AudioEditorConfigs(audioTracks: _audioTracks),
      clipsEditor: ClipsEditorConfigs(clips: [initialClip]),
      videoEditor: const VideoEditorConfigs(
        initialMuted: false,
        initialPlay: false,
        isAudioSupported: true,
        minTrimDuration: Duration(seconds: 1),
        playTimeSmoothingDuration: Duration(milliseconds: 450),
      ),
      imageGeneration: const ImageGenerationConfigs(
        captureImageByteFormat: ui.ImageByteFormat.rawStraightRgba,
      ),
    );
  }

  Widget _buildVideoPlayer() {
    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }
    return ValueListenableBuilder<List<VideoEffect>>(
      valueListenable: _effects,
      builder: (context, effects, _) => Center(
        child: AspectRatio(
          aspectRatio: controller.value.aspectRatio > 0
              ? controller.value.aspectRatio
              : 16 / 9,
          child: VideoEffectPreview(
            effects: effects,
            position: _playhead,
            videoDuration: _metadata?.duration ?? Duration.zero,
            child: VideoPlayer(controller),
          ),
        ),
      ),
    );
  }

  void _onPlayerTick() {
    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) return;
    _playhead.value = controller.value.position;
    _proController?.setPlayTime(controller.value.position);
  }

  Future<VideoClip?> _addClip() async {
    final picked = await _picker.pickVideo(source: ImageSource.gallery);
    if (picked == null || !mounted) return null;
    final video = EditorVideo.file(picked.path);
    final metadata = await _engine.getMetadata(video);
    final thumbs = await _engine.getThumbnails(
      ThumbnailConfigs(
        video: video,
        outputSize: const Size(112, 112),
        boxFit: ThumbnailBoxFit.cover,
        timestamps: [
          Duration.zero,
          Duration(milliseconds: metadata.duration.inMilliseconds ~/ 2),
          metadata.duration,
        ],
        outputFormat: ThumbnailFormat.jpeg,
      ),
    );
    return VideoClip(
      id: 'clip-' + DateTime.now().microsecondsSinceEpoch.toString(),
      title: picked.name,
      duration: metadata.duration,
      clip: EditorVideoClip.file(picked.path),
      thumbnails: thumbs.map((bytes) => MemoryImage(bytes)).toList(),
    );
  }

  EditorVideo _editorVideoFromClip(VideoClip clip) {
    final source = clip.clip;
    return EditorVideo.autoSource(
      networkUrl: source.networkUrl,
      assetPath: source.assetPath,
      byteArray: source.bytes,
      file: source.file,
    );
  }

  Future<Uint8List> _readKeyFrame(VideoClip clip) async {
    final cached = _keyFrameCache[clip.id];
    if (cached != null) return cached;
    final frames = await _engine.getKeyFrames(
      KeyFramesConfigs(
        video: _editorVideoFromClip(clip),
        outputSize: const Size.square(200),
        boxFit: ThumbnailBoxFit.cover,
        maxOutputFrames: 1,
        outputFormat: ThumbnailFormat.jpeg,
      ),
    );
    if (frames.isEmpty) throw StateError('No key frame available.');
    _keyFrameCache[clip.id] = frames.first;
    return frames.first;
  }

  Future<List<Uint8List>> _readKeyFrames(VideoClip clip) async {
    final cached = _keyFramesCache[clip.id];
    if (cached != null) return cached;
    final frames = await _engine.getKeyFrames(
      KeyFramesConfigs(
        video: _editorVideoFromClip(clip),
        outputSize: const Size.square(200),
        boxFit: ThumbnailBoxFit.cover,
        maxOutputFrames: 8,
        outputFormat: ThumbnailFormat.jpeg,
      ),
    );
    _keyFramesCache[clip.id] = frames;
    return frames;
  }

  Future<void> _mergeClips(
    List<VideoClip> clips,
    void Function(double) onProgress,
  ) async {
    if (clips.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      onProgress(0);
      final directory = await getApplicationCacheDirectory();
      final output = File(
        directory.path + '/pixelmagic_timeline_' +
            DateTime.now().microsecondsSinceEpoch.toString() + '.mp4',
      );
      final segments = <VideoSegment>[];
      for (var i = 0; i < clips.length; i++) {
        final clip = clips[i];
        segments.add(
          VideoSegment(
            video: _editorVideoFromClip(clip),
            startTime: clip.trimSpan?.start,
            endTime: clip.trimSpan?.end,
            transition: i < clips.length - 1
                ? ClipTransition(
                    type: _transitionType,
                    duration: _transitionDuration,
                  )
                : null,
          ),
        );
      }
      await _engine.renderVideoToFile(
        output.path,
        VideoRenderData(
          id: _taskId + '-timeline',
          videoSegments: segments,
          outputFormat: VideoOutputFormat.mp4,
          maxFrameRate: 60,
          bitrate: 12000000,
          shouldOptimizeForNetworkUse: true,
        ),
      );
      onProgress(1);
      _sourcePath = output.path;
      _video = EditorVideo.file(output.path);
      await _loadSource(createConfigs: false);

      final editor = _editorKey.currentState;
      if (editor != null && _metadata != null) {
        _proController = ProVideoController(
          videoPlayer: _buildVideoPlayer(),
          initialResolution: _metadata!.resolution,
          videoDuration: _metadata!.duration,
          fileSize: _metadata!.fileSize,
          thumbnails: _thumbnails,
        )..initialize(
            configsFunction: () => _configs!.videoEditor,
            callbacksAudioFunction: () =>
                editor.audioEditorCallbacks ?? const AudioEditorCallbacks(),
            callbacksFunction: () =>
                editor.callbacks.videoEditorCallbacks ?? VideoEditorCallbacks(),
          );
        editor.initializeVideoEditor();
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'क्लिप जोड़ने में समस्या: ' + e.toString());
      rethrow;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }



  Future<void> _chooseOverlayVideo() async {
    final picked = await _picker.pickVideo(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    setState(() {
      _overlayVideoPath = picked.path;
      _useGreenScreen = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Overlay video added for picture-in-picture.')),
    );
  }

  void _showOverlayControls() {
    if (_overlayVideoPath == null) {
      _chooseOverlayVideo();
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _editorPanel,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Video Overlay / Chroma Key',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                SwitchListTile(
                  value: _useGreenScreen,
                  title: const Text('Remove green screen'),
                  subtitle: const Text('Transparent green area reveals the main video'),
                  onChanged: (value) => refreshSheet(() => setState(() => _useGreenScreen = value)),
                ),
                Row(
                  children: [
                    const Text('Overlay size'),
                    Expanded(
                      child: Slider(
                        min: 0.15,
                        max: 0.60,
                        divisions: 9,
                        value: _overlaySizeFactor,
                        onChanged: (value) => refreshSheet(() => setState(() => _overlaySizeFactor = value)),
                      ),
                    ),
                    Text((_overlaySizeFactor * 100).round().toString() + '%'),
                  ],
                ),
                DropdownButton<_OverlayCorner>(
                  value: _overlayCorner,
                  isExpanded: true,
                  items: _OverlayCorner.values.map((corner) => DropdownMenuItem(
                    value: corner,
                    child: Text(corner.name),
                  )).toList(),
                  onChanged: (value) {
                    if (value != null) refreshSheet(() => setState(() => _overlayCorner = value));
                  },
                ),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        _chooseOverlayVideo();
                      },
                      icon: const Icon(Icons.video_library),
                      label: const Text('Change video'),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _overlayVideoPath = null;
                          _useGreenScreen = false;
                        });
                        Navigator.pop(sheetContext);
                      },
                      child: const Text('Remove overlay'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  VideoSpeedRamp _speedPreset(String name) {
    switch (name) {
      case 'Speed up':
        return const VideoSpeedRamp([
          VideoSpeedRampPoint(position: 0, speed: 1),
          VideoSpeedRampPoint(position: 0.35, speed: 1),
          VideoSpeedRampPoint(position: 0.70, speed: 3),
          VideoSpeedRampPoint(position: 1, speed: 3),
        ]);
      case 'Slow motion':
        return const VideoSpeedRamp([
          VideoSpeedRampPoint(position: 0, speed: 1),
          VideoSpeedRampPoint(position: 0.35, speed: 0.25),
          VideoSpeedRampPoint(position: 0.70, speed: 0.25),
          VideoSpeedRampPoint(position: 1, speed: 1),
        ]);
      case 'Montage':
        return const VideoSpeedRamp([
          VideoSpeedRampPoint(position: 0, speed: 2),
          VideoSpeedRampPoint(position: 0.35, speed: 0.5),
          VideoSpeedRampPoint(position: 0.65, speed: 2),
          VideoSpeedRampPoint(position: 1, speed: 1),
        ]);
      default:
        return const VideoSpeedRamp([
          VideoSpeedRampPoint(position: 0, speed: 1),
          VideoSpeedRampPoint(position: 0.5, speed: 0.35),
          VideoSpeedRampPoint(position: 1, speed: 2.5),
        ]);
    }
  }

  void _showSpeedOptions() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _editorPanel,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.68,
          child: ListView(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Speed & Speed Ramp', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              for (final speed in [0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0, 8.0])
                ListTile(
                  leading: Icon(_playbackSpeed == speed && _speedRamp == null ? Icons.check_circle : Icons.speed),
                  title: Text(speed.toString() + '×'),
                  subtitle: Text(speed < 1 ? 'Slow motion' : speed > 1 ? 'Fast motion' : 'Normal speed'),
                  onTap: () {
                    setState(() {
                      _playbackSpeed = speed;
                      _speedRamp = null;
                    });
                    Navigator.pop(sheetContext);
                  },
                ),
              const Divider(),
              for (final name in ['Speed up', 'Slow motion', 'Montage', 'Hero ramp'])
                ListTile(
                  leading: const Icon(Icons.show_chart),
                  title: Text(name),
                  subtitle: const Text('Variable speed curve with smooth ramps'),
                  onTap: () {
                    setState(() {
                      _playbackSpeed = 1;
                      _speedRamp = _speedPreset(name);
                    });
                    Navigator.pop(sheetContext);
                  },
                ),
              SwitchListTile(
                value: _reverseVideo,
                title: const Text('Reverse video'),
                onChanged: (value) => refreshSheet(() => setState(() => _reverseVideo = value)),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Future<void> _addMusicTrack() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.audio);
    final path = result?.files.single.path;
    if (path == null || !mounted) return;
    try {
      await _audioPlayer.setSourceDeviceFile(path);
      final duration = await _audioPlayer.getDuration() ?? Duration.zero;
      if (!mounted) return;
      _audioTracks.add(
        AudioTrack(
          id: 'audio-' + DateTime.now().microsecondsSinceEpoch.toString(),
          title: result!.files.single.name,
          subtitle: 'Device audio',
          duration: duration,
          audio: EditorAudio.file(File(path)),
        ),
      );
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Audio track added. Open Audio to place it on the timeline.')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Audio could not be loaded: ' + e.toString())),
        );
      }
    }
  }

  Future<void> _playAudioTrack(AudioTrack track) async {
    final audio = track.audio;
    if (!audio.hasFile) return;
    await _audioPlayer.setReleaseMode(track.loop ? ReleaseMode.loop : ReleaseMode.stop);
    await _audioPlayer.play(
      DeviceFileSource(audio.file!.path),
      position: track.audioStartTime ?? Duration.zero,
      volume: track.volume.clamp(0.0, 1.0).toDouble(),
    );
  }

  Future<void> _balanceAudio(double balance) async {
    final overlayVolume = balance < 0 ? 1 + balance : 1.0;
    final originalVolume = balance > 0 ? 1 - balance : 1.0;
    await _audioPlayer.setVolume(overlayVolume);
    await _videoController?.setVolume(originalVolume);
  }

  AudioEditorCallbacks _audioCallbacks() => AudioEditorCallbacks(
        onPlay: _playAudioTrack,
        onStop: (_) => _audioPlayer.stop(),
        onMuteToggle: (muted) => _audioPlayer.setVolume(muted ? 0 : 1),
        onStartTimeChange: (position) => _audioPlayer.seek(position),
        onBalanceChange: _balanceAudio,
        onBuildWaveformSelector: (audio, videoDuration, onStartTimeChanged) {
          return AudioWaveform.streaming(
            config: WaveformConfigs(
              video: EditorVideo.file(audio.audio.file!.path),
              resolution: WaveformResolution.medium,
            ),
            currentPosition: audio.startTime ?? Duration.zero,
            onSeek: onStartTimeChanged,
            showPositionIndicator: true,
            style: const WaveformStyle(height: 58),
          );
        },
      );

  Future<void> _generateVideo(CompleteParameters parameters) async {
    final directory = await getApplicationDocumentsDirectory();
    final output = directory.path + '/PixelMagic_Pro_' +
        DateTime.now().millisecondsSinceEpoch.toString() + '.mp4';

    if (mounted) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('वीडियो एक्सपोर्ट हो रहा है'),
          content: StreamBuilder<ProgressModel>(
            stream: _engine.progressStreamById(_taskId),
            builder: (context, snapshot) {
              final progress = snapshot.data?.progress ?? 0;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(value: progress > 0 ? progress : null),
                  const SizedBox(height: 10),
                  Text((progress * 100).toStringAsFixed(0) + '%'),
                ],
              );
            },
          ),
        ),
      );
    }

    try {
      var renderSource = _video!;
      final speedRenderApplied = _playbackSpeed != 1 || _speedRamp != null || _reverseVideo;
      if (speedRenderApplied) {
        final cache = await getApplicationCacheDirectory();
        final speedPath = cache.path + '/pixelmagic_speed_' +
            DateTime.now().microsecondsSinceEpoch.toString() + '.mp4';
        await _engine.renderVideoToFile(
          speedPath,
          VideoRenderData(
            id: _taskId + '-speed',
            videoSegments: [
              VideoSegment(
                video: _video!,
                startTime: parameters.startTime,
                endTime: parameters.endTime,
                playbackSpeed: _speedRamp == null ? _playbackSpeed : null,
                speedRamp: _speedRamp,
                reverseVideo: _reverseVideo,
                frameBlending: _playbackSpeed < 1 || _speedRamp != null,
              ),
            ],
            outputFormat: VideoOutputFormat.mp4,
            maxFrameRate: 60,
            bitrate: 16000000,
          ),
        );
        renderSource = EditorVideo.file(speedPath);
      }

      final selectedAudio = parameters.audioTracks;
      var originalVolume = 1.0;
      for (final track in selectedAudio) {
        if (track.volumeBalance > 0) {
          originalVolume = (1 - track.volumeBalance).clamp(0.0, 1.0).toDouble();
        }
      }
      final renderedAudioTracks = <VideoAudioTrack>[];
      for (final track in selectedAudio) {
        final audioPath = track.audio.file!.path;
        final overlayVolume = track.volumeBalance < 0
            ? track.volume * (1 + track.volumeBalance)
            : track.volume;
        renderedAudioTracks.add(
          VideoAudioTrack(
            path: audioPath,
            volume: overlayVolume,
            playbackSpeed: _speedRamp == null ? _playbackSpeed : 1,
            speedRamp: _speedRamp,
            loop: track.loop,
            audioStartTime: track.audioStartTime,
            audioEndTime: track.audioEndTime,
            startTime: track.startTime,
            endTime: track.endTime,
          ),
        );
      }
      final canvas = _metadata!.resolution;
      final pipWidth = canvas.width * _overlaySizeFactor;
      final pipHeight = canvas.height * _overlaySizeFactor;
      const margin = 24.0;
      final pipOffset = switch (_overlayCorner) {
        _OverlayCorner.topLeft => const Offset(margin, margin),
        _OverlayCorner.topRight => Offset(canvas.width - pipWidth - margin, margin),
        _OverlayCorner.bottomLeft => Offset(margin, canvas.height - pipHeight - margin),
        _OverlayCorner.bottomRight => Offset(canvas.width - pipWidth - margin, canvas.height - pipHeight - margin),
      };
      final composition = _overlayVideoPath == null
          ? null
          : VideoComposition(
              canvasSize: canvas,
              layers: [
                VideoLayer(
                  clips: [VideoSegment(video: renderSource, volume: originalVolume)],
                ),
                VideoLayer(
                  clips: [VideoSegment(video: EditorVideo.file(_overlayVideoPath!), volume: 0)],
                  transform: SegmentTransform(
                    offset: pipOffset,
                    size: Size(pipWidth, pipHeight),
                    fit: SegmentFit.cover,
                  ),
                  chromaKey: _useGreenScreen ? const ChromaKey.greenScreen() : null,
                ),
              ],
            );
      final renderData = VideoRenderData(
        id: _taskId,
        videoSegments: composition == null
            ? [VideoSegment(video: renderSource, volume: originalVolume)]
            : null,
        composition: composition,
        audioTracks: renderedAudioTracks,
        outputFormat: VideoOutputFormat.mp4,
        enableAudio: true,
        imageLayers: parameters.layers.isNotEmpty
            ? [ImageLayer(image: EditorLayerImage.memory(parameters.image))]
            : null,
        blur: parameters.blur,
        colorFilters: parameters.colorFilters
            .map((matrix) => ColorFilter(matrix: matrix))
            .toList(),
        effects: _effects.value,
        startTime: speedRenderApplied ? null : parameters.startTime,
        endTime: speedRenderApplied ? null : parameters.endTime,
        transform: parameters.isTransformed
            ? ExportTransform(
                width: parameters.cropWidth,
                height: parameters.cropHeight,
                rotateTurns: parameters.rotateTurns,
                x: parameters.cropX,
                y: parameters.cropY,
                flipX: parameters.flipX,
                flipY: parameters.flipY,
              )
            : null,
        maxFrameRate: 60,
        bitrate: 16000000,
        shouldOptimizeForNetworkUse: true,
      );

      _outputPath = await _engine.renderVideoToFile(output, renderData);
      await LocalDownloads.registerFile(_outputPath!, mediaType: 'video');
      try {
        await Gal.requestAccess();
        await Gal.putVideo(_outputPath!);
      } catch (_) {
        // The exported file remains available in PixelMagic Downloads.
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('प्रो वीडियो Gallery और Downloads में सेव हो गया।')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: ' + e.toString())),
        );
      }
      rethrow;
    } finally {
      if (mounted && Navigator.of(context, rootNavigator: true).canPop()) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
  }

  void _handleCloseEditor(EditorMode mode) {
    if (_outputPath != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('आपका एडिटेड वीडियो सेव है।')),
      );
    }
    _audioPlayer.stop();
    Navigator.of(context).pop();
  }

  void _showEffects() {
    final controller = TextEditingController();
    var query = '';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _editorPanel,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) {
          final presets = _effectPresets.where((preset) {
            return preset.label.toLowerCase().contains(query.toLowerCase());
          }).toList();
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(sheetContext).height * 0.78,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '100+ Video Effects',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            _effects.value = [];
                            setState(() {});
                            refreshSheet(() {});
                          },
                          child: const Text('Clear'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: controller,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search glitch, VHS, film, mirror…',
                      ),
                      onChanged: (value) => refreshSheet(() => query = value),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        childAspectRatio: 2.7,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemCount: presets.length,
                      itemBuilder: (context, index) {
                        final preset = presets[index];
                        final selected = _effects.value.any(
                          (effect) => effect.type == preset.type &&
                              effect.intensity == preset.intensity,
                        );
                        return Material(
                          color: selected ? const Color(0xFF254D50) : const Color(0xFF1B2635),
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              final next = _effects.value.toList();
                              if (selected) {
                                next.removeWhere((effect) =>
                                    effect.type == preset.type &&
                                    effect.intensity == preset.intensity);
                              } else if (next.length < 3) {
                                next.add(preset.effect);
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('एक साथ अधिकतम 3 effects लगा सकते हैं।')),
                                );
                                return;
                              }
                              _effects.value = next;
                              setState(() {});
                              refreshSheet(() {});
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              child: Row(
                                children: [
                                  Icon(
                                    selected ? Icons.check_circle : Icons.auto_awesome,
                                    color: selected ? _editorAccent : Colors.white70,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(preset.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                        Text('Intensity ' + (preset.intensity * 100).round().toString() + '%',
                                            style: const TextStyle(fontSize: 9, color: Colors.white60)),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(controller.dispose);
  }

  void _showTransitions() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _editorPanel,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.68,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Clip Transitions', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: ClipTransitionType.values.length,
                  itemBuilder: (context, index) {
                    final type = ClipTransitionType.values[index];
                    final selected = type == _transitionType;
                    return ListTile(
                      leading: Icon(selected ? Icons.check_circle : Icons.animation,
                          color: selected ? _editorAccent : Colors.white70),
                      title: Text(_titleCase(type.name)),
                      subtitle: Text(type.isDip ? 'Dip transition' : 'Overlap transition'),
                      trailing: selected ? const Icon(Icons.check, color: _editorAccent) : null,
                      onTap: () {
                        setState(() => _transitionType = type);
                        Navigator.pop(sheetContext);
                      },
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                child: Row(
                  children: [
                    const Text('Duration'),
                    Expanded(
                      child: Slider(
                        min: 200,
                        max: 1500,
                        divisions: 13,
                        value: _transitionDuration.inMilliseconds.toDouble(),
                        onChanged: (value) => refreshSheet(() => setState(() {
                          _transitionDuration = Duration(milliseconds: value.round());
                        })),
                      ),
                    ),
                    Text((_transitionDuration.inMilliseconds / 1000).toStringAsFixed(1) + 's'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  String _titleCase(String value) {
    if (value.isEmpty) return value;
    return value[0].toUpperCase() +
        value.substring(1).replaceAllMapped(
          RegExp(r'([A-Z])'),
          (match) => ' ' + match.group(0)!.toLowerCase(),
        );
  }

  Widget _buildEditor() {
    final configs = _configs!;
    final controller = _videoController!;
    return Stack(
      children: [
        ProImageEditor.video(
          _proController!,
          key: _editorKey,
          configs: configs,
          callbacks: ProImageEditorCallbacks(
            onCompleteWithParameters: _generateVideo,
            onCloseEditor: _handleCloseEditor,
            videoEditorCallbacks: VideoEditorCallbacks(
              onPause: controller.pause,
              onPlay: controller.play,
              onMuteToggle: (isMuted) => controller.setVolume(isMuted ? 0 : 1),
              onTrimSpanUpdate: (_) {
                if (controller.value.isPlaying) _proController?.pause();
              },
              onTrimSpanEnd: (span) async {
                await controller.pause();
                await controller.seekTo(span.start);
                _playhead.value = span.start;
              },
            ),
            audioEditorCallbacks: _audioCallbacks(),
            clipsEditorCallbacks: ClipsEditorCallbacks(
              onBuildPlayer: (proController, clip) => _ClipPreviewer(
                proController: proController,
                videoConfigs: configs.videoEditor,
                videoClip: clip,
              ),
              onMergeClips: _mergeClips,
              onReadKeyFrame: _readKeyFrame,
              onReadKeyFrames: _readKeyFrames,
              onAddClip: _addClip,
            ),
          ),
        ),
        Positioned(
          right: 10,
          top: MediaQuery.paddingOf(context).top + 70,
          child: Column(
            children: [
              FloatingActionButton.small(
                heroTag: 'pixelmagic-vfx',
                tooltip: '100+ Video Effects',
                backgroundColor: const Color(0xFF254D50),
                onPressed: _showEffects,
                child: const Icon(Icons.auto_awesome, color: _editorAccent),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'pixelmagic-speed',
                tooltip: 'Speed and speed ramp',
                backgroundColor: const Color(0xFF254D50),
                onPressed: _showSpeedOptions,
                child: const Icon(Icons.speed, color: _editorAccent),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'pixelmagic-pip',
                tooltip: 'Video overlay / green screen',
                backgroundColor: const Color(0xFF254D50),
                onPressed: _showOverlayControls,
                child: const Icon(Icons.picture_in_picture_alt, color: _editorAccent),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'pixelmagic-audio',
                tooltip: 'Add music track',
                backgroundColor: const Color(0xFF254D50),
                onPressed: _addMusicTrack,
                child: const Icon(Icons.music_note, color: _editorAccent),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'pixelmagic-transitions',
                tooltip: 'Transitions',
                backgroundColor: const Color(0xFF254D50),
                onPressed: _showTransitions,
                child: const Icon(Icons.swap_horiz, color: _editorAccent),
              ),
            ],
          ),
        ),
        if (_busy)
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: LinearProgressIndicator(minHeight: 3),
          ),
        if (_error != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 110,
            child: Material(
              color: Colors.red.shade900,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(_error!, style: const TextStyle(fontSize: 11)),
              ),
            ),
          ),
        if (_effects.value.isNotEmpty)
          Positioned(
            left: 12,
            top: MediaQuery.paddingOf(context).top + 72,
            child: IgnorePointer(
              child: Chip(
                avatar: const Icon(Icons.auto_awesome, size: 16),
                label: Text(_effects.value.length.toString() + ' VFX'),
                backgroundColor: const Color(0xFF254D50),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_proController != null && _configs != null && _videoController != null) {
      return _buildEditor();
    }
    return Scaffold(
      appBar: AppBar(title: const Text('PixelMagic Pro Video Editor')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.movie_creation_outlined, size: 64, color: _editorAccent),
              const SizedBox(height: 16),
              const Text('Professional Multi-Clip Editor',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text(
                'वीडियो जोड़ें, क्लिप काटें, लेयर, टेक्स्ट, फिल्टर, ट्रांज़िशन और VFX लगाएँ।',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60),
              ),
              const SizedBox(height: 22),
              if (_busy) const CircularProgressIndicator(),
              if (_error != null) Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ),
              FilledButton.icon(
                onPressed: _busy ? null : _chooseVideo,
                icon: const Icon(Icons.video_library),
                label: const Text('Choose first video'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EffectPreset {
  const _EffectPreset({required this.type, required this.intensity});

  final VideoEffectType type;
  final double intensity;

  String get label {
    final raw = type.name;
    final spaced = raw.replaceAllMapped(
      RegExp(r'([A-Z])'),
      (match) => ' ' + match.group(0)!.toLowerCase(),
    );
    return spaced[0].toUpperCase() + spaced.substring(1) +
        ' ' + (intensity * 100).round().toString();
  }

  VideoEffect get effect => VideoEffect(type: type, intensity: intensity);
}

class _ClipPreviewer extends StatefulWidget {
  const _ClipPreviewer({
    required this.proController,
    required this.videoConfigs,
    required this.videoClip,
  });

  final ProVideoController proController;
  final VideoEditorConfigs videoConfigs;
  final VideoClip videoClip;

  @override
  State<_ClipPreviewer> createState() => _ClipPreviewerState();
}

class _ClipPreviewerState extends State<_ClipPreviewer> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final source = widget.videoClip.clip;
    VideoPlayerController controller;
    if (source.hasFile) {
      controller = VideoPlayerController.file(File(source.file!.path));
    } else if (source.hasAssetPath) {
      controller = VideoPlayerController.asset(source.assetPath!);
    } else if (source.hasNetworkUrl) {
      controller = VideoPlayerController.networkUrl(Uri.parse(source.networkUrl!));
    } else {
      final directory = await getApplicationCacheDirectory();
      final file = File(directory.path + '/pixelmagic_clip_' + widget.videoClip.id + '.mp4');
      await file.writeAsBytes(source.bytes!, flush: true);
      controller = VideoPlayerController.file(file);
    }
    _controller = controller;
    await controller.initialize();
    await controller.setVolume(widget.videoConfigs.initialMuted ? 0 : 1);
    widget.proController.initialize(
      callbacksAudioFunction: () => const AudioEditorCallbacks(),
      callbacksFunction: () => VideoEditorCallbacks(
        onPause: controller.pause,
        onPlay: controller.play,
        onMuteToggle: (isMuted) => controller.setVolume(isMuted ? 0 : 1),
        onTrimSpanUpdate: (_) {
          if (controller.value.isPlaying) widget.proController.pause();
        },
        onTrimSpanEnd: (span) async {
          await controller.pause();
          await controller.seekTo(span.start);
        },
      ),
      configsFunction: () => widget.videoConfigs,
    );
    controller.addListener(_tick);
    if (mounted) setState(() => _ready = true);
  }

  void _tick() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    widget.proController.setPlayTime(controller.value.position);
  }

  @override
  void dispose() {
    _controller?.removeListener(_tick);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (!_ready || controller == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Center(
      child: AspectRatio(
        aspectRatio: controller.value.aspectRatio > 0
            ? controller.value.aspectRatio
            : 16 / 9,
        child: VideoPlayer(controller),
      ),
    );
  }
}

enum _OverlayCorner { topLeft, topRight, bottomLeft, bottomRight }
