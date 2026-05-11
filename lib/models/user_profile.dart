// lib/models/user_profile.dart

class UserModel {
  String? id; 
  String firstName;
  String lastName;
  String email;
  String encryptedPhone;

  UserModel({
    this.id,
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.encryptedPhone,
  });

  Map<String, dynamic> toMap() {
    return {
      'firstName': firstName,
      'lastName': lastName,
      'email': email,
      'encryptedPhone': encryptedPhone,
    };
  }

  factory UserModel.fromMap(Map<String, dynamic> map, String docId) {
    return UserModel(
      id: docId,
      firstName: map['firstName'] ?? 'Unknown',
      lastName: map['lastName'] ?? 'Unknown',
      email: map['email'] ?? 'Unknown',
      encryptedPhone: map['encryptedPhone'] ?? 'Not Provided',
    );
  }
}