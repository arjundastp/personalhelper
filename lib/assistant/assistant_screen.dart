import 'package:material_ui/material_ui.dart';

import '../main.dart' show AppColors;
import '../sprint/insights_view.dart' show SprintColors;
import 'assistant_state.dart';

/// "Assistant" tab: ask by voice or text; answers come from your DayMate data, on the phone.
class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final a = AssistantState.instance;
  final input = TextEditingController();
  final scroll = ScrollController();

  static const _suggestions = [
    "What's on today?",
    'How many hours do I need?',
    'What needs my attention?',
    'Remind me to stretch in 30 minutes',
    'Set a timer for 10 minutes',
    'Add review PR to today',
  ];

  @override
  void initState() {
    super.initState();
    if (a.ai == 'unknown') a.refreshAi();
    input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? text]) async {
    final t = text ?? input.text;
    if (t.trim().isEmpty) return;
    input.clear();
    await a.send(t);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: a,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Assistant'),
          actions: [if (a.messages.isNotEmpty) IconButton(tooltip: 'Clear conversation', onPressed: a.clear, icon: const Icon(Icons.delete_sweep_outlined))],
        ),
        body: Column(
          children: [
            _AiStatus(state: a),
            Expanded(
              child: a.messages.isEmpty
                  ? _Empty(onPick: _send)
                  : ListView.builder(
                      controller: scroll,
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                      itemCount: a.messages.length + (a.busy ? 1 : 0),
                      itemBuilder: (context, i) {
                        if (a.busy && i == 0) return const _Thinking();
                        final m = a.messages[a.messages.length - 1 - (i - (a.busy ? 1 : 0))];
                        return _Bubble(message: m);
                      },
                    ),
            ),
            SafeArea(
              top: false,
              child: Container(
                color: Theme.of(context).brightness == Brightness.light ? const Color(0xFFF0F2F5) : const Color(0xFF1F2C34),
                padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        minLines: 1,
                        maxLines: 4,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        style: const TextStyle(fontSize: 15.5),
                        decoration: InputDecoration(
                          hintText: a.listening ? 'Listening…' : 'Ask or tell DayMate…',
                          filled: true,
                          fillColor: Theme.of(context).colorScheme.surface,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    input.text.trim().isEmpty
                        ? _MicButton(listening: a.listening, onTap: a.busy ? null : a.listen)
                        : IconButton.filled(
                            tooltip: 'Send',
                            style: IconButton.styleFrom(backgroundColor: AppColors.accent, minimumSize: const Size(52, 52)),
                            onPressed: a.busy ? null : _send,
                            icon: const Icon(Icons.send_rounded, color: Colors.white),
                          ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MicButton extends StatelessWidget {
  final bool listening;
  final VoidCallback? onTap;
  const _MicButton({required this.listening, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: listening ? 'Listening' : 'Speak to DayMate',
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: listening ? AppColors.red : AppColors.accent,
        shape: BoxShape.circle,
        boxShadow: listening ? [BoxShadow(color: AppColors.red.withValues(alpha: 0.4), blurRadius: 12, spreadRadius: 2)] : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: const Icon(Icons.mic_rounded, color: Colors.white, size: 26),
        ),
      ),
    ),
  );
}

/// On-device AI status: ready, needs a one-time download, or not offered on this phone.
class _AiStatus extends StatelessWidget {
  final AssistantState state;
  const _AiStatus({required this.state});

  @override
  Widget build(BuildContext context) {
    final c = SprintColors.of(context);
    final (IconData icon, Color color, String text) = switch (state.ai) {
      'available' => (Icons.auto_awesome_rounded, c.done, 'On-device AI ready · nothing leaves your phone'),
      'downloadable' => (Icons.download_rounded, const Color(0xFFE5773A), 'On-device AI needs a one-time download by Android'),
      'downloading' => (Icons.downloading_rounded, const Color(0xFFE5773A), 'Downloading the on-device AI… (Wi-Fi recommended)'),
      'unknown' => (Icons.hourglass_empty_rounded, c.muted, 'Checking the on-device AI…'),
      _ => (Icons.info_outline_rounded, c.muted, 'Basic mode: this phone does not offer on-device AI chat yet. Common requests still work.'),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      color: color.withValues(alpha: 0.10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 12.5, color: c.ink)),
          ),
          if (state.ai == 'downloadable')
            TextButton(onPressed: state.downloadAi, child: const Text('Download'))
          else if (state.ai == 'downloading')
            const Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final void Function(String) onPick;
  const _Empty({required this.onPick});

  @override
  Widget build(BuildContext context) {
    final c = SprintColors.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
      children: [
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(color: AppColors.accent.withValues(alpha: 0.14), shape: BoxShape.circle),
            child: const Icon(Icons.assistant_rounded, size: 40, color: AppColors.accent),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Ask about your day',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: c.ink),
        ),
        const SizedBox(height: 6),
        Text(
          'Tap the mic and speak, or type. I use your reminders, tasks, notes, hours and Teams summary, all on this phone.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: c.muted, height: 1.45),
        ),
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in _AssistantScreenState._suggestions)
              ActionChip(
                label: Text(s, style: const TextStyle(fontSize: 13)),
                onPressed: () => onPick(s),
              ),
          ],
        ),
      ],
    );
  }
}

class _Thinking extends StatelessWidget {
  const _Thinking();

  @override
  Widget build(BuildContext context) {
    final c = SprintColors.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(16)),
        child: const SizedBox(width: 22, height: 10, child: LinearProgressIndicator(minHeight: 3)),
      ),
    );
  }
}

class _Bubble extends StatefulWidget {
  final AssistantMessage message;
  const _Bubble({required this.message});

  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  bool undone = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final c = SprintColors.of(context);
    final light = Theme.of(context).brightness == Brightness.light;
    final mine = m.fromUser;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: mine ? (light ? const Color(0xFFD9FDD3) : const Color(0xFF005C4B)) : c.card,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(mine ? 16 : 4),
              bottomRight: Radius.circular(mine ? 4 : 16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(m.text, style: TextStyle(fontSize: 15, color: c.ink, height: 1.35)),
              if (m.done != null || m.viaAi) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (m.done != null) ...[
                      Icon(undone ? Icons.undo_rounded : Icons.check_circle_rounded, size: 15, color: undone ? c.muted : c.done),
                      const SizedBox(width: 4),
                      Text(
                        undone ? 'Undone' : m.done!,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: undone ? c.muted : c.done),
                      ),
                    ],
                    if (m.viaAi) ...[
                      if (m.done != null) const SizedBox(width: 10),
                      Icon(Icons.auto_awesome_rounded, size: 13, color: c.muted),
                      const SizedBox(width: 3),
                      Text('on-device AI', style: TextStyle(fontSize: 11.5, color: c.muted)),
                    ],
                    if (m.undo != null && !undone) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () async {
                          await m.undo!();
                          m.undo = null;
                          if (mounted) setState(() => undone = true);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Text(
                            'Undo',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
