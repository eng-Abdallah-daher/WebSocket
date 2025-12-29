import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';
import 'dart:io' show File;
import 'package:path_provider/path_provider.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext c) => const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: ChatPage(),
      );
}

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});
  @override
  _ChatPageState createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with TickerProviderStateMixin {
  late WebSocketChannel channel;
  final ctrl = TextEditingController();
  final msgs = <Map<String, dynamic>>[];
  final clientId = UniqueKey().toString();
  bool someoneTyping = false;
  String? typingUser;
  Timer? _typingTimer;

  @override
  void initState() {
    super.initState();
    channel = WebSocketChannel.connect(Uri.parse('ws://localhost:3000'));
    channel.stream.listen(_onData);
  }

  Future<String> _saveTemp(Uint8List bytes, String ext) async {
    if (kIsWeb) return '';
    final dir = await getTemporaryDirectory();
    final file =
        File('${dir.path}/${DateTime.now().millisecondsSinceEpoch}.$ext');
    await file.writeAsBytes(bytes);
    return file.path;
  }

void _onData(dynamic raw) async {
    String s;
    if (raw is String)
      s = raw;
    else if (raw is Uint8List)
      s = utf8.decode(raw);
    else
      return;
    final m = jsonDecode(s) as Map<String, dynamic>;
    if (m['type'] == 'typing' && m['clientId'] != clientId) {
      setState(() {
        someoneTyping = true;
        typingUser = m['username'] ?? 'Someone';
      });
      _typingTimer?.cancel();
      _typingTimer = Timer(const Duration(seconds: 2), () {
        setState(() => someoneTyping = false);
      });
      return;
    }
    if (m['type'] == 'audio' || m['type'] == 'video') {
      final bytes = base64Decode(m['data'] as String);
      final ext = m['type'] == 'audio' ? 'mp3' : 'mp4';
      m['url'] = await _saveTemp(bytes, ext);
    }
    setState(() => msgs.insert(0, m));
  }

  void send(Map<String, dynamic> p) => channel.sink.add(jsonEncode(p));

  String get username => 'User-${clientId.substring(clientId.length - 5)}';

  void sendText() {
    final txt = ctrl.text.trim();
    if (txt.isEmpty) return;
    send({'type': 'message', 'text': txt, 'clientId': clientId, 'username': username});
    ctrl.clear();
  }

  Future pickSend(String type) async {
    final r = await FilePicker.platform.pickFiles(
      type: type == 'image'
          ? FileType.image
          : type == 'audio'
              ? FileType.audio
              : FileType.video,
      withData: true,
    );
    if (r == null || r.files.single.bytes == null) return;
    final b64 = base64Encode(r.files.single.bytes!);
    send({
      'type': type,
      'filename': r.files.single.name,
      'data': b64,
      'clientId': clientId,
      'username': username
    });
  }

  @override
  void dispose() {
    channel.sink.close();
    ctrl.dispose();
    _typingTimer?.cancel();
    super.dispose();
  }

  Widget bubble(Widget child, bool isMe, String time) {
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: Column(
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
              constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(context).size.width * 0.72),
              decoration: BoxDecoration(
                gradient: isMe
                    ? const LinearGradient(
                        colors: [Color(0xFF7F53AC), Color(0xFF647DEE)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : const LinearGradient(
                        colors: [Color(0xFFF8FFAE), Color(0xFF43C6AC)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(28),
                  topRight: const Radius.circular(28),
                  bottomLeft: Radius.circular(isMe ? 28 : 8),
                  bottomRight: Radius.circular(isMe ? 8 : 28),
                ),
                boxShadow: [
                  BoxShadow(
                    color: isMe ? Colors.purple.withOpacity(0.18) : Colors.teal.withOpacity(0.13),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: child,
            ),
            const SizedBox(height: 6),
            Text(
              time,
              style: TextStyle(
                color: isMe ? Colors.purple.shade200 : Colors.teal.shade700,
                fontSize: 12,
                fontStyle: FontStyle.italic,
                fontWeight: FontWeight.w500,
              ),
            )
          ],
        ),
      ),
    );
  }

  Widget buildMsg(Map<String, dynamic> m) {
    final isMe = m['clientId'] == clientId;
    final time = m['timestamp'] != null
        ? DateTime.parse(m['timestamp'])
            .toLocal()
            .toString()
            .split(' ')[1]
            .substring(0, 5)
        : '';
    final name = m['username'] ?? (isMe ? username : 'User');
    Widget msgWidget;
    switch (m['type'] as String) {
      case 'message':
        msgWidget = Text(
          m['text'] as String,
          style: TextStyle(
            color: isMe ? Colors.white : Colors.black87,
            fontSize: 18,
          ),
        );
        break;
      case 'image':
        final bytes = base64Decode(m['data'] as String);
        msgWidget = Image.memory(bytes, fit: BoxFit.cover);
        break;
      case 'audio':
        msgWidget = AudioPlayerWidget(url: m['url'] as String);
        break;
      case 'video':
        msgWidget = VideoPlayerWidget(url: m['url'] as String);
        break;
      default:
        return const SizedBox();
    }
    return Column(
      crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 8, right: 8, bottom: 2),
          child: Text(
            name,
            style: TextStyle(
              color: isMe ? Colors.purple.shade300 : Colors.teal.shade700,
              fontWeight: FontWeight.bold,
              fontSize: 13,
              letterSpacing: 0.2,
            ),
          ),
        ),
        bubble(msgWidget, isMe, time),

      ],
    );
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        backgroundColor: const Color(0xFFF5F7FB),
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(90),
          child: AppBar(
            elevation: 0,
            backgroundColor: Colors.transparent,
            flexibleSpace: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF7F53AC), Color(0xFF647DEE)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: Colors.white,
                      child: Icon(Icons.flash_on, color: Color(0xFF7F53AC)),
                    ),
                    const SizedBox(width: 12),
                    const Text('Power Chat', style: TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
                if (someoneTyping && typingUser != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, top: 6),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF7F53AC)),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$typingUser is typing...',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w500,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.more_vert, color: Colors.white),
                onPressed: () {},
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFFF8FFAE), Color(0xFF43C6AC)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                  ),
                  ListView.builder(
                    reverse: true,
                    itemCount: msgs.length,
                    padding: const EdgeInsets.only(bottom: 90, top: 10),
                    itemBuilder: (_, i) => buildMsg(msgs[i]),
                  ),
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(32),
                  topRight: Radius.circular(32),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.purple.withOpacity(0.08),
                    blurRadius: 18,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 54,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F7FB),
                        borderRadius: BorderRadius.circular(32),
                        boxShadow: [
                          BoxShadow(
                              color: Colors.purple.withOpacity(0.07),
                              blurRadius: 8,
                              offset: const Offset(0, 2))
                        ],
                      ),
                      child: Row(
                        children: [
                          const SizedBox(width: 18),
                          Expanded(
                            child: TextField(
                              controller: ctrl,
                              onChanged: (_) => send({'type': 'typing', 'clientId': clientId, 'username': username}),
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
                              decoration: const InputDecoration(
                                hintText: 'Type a message...',
                                border: InputBorder.none,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.mic, color: Color(0xFF7F53AC)),
                            onPressed: () {},
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF7F53AC), Color(0xFF647DEE)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.purple.withOpacity(0.18),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.send, color: Colors.white),
                      onPressed: sendText,
                    ),
                  ),
                  const SizedBox(width: 6),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.attach_file, color: Color(0xFF7F53AC)),
                    color: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    onSelected: pickSend,
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'image', child: Text('Image', style: TextStyle(fontWeight: FontWeight.w500))),
                      PopupMenuItem(value: 'audio', child: Text('Audio', style: TextStyle(fontWeight: FontWeight.w500))),
                      PopupMenuItem(value: 'video', child: Text('Video', style: TextStyle(fontWeight: FontWeight.w500))),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

