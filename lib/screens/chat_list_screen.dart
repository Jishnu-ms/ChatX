import 'package:chat_app/screens/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'chat_screen.dart';
import 'user_list_screen.dart';

class ChatListScreen extends StatefulWidget {
  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  final currentUser = FirebaseAuth.instance.currentUser!;
  String searchQuery = "";
  bool isSearching = false;

  void _deleteEntireChat(String chatId) async {
    final bool? confirm = await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text("Delete this chat?"),
        content: const Text("All messages will be permanently removed."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("Cancel", style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text("Delete", style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final chatRef = FirebaseFirestore.instance.collection('chats').doc(chatId);
      final messages = await chatRef.collection('messages').get();
      for (var doc in messages.docs) {
        await doc.reference.delete();
      }
      await chatRef.delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FD),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        centerTitle: false,
        title: isSearching 
          ? TextField(
              autofocus: true,
              decoration: const InputDecoration(hintText: "Search chats...", border: InputBorder.none),
              onChanged: (val) => setState(() => searchQuery = val.toLowerCase()),
            )
          : const Text("Chats", style: TextStyle(color: Colors.black, fontSize: 24, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: Icon(isSearching ? Icons.close : Icons.search, color: Colors.black54),
            onPressed: () => setState(() { isSearching = !isSearching; searchQuery = ""; }),
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: Colors.redAccent, size: 24),
            onPressed: () => _showLogoutDialog(context),
          ),
          IconButton(
            icon: const Icon(Icons.add, color: Colors.indigoAccent, size: 28),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => UserListScreen())),
          )
        ],
      ),
      body: StreamBuilder(
        stream: FirebaseFirestore.instance
            .collection('chats')
            .where('users', arrayContains: currentUser.uid)
            .snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());

          final chats = snapshot.data!.docs;
          if (chats.isEmpty) return const Center(child: Text("No conversations"));

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: chats.length,
            itemBuilder: (context, index) {
              final chat = chats[index];
              final users = List<String>.from(chat['users']);
              final otherUserId = users.firstWhere((id) => id != currentUser.uid);

              return FutureBuilder<DocumentSnapshot>(
                future: FirebaseFirestore.instance.collection('users').doc(otherUserId).get(),
                builder: (context, userSnap) {
                  if (!userSnap.hasData) return const SizedBox();
                  final userData = userSnap.data!;
                  final userName = userData['username'].toString();

                  if (searchQuery.isNotEmpty && !userName.toLowerCase().contains(searchQuery)) {
                    return const SizedBox();
                  }

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: InkWell(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => ChatScreen(receiverId: otherUserId, receiverEmail: userData['email'])),
                      ),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 15, offset: const Offset(0, 5))],
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor: Colors.indigoAccent.withOpacity(0.1),
                              child: Text(userName[0].toUpperCase(), style: const TextStyle(color: Colors.indigoAccent, fontWeight: FontWeight.bold, fontSize: 18)),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                userName, 
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            // --- ROW ALIGNED DOTS AND COUNT ---
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                StreamBuilder<QuerySnapshot>(
                                  stream: FirebaseFirestore.instance
                                      .collection('chats')
                                      .doc(chat.id)
                                      .collection('messages')
                                      .where('receiver', isEqualTo: currentUser.uid)
                                      .where('isSeen', isEqualTo: false)
                                      .snapshots(),
                                  builder: (context, unreadSnap) {
                                    if (!unreadSnap.hasData || unreadSnap.data!.docs.isEmpty) return const SizedBox();
                                    return Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(color: const Color(0xFF6366F1), borderRadius: BorderRadius.circular(12)),
                                      child: Text(
                                        unreadSnap.data!.docs.length.toString(),
                                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                      ),
                                    );
                                  },
                                ),
                                PopupMenuButton<String>(
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.more_vert, color: Colors.grey, size: 22),
                                  onSelected: (value) { if (value == 'delete') _deleteEntireChat(chat.id); },
                                  itemBuilder: (context) => [
                                    const PopupMenuItem(value: 'delete', child: Text("Delete", style: TextStyle(color: Colors.red))),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

void _showLogoutDialog(BuildContext context) {
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text("Logout", style: TextStyle(fontWeight: FontWeight.bold)),
      content: const Text("Are you sure you want to log out?"),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent.withOpacity(0.1), foregroundColor: Colors.redAccent, elevation: 0),
          onPressed: () async {
            await FirebaseAuth.instance.signOut();
            Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (context) => LoginScreen()), (route) => false);
          },
          child: const Text("Logout"),
        ),
      ],
    ),
  );
}

// Keep the _showLogoutDialog function below as per your current code...

// --- LOGOUT DIALOG REMAINS SAME ---
