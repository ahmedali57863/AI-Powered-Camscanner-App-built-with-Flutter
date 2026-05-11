// lib/helpers/encryption.dart
//Its and XOR based encryption method, and yea it works both ways . It's not the most secure method, but it adds a
// layer of obfuscation to the data stored in Firestore. You can use it to encrypt sensitive fields before saving 
//and decrypt them when retrieving.


class SimpleEncryption {
  static String encryptDecrypt(String input) {
    const String key = 'SmartSpendKey_1'; 
    List<int> inputBytes = input.codeUnits;
    List<int> keyBytes = key.codeUnits;
    List<int> resultBytes = [];

    for (int i = 0; i < inputBytes.length; i++) {
      resultBytes.add(inputBytes[i] ^ keyBytes[i % keyBytes.length]);
    }
    return String.fromCharCodes(resultBytes);
  }
}