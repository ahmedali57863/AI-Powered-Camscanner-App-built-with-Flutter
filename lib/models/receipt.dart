// lib/models/receipt.dart

class Receipt {
  String? id; 
  String merchantName;
  double amount;
  DateTime date;
  String category;
  List<ReceiptItem> items;
  List<String> imagePaths;

  Receipt({
    this.id,
    required this.merchantName,
    required this.amount,
    required this.date,
    required this.category,
    required this.items,
    required this.imagePaths,
  });

  Map<String, dynamic> toMap() {
    return {
      'merchantName': merchantName,
      'amount': amount,
      'date': date.toIso8601String(),
      'category': category,
      'items': items.map((i) => {'name': i.name, 'price': i.price}).toList(),
      'imagePaths': imagePaths,
    };
  }

  factory Receipt.fromMap(Map<String, dynamic> map, String docId) {
    return Receipt(
      id: docId,
      merchantName: map['merchantName'] ?? 'Unknown',
      amount: (map['amount'] ?? 0.0).toDouble(),
      date: map['date'] != null ? DateTime.parse(map['date']) : DateTime.now(),
      category: map['category'] ?? 'Other',
      items: (map['items'] as List<dynamic>? ?? [])
          .map((i) => ReceiptItem(
                name: i['name'] ?? '',
                price: (i['price'] ?? 0.0).toDouble(),
              ))
          .toList(),
      imagePaths: List<String>.from(map['imagePaths'] ?? []),
    );
  }
}

class ReceiptItem {
  String name;
  double price;

  ReceiptItem({
    required this.name,
    required this.price,
  });
}