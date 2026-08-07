import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'plant_camera.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');
  runApp(const PlantCamApp());
}

class PlantCamApp extends StatelessWidget {
  const PlantCamApp({super.key});

  static const _primaryGreen = Color(0xFF669966);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Plant Cam',
      theme: ThemeData(
        scaffoldBackgroundColor: Colors.white,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _primaryGreen,
          primary: _primaryGreen,
          surface: Colors.white,
        ),
        useMaterial3: true,
      ),
      home: const PlantCamera(),
    );
  }
}
