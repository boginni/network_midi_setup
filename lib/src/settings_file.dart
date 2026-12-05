import 'dart:io';

// The options `set` keeps, one `key=value` per line, so `send` needs none.
class SettingsFile {
  const SettingsFile(this.file);

  final File file;

  Map<String, String> read() {
    if (!file.existsSync()) {
      return {};
    }
    return parseSettings(file.readAsStringSync());
  }

  void write(Map<String, String> settings) =>
      (file..parent.createSync(recursive: true)).writeAsStringSync(
        [
          for (final MapEntry(:key, :value) in settings.entries) '$key=$value',
          '',
        ].join('\n'),
      );
}

Map<String, String> parseSettings(String text) => {
  for (final line in text.split('\n'))
    if (line.contains('=') && !line.trimLeft().startsWith('#'))
      line.substring(0, line.indexOf('=')).trim(): line
          .substring(line.indexOf('=') + 1)
          .trim(),
};

// ~/.config/network_midi/settings.conf, shared by the app and the command.
SettingsFile defaultSettingsFile() {
  final home = Platform.environment['HOME'] ?? '.';
  final config = Platform.environment['XDG_CONFIG_HOME'] ?? '$home/.config';
  return SettingsFile(File('$config/network_midi/settings.conf'));
}