class AudioPlayerWidget extends StatefulWidget {
  final String url;
  const AudioPlayerWidget({required this.url, super.key});
  @override
  _AudioPlayerWidgetState createState() => _AudioPlayerWidgetState();
}

class _AudioPlayerWidgetState extends State<AudioPlayerWidget> {
  late final AudioPlayer _player = AudioPlayer();
  bool playing = false;
  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future toggle() async {
    if (playing)
      await _player.pause();
    else {
      await _player.setAudioSource(AudioSource.uri(Uri.parse(widget.url)));
      await _player.play();
    }
    setState(() => playing = !playing);
  }

  @override
  Widget build(BuildContext c) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
            icon: Icon(playing ? Icons.pause_circle : Icons.play_circle,
                color: playing ? Colors.redAccent : Colors.greenAccent,
                size: 30),
            onPressed: toggle),
        const SizedBox(width: 8),
        Text(playing ? 'Playing…' : 'Play Audio',
            style: const TextStyle(color: Colors.white))
      ]);
}

class VideoPlayerWidget extends StatefulWidget {
  final String url;
  const VideoPlayerWidget({required this.url, super.key});
  @override
  _VideoPlayerWidgetState createState() => _VideoPlayerWidgetState();
}

class _VideoPlayerWidgetState extends State<VideoPlayerWidget> {
  late final VideoPlayerController _vc =
      VideoPlayerController.network(widget.url)
        ..initialize().then((_) => setState(() {}));
  @override
  void dispose() {
    _vc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    if (!_vc.value.isInitialized) return const SizedBox(height: 200);
    return Column(children: [
      AspectRatio(aspectRatio: _vc.value.aspectRatio, child: VideoPlayer(_vc)),
      IconButton(
          icon: Icon(
              _vc.value.isPlaying ? Icons.pause_circle : Icons.play_circle,
              color: Colors.white,
              size: 30),
          onPressed: () =>
              setState(() => _vc.value.isPlaying ? _vc.pause() : _vc.play())),
    ]);
  }
}
