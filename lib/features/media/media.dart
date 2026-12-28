import 'dart:async';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as im;
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';
import '../../core/ui.dart';
import '../../core/store.dart';
import '../notifications/bridge.dart';

const maxMedia = 4194304;
typedef Attachment = ({Uint8List bytes, String kind, String label});
Uint8List compress((Uint8List, bool) input) {
  final (bytes, hd) = input;
  final decoder = im.findDecoderForData(bytes);
  final info = decoder?.startDecode(bytes);
  if (info == null || info.width * info.height > 24000000) {
    throw const Notice('Choose a smaller image.');
  }
  final src = decoder!.decodeFrame(0);
  if (src == null) throw const Notice('Unsupported image.');
  final image = im.bakeOrientation(src);
  image.exif = im.ExifData();
  final side = hd ? 2048 : 1280;
  final out = image.width <= side && image.height <= side
      ? image
      : im.copyResize(
          image,
          width: image.width >= image.height ? side : null,
          height: image.height > image.width ? side : null,
        );
  return im.encodeJpg(out, quality: hd ? 89 : 76);
}

Future<List<Attachment>> pickMedia(BuildContext context) async {
  final type = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in [
              ('Photos', Icons.photo_library_outlined),
              ('HD photos', Icons.hd_outlined),
              ('Camera', Icons.photo_camera_outlined),
              if (!kIsWeb) ('MP4 video', Icons.videocam_outlined),
              ('PDF document', Icons.picture_as_pdf_outlined),
              if (!kIsWeb) ('Voice note', Icons.mic_none_rounded),
            ])
              ListTile(
                leading: Icon(item.$2),
                title: Text(item.$1),
                onTap: () => Navigator.pop(ctx, item.$1),
              ),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Up to 4 MB per file • 3 photos at a time'),
            ),
          ],
        ),
      ),
    ),
  );
  if (type == null || !context.mounted) return [];
  final picker = ImagePicker();
  final List<XFile> files;
  if (type == 'Voice note') {
    final file = await showModalBottomSheet<XFile>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => const RecorderSheet(),
    );
    if (file == null) return [];
    files = [file];
  } else if (type == 'Camera') {
    final file = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 2048,
      maxHeight: 2048,
    );
    if (file == null) return [];
    files = [file];
  } else if (type.contains('photos') || type == 'Photos') {
    files = await picker.pickMultiImage(
      limit: 3,
      maxWidth: 2048,
      maxHeight: 2048,
    );
  } else {
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: type,
          extensions: [type == 'PDF document' ? 'pdf' : 'mp4'],
        ),
      ],
    );
    if (file == null) return [];
    files = [file];
  }
  final result = <Attachment>[];
  for (final file in files.take(3)) {
    final kind = switch (type) {
      'MP4 video' => 'video',
      'PDF document' => 'pdf',
      'Voice note' => 'voice',
      _ => 'image',
    };
    if (await file.length() > (kind == 'image' ? 12 * 1024 * 1024 : maxMedia)) {
      throw const Notice('File too large. Choose a smaller file.');
    }
    var bytes = await file.readAsBytes();
    if (kind == 'image') {
      bytes = await compute(compress, (bytes, type == 'HD photos'));
    }
    if (bytes.length > maxMedia) {
      throw const Notice('Compressed file exceeds 4 MB.');
    }
    result.add((
      bytes: bytes,
      kind: kind,
      label: kind == 'image' ? 'Photo' : type,
    ));
    if (kind == 'voice') await File(file.path).delete();
  }
  return result;
}

class RecorderSheet extends StatefulWidget {
  const RecorderSheet({super.key});
  @override
  State<RecorderSheet> createState() => _RecorderSheetState();
}

class _RecorderSheetState extends State<RecorderSheet> {
  final recorder = AudioRecorder();
  Timer? timer;
  String? path;
  bool recording = false, paused = false, done = false, keep = false;
  int seconds = 0;
  @override
  void dispose() {
    timer?.cancel();
    recorder.dispose().whenComplete(() async {
      if (!keep && path != null && await File(path!).exists()) {
        await File(path!).delete();
      }
    });
    super.dispose();
  }

