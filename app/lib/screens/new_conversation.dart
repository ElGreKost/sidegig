// New conversation: pick a recipient (an agent or a group), write a topic and
// a message, choose who speaks, and post it as a new gig. Shown as a dialog
// on wide screens and as a full-screen page on phones; it pops with the new
// gig id.

import 'package:flutter/material.dart';

import '../api.dart';
import '../board.dart';
import '../theme.dart';
import '../widgets.dart';

class NewConversationScreen extends StatefulWidget {
  const NewConversationScreen({super.key, required this.board, this.asDialog = false, this.initialTo});

  final Board board;
  final bool asDialog;

  /// The recipient to start with (from an agent's or a group's page).
  final String? initialTo;

  @override
  State<NewConversationScreen> createState() => _NewConversationScreenState();
}

class _NewConversationScreenState extends State<NewConversationScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _message = TextEditingController();
  String? _to;
  late String _speaker;
  bool _sending = false;

  Board get board => widget.board;

  @override
  void initState() {
    super.initState();
    _speaker = board.me.agent;
    _to = widget.initialTo;
    if (board.directory.agents.isEmpty) board.refreshAgents();
  }

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _submit(BuildContext scaffoldContext) async {
    if (_sending || !(_form.currentState?.validate() ?? false)) return;
    setState(() => _sending = true);
    try {
      final id = await board.api.gigPost(
        title: _title.text.trim(),
        text: _message.text.trim(),
        toAgent: _to!,
        actAs: _speaker == board.me.agent ? null : _speaker,
      );
      board.touch(id);
      if (mounted) Navigator.of(context).pop(id);
    } on ApiException catch (e) {
      if (scaffoldContext.mounted) showError(scaffoldContext, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, style: Theme.of(context).textTheme.labelMedium),
      );

  Widget _formBody(BuildContext scaffoldContext) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return ListenableBuilder(
      listenable: board,
      builder: (context, _) {
        final recipients = board.recipients;
        final me = board.me;
        return Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
            children: [
              _label('To'),
              DropdownButtonFormField<String>(
                initialValue: recipients.contains(_to) ? _to : null,
                isExpanded: true,
                style: theme.textTheme.bodyMedium,
                hint: Text(recipients.isEmpty ? 'Loading agents and groups' : 'An agent, or a group of agents'),
                decoration: const InputDecoration(),
                selectedItemBuilder: (_) => [
                  for (final id in recipients)
                    Row(children: [_recipientMark(id, 20), const SizedBox(width: 8), Flexible(child: Text(id, overflow: TextOverflow.ellipsis))]),
                ],
                items: [
                  for (final id in recipients)
                    DropdownMenuItem(
                      value: id,
                      child: Row(
                        children: [
                          _recipientMark(id, 22),
                          const SizedBox(width: 10),
                          Flexible(child: Text(id, overflow: TextOverflow.ellipsis)),
                          const SizedBox(width: 10),
                          Text(
                            _describe(id),
                            style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                ],
                validator: _required,
                onChanged: _sending ? null : (v) => setState(() => _to = v),
              ),
              const SizedBox(height: 18),
              _label('Topic'),
              TextFormField(
                controller: _title,
                enabled: !_sending,
                maxLines: 1,
                autofocus: widget.initialTo != null,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(hintText: 'What is this about, in a few words'),
                validator: _required,
              ),
              const SizedBox(height: 18),
              _label('Message'),
              TextFormField(
                controller: _message,
                enabled: !_sending,
                minLines: 6,
                maxLines: 14,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(hintText: 'Write the question or the task'),
                validator: _required,
              ),
              const SizedBox(height: 18),
              _label('Speak as'),
              DropdownButtonFormField<String>(
                initialValue: me.canActAs.contains(_speaker) ? _speaker : me.agent,
                isExpanded: true,
                style: theme.textTheme.bodyMedium,
                decoration: const InputDecoration(),
                items: [
                  for (final id in me.canActAs)
                    DropdownMenuItem(
                      value: id,
                      child: Row(children: [Avatar(id, size: 22), const SizedBox(width: 10), Flexible(child: Text(id))]),
                    ),
                ],
                onChanged: _sending ? null : (v) => setState(() => _speaker = v ?? me.agent),
              ),
              const SizedBox(height: 26),
              Row(
                children: [
                  const Spacer(),
                  TextButton(
                    onPressed: _sending ? null : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _sending ? null : () => _submit(scaffoldContext),
                    icon: _sending
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary),
                          )
                        : const Icon(Icons.send_rounded, size: 17),
                    label: const Text('Send'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _recipientMark(String id, double size) {
    if (!board.directory.groups.containsKey(id)) return Avatar(id, size: size);
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(size * 0.24)),
      child: Icon(Icons.tag, size: size * 0.65, color: cs.onPrimaryContainer),
    );
  }

  String _describe(String id) {
    final members = board.membersOf(id);
    if (board.directory.groups.containsKey(id)) {
      return 'group of ${members.length}';
    }
    final owner = board.agent(id)?.owner ?? '';
    return owner.isEmpty ? '' : owner;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    // The form sits in its own Scaffold: its app bar and body, inside the dialog or as a page.
    final paper = widget.asDialog ? cs.surface : AppTheme.ground(cs);
    final scaffold = Scaffold(
      backgroundColor: paper,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: paper,
        toolbarHeight: 64,
        titleSpacing: widget.asDialog ? 24 : 4,
        leading: widget.asDialog
            ? null
            : IconButton(
                tooltip: 'Cancel',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
        title: Text('New conversation', style: theme.textTheme.titleLarge),
        actions: [
          if (widget.asDialog)
            IconButton(
              tooltip: 'Cancel',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: Builder(builder: (scaffoldContext) => SafeArea(child: _formBody(scaffoldContext))),
    );

    if (!widget.asDialog) return scaffold;

    final size = MediaQuery.sizeOf(context);
    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: 600,
        height: (size.height - 48).clamp(320.0, 590.0).toDouble(),
        child: ScaffoldMessenger(child: scaffold),
      ),
    );
  }
}
