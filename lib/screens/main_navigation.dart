import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; 
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:pdf/pdf.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:smartspend/models/receipt.dart';
import 'package:smartspend/screens/login_screen.dart';
import 'package:smartspend/screens/profile_screen.dart';

const String geminiApiKey = '';

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});
  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _currentIndex = 0;
  final List<File> _scannedPages = [];
  final ImagePicker _picker = ImagePicker();

  bool _isPickerActive = false; 
  bool _isScanning = false;
  bool _isParsingAI = false;
  Receipt? _lastSavedReceipt;
  String? _errorMessage;
  String _userName = "Friend";

  final Color bgColor = const Color(0xFF13151B);
  final Color accentColor = const Color(0xFF00D28A);
  final Color cardColor = const Color(0xFF1C1E26);
  final Color textMuted = const Color(0xFF8B8D98);

  @override
  void initState() {
    super.initState();
    _fetchUserName();
  }


  Future<void> _fetchUserName() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      if (doc.exists && mounted) {
        setState(() {
          _userName = doc.data()?['firstName'] ?? "Friend";
        });
      }
    }
  }


  String _getGreeting() {
    var hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  String _getFormattedDate() {
    final now = DateTime.now();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    const weekdays = [
      'Monday', 'Tuesday', 'Wednesday', 'Thursday', 
      'Friday', 'Saturday', 'Sunday',
    ];
    return "${weekdays[now.weekday - 1]}, ${months[now.month - 1]} ${now.day}, ${now.year}";
  }

  Future<void> _pickAndCropImage(ImageSource source) async {
    if (_isPickerActive) return;

    try {
      setState(() => _isPickerActive = true);

      final pickedFile = await _picker.pickImage(source: source);
      
      if (pickedFile != null) {
        final croppedFile = await ImageCropper().cropImage(
          sourcePath: pickedFile.path,
          uiSettings: [
            AndroidUiSettings(
              toolbarTitle: 'Crop Document',
              toolbarColor: bgColor,
              toolbarWidgetColor: accentColor,
              initAspectRatio: CropAspectRatioPreset.original,
              lockAspectRatio: false,
            ),
          ],
        );

        if (croppedFile != null) {
          setState(() {
            _scannedPages.add(File(croppedFile.path));
            _lastSavedReceipt = null;
            _errorMessage = null;
          });
        }
      }
    } on PlatformException catch (e) {
      if (e.code == 'already_active') {
        debugPrint("Image picker was already active, ignoring.");
      } else {
        debugPrint("Image picker error: $e");
      }
    } catch (e) {
      debugPrint("General error: $e");
    } finally {
      if (mounted) {
        setState(() => _isPickerActive = false);
      }
    }
  }

  Future<void> _processMultiPageDocument() async {
    setState(() => _isScanning = true);
    try {
      String fullCombinedText = "";
      for (var file in _scannedPages) {
        final inputImage = InputImage.fromFile(file);
        final textRecognizer = TextRecognizer(
          script: TextRecognitionScript.latin,
        );
        final recognizedText = await textRecognizer.processImage(inputImage);
        fullCombinedText += "${recognizedText.text}\n";
        textRecognizer.close();
      }

      if (fullCombinedText.trim().isNotEmpty) {
        await _parseReceiptWithGemini(fullCombinedText);
      } else {
        setState(
          () => _errorMessage = "No text could be found in these images.",
        );
      }
    } catch (e) {
      setState(() => _errorMessage = "ML Kit Error: $e");
    } finally {
      setState(() => _isScanning = false);
    }
  }

  Future<void> _parseReceiptWithGemini(String rawText) async {
    setState(() => _isParsingAI = true);
    try {
      final model = GenerativeModel(
        model: 'gemini-2.5-flash',
        apiKey: geminiApiKey,
      );
      final prompt =
          '''
      You are a precise financial data extractor. Analyze the following multi-page receipt text and extract EVERY individual item purchased, along with the total summary.
      Return ONLY a valid JSON object. Do not include markdown formatting or extra text.
      
      Required JSON format:
      {
        "merchant": "Name of the store",
        "amount": 0.00,
        "date": "YYYY-MM-DD",
        "category": "Groceries",
        "items": [
          {"name": "Item 1", "price": 0.00},
          {"name": "Item 2", "price": 0.00}
        ]
      }
      Receipt Text:
      $rawText
      ''';

      final response = await model.generateContent([Content.text(prompt)]);
      String cleanJson = response.text!
          .replaceAll('```json', '')
          .replaceAll('```', '')
          .trim();
      final Map<String, dynamic> data = jsonDecode(cleanJson);

      List<ReceiptItem> parsedItems = [];
      if (data['items'] != null) {
        for (var item in data['items']) {
          parsedItems.add(
            ReceiptItem(
              name: item['name']?.toString() ?? 'Unknown Item',
              price: double.tryParse(item['price']?.toString() ?? '0') ?? 0.0,
            ),
          );
        }
      }

      final newReceipt = Receipt(
        merchantName: data['merchant']?.toString() ?? 'Unknown',
        amount: double.tryParse(data['amount']?.toString() ?? '0') ?? 0.0,
        date:
            DateTime.tryParse(data['date']?.toString() ?? '') ?? DateTime.now(),
        category: data['category']?.toString() ?? 'Other',
        items: parsedItems,
        imagePaths: _scannedPages.map<String>((file) => file.path).toList(),
      );

      final String uid = FirebaseAuth.instance.currentUser!.uid;
      DocumentReference docRef = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('receipts')
          .add(newReceipt.toMap());

      newReceipt.id = docRef.id;

      setState(() {
        _lastSavedReceipt = newReceipt;
      });
    } catch (e) {
      setState(() => _errorMessage = "Error: $e");
    } finally {
      setState(() => _isParsingAI = false);
    }
  }

  void _resetScanner() {
    setState(() {
      _scannedPages.clear();
      _lastSavedReceipt = null;
      _errorMessage = null;
    });
  }

  Future<void> _exportToPDF(Receipt receipt) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context context) {
          return pw.Padding(
            padding: const pw.EdgeInsets.all(20),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  "SmartSpend Digitized Document",
                  style: pw.TextStyle(fontSize: 12, color: PdfColors.grey),
                ),
                pw.SizedBox(height: 20),
                pw.Text(
                  receipt.merchantName.toUpperCase(),
                  style: pw.TextStyle(
                    fontSize: 28,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  "Date: ${receipt.date.toLocal().toString().split(' ')[0]}",
                ),
                pw.Text("Category: ${receipt.category}"),
                pw.SizedBox(height: 30),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      "ITEM",
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                    pw.Text(
                      "PRICE",
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                  ],
                ),
                pw.Divider(thickness: 2),
                ...receipt.items.map(
                  (item) => pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 8),
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          item.name,
                          style: const pw.TextStyle(fontSize: 14),
                        ),
                        pw.Text(
                          "Rs ${item.price.toStringAsFixed(0)}",
                          style: const pw.TextStyle(fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
                pw.Divider(thickness: 2),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      "TOTAL",
                      style: pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      "Rs ${receipt.amount.toStringAsFixed(0)}",
                      style: pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );

    for (String path in receipt.imagePaths) {
      final file = File(path);
      if (file.existsSync()) {
        final imageBytes = await file.readAsBytes();
        final pdfImage = pw.MemoryImage(imageBytes);
        pdf.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            build: (pw.Context context) {
              return pw.Center(child: pw.Image(pdfImage));
            },
          ),
        );
      }
    }

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: '${receipt.merchantName.replaceAll(' ', '_')}_Document.pdf',
    );
  }

  void _showPickerOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            const Padding(
              padding: EdgeInsets.all(16.0),
              child: Text(
                "Add a Document Page",
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
            ListTile(
              leading: Icon(Icons.photo_library, color: accentColor),
              title: const Text(
                'Choose from Gallery',
                style: TextStyle(color: Colors.white),
              ),
              onTap: () {
                Navigator.of(context).pop();
                _pickAndCropImage(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: Icon(Icons.camera_alt, color: accentColor),
              title: const Text(
                'Take a Photo',
                style: TextStyle(color: Colors.white),
              ),
              onTap: () {
                Navigator.of(context).pop();
                _pickAndCropImage(ImageSource.camera);
              },
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeScreen() {
    final String uid = FirebaseAuth.instance.currentUser!.uid;
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('receipts')
          .orderBy('date', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: accentColor));
        }

        final docs = snapshot.data?.docs ?? [];

        // --- DYNAMIC LOGIC CALCULATIONS ---
        double currentMonthSpend = 0;
        double latestReceiptAmount = 0;
        final currentMonth = DateTime.now().month;
        final currentYear = DateTime.now().year;

        for (var i = 0; i < docs.length; i++) {
          final data = docs[i].data() as Map<String, dynamic>;
          final amount = (data['amount'] ?? 0.0).toDouble();
          final dateStr = data['date'];

          if (i == 0) {
            latestReceiptAmount = amount;   
          }

          if (dateStr != null) {
            final date = DateTime.tryParse(dateStr);
            if (date != null &&
                date.month == currentMonth &&
                date.year == currentYear) {
              currentMonthSpend += amount;
            }
          }
        }
        

        return SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24.0,
                    vertical: 20.0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // --- HEADER ---
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    "${_getGreeting()} ",
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                  const Text(
                                    "👋",
                                    style: TextStyle(fontSize: 24),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _getFormattedDate(),
                                style: TextStyle(
                                  color: textMuted,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                          StreamBuilder<DocumentSnapshot>(
                            stream: FirebaseFirestore.instance
                                .collection('users')
                                .doc(FirebaseAuth.instance.currentUser!.uid)
                                .snapshots(),
                            builder: (context, snapshot) {
                              String? base64String;
                              if (snapshot.hasData && snapshot.data!.exists) {
                                var data = snapshot.data!.data()
                                    as Map<String, dynamic>?;
                                base64String = data?['profileImageBase64'];
                              }

                              return GestureDetector(
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) =>
                                          const ProfileScreen(),
                                    ),
                                  );
                                },
                                child: CircleAvatar(
                                  backgroundColor: accentColor,
                                  radius: 22,
                                  backgroundImage: base64String != null
                                      ? MemoryImage(base64Decode(base64String))
                                      : null,
                                  child: base64String == null
                                      ? Text(
                                          _userName.isNotEmpty
                                              ? _userName[0].toUpperCase()
                                              : "U",
                                          style: const TextStyle(
                                            color: Colors.black,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 18,
                                          ),
                                        )
                                      : null,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 30),

                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF004D36), Color(0xFF13151B)],
                          ),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: accentColor.withAlpha(50),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: accentColor.withAlpha(20),
                              blurRadius: 20,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              "THIS MONTH'S SPEND",
                              style: TextStyle(
                                color: Color(0xFF00D28A),
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  "Rs ",
                                  style: TextStyle(
                                    color: accentColor,
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                
                                Text(
                                  currentMonthSpend.toStringAsFixed(0),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 48,
                                    fontWeight: FontWeight.w900,
                                    height: 1.0,
                                    letterSpacing: -1,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 25),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      "Latest Receipt",
                                      style: TextStyle(
                                        color: Colors.grey,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      "Rs ${latestReceiptAmount.toStringAsFixed(0)}",
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                                Container(
                                  width: 1,
                                  height: 30,
                                  color: Colors.white24,
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      "Total Receipts",
                                      style: TextStyle(
                                        color: Colors.grey,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      "${docs.length}",
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 35),

                      // --- QUICK ACTIONS ---
                      const Text(
                        "QUICK ACTIONS",
                        style: TextStyle(
                          color: Colors.grey,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 15),
                      Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () =>
                                  _pickAndCropImage(ImageSource.camera),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 15,
                                ),
                                decoration: BoxDecoration(
                                  color: accentColor.withAlpha(20),
                                  border: Border.all(color: accentColor),
                                  borderRadius: BorderRadius.circular(15),
                                ),
                                child: Column(
                                  children: [
                                    Icon(
                                      Icons.camera_alt,
                                      color: accentColor,
                                      size: 28,
                                    ),
                                    const SizedBox(height: 8),
                                    const Text(
                                      "Scan Receipt",
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 15),
                          Expanded(
                            child: GestureDetector(
                              onTap: () =>
                                  _pickAndCropImage(ImageSource.gallery),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 15,
                                ),
                                decoration: BoxDecoration(
                                  color: cardColor,
                                  borderRadius: BorderRadius.circular(15),
                                ),
                                child: Column(
                                  children: [
                                    const Icon(
                                      Icons.photo_library,
                                      color: Colors.grey,
                                      size: 28,
                                    ),
                                    const SizedBox(height: 8),
                                    const Text(
                                      "Upload Image",
                                      style: TextStyle(
                                        color: Colors.grey,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 35),

                      const Text(
                        "RECENT SCANS",
                        style: TextStyle(
                          color: Colors.grey,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
              ),

              // --- RECENT RECEIPTS LIST ---
              if (docs.isEmpty)
                SliverToBoxAdapter(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(40.0),
                      child: Text(
                        "No receipts yet. Tap 'Scan' to start!",
                        style: TextStyle(color: textMuted),
                      ),
                    ),
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final receiptMap =
                        docs[index].data() as Map<String, dynamic>;
                    final receipt = Receipt.fromMap(receiptMap, docs[index].id);

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24.0,
                        vertical: 6.0,
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Theme(
                          data: Theme.of(
                            context,
                          ).copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            iconColor: accentColor,
                            collapsedIconColor: Colors.grey,
                            leading: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: accentColor.withAlpha(20),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.receipt_long,
                                color: accentColor,
                              ),
                            ),
                            title: Text(
                              receipt.merchantName,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: Colors.white,
                              ),
                            ),
                            subtitle: Text(
                              receipt.date.toLocal().toString().split(' ')[0],
                              style: TextStyle(color: textMuted, fontSize: 12),
                            ),
                            trailing: Text(
                              "Rs ${receipt.amount.toStringAsFixed(0)}",
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: accentColor,
                              ),
                            ),
                            children: [
                              ...receipt.items.map(
                                (item) => Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16.0,
                                    vertical: 4.0,
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        item.name,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                        ),
                                      ),
                                      Text(
                                        "Rs ${item.price.toStringAsFixed(0)}",
                                        style: const TextStyle(
                                          color: Colors.white70,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(16.0),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.edit,
                                        color: Colors.grey,
                                        size: 20,
                                      ),
                                      onPressed: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (context) =>
                                              EditReceiptScreen(
                                            receipt: receipt,
                                          ),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.picture_as_pdf,
                                        color: Colors.grey,
                                        size: 20,
                                      ),
                                      onPressed: () => _exportToPDF(receipt),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        color: Colors.redAccent,
                                        size: 20,
                                      ),
                                      onPressed: () => FirebaseFirestore
                                          .instance
                                          .collection('users')
                                          .doc(
                                            FirebaseAuth
                                                .instance
                                                .currentUser!
                                                .uid,
                                          )
                                          .collection('receipts')
                                          .doc(receipt.id)
                                          .delete(),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }, childCount: docs.length),
                ),

              const SliverToBoxAdapter(
                child: SizedBox(height: 100),
              ), // Bottom padding for nav bar
            ],
          ),
        );
      },
    );
  }

  Widget _buildAnalyticsScreen() {
    final String uid = FirebaseAuth.instance.currentUser!.uid;
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('receipts')
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return Center(child: CircularProgressIndicator(color: accentColor));
        }
        if (snapshot.data!.docs.isEmpty) {
          return SafeArea(
            child: Center(
              child: Text(
                "No cloud data to analyze yet.",
                style: TextStyle(color: textMuted),
              ),
            ),
          );
        }

        //starting analaytics nowwx,fed up.
        double totalSpend = 0;
        Map<String, double> categoryTotals = {};

        for (var doc in snapshot.data!.docs) {
          final receipt = Receipt.fromMap(
            doc.data() as Map<String, dynamic>,
            doc.id,
          );
          totalSpend += receipt.amount;
          categoryTotals[receipt.category] =
              (categoryTotals[receipt.category] ?? 0) + receipt.amount;
        }

        final sectionColors = [
          const Color(0xFF00D28A), 
          const Color(0xFF2E3192), 
          const Color(0xFF9C27B0), 
          const Color(0xFFFFC107), 
          const Color(0xFFFF5252),
          Colors.orange,
          Colors.teal,
        ];

        int colorIndex = 0;
        List<PieChartSectionData> pieSections = [];
        List<Widget> legendItems = [];

        categoryTotals.forEach((category, amount) {
          final color = sectionColors[colorIndex % sectionColors.length];
          final percentage = (amount / totalSpend) * 100;

          pieSections.add(
            PieChartSectionData(
              color: color,
              value: amount,
              title: '${percentage.toStringAsFixed(1)}%',
              radius: 65,
              titleStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          );

          legendItems.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 15.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(width: 15),
                      Text(
                        category,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    "Rs ${amount.toStringAsFixed(0)}",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          );
          colorIndex++;
        });

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Analytics",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  "Your spending breakdown.",
                  style: TextStyle(color: textMuted, fontSize: 14),
                ),
                const SizedBox(height: 40),

                // --- PIE CHART ---
                SizedBox(
                  height: 250,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      PieChart(
                        PieChartData(
                          sectionsSpace: 4,
                          centerSpaceRadius: 60,
                          sections: pieSections,
                          borderData: FlBorderData(show: false),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "Total",
                            style: TextStyle(color: textMuted, fontSize: 12),
                          ),
                          Text(
                            "Rs ${totalSpend.toStringAsFixed(0)}",
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 40),
                const Text(
                  "CATEGORIES",
                  style: TextStyle(
                    color: Colors.grey,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 20),

                // --- LEGEND ---
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: accentColor.withAlpha(30)),
                    ),
                    child: ListView(children: legendItems),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      body: _scannedPages.isNotEmpty
          ? Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      height: 250,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: _scannedPages.length,
                        itemBuilder: (context, index) {
                          return Padding(
                            padding: const EdgeInsets.all(10.0),
                            child: Container(
                              width: 180,
                              decoration: BoxDecoration(
                                border: Border.all(color: accentColor),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.file(
                                  _scannedPages[index],
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "${_scannedPages.length} Page(s) Ready",
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: accentColor,
                      ),
                    ),
                    const SizedBox(height: 20),

                    if (_isScanning)
                      Column(
                        children: [
                          CircularProgressIndicator(color: accentColor),
                          const SizedBox(height: 10),
                          Text(
                            "Extracting multi-page text...",
                            style: TextStyle(color: textMuted),
                          ),
                        ],
                      )
                    else if (_isParsingAI)
                      Column(
                        children: [
                          CircularProgressIndicator(color: accentColor),
                          const SizedBox(height: 10),
                          Text(
                            "Uploading to Firebase...",
                            style: TextStyle(color: textMuted),
                          ),
                        ],
                      )
                    else if (_errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20.0),
                        child: Container(
                          padding: const EdgeInsets.all(15),
                          decoration: BoxDecoration(
                            color: Colors.red.withAlpha(25),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.red),
                          ),
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(
                              color: Colors.red,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    else if (_lastSavedReceipt != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20.0),
                        child: Container(
                          decoration: BoxDecoration(
                            color: cardColor,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: accentColor.withAlpha(50),
                            ),
                          ),
                          padding: const EdgeInsets.all(24.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Center(
                                child: Chip(
                                  avatar: const Icon(
                                    Icons.cloud_done,
                                    color: Colors.black,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    "Synced to Cloud",
                                    style: TextStyle(
                                      color: Colors.black,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  backgroundColor: accentColor,
                                ),
                              ),
                              const SizedBox(height: 20),
                              Text(
                                _lastSavedReceipt!.merchantName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                "${_lastSavedReceipt!.date.toLocal().toString().split(' ')[0]}  •  ${_lastSavedReceipt!.category}",
                                style: TextStyle(color: textMuted),
                              ),
                              const Divider(
                                height: 30,
                                thickness: 1,
                                color: Colors.white24,
                              ),
                              ..._lastSavedReceipt!.items.map(
                                (item) => Padding(
                                  padding: const EdgeInsets.only(bottom: 8.0),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          item.name,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 16,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        "Rs ${item.price.toStringAsFixed(0)}",
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const Divider(
                                height: 30,
                                thickness: 1,
                                color: Colors.white24,
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    "TOTAL",
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    "Rs ${_lastSavedReceipt!.amount.toStringAsFixed(0)}",
                                    style: TextStyle(
                                      fontSize: 22,
                                      color: accentColor,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 30),
                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: accentColor,
                                    foregroundColor: Colors.black,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(15),
                                    ),
                                  ),
                                  onPressed: _resetScanner,
                                  child: const Text(
                                    "Done",
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20.0),
                        child: Column(
                          children: [
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: OutlinedButton.icon(
                                onPressed: _showPickerOptions,
                                icon: Icon(
                                  Icons.add_photo_alternate,
                                  color: accentColor,
                                ),
                                label: Text(
                                  "Add Another Page",
                                  style: TextStyle(
                                    color: accentColor,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(
                                    color: accentColor,
                                    width: 2,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 15),
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: ElevatedButton.icon(
                                onPressed: _processMultiPageDocument,
                                icon: const Icon(Icons.cloud_upload),
                                label: const Text(
                                  "Analyze & Upload",
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: accentColor,
                                  foregroundColor: Colors.black,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 80),
                  ],
                ),
              ),
            )
          : (_currentIndex == 0 ? _buildHomeScreen() : _buildAnalyticsScreen()),

      // Custom Dark Mode Bottom Navigation Bar
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: cardColor,
          border: Border(
            top: BorderSide(color: Colors.white.withAlpha(10), width: 1),
          ),
        ),
        child: BottomNavigationBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          type: BottomNavigationBarType.fixed,
          currentIndex: _currentIndex,
          selectedItemColor: accentColor,
          unselectedItemColor: textMuted,
          onTap: (index) {
            if (index == 2) {
              // Logout button tapped
              FirebaseAuth.instance.signOut().then((_) {
                if (mounted) {
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const LoginScreen(),
                    ),
                  );
                }
              });
            } else {
              setState(() {
                _currentIndex = index;
                _scannedPages.clear(); // Reset scanner if tab changes
              });
            }
          },
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_filled),
              label: "Home",
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.insert_chart_outlined),
              label: "Analytics",
            ),
            BottomNavigationBarItem(icon: Icon(Icons.logout), label: "Logout"),
          ],
        ),
      ),
    );
  }
}

