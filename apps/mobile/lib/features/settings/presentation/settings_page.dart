import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../../diagnostics/failure_messages.dart';

/// Moldura das telas de Ajustes: barra com título e voltar, lista rolável com grupos espaçados, largura de leitura
/// limitada em telas largas.
class SettingsPage extends StatelessWidget {
  const SettingsPage({required this.title, required this.children, super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(TdSpace.md, TdSpace.md, TdSpace.md, TdSpace.xxl),
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: TdSpace.xl), children[i]],
            ],
          ),
        ),
      ),
    ),
  );
}

/// Conteúdo que depende de uma consulta: carregando, erro com "tentar de novo" ou o resultado.
class AsyncSection<T> extends ConsumerWidget {
  const AsyncSection({required this.value, required this.onRetry, required this.builder, super.key});

  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (value) {
    AsyncData(:final value) => builder(value),
    AsyncError(:final error) => Padding(
      padding: const EdgeInsets.symmetric(vertical: TdSpace.xl),
      child: TdErrorView(
        message: failureMessage(AppLocalizations.of(context), ApiFailure.from(error)),
        onRetry: onRetry,
      ),
    ),
    _ => const Padding(
      padding: EdgeInsets.symmetric(vertical: TdSpace.xxl),
      child: TdLoadingIndicator(),
    ),
  };
}

/// Aviso curto no rodapé (confirmações e falhas de ações). Anunciado por leitores de tela.
void showSettingsMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
