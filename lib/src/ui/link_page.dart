import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

import '../link/keyboard_receiver.dart';
import '../link/keyboard_sharer.dart';
import '../link/link_frames.dart';
import 'link_store.dart';

class LinkPage extends StatefulWidget {
  const LinkPage({super.key, required this.store});

  final LinkStore store;

  @override
  State<LinkPage> createState() => _LinkPageState();
}

class _LinkPageState extends State<LinkPage> {
  late final AppLifecycleListener _exit;

  LinkStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _store.load();
    // Closing the window lets go of what's held on the other side first.
    _exit = AppLifecycleListener(
      onExitRequested: () async {
        await _store.close();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) {
          final error = _store.error;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_store.canShare && _store.canReceive) ...[
                SegmentedButton<LinkMode>(
                  segments: const [
                    ButtonSegment(
                      value: LinkMode.share,
                      icon: Icon(Icons.piano),
                      label: Text('Share this keyboard'),
                    ),
                    ButtonSegment(
                      value: LinkMode.receive,
                      icon: Icon(Icons.wifi_tethering),
                      label: Text('Receive a keyboard'),
                    ),
                  ],
                  selected: {_store.mode},
                  onSelectionChanged: (s) => _store.setMode(s.single),
                ),
                const SizedBox(height: 20),
              ],
              if (!_store.canShare && !_store.canReceive)
                const Text(
                  'This system can neither read a keyboard nor make a MIDI '
                  'input. Network MIDI shares from Linux and receives on '
                  'Linux and macOS.',
                )
              else
                switch (_store.mode) {
                  LinkMode.share => _SharePanel(store: _store),
                  LinkMode.receive => _ReceivePanel(store: _store),
                },
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              _Log(lines: _store.log),
            ],
          );
        },
      ),
    );
  }
}

class _SharePanel extends StatefulWidget {
  const _SharePanel({required this.store});

  final LinkStore store;

  @override
  State<_SharePanel> createState() => _SharePanelState();
}

