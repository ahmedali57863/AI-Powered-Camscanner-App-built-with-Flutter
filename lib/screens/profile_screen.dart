// lib/screens/profile_screen.dart

import 'dart:convert'; // Required for Base64 magics
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:smartspend/screens/login_screen.dart'; 

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final User? user = FirebaseAuth.instance.currentUser;
  bool _isLoading = false;

  final Color bgColor = const Color(0xFF13151B);
  final Color accentColor = const Color(0xFF00D28A);
  final Color fieldColor = const Color(0xFF1C1E26);
  final Color textMuted = const Color(0xFF8B8D98);

  // The new Base64 text-based upload function
  Future<void> _pickAndSaveImageAsText() async {
    final ImagePicker picker = ImagePicker();
    
    // We aggressively compress it to keep the text string small!
    final XFile? image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 250, 
      maxHeight: 250,
      imageQuality: 50, 
    );

    if (image == null) return; 

    setState(() => _isLoading = true);
    final uid = user!.uid;

    try {
      // 1. Read the image file as raw bytes
      final bytes = await image.readAsBytes();
      
      // 2. Translate those bytes into a Base64 Text String
      final String base64Image = base64Encode(bytes);

      // 3. Save the text string directly into Firestore!
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'profileImageBase64': base64Image,
      }, SetOptions(merge: true)); // merge: true prevents deleting existing user data
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text("Profile picture updated!", style: TextStyle(color: Colors.black)),
            backgroundColor: accentColor,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Error saving image: $e"), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String displayName = user?.displayName ?? "SmartSpend User";
    String displayEmail = user?.email ?? "No Email found";
    String displayInitial = displayName.isNotEmpty ? displayName[0].toUpperCase() : "U";

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text("Your Profile", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      ),
      // We use a StreamBuilder so the picture updates the millisecond it saves to the database
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance.collection('users').doc(user!.uid).snapshots(),
        builder: (context, snapshot) {
          
          String? base64String;
          if (snapshot.hasData && snapshot.data!.exists) {
            var data = snapshot.data!.data() as Map<String, dynamic>?;
            base64String = data?['profileImageBase64'];
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(height: 20),
                  
                  GestureDetector(
                    onTap: _pickAndSaveImageAsText, 
                    child: Center(
                      child: Stack(
                        children: [
                          CircleAvatar(
                            radius: 70,
                            backgroundColor: accentColor,
                            foregroundColor: Colors.black,
                            // If we have a text string, decode it back into an image!
                            backgroundImage: base64String != null 
                                ? MemoryImage(base64Decode(base64String)) 
                                : null,
                            child: base64String == null 
                              ? Text(displayInitial, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 60)) 
                              : null,
                          ),
                          
                          if (_isLoading)
                            Positioned.fill(
                              child: Container(
                                decoration: BoxDecoration(color: Colors.black.withAlpha(120), shape: BoxShape.circle),
                                child: const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                              ),
                            ),
                            
                          if (!_isLoading)
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: const BoxDecoration(color: Color(0xFF00D28A), shape: BoxShape.circle),
                                child: const Icon(Icons.camera_alt, color: Colors.black, size: 20),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  
                  TextButton(
                    onPressed: _pickAndSaveImageAsText,
                    child: Text("Change Profile Photo", style: TextStyle(color: accentColor, fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 40),

                  const Align(alignment: Alignment.centerLeft, child: Text("PERSONAL INFORMATION", style: TextStyle(color: Color(0xFF8B8D98), fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1))),
                  const SizedBox(height: 10),
                  
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: fieldColor, borderRadius: BorderRadius.circular(12)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Display Name", style: TextStyle(color: textMuted, fontSize: 12)),
                        const SizedBox(height: 4),
                        Text(displayName, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: fieldColor, borderRadius: BorderRadius.circular(12)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Email Address", style: TextStyle(color: textMuted, fontSize: 12)),
                        const SizedBox(height: 4),
                        Text(displayEmail, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  
                  const SizedBox(height: 100), 

                  SizedBox(
                    width: double.infinity,
                    height: 55,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                        side: const BorderSide(color: Colors.red, width: 1.5),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                      ),
                      onPressed: () async {
                        await FirebaseAuth.instance.signOut();
                        if (context.mounted) {
                          Navigator.pushAndRemoveUntil(
                            context, 
                            MaterialPageRoute(builder: (context) => const LoginScreen()),
                            (route) => false 
                          );
                        }
                      },
                      icon: const Icon(Icons.logout, size: 20),
                      label: const Text("LOGOUT ACCOUNT", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          );
        }
      ),
    );
  }
}