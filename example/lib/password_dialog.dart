import 'package:material_ui/material_ui.dart';

/// Asks for the password of a protected file. Pops with the password, or with null when the user cancels.
class PasswordDialog extends StatefulWidget {
  const new({super.key, required this.isWrong});

  /// True when the previous password did not open the file.
  final bool isWrong;

  @override
  State<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<PasswordDialog> {
  final TextEditingController _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _password.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Password'),
    content: TextField(
      controller: _password,
      autofocus: true,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(errorText: widget.isWrong ? 'Wrong password' : null),
      onSubmitted: (String _) => _submit(),
    ),
    actions: <Widget>[
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _submit, child: const Text('Open')),
    ],
  );
}