// --- EDIT RECEIPT SCREEN (Updated for Dark Mode) ---
class EditReceiptScreen extends StatefulWidget {
  final Receipt receipt;
  const EditReceiptScreen({super.key, required this.receipt});
  @override
  State<EditReceiptScreen> createState() => _EditReceiptScreenState();
}

class _EditReceiptScreenState extends State<EditReceiptScreen> {
  late TextEditingController _merchantCtrl;
  late TextEditingController _amountCtrl;
  late TextEditingController _categoryCtrl;
  late List<TextEditingController> _itemNameCtrls;
  late List<TextEditingController> _itemPriceCtrls;

  final Color bgColor = const Color(0xFF13151B);
  final Color accentColor = const Color(0xFF00D28A);
  final Color fieldColor = const Color(0xFF1C1E26);

  @override
  void initState() {
    super.initState();
    _merchantCtrl = TextEditingController(text: widget.receipt.merchantName);
    _amountCtrl = TextEditingController(text: widget.receipt.amount.toString());
    _categoryCtrl = TextEditingController(text: widget.receipt.category);
    _itemNameCtrls = widget.receipt.items
        .map((i) => TextEditingController(text: i.name))
        .toList();
    _itemPriceCtrls = widget.receipt.items
        .map((i) => TextEditingController(text: i.price.toString()))
        .toList();
  }