  Future<void> start() async {
    if (!await recorder.hasPermission()) {
      throw const Notice('Allow microphone access to record a message.');
    }
    path =
        '${(await getTemporaryDirectory()).path}/voice-${DateTime.now().microsecondsSinceEpoch}.m4a';
    await recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 64000,
        numChannels: 1,
      ),
      path: path!,
    );
    if (!mounted) return;
    setState(() => recording = true);
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!paused) {
        setState(() => seconds++);
        if (seconds >= 180) guard(context, stop);
      }
    });
  }

  Future<void> stop() async {
    timer?.cancel();
    await recorder.stop();
    if (mounted) {
      setState(() {
        done = true;
        recording = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Voice note · ${seconds}s / 180s',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (recording)
            StreamBuilder<Amplitude>(
              stream: recorder.onAmplitudeChanged(
                const Duration(milliseconds: 150),
              ),
              builder: (_, s) => LinearProgressIndicator(
                value: (((s.data?.current ?? -60) + 60) / 60).clamp(0, 1),
              ),
            ),
          if (done) Player(path!),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Discard'),
              ),
              if (recording)
                IconButton(
                  tooltip: paused ? 'Resume' : 'Pause',
                  icon: Icon(paused ? Icons.play_arrow : Icons.pause),
                  onPressed: () => guard(context, () async {
                    await (paused ? recorder.resume() : recorder.pause());
                    if (mounted) setState(() => paused = !paused);
                  }),
                ),
              FilledButton(
                onPressed: () =>
                    done ? finish() : guard(context, recording ? stop : start),
                child: Text(
                  done
                      ? 'Attach'
                      : recording
                      ? 'Stop'
                      : 'Record',
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  void finish() {
    keep = true;
    Navigator.pop(context, XFile(path!));
  }
}

class Player extends StatefulWidget {
  const Player(this.path, {super.key});
  final String path;
  @override
  State<Player> createState() => _PlayerState();
}

class _PlayerState extends State<Player> {
  final audio = AudioPlayer();
  late final loaded = audio.setFilePath(widget.path);
  @override
  void dispose() {
    audio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Duration?>(
    future: loaded,
    builder: (_, s) {
      if (s.hasError) return const Text('Audio unavailable');
      if (!s.hasData) return const LinearProgressIndicator();
      return Row(
        children: [
          StreamBuilder<PlayerState>(
            stream: audio.playerStateStream,
            builder: (_, state) => IconButton(
              tooltip: 'Play or pause',
              onPressed: () async {
                if (audio.processingState == ProcessingState.completed) {
                  await audio.seek(Duration.zero);
                  await audio.play();
                } else {
                  await (audio.playing ? audio.pause() : audio.play());
                }
              },
              icon: Icon(
                audio.playing &&
                        audio.processingState != ProcessingState.completed
                    ? Icons.pause
                    : Icons.play_arrow,
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<Duration>(
              stream: audio.positionStream,
              builder: (_, p) => Slider(
                value: (p.data?.inMilliseconds ?? 0).toDouble().clamp(
                  0,
                  s.data!.inMilliseconds.toDouble(),
                ),
                max: s.data!.inMilliseconds.toDouble(),
                onChanged: (v) => audio.seek(Duration(milliseconds: v.toInt())),
              ),
            ),
          ),
          TextButton(
            onPressed: () async {
              await audio.setSpeed(audio.speed >= 2 ? 1 : audio.speed + .5);
              if (mounted) setState(() {});
            },
            child: Text('${audio.speed}×'),
          ),
        ],
      );
    },
  );
}

class Viewer extends StatefulWidget {
  const Viewer(this.message, {super.key});
  final Doc message;
  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> {
  late Future<Uint8List> load = fetch();
  VideoPlayerController? video;
  File? file;
  String get kind => widget.message['kind'];
  Future<Uint8List> fetch() async {
    if (kIsWeb && (kind == 'video' || kind == 'voice')) {
      throw const Notice('Open this recording on Android.');
    }
    final bytes = await Bridge.request(
      'download',
      room: widget.message.reference.parent.parent!.id,
      id: widget.message.id,
    );
    if (bytes.length > maxMedia || !mounted) {
      throw const Notice('File unavailable.');
    }
    if (kind == 'video' || kind == 'voice') {
      final dir = await getTemporaryDirectory();
      final local = File(
        '${dir.path}/${DateTime.now().microsecondsSinceEpoch}.${kind == "video" ? "mp4" : "m4a"}',
      );
      await local.writeAsBytes(bytes);
      if (!mounted) {
        await local.delete();
        return bytes;
      }
      file = local;
      if (kind == 'video') {
        video = VideoPlayerController.file(local);
        await video!.initialize();
      }
    }
    return bytes;
  }

  @override
  void dispose() {
    video?.dispose();
    file?.delete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.message['text'])),
    body: Center(
      child: FutureBuilder(
        future: load,
        builder: (_, s) {
          if (s.hasError) {
            return TextButton(
              onPressed: () => setState(() => load = fetch()),
              child: Text('${friendly(s.error!)} Retry'),
            );
          }
          if (!s.hasData) return const CircularProgressIndicator();
          return switch (kind) {
            'image' => InteractiveViewer(
              maxScale: 6,
              child: Image.memory(
                s.data!,
                errorBuilder: (_, e, t) => const Text('Invalid image'),
              ),
            ),
            'pdf' => PdfPreview(
              build: (_) => s.data!,
              allowPrinting: false,
              allowSharing: false,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
            ),
            'voice' => Player(file!.path),
            'video' => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: AspectRatio(
                    aspectRatio: video!.value.aspectRatio,
                    child: VideoPlayer(video!),
                  ),
                ),
                VideoProgressIndicator(video!, allowScrubbing: true),
                IconButton(
                  tooltip: 'Play or pause',
                  icon: const Icon(Icons.play_arrow),
                  onPressed: () =>
                      video!.value.isPlaying ? video!.pause() : video!.play(),
                ),
              ],
            ),
            _ => const Text('Unsupported attachment'),
          };
        },
      ),
    ),
  );
}
