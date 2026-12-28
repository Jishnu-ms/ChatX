import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:intl/intl.dart';
import '../../core/store.dart';
import '../../core/ui.dart';
import '../notifications/bridge.dart';

Query<Data> callQuery(Store store) => store.db
    .collection('calls')
    .where('users', arrayContains: store.uid)
    .orderBy('created', descending: true);
bool incoming(Doc d, String uid) =>
    d['users'][1] == uid &&
    d['state'] == 'ringing' &&
    timeOf(
          d['created'],
        )?.isAfter(DateTime.now().subtract(const Duration(seconds: 55))) ==
        true;
bool callInProgress = false;
Future<void> openCall(BuildContext context, Store store, Doc d) =>
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            CallPage(store, d['users'][0], d['video'], invitation: d),
        fullscreenDialog: true,
      ),
    );
Future<void> dial(
  BuildContext context,
  Store store,
  String peer,
  bool video,
) async {
  if (!await confirm(
    context,
    video ? 'Start video call?' : 'Start voice call?',
    'Direct WebRTC calls may reveal your IP address to the other person. Some networks block them.',
  )) {
    return;
  }
  if (context.mounted) {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CallPage(store, peer, video),
        fullscreenDialog: true,
      ),
    );
  }
}

class CallLog extends StatefulWidget {
  const CallLog(this.store, {super.key});
  final Store store;
  @override
  State<CallLog> createState() => _CallLogState();
}

class _CallLogState extends State<CallLog> {
  late final events = callQuery(widget.store).limit(30).snapshots();
  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: events,
    builder: (_, s) {
      if (s.hasError) {
        return Empty(
          Icons.signal_wifi_off,
          'Calls unavailable',
          friendly(s.error!),
        );
      }
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      final docs = s.data!.docs;
      if (docs.isEmpty) {
        return const Empty(
          Icons.call_outlined,
          'No calls yet',
          'Start a voice or video call from a conversation.',
        );
      }
      return ListView.builder(
        itemCount: docs.length,
        itemBuilder: (_, i) {
          final d = docs[i],
              peer = (d['users'] as List).firstWhere(
                (id) => id != widget.store.uid,
              ),
              time = timeOf(d['created']);
          final ring = incoming(d, widget.store.uid);
          final state = d['state'] == 'ringing' && !ring
              ? 'Unanswered'
              : d['state'] == 'active'
              ? 'Answered'
              : d['state'];
          return ListTile(
            leading: Avatar(
              peer,
              icon: d['video'] ? Icons.videocam : Icons.call,
            ),
            title: FutureBuilder(
              future: widget.store.name(peer),
              builder: (_, n) => Text(n.data ?? safeName(peer)),
            ),
            subtitle: Text(
              '$state · ${time == null ? "" : DateFormat.MMMd().add_Hm().format(time)}',
            ),
            trailing: Icon(ring ? Icons.call_received : Icons.call_made),
            onTap: () => ring
                ? openCall(context, widget.store, d)
                : dial(context, widget.store, peer, d['video']),
          );
        },
      );
    },
  );
}

class CallPage extends StatefulWidget {
  const CallPage(
    this.store,
    this.peer,
    this.video, {
    super.key,
    this.invitation,
  });
  final Store store;
  final String peer;
  final bool video;
  final Doc? invitation;
  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  final local = RTCVideoRenderer(), remote = RTCVideoRenderer();
  RTCPeerConnection? pc;
  MediaStream? stream;
  late final ref =
      widget.invitation?.reference ?? widget.store.db.collection('calls').doc();
  late final name = widget.store.name(widget.peer);
  bool get caller => widget.invitation == null;
  late bool waiting = !caller;
  bool ready = false,
      muted = false,
      camera = true,
      speaker = false,
      answered = false,
      published = false,
      closed = false;
  String status = 'Preparing call…';
  DateTime? connected;
  Timer? timer, deadline;
  StreamSubscription? sub;
  @override
  void initState() {
    super.initState();
    callInProgress = true;
    if (caller) {
      connect();
    } else {
      status = widget.video ? 'Incoming video call' : 'Incoming voice call';
      published = true;
      listen();
      timeout(
        55 -
            DateTime.now()
                .difference(timeOf(widget.invitation!['created'])!)
                .inSeconds,
      );
    }
  }

