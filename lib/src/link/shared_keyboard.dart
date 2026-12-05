import 'dart:convert';

// A keyboard another machine shares, as its announcement tells it.
class SharedKeyboard {
  const SharedKeyboard({
    required this.id,
    required this.name,
    required this.keyboard,
    required this.address,
    required this.port,
  });

  // Picked again by the receiver when it comes back.
  final String id;

  // The sharing machine's name for itself.
  final String name;

  // Empty while no keyboard is plugged in there.
  final String keyboard;
  final String address;
  final int port;

  String get title => keyboard.isEmpty ? name : '$name – $keyboard';

  static const _app = 'network_midi';

  static String announcement({
    required String id,
    required String name,
    required String keyboard,
    required int port,
  }) => jsonEncode({
    'app': _app,
    'v': 1,
    'id': id,
    'name': name,
    'keyboard': keyboard,
    'port': port,
  });

  // Null for anything else on the discovery port.
  static SharedKeyboard? fromAnnouncement(String text, String address) {
    try {
      final json = jsonDecode(text);
      if (json case {
        'app': _app,
        'v': 1,
        'id': final String id,
        'name': final String name,
        'keyboard': final String keyboard,
        'port': final int port,
      }) {
        return SharedKeyboard(
          id: id,
          name: name,
          keyboard: keyboard,
          address: address,
          port: port,
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is SharedKeyboard &&
      other.id == id &&
      other.name == name &&
      other.keyboard == keyboard &&
      other.address == address &&
      other.port == port;

  @override
  int get hashCode => Object.hash(id, name, keyboard, address, port);
}
