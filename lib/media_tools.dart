// ignore_for_file: deprecated_member_use

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'local_downloads.dart';
import 'local_video_engine.dart';

const _toolAccent = Color(0xFF55DCCB);

String _sizeLabel(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
}

class MediaCompressorScreen extends StatefulWidget {
  const MediaCompressorScreen({super.key});
  @override
  State<MediaCompressorScreen> createState() => _MediaCompressorScreenState();
}

class _MediaCompressorScreenState extends State<MediaCompressorScreen> {
  final picker = ImagePicker();
  File? source;
  String kind = 'photo';
  double quality = 65;
  bool busy = false;
  String? resultPath, error;

  Future<void> choose(String type) async {
    if (type == 'photo') {
      final file = await picker.pickImage(source: ImageSource.gallery, imageQuality: 100);
      if (file != null && mounted) setState(() { source = File(file.path); kind = type; resultPath = null; error = null; });
    } else {
      final file = await picker.pickVideo(source: ImageSource.gallery);
      if (file != null && mounted) setState(() { source = File(file.path); kind = type; resultPath = null; error = null; });
    }
  }

  Future<void> compress() async {
    final input = source;
    if (input == null || busy) return;
    setState(() { busy = true; error = null; resultPath = null; });
    try {
      String output;
      if (kind == 'photo') {
        final decoded = img.decodeImage(await input.readAsBytes());
        if (decoded == null) throw Exception('This photo format could not be opened.');
        final dir = await getApplicationDocumentsDirectory();
        final folder = Directory('${dir.path}/PixelMagicDownloads');
        if (!await folder.exists()) await folder.create(recursive: true);
        output = '${folder.path}/PixelMagic_Compressed_${DateTime.now().millisecondsSinceEpoch}.jpg';
        await File(output).writeAsBytes(img.encodeJpg(decoded, quality: quality.round()), flush: true);
        await LocalDownloads.registerFile(output, mediaType: 'image');
      } else {
        final crf = (42 - (quality / 100 * 22)).round().clamp(20, 40);
        output = await LocalVideoEngine.compressVideo(input: input.path, crf: crf);
      }
      if (mounted) setState(() => resultPath = output);
    } catch (e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Photo & Video Compressor')),
    body: ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Reduce media size', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const Text('Compress photos and videos locally on your phone.', style: TextStyle(color: Colors.white60)),
      const SizedBox(height: 18),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'photo', label: Text('Photo'), icon: Icon(Icons.image)),
          ButtonSegment(value: 'video', label: Text('Video'), icon: Icon(Icons.video_file)),
        ],
        selected: {kind}, onSelectionChanged: busy ? null : (v) => choose(v.first),
      ),
      const SizedBox(height: 14),
      OutlinedButton.icon(onPressed: busy ? null : () => choose(kind),
        icon: Icon(kind == 'photo' ? Icons.add_photo_alternate : Icons.video_library),
        label: Text(source == null ? 'Choose ${kind == 'photo' ? 'photo' : 'video'}' : 'Choose another $kind')),
      if (source != null) ...[
        const SizedBox(height: 10),
        Text('Original size: ${_sizeLabel(source!.lengthSync())}', style: const TextStyle(color: _toolAccent)),
        if (kind == 'photo') ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(source!, height: 220, fit: BoxFit.contain)),
        const SizedBox(height: 14),
        Text('Compression quality: ${quality.round()}%'),
        Slider(value: quality, min: 20, max: 95, divisions: 15,
          onChanged: busy ? null : (v) => setState(() { quality = v; resultPath = null; })),
        const Text('Lower quality makes a smaller file. Video compression may take a few minutes.', style: TextStyle(color: Colors.white54, fontSize: 12)),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: busy ? null : compress,
          icon: const Icon(Icons.compress), label: Text(busy ? 'Compressing…' : 'Compress and save')),
      ],
      if (busy) const Padding(padding: EdgeInsets.all(14), child: LinearProgressIndicator()),
      if (resultPath != null) ...[
        const SizedBox(height: 16),
        Card(color: const Color(0xFF111F2B), child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Compression complete', style: TextStyle(color: _toolAccent, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text('Before: ${_sizeLabel(source!.lengthSync())}'),
          Text('After: ${_sizeLabel(File(resultPath!).lengthSync())}'),
          Text('Saved: ${(100 - File(resultPath!).lengthSync() / source!.lengthSync() * 100).clamp(0, 100).toStringAsFixed(1)}%'),
          const SizedBox(height: 6), const Text('Saved in PixelMagic Downloads.', style: TextStyle(color: Colors.white60, fontSize: 12)),
        ]))),
      ],
      if (error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(error!, style: const TextStyle(color: Colors.redAccent))),
    ]),
  );
}