class _SharePanelState extends State<_SharePanel> {
  late final _name = TextEditingController(
    text: widget.store.kept['name'] ?? Platform.localHostname,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _share() {
    final name = _name.text.trim();
    widget.store.share(name: name.isEmpty ? Platform.localHostname : name);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final sharing = store.sharing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _KeyboardPicker(store: store, enabled: !sharing),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          enabled: !sharing,
          decoration: const InputDecoration(
            labelText: 'Name the other machine sees',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) => _share(),
        ),
        const SizedBox(height: 16),
        _BigButton(
          on: sharing,
          start: 'Start sharing',
          onStart: _share,
          onStop: store.stopSharing,
        ),
        const SizedBox(height: 16),
        _Status(
          color: switch (store.shareState) {
            ShareState.stopped => null,
            ShareState.waitingForKeyboard => Colors.amber,
            ShareState.sharing =>
              store.receivers.isEmpty ? Colors.amber : Colors.green,
          },
          text: switch (store.shareState) {
            ShareState.stopped =>
              'Not sharing. Start, then open Network MIDI on the other '
                  'machine and pick "Receive a keyboard".',
            ShareState.waitingForKeyboard => 'Plug in the keyboard...',
            ShareState.sharing when store.receivers.isEmpty =>
              'Sharing ${store.sharedKeyboard}. Waiting for the other '
                  'machine: open Network MIDI there and pick "Receive a '
                  'keyboard".',
            ShareState.sharing =>
              'Sharing ${store.sharedKeyboard} with '
                  '${store.receivers.join(', ')}.',
          },
        ),
        if (store.addresses.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'This machine\'s address, if the other one asks: '
            '${store.addresses.join(', ')}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _ReceivePanel extends StatefulWidget {
  const _ReceivePanel({required this.store});

  final LinkStore store;

  @override
  State<_ReceivePanel> createState() => _ReceivePanelState();
}

class _ReceivePanelState extends State<_ReceivePanel> {
  final _host = TextEditingController();

  @override
  void dispose() {
    _host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Keyboards shared nearby', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (store.found.isEmpty)
          const ListTile(
            leading: SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            title: Text('Looking...'),
            subtitle: Text(
              'On the machine with the keyboard, open Network MIDI and '
              'press "Start sharing". Both need to be on the same network.',
            ),
          ),
        for (final keyboard in store.found)
          Card.outlined(
            child: ListTile(
              leading: const Icon(Icons.piano),
              title: Text(keyboard.title),
              subtitle: Text(
                keyboard.keyboard.isEmpty
                    ? 'No keyboard plugged in there yet'
                    : keyboard.address,
              ),
              trailing: store.receivingId == keyboard.id
                  ? OutlinedButton(
                      onPressed: store.stopReceiving,
                      child: const Text('Disconnect'),
                    )
                  : FilledButton(
                      onPressed: () => store.receive(keyboard),
                      child: const Text('Connect'),
                    ),
            ),
          ),
        const SizedBox(height: 12),
        _Status(
          color: switch (store.receiveState) {
            ReceiveState.stopped => null,
            ReceiveState.connecting => Colors.amber,
            ReceiveState.receiving => Colors.green,
          },
          text: switch (store.receiveState) {
            ReceiveState.stopped => 'Not receiving.',
            ReceiveState.connecting =>
              'Connecting to ${store.receivingTitle}...',
            ReceiveState.receiving =>
              'Receiving. In any app, choose the MIDI input '
                  '"${store.receivingTitle}".',
          },
        ),
        if (store.receiving &&
            !store.found.any((k) => k.id == store.receivingId)) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: store.stopReceiving,
              child: const Text('Disconnect'),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Card.outlined(
          child: ExpansionTile(
            shape: const Border(),
            title: const Text('Not in the list? Connect by address'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              const Text(
                'Some networks block finding devices. The sharing machine '
                'shows its address under its Start button.',
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _host,
                      decoration: const InputDecoration(
                        labelText: 'Address of the sharing machine',
                        hintText: '192.168.0.5',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () {
                      final host = _host.text.trim();
                      if (host.isNotEmpty) {
                        store.receiveAt(host, linkPort);
                      }
                    },
                    child: const Text('Connect'),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (Platform.isMacOS) ...[
          const SizedBox(height: 12),
          Text(
            'The first time, macOS asks whether Network MIDI may find '
            'devices on your local network: allow it, or nothing shows up.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({
    required this.on,
    required this.start,
    required this.onStart,
    required this.onStop,
  });

  final bool on;
  final String start;
  final VoidCallback onStart;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: on
          ? FilledButton.tonalIcon(
              onPressed: onStop,
              icon: const Icon(Icons.stop),
              label: const Text('Stop'),
            )
          : FilledButton.icon(
              onPressed: onStart,
              icon: const Icon(Icons.play_arrow),
              label: Text(start),
            ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({required this.color, required this.text});

  // Null when stopped.
  final Color? color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Icon(
            Icons.circle,
            size: 12,
            color: color ?? Theme.of(context).colorScheme.outline,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    );
  }
}

class _KeyboardPicker extends StatelessWidget {
  const _KeyboardPicker({required this.store, required this.enabled});

  final LinkStore store;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final device = store.device;
    final known = store.keyboards.any((k) => k.id == device);
    return Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<String?>(
            key: ValueKey(Object.hash(device, store.keyboards.length)),
            initialValue: device,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Keyboard',
              border: OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem(
                child: Text(
                  store.keyboards.isEmpty
                      ? 'The first one plugged in (none found now)'
                      : 'The first one found (${store.keyboards.first.name})',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              for (final k in store.keyboards)
                DropdownMenuItem(
                  value: k.id,
                  child: Text(k.name, overflow: TextOverflow.ellipsis),
                ),
              if (device != null && !known)
                DropdownMenuItem(
                  value: device,
                  child: Text(
                    '$device (not plugged in)',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: enabled ? store.pickDevice : null,
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Look for keyboards again',
          onPressed: enabled ? store.refreshKeyboards : null,
          icon: const Icon(Icons.refresh),
        ),
      ],
    );
  }
}

class _Log extends StatelessWidget {
  const _Log({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 140,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: ListView.builder(
        reverse: true,
        itemCount: lines.length,
        itemBuilder: (context, i) => SelectableText(
          lines[lines.length - 1 - i],
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
        ),
      ),
    );
  }
}
