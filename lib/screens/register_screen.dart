// lib/screens/register_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart'; 
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:smartspend/models/user_profile.dart';
import 'package:smartspend/helpers/encryption.dart'; 
import 'package:smartspend/screens/main_navigation.dart'; 

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
 //objects.
  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;
  
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;
  bool _passwordsMatch = true;
  bool _termsAccepted = false;

  final Color bgColor = const Color(0xFF13151B);
  final Color accentColor = const Color(0xFF00D28A);
  final Color fieldColor = const Color(0xFF1C1E26);
  final Color textMuted = const Color(0xFF8B8D98);

  @override
  void dispose() {
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose(); 
  }

  void _checkPasswordsMatch() {
    setState(() {
      _passwordsMatch = (_passwordCtrl.text == _confirmPasswordCtrl.text);
    });
  }

  Future<void> _createAccount() async {
    setState(() {
      _errorMessage = null;
      
      if (_passwordCtrl.text.length < 6) {
        _errorMessage = "Password must be at least 6 characters long.";
        return;
      }
      if (_passwordCtrl.text != _confirmPasswordCtrl.text) {
        _passwordsMatch = false;
        return; 
      }
      if (!_termsAccepted) {
        _errorMessage = "You must agree to the Terms and Conditions.";
        return;
      }
    });

    if (_errorMessage != null || !_passwordsMatch || !_termsAccepted) return; 

    setState(() => _isLoading = true);

    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: _emailCtrl.text.trim(),
        password: _passwordCtrl.text,
      );
      
      final String fullName = "${_firstNameCtrl.text.trim()} ${_lastNameCtrl.text.trim()}".trim();
      await credential.user!.updateDisplayName(fullName);


      final String userUid = credential.user!.uid;

      String encryptedPhoneNumber = 'Not Provided';
      if (_phoneCtrl.text.trim().isNotEmpty) {
        encryptedPhoneNumber = SimpleEncryption.encryptDecrypt(_phoneCtrl.text.trim());
      }

      final newUserProfile = UserModel(
        firstName: _firstNameCtrl.text.trim(),
        lastName: _lastNameCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        encryptedPhone: encryptedPhoneNumber, 
      );

      await _db.collection('users').doc(userUid).set(newUserProfile.toMap());

      if (mounted) {
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const MainNavigation()));
      }

    } on FirebaseAuthException catch (e) {
      if (e.code == 'weak-password') {
        setState(() => _errorMessage = "This password is too weak.");
      } else if (e.code == 'email-already-in-use') {
        setState(() => _errorMessage = "This account already exists. Please log in.");
      } else {
        setState(() => _errorMessage = "Firebase Error: ${e.message}");
      }
    } catch (e) {
      setState(() => _errorMessage = "Error creating account: $e");
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showLegalDialog(String title, String content) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: bgColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          content: SingleChildScrollView(
            child: Text(
              content,
              style: TextStyle(color: textMuted, height: 1.5),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text("Close", style: TextStyle(color: accentColor, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: accentColor, borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.receipt_long, color: Colors.black, size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Text("SmartSpend", style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                ],
              ),
              const SizedBox(height: 50),

              const Text("Create your", style: TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w900, height: 1.1, letterSpacing: -1)),
              RichText(text: TextSpan(children: [TextSpan(text: "free account.", style: TextStyle(color: accentColor, fontSize: 40, fontWeight: FontWeight.w900, height: 1.1, letterSpacing: -1))])),
              const SizedBox(height: 10),
              Text("Join thousands tracking smarter with AI.", style: TextStyle(color: textMuted, fontSize: 16)),
              
              const SizedBox(height: 40),

              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text("FIRST NAME", style: TextStyle(color: textMuted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1)),
                  const SizedBox(height: 8),
                  TextField(controller: _firstNameCtrl, style: const TextStyle(color: Colors.white), decoration: InputDecoration(filled: true, fillColor: fieldColor, prefixIcon: const Icon(Icons.person_outline, color: Color(0xFF9C27B0), size: 20), hintText: "John", hintStyle: TextStyle(color: textMuted), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none))),
                ])),
                const SizedBox(width: 15),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text("LAST NAME", style: TextStyle(color: textMuted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1)),
                  const SizedBox(height: 8),
                  TextField(controller: _lastNameCtrl, style: const TextStyle(color: Colors.white), decoration: InputDecoration(filled: true, fillColor: fieldColor, prefixIcon: const Icon(Icons.person_outline, color: Color(0xFF9C27B0), size: 20), hintText: "Michael", hintStyle: TextStyle(color: textMuted), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none))),
                ])),
              ]),
              const SizedBox(height: 20),

              Text("EMAIL ADDRESS", style: TextStyle(color: textMuted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1)),
              const SizedBox(height: 8),
              TextField(controller: _emailCtrl, style: const TextStyle(color: Colors.white), decoration: InputDecoration(filled: true, fillColor: fieldColor, prefixIcon: Icon(Icons.email_outlined, color: textMuted, size: 20), hintText: "abc@example.com", hintStyle: TextStyle(color: textMuted), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none))),
              const SizedBox(height: 20),

              Text("PHONE (OPTIONAL)", style: TextStyle(color: textMuted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1)),
              const SizedBox(height: 8),
              TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, style: const TextStyle(color: Colors.white), decoration: InputDecoration(filled: true, fillColor: fieldColor, prefixIcon: const Padding(padding: EdgeInsets.all(12.0), child: Text("🇵🇰", style: TextStyle(fontSize: 22))), hintText: "03xxxxxxxxx", hintStyle: TextStyle(color: textMuted), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none))),
              const SizedBox(height: 20),

              Text("PASSWORD", style: TextStyle(color: textMuted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1)),
              const SizedBox(height: 8),
              TextField(controller: _passwordCtrl, obscureText: _obscurePassword, style: const TextStyle(color: Colors.white), decoration: InputDecoration(filled: true, fillColor: fieldColor, prefixIcon: const Icon(Icons.lock_outline, color: Colors.amber, size: 20), suffixIcon: IconButton(icon: Icon(_obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: textMuted, size: 20), onPressed: () => setState(() => _obscurePassword = !_obscurePassword)), hintText: "••••••", hintStyle: TextStyle(color: textMuted), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none))),
              const SizedBox(height: 20),
              
              Text("CONFIRM PASSWORD", style: TextStyle(color: textMuted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1)),
              const SizedBox(height: 8),
              TextField(
                controller: _confirmPasswordCtrl, 
                obscureText: true, 
                style: const TextStyle(color: Colors.white), 
                onChanged: (v) => _checkPasswordsMatch(), 
                decoration: InputDecoration(
                  filled: true, 
                  fillColor: fieldColor, 
                  prefixIcon: const Icon(Icons.lock_outline, color: Colors.red, size: 20), 
                  suffixIcon: const Icon(Icons.visibility_off_outlined, color: Colors.grey, size: 20), 
                  hintText: "••••••", 
                  hintStyle: TextStyle(color: textMuted), 
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: _passwordsMatch ? BorderSide.none : const BorderSide(color: Colors.red, width: 2)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: _passwordsMatch ? BorderSide(color: accentColor) : const BorderSide(color: Colors.red, width: 2)),
                )
              ),
              
              if (!_passwordsMatch) 
                const Padding(
                  padding: EdgeInsets.only(top: 8.0),
                  child: Row(children: [Icon(Icons.warning_amber_rounded, color: Colors.red, size: 14), SizedBox(width: 4), Text("Passwords do not match", style: TextStyle(color: Colors.red, fontSize: 11))]),
                ),
              const SizedBox(height: 10),

              if (_errorMessage != null)
                Padding(padding: const EdgeInsets.symmetric(vertical: 10.0), child: Container(padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: Colors.red.withAlpha(25), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.red)), child: Row(children: [const Icon(Icons.error_outline, color: Colors.red), const SizedBox(width: 10), Expanded(child: Text(_errorMessage!, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)))]))),
              
              // CLICKABLE CHECKBOX ROW ---
              Row(
                children: [
                  Checkbox(
                    value: _termsAccepted, 
                    onChanged: (v) => setState(() => _termsAccepted = v!), 
                    activeColor: accentColor, 
                    checkColor: Colors.black, 
                    side: const BorderSide(color: Colors.grey)
                  ),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: TextStyle(color: textMuted, fontSize: 13), 
                        children: [
                          const TextSpan(text: "I agree to the "), 
                          TextSpan(
                            text: "Terms of Service", 
                            style: TextStyle(color: accentColor, fontWeight: FontWeight.bold),
                            recognizer: TapGestureRecognizer()..onTap = () {
                              _showLegalDialog(
                                "Terms of Service", 
                                "1. You agree to use SmartSpend responsibly.\n2. Do not attempt to reverse-engineer the app.\n3. We reserve the right to suspend accounts violating these terms."
                              );
                            },
                          ), 
                          const TextSpan(text: " and "), 
                          TextSpan(
                            text: "Privacy Policy", 
                            style: TextStyle(color: accentColor, fontWeight: FontWeight.bold),
                            recognizer: TapGestureRecognizer()..onTap = () {
                              _showLegalDialog(
                                "Privacy Policy", 
                                "1. We collect your email and name for authentication.\n2. Receipts are stored securely in Google Firebase.\n3. Receipt images are processed using ML Kit and Gemini AI for data extraction.\n4. We do not sell your personal data."
                              );
                            },
                          )
                        ]
                      )
                    )
                  ),
                ],
              ),
              const SizedBox(height: 20),

              Container(
                width: double.infinity,
                height: 55,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(15), boxShadow: [BoxShadow(color: accentColor.withAlpha(76), blurRadius: 20, offset: const Offset(0, 8))]),
                child: _isLoading 
                  ? Center(child: CircularProgressIndicator(color: accentColor))
                  : ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: accentColor, foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))),
                    onPressed: _createAccount,
                    child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text("Create Account", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)), SizedBox(width: 8), Icon(Icons.arrow_right_alt, size: 24)]),
                  ),
              ),
              
              // Back to Login Button
              Center(
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text("Already have an account? Log in", style: TextStyle(color: textMuted, fontSize: 14)),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}