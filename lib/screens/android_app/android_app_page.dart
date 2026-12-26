import 'package:material_ui/material_ui.dart';
import 'package:peridot/screens/android_app/android_login_page.dart';
import 'package:peridot/screens/request/request_page.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/services/request_window.dart';

/// What an Android app that opened Peridot asks the user, in its own task, one
/// call after the other.
class AndroidAppPage extends StatefulWidget {
  final AndroidSigner signer;

  const AndroidAppPage({super.key, required this.signer});

  @override
  State<AndroidAppPage> createState() => _AndroidAppPageState();
}

class _AndroidAppPageState extends State<AndroidAppPage> {
  AndroidCall? _shown;

  @override
  void initState() {
    super.initState();
    widget.signer.addListener(_lockAnswers);
    // not during the build: the page it covers may listen to the lock
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _lockAnswers();
    });
  }

  @override
  void dispose() {
    widget.signer.removeListener(_lockAnswers);
    super.dispose();
  }

  // A second tap on Allow must not answer the next call.
  void _lockAnswers() {
    final current = widget.signer.current;
    if (current != null && current != _shown) RequestWindow.lockAnswers();
    _shown = current;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.signer,
      builder: (context, _) {
        final call = widget.signer.current;
        if (call == null) {
          return Scaffold(
            body: widget.signer.isAnswering
                ? Center(child: CircularProgressIndicator())
                : null,
          );
        }
        if (call.isLogin) {
          return AndroidLoginPage(
            key: ObjectKey(call),
            signer: widget.signer,
            call: call,
          );
        }
        return RequestPage(
          key: ObjectKey(call),
          requestKey: call.requestKey!,
          onAnswered: () => widget.signer.hide(call),
        );
      },
    );
  }
}