  @override
  void dispose() {
    _merchantCtrl.dispose();
    _amountCtrl.dispose();
    _categoryCtrl.dispose();
    for (var c in _itemNameCtrls) {
      c.dispose();
    }
    for (var c in _itemPriceCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  void _saveChanges() async {
    widget.receipt.merchantName = _merchantCtrl.text;
    widget.receipt.amount =
        double.tryParse(_amountCtrl.text) ?? widget.receipt.amount;
    widget.receipt.category = _categoryCtrl.text;
    for (int i = 0; i < widget.receipt.items.length; i++) {
      widget.receipt.items[i].name = _itemNameCtrls[i].text;
      widget.receipt.items[i].price =
          double.tryParse(_itemPriceCtrls[i].text) ??
          widget.receipt.items[i].price;
    }

    if (widget.receipt.id != null) {
      final String uid = FirebaseAuth.instance.currentUser!.uid;
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('receipts')
          .doc(widget.receipt.id)
          .update(widget.receipt.toMap());
    }
    if (mounted) Navigator.pop(context);
  }

  InputDecoration _darkInputDeco(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.grey),
      filled: true,
      fillColor: fieldColor,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: accentColor),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: const Text(
          "Edit Document",
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.check, color: accentColor, size: 30),
            onPressed: _saveChanges,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Document Summary",
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Colors.grey,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 15),
            TextField(
              controller: _merchantCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: _darkInputDeco("Merchant Name"),
            ),
            const SizedBox(height: 15),
            TextField(
              controller: _categoryCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: _darkInputDeco("Category"),
            ),
            const SizedBox(height: 15),
            TextField(
              controller: _amountCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: _darkInputDeco("Total Amount"),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 40),
            const Text(
              "Line Items",
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Colors.grey,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 15),
            ...List.generate(widget.receipt.items.length, (index) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 15.0),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _itemNameCtrls[index],
                        style: const TextStyle(color: Colors.white),
                        decoration: _darkInputDeco("Item Name"),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 1,
                      child: TextField(
                        controller: _itemPriceCtrls[index],
                        style: const TextStyle(color: Colors.white),
                        decoration: _darkInputDeco("Price"),
                        keyboardType: TextInputType.number,
                      ),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 40),
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accentColor,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                onPressed: _saveChanges,
                child: const Text(
                  "Sync Changes",
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}