import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:swipe_to/swipe_to.dart';

class ChatScreen extends StatefulWidget {
  final String receiverId;
  final String receiverEmail;

  ChatScreen({required this.receiverId, required this.receiverEmail});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _firestore = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;
  final messageController = TextEditingController();
  final FocusNode messageFocusNode = FocusNode();
  
  Map<String, dynamic>? replyMessage;

  String getChatId(String user1, String user2) {
    return user1.compareTo(user2) < 0 ? "${user1}_$user2" : "${user2}_$user1";
  }

void sendMessage() {
    if (messageController.text.trim().isEmpty) return;

    final currentUser = _auth.currentUser!;
    final chatId = getChatId(currentUser.uid, widget.receiverId);

    // 1. CAPTURE all data into local variables FIRST
    final textToSend = messageController.text.trim();
    final String? capturedReplyText = replyMessage != null ? replyMessage!['text'] : null;

    // 2. Clear UI immediately for that "snappy" feel
    messageController.clear();
    
    if (replyMessage != null) {
      setState(() {
        replyMessage = null; // This clears the preview bar
      });
    }

    // 3. Use the CAPTURED variable for the database
    final messageData = {
      'text': textToSend,
      'sender': currentUser.uid,
      'receiver': widget.receiverId,
      'timestamp': FieldValue.serverTimestamp(),
      'isSeen': false,
      'isDeleted': false,
      'replyTo': capturedReplyText, // Use the local variable here
    };

    _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .add(messageData);

    _firestore.collection('chats').doc(chatId).set({
      'users': [currentUser.uid, widget.receiverId],
      'lastMessage': textToSend,
      'lastTimestamp': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
  

  void deleteMessage(String messageId, bool forEveryone) {
    final chatId = getChatId(_auth.currentUser!.uid, widget.receiverId);
    if (forEveryone) {
      _firestore.collection('chats').doc(chatId).collection('messages').doc(messageId).update({
        'text': '🚫 This message was deleted',
        'isDeleted': true,
      });
    } else {
      _firestore.collection('chats').doc(chatId).collection('messages').doc(messageId).delete();
    }
  }

  void markAsSeen(String messageId) {
    final chatId = getChatId(_auth.currentUser!.uid, widget.receiverId);
    _firestore.collection('chats').doc(chatId).collection('messages').doc(messageId).update({'isSeen': true});
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = _auth.currentUser!;
    final chatId = getChatId(currentUser.uid, widget.receiverId);

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FD),
      appBar: AppBar(
        elevation: 0.5,
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        title: Text(widget.receiverEmail, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _firestore
                  .collection('chats')
                  .doc(chatId)
                  .collection('messages')
                  .orderBy('timestamp', descending: true)
                  .snapshots(),
              builder: (context, snapshot) {
                // Check if we have data to avoid the "Loading Flash"
                if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(child: Text("Say hi! 👋", style: TextStyle(color: Colors.grey)));
                }

                final messages = snapshot.data!.docs;

                return ListView.builder(
                  key: const PageStorageKey('chat_list_key'), // Keeps scroll state stable
                  reverse: true,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final msgDoc = messages[index];
                    final msg = msgDoc.data() as Map<String, dynamic>;
                    final isMe = msg['sender'] == currentUser.uid;

                    List hiddenBy = msg['hiddenBy'] ?? [];
if (hiddenBy.contains(currentUser.uid)) {
  return const SizedBox.shrink(); // Hide the message for ME only
}

                    if (!isMe && msg['isSeen'] == false) {
                      markAsSeen(msgDoc.id);
                    }

                    return SwipeTo(
                      key: ValueKey(msgDoc.id), // Unique key prevents widget flashing
                      onRightSwipe: (details) {
                        setState(() => replyMessage = msg);
                        messageFocusNode.requestFocus();
                      },
                      child: GestureDetector(
                        onLongPress: () => _showMessageOptions(msgDoc.id, msg, isMe),
                        child: _buildMessageBubble(msg, isMe),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (replyMessage != null) _buildReplyPreview(),
          _buildInputSection(),
        ],
      ),
    );
  }

  Widget _buildReplyPreview() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Container(width: 4, decoration: BoxDecoration(borderRadius: BorderRadius.circular(2),color: const Color(0xFF6366F1))),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("Replying to", style: TextStyle(color: Color(0xFF6366F1), fontWeight: FontWeight.bold, fontSize: 12)),
                  Text(replyMessage!['text'], style: const TextStyle(color: Colors.black54), maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            IconButton(icon: const Icon(Icons.close, size: 20), onPressed: () => setState(() => replyMessage = null)),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(Map<String, dynamic> msg, bool isMe) {
    bool isDeleted = msg['isDeleted'] ?? false;
    Timestamp? time = msg['timestamp'] as Timestamp?;
    String formattedTime = time != null ? DateFormat('hh:mm a').format(time.toDate()) : "";

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (msg['replyTo'] != null && !isDeleted)
              Container(
                margin: const EdgeInsets.only(bottom: 2),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(color: Colors.grey.shade200, borderRadius: BorderRadius.circular(10)),
                child: Text(msg['replyTo'], style: const TextStyle(fontSize: 11, color: Colors.black54)),
              ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDeleted ? Colors.grey.shade200 : (isMe ? const Color(0xFF6366F1) : Colors.white),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(15),
                  topRight: const Radius.circular(15),
                  bottomLeft: Radius.circular(isMe ? 15 : 2),
                  bottomRight: Radius.circular(isMe ? 2 : 15),
                ),
              ),
              child: Text(
                msg['text'],
                style: TextStyle(
                  color: isMe && !isDeleted ? Colors.white : Colors.black87,
                  fontStyle: isDeleted ? FontStyle.italic : FontStyle.normal,
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(formattedTime, style: const TextStyle(fontSize: 10, color: Colors.grey)),
                if (isMe && !isDeleted) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.done_all, size: 14, color: msg['isSeen'] == true ? Colors.blue : Colors.grey),
                ]
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showMessageOptions(String id, Map<String, dynamic> msg, bool isMe) {
    if (msg['isDeleted'] == true) return;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.reply),
              title: const Text("Reply"),
              onTap: () {
                Navigator.pop(context);
                setState(() => replyMessage = msg);
                messageFocusNode.requestFocus();
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text("Delete for me"),
              onTap: () {
                Navigator.pop(context);
                deleteMessage(id, false);
              },
            ),
            if (isMe) ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: const Text("Delete for everyone"),
              onTap: () {
                Navigator.pop(context);
                deleteMessage(id, true);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputSection() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Colors.grey.shade100)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: messageController,
              focusNode: messageFocusNode,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: "Type a message...",
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
                fillColor: const Color(0xFFF3F4F6),
                filled: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: sendMessage,
            child: const CircleAvatar(
              radius: 22,
              backgroundColor: Color(0xFF6366F1),
              child: Icon(Icons.send, color: Colors.white, size: 20),
            ),
          ),
        ],
      ),
    );
  }
}