import 'dart:io';

import 'package:flutter/material.dart';

Widget buildCapturedImage(String path) {
  return Image.file(File(path), fit: BoxFit.cover);
}
