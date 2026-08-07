import 'package:flutter/material.dart';

Widget buildCapturedImage(String path) {
  return Image.network(path, fit: BoxFit.cover);
}
