import 'dart:io';
import 'package:http/http.dart' as http;
import '../network/api_client.dart';

/// Upload ảnh lên Cloudinary qua backend (POST /api/files/upload).
class UploadService {
  /// Upload ảnh local, trả về secure URL.
  /// [folder] phân loại ảnh trên Cloudinary (vd: "meters", "residents/idcard").
  static Future<String> uploadImage(String localPath, {String folder = 'general'}) async {
    final file = File(localPath);
    if (!await file.exists()) {
      throw Exception('Không tìm thấy tệp ảnh: $localPath');
    }
    final filename = localPath.split(RegExp(r'[\\/]')).last;
    final bytes = await file.readAsBytes();

    final data = await ApiClient.postMultipart(
      '/api/files/upload',
      fields: {'folder': folder},
      files: [
        http.MultipartFile.fromBytes('file', bytes, filename: filename),
      ],
    );

    if (data is Map && data['url'] != null) {
      return data['url'].toString();
    }
    throw Exception('Máy chủ không trả về URL ảnh.');
  }
}
