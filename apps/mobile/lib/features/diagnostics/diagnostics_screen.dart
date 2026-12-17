import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_providers.dart';
import '../../l10n/app_localizations.dart';
import 'backend_health.dart';
import 'failure_messages.dart';

/// Tela técnica temporária: confirma ambiente e conexão com o backend. Sem identidade visual definitiva.
class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  HealthResult? _result;
  bool _checking = false;

  Future<void> _check() async {
    setState(() => _checking = true);
    final result = await ref.read(backendHealthProvider).check();
    if (mounted) {
      setState(() {
        _result = result;
        _checking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final config = ref.watch(appConfigProvider);
    final status = switch (_result) {
      null => null,
      HealthUp() => l10n.diagnosticsServerUp,
      HealthDown() => l10n.diagnosticsServerDown,
      HealthFailed(:final failure) => failureMessage(l10n, failure),
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.diagnosticsTitle)),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.diagnosticsEnvironment(config.environment.name)),
            Text(l10n.diagnosticsServer(config.apiBaseUrl.host)),
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('diagnostics.check'),
              onPressed: _checking ? null : _check,
              child: Text(_checking ? l10n.diagnosticsChecking : l10n.diagnosticsCheck),
            ),
            if (status != null) ...[const SizedBox(height: 16), Text(status, key: const Key('diagnostics.status'))],
          ],
        ),
      ),
    );
  }
}
