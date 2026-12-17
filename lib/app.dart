import 'package:flutter/material.dart';
import 'features/home/home_page.dart';

class StableLinkApp extends StatelessWidget {
  const StableLinkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'StableLink VPN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4778E8),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF101522),
      ),
      home: const HomePage(),
    );
  }
}