  void timeout(int seconds) {
    deadline?.cancel();
    deadline = Timer(
      Duration(seconds: seconds),
      () => finish('No connection. Try another network.'),
    );
  }

  void listen() {
    sub = ref.snapshots().listen((s) async {
      if (closed || !s.exists) return;
      if (['ended', 'declined'].contains(s['state'])) {
        finish(
          s['state'] == 'declined' ? 'Call declined' : 'Call ended',
          write: false,
        );
        return;
      }
      if (!caller && waiting && s['state'] == 'active') {
        finish('Answered on another device', write: false);
        return;
      }
      if (caller && s['state'] == 'active' && !answered) {
        answered = true;
        try {
          await pc!.setRemoteDescription(
            RTCSessionDescription(s['answer'], 'answer'),
          );
        } catch (_) {
          finish('Couldn’t connect.');
        }
      }
    }, onError: (_) => finish('Call signaling unavailable.', write: false));
  }

  Future<void> connect() async {
    if (closed) return;
    setState(() {
      waiting = false;
      status = 'Connecting…';
    });
    try {
      await Future.wait([local.initialize(), remote.initialize()]);
      if (closed) return;
      final media = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': widget.video
            ? {'facingMode': 'user', 'width': 640, 'height': 480}
            : false,
      });
      if (closed) {
        for (final t in media.getTracks()) {
          await t.stop();
        }
        await media.dispose();
        return;
      }
      stream = media;
      local.srcObject = media;
      setState(() => ready = true);
      final connection = await createPeerConnection({
        'iceServers': [
          {
            'urls': const String.fromEnvironment(
              'CHATX_STUN',
              defaultValue: 'stun:stun.l.google.com:19302',
            ),
          },
        ],
        'sdpSemantics': 'unified-plan',
      });
      if (closed) {
        await connection.close();
        return;
      }
      pc = connection;
      for (final track in media.getTracks()) {
        await connection.addTrack(track, media);
      }
      connection.onTrack = (e) {
        if (!closed && e.streams.isNotEmpty) {
          remote.srcObject = e.streams.first;
          setState(() {});
        }
      };
      connection.onConnectionState = (state) {
        if (closed) return;
        switch (state) {
          case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
            deadline?.cancel();
            connected ??= DateTime.now();
            timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
              if (!closed) setState(() {});
            });
            setState(() => status = 'Connected');
          case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
            finish('Connection failed. Try another network.');
          case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
            setState(() => status = 'Reconnecting…');
            timeout(15);
          default:
            break;
        }
      };
      if (!caller) {
        await connection.setRemoteDescription(
          RTCSessionDescription(widget.invitation!['offer'], 'offer'),
        );
      }
      final ice = Completer<void>();
      connection.onIceGatheringState = (s) {
        if (s == RTCIceGatheringState.RTCIceGatheringStateComplete &&
            !ice.isCompleted) {
          ice.complete();
        }
      };
      final desc = caller
          ? await connection.createOffer()
          : await connection.createAnswer();
      await connection.setLocalDescription(desc);
      if (connection.iceGatheringState !=
          RTCIceGatheringState.RTCIceGatheringStateComplete) {
        await ice.future.timeout(const Duration(seconds: 10));
      }
      final sdp = (await connection.getLocalDescription())?.sdp;
      if (sdp == null || !sdp.contains('a=candidate:')) {
        throw StateError('No network candidates');
      }
      if (closed) return;
      if (caller) {
        published = true;
        timeout(55);
        await ref.set({
          'users': [widget.store.uid, widget.peer],
          'video': widget.video,
          'state': 'ringing',
          'offer': sdp,
          'created': FieldValue.serverTimestamp(),
        });
        if (closed) return;
        listen();
        setState(() => status = 'Calling…');
        unawaited(Bridge.notify(ref.id, ref.id, call: true));
      } else {
        await ref.update({'answer': sdp, 'state': 'active'});
      }
    } catch (_) {
      finish('Call unavailable. Check permissions and network.');
    }
  }

  void endSignal() {
    if (!published) return;
    unawaited(
      ref
          .update({
            'state': waiting ? 'declined' : 'ended',
            'ended': FieldValue.serverTimestamp(),
          })
          .catchError((_) {}),
    );
  }

  void finish(String reason, {bool write = true}) {
    if (closed) return;
    if (write) endSignal();
    closed = true;
    release();
    if (mounted) {
      toast(context, reason);
      Navigator.pop(context);
    }
  }

  void release() {
    deadline?.cancel();
    timer?.cancel();
    sub?.cancel();
    for (final track in stream?.getTracks() ?? <MediaStreamTrack>[]) {
      track.stop();
    }
    pc?.close();
    pc?.dispose();
    stream?.dispose();
    local.dispose();
    remote.dispose();
  }

  @override
  void dispose() {
    callInProgress = false;
    if (!closed) {
      endSignal();
      closed = true;
      release();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = connected == null
        ? 0
        : DateTime.now().difference(connected!).inSeconds;
    return Scaffold(
      backgroundColor: const Color(0xff0b1020),
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.video && ready)
              RTCVideoView(
                remote,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              ),
            if (widget.video && ready && camera)
              Positioned(
                right: 16,
                bottom: 120,
                width: 100,
                height: 145,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: RTCVideoView(
                    local,
                    mirror: true,
                    objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  ),
                ),
              ),
            Column(
              children: [
                const SizedBox(height: 50),
                FutureBuilder(
                  future: name,
                  builder: (_, s) => Text(
                    s.data ?? 'ChatX',
                    style: const TextStyle(
                      fontSize: 26,
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  status == 'Connected'
                      ? '${elapsed ~/ 60}:${(elapsed % 60).toString().padLeft(2, "0")}'
                      : status,
                  style: const TextStyle(color: Colors.white),
                ),
                const Spacer(),
                if (waiting)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'Accepting a direct call can reveal your IP address.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    if (waiting)
                      IconButton.filled(
                        tooltip: 'Accept',
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.green,
                        ),
                        onPressed: connect,
                        icon: const Icon(Icons.call),
                      ),
                    if (ready) ...[
                      IconButton.filled(
                        tooltip: 'Microphone',
                        onPressed: () => setState(() {
                          muted = !muted;
                          for (final t in stream!.getAudioTracks()) {
                            t.enabled = !muted;
                          }
                        }),
                        icon: Icon(muted ? Icons.mic_off : Icons.mic),
                      ),
                      IconButton.filled(
                        tooltip: 'Speaker',
                        onPressed: () => guard(context, () async {
                          await Helper.setSpeakerphoneOn(!speaker);
                          if (mounted) setState(() => speaker = !speaker);
                        }),
                        icon: Icon(
                          speaker ? Icons.volume_up : Icons.volume_down,
                        ),
                      ),
                      if (widget.video) ...[
                        IconButton.filled(
                          tooltip: 'Camera',
                          onPressed: () => setState(() {
                            camera = !camera;
                            stream!.getVideoTracks().first.enabled = camera;
                          }),
                          icon: Icon(
                            camera ? Icons.videocam : Icons.videocam_off,
                          ),
                        ),
                        IconButton.filled(
                          tooltip: 'Switch camera',
                          onPressed: () => Helper.switchCamera(
                            stream!.getVideoTracks().first,
                          ),
                          icon: const Icon(Icons.cameraswitch_outlined),
                        ),
                      ],
                    ],
                    IconButton.filled(
                      tooltip: waiting ? 'Decline' : 'End call',
                      style: IconButton.styleFrom(backgroundColor: Colors.red),
                      onPressed: () => finish('Call ended'),
                      icon: const Icon(Icons.call_end),
                    ),
                  ],
                ),
                const SizedBox(height: 30),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
