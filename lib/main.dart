// lib/main.dart
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:provider/provider.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'dart:async';

import 'firebase_options.dart';
import 'splash_screen.dart';
import 'app_theme.dart';
import 'theme_notifier.dart';
import 'providers/chat_provider.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import 'services/websocket_service.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeNotifier()),
        ChangeNotifierProvider(create: (_) => ChatProvider()),
        // We provide the WebSocketService here so it's a singleton
        Provider<WebSocketService>(
          create: (_) => WebSocketService(),
          dispose: (_, service) => service.dispose(),
        ),
      ],
      child: const ZarqMessengerApp(),
    ),
  );
}

class ZarqMessengerApp extends StatelessWidget {
  const ZarqMessengerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasData) {
          // Get the service from the provider and connect it
          final websocketService = Provider.of<WebSocketService>(context, listen: false);
          websocketService.connect();
          return MaterialApp(
            title: 'Zarq Messenger',
            theme: zarqDarkTheme,
            navigatorKey: navigatorKey,
            home: const HomeScreen(),
          );
        } else {
          return MaterialApp(
            title: 'Zarq Messenger',
            theme: zarqDarkTheme,
            navigatorKey: navigatorKey,
            home: const LoginScreen(),
          );
        }
      },
    );
  }
}
