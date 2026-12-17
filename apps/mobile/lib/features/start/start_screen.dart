import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/design.dart';
import '../../core/session/app_session.dart';
import '../../l10n/app_localizations.dart';

/// Primeiro frame do Flutter: mesmo fundo e mesma marca da splash nativa (sem flash nem atraso artificial).
/// Fica visível só enquanto o armazenamento seguro é lido; se a leitura falhar, oferece tentar de novo.
class StartScreen extends ConsumerWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = ref.watch(appSessionProvider) == SessionStatus.failed;
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: failed
              ? Padding(
                  padding: const EdgeInsets.all(TdSpace.screen),
                  child: TdErrorView(
                    message: l10n.startFailed,
                    onRetry: () => ref.read(appSessionProvider.notifier).retry(),
                  ),
                )
              : Semantics(label: l10n.commonLoading, child: const TdBrandMark()),
        ),
      ),
    );
  }
}
