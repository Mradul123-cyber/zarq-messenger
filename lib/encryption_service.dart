import 'package:encrypt/encrypt.dart';
import 'dart:convert'; // Required for base64Encode/base64Decode

class EncryptionService {
  static final _key = Key.fromUtf8('my32lengthsupersecretsecretkey!!');

  // Helper to get a new Encrypter instance with the correct AES mode and padding
  static Encrypter _getEncrypter() {
    return Encrypter(AES(_key, mode: AESMode.cbc, padding: 'PKCS7'));
  }

  static String encrypt(String plainText) {
    final encrypter = _getEncrypter(); // Get a fresh encrypter instance
    final iv = IV.fromSecureRandom(16); // Generate a new, random IV for EACH encryption

    final encrypted = encrypter.encrypt(plainText, iv: iv);
    final combinedBytes = iv.bytes + encrypted.bytes; // Prepend IV to ciphertext
    return base64Encode(combinedBytes);
  }

  static String decrypt(String encryptedTextBase64) {
    try {
      final encrypter = _getEncrypter(); // Get a fresh decrypter instance
      final combinedBytes = base64Decode(encryptedTextBase64);

      if (combinedBytes.length < 16) {
        throw FormatException('Encrypted text is too short to contain IV and ciphertext.');
      }

      final ivBytes = combinedBytes.sublist(0, 16);
      final cipherTextBytes = combinedBytes.sublist(16);

      final iv = IV(ivBytes); // Recreate IV object from extracted bytes
      final encrypted = Encrypted(cipherTextBytes); // Create Encrypted object from ciphertext bytes

      final decrypted = encrypter.decrypt(encrypted, iv: iv); // Decrypt using extracted IV
      return decrypted;
    } catch (e) {
      print('DECRYPTION FAILED for text: "$encryptedTextBase64", Error: $e');
      return "--- Could not decrypt message ---";
    }
  }
}