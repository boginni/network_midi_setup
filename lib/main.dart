import 'package:flutter/material.dart';

import 'src/ui/link_page.dart';
import 'src/ui/link_store.dart';

void main() => runApp(const NetworkMidiApp());

class NetworkMidiApp extends StatelessWidget {
  const NetworkMidiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Network MIDI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.dark,
      ),
      home: LinkPage(store: LinkStore()),
    );
  }
}
