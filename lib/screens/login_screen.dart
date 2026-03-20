import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'chat_list_screen.dart';

class LoginScreen extends StatefulWidget {
  @override
  _LoginScreenState createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final usernameController = TextEditingController();

  final _auth = FirebaseAuth.instance;
  bool isLoading = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  // --- LOGIC KEPT EXACTLY AS PROVIDED ---
  void login() async {
    if (emailController.text.isEmpty || passwordController.text.isEmpty) {
      showError("Enter email & password");
      return;
    }
    setState(() => isLoading = true);
    try {
      await _auth.signInWithEmailAndPassword(
        email: emailController.text.trim(),
        password: passwordController.text.trim(),
      );
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => ChatListScreen()),
      );
    } catch (e) {
      showError(e.toString());
    }
    setState(() => isLoading = false);
  }

  void register() async {
    if (emailController.text.isEmpty ||
        passwordController.text.isEmpty ||
        usernameController.text.isEmpty) {
      showError("Fill all fields");
      return;
    }
    setState(() => isLoading = true);
    try {
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: emailController.text.trim(),
        password: passwordController.text.trim(),
      );
      final user = userCredential.user;
      await FirebaseFirestore.instance.collection('users').doc(user!.uid).set({
        'email': emailController.text.trim(),
        'username': usernameController.text.trim(),
        'isOnline': true,
      });
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => ChatListScreen()),
      );
    } on FirebaseAuthException catch (e) {
      showError(e.message ?? "Auth error");
    }
    setState(() => isLoading = false);
  }

  void showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FD),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            children: [
              // Logo/Icon Section
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFF6366F1).withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.chat_bubble_rounded, 
                  size: 60, color: Color(0xFF6366F1)),
              ),
              const SizedBox(height: 24),
              const Text(
                "Welcome Back",
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                "Connect with your friends instantly",
                style: TextStyle(color: Colors.grey.shade600),
              ),
              const SizedBox(height: 40),
              
              // Modern Tab Bar
            Container(
  height: 50,
  padding: const EdgeInsets.all(4), // Adds a tiny gap between the edge and the sliding background
  decoration: BoxDecoration(
    color: Colors.grey.shade200,
    borderRadius: BorderRadius.circular(55),
  ),
  child: TabBar(
    controller: _tabController,
    // Fix 1: Removes the default bottom line (Material 3 default)
    dividerColor: Colors.transparent, 
    // Fix 2: Ensures the blue background fills the whole tab area
    indicatorSize: TabBarIndicatorSize.tab, 
    indicator: BoxDecoration(
      borderRadius: BorderRadius.circular(55),
      color: const Color(0xFF6366F1),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF6366F1).withOpacity(0.3),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    labelColor: Colors.white,
    unselectedLabelColor: Colors.black54,
    labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
    unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15),
    tabs: const [
      Tab(text: "Login"),
      Tab(text: "Register"),
    ],
  ),
),
              
              const SizedBox(height: 30),

              // Forms Section
              SizedBox(
                height: 350, // Fixed height for the tab views
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildLoginForm(),
                    _buildRegisterForm(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoginForm() {
    return Column(
      children: [
        const SizedBox(height: 16),
        _buildTextField(emailController, "Email", Icons.email_outlined, false),
        const SizedBox(height: 16),
        _buildTextField(passwordController, "Password", Icons.lock_outline, true),
        const SizedBox(height: 30),
        isLoading 
          ? const CircularProgressIndicator() 
          : _buildActionButton("Sign In", login),
      ],
    );
  }

  Widget _buildRegisterForm() {
    return Column(
      children: [
        const SizedBox(height: 16),
        _buildTextField(usernameController, "Username", Icons.person_outline, false),
        const SizedBox(height: 16),
        _buildTextField(emailController, "Email", Icons.email_outlined, false),
        const SizedBox(height: 16),
        _buildTextField(passwordController, "Password", Icons.lock_outline, true),
        const SizedBox(height: 30),
        isLoading 
          ? const CircularProgressIndicator() 
          : _buildActionButton("Create Account", register),
      ],
    );
  }

  Widget _buildTextField(TextEditingController controller, String label, IconData icon, bool isPassword) {
    return TextField(
      controller: controller,
      obscureText: isPassword,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: const Color(0xFF6366F1)),
        filled: true,
        fillColor: Colors.white,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: Colors.grey.shade200),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Color(0xFF6366F1), width: 2),
        ),
      ),
    );
  }

  Widget _buildActionButton(String title, VoidCallback onPressed) {
    return SizedBox(
      width: double.infinity,
      height: 55,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF6366F1),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          elevation: 0,
        ),
        child: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        ),
      ),
    );
  }
}