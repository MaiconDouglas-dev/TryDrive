import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/design/design.dart';
import '../../../l10n/app_localizations.dart';

/// No lugar da entrada (colar, digitar, ler) enquanto há uma pendência na conferência: explica e leva até ela.
class PendingReviewNotice extends StatelessWidget {
  const PendingReviewNotice({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(TdSpace.screen),
    children: [
      TdInlineMessage.warning(message),
      const SizedBox(height: TdSpace.lg),
      TdPrimaryButton(
        label: AppLocalizations.of(context).labelScanReviewList,
        icon: Icons.fact_check_outlined,
        onPressed: () => context.pushReplacement(AppRoutes.entryReview),
      ),
    ],
  );
}
