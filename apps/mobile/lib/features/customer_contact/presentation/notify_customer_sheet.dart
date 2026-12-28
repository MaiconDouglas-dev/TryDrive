import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../l10n/app_localizations.dart';
import '../application/customer_contact.dart';
import '../domain/whatsapp.dart';

/// "Avisar cliente": número e mensagem, e abre o WhatsApp com tudo pronto. O envio é sempre da pessoa.
Future<void> showNotifyCustomer(BuildContext context, {required List<ParcelView> parcels}) =>
    showTdBottomSheet<void>(context, builder: (_) => NotifyCustomerSheet(parcels: parcels));

class NotifyCustomerSheet extends ConsumerStatefulWidget {
  const NotifyCustomerSheet({required this.parcels, super.key});

  /// Encomendas ainda abertas da parada. Cada uma pode ser de um cliente diferente.
  final List<ParcelView> parcels;

  @override
  ConsumerState<NotifyCustomerSheet> createState() => _NotifyCustomerSheetState();
}

class _NotifyCustomerSheetState extends ConsumerState<NotifyCustomerSheet> {
  final _phone = TextEditingController();
  final _message = TextEditingController();
  late ParcelView? _parcel = widget.parcels.length == 1 ? widget.parcels.single : null;

  /// A pessoa já mexeu no número: o que estava guardado não entra por cima.
  bool _typed = false;
  bool _busy = false;
  String? _phoneError;
  String? _error;

  @override
  void initState() {
    super.initState();
    ref.listenManual(customerPhonesProvider, (_, next) => _showSaved(next.value ?? const {}), fireImmediately: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_message.text.isEmpty) {
      _message.text = AppLocalizations.of(context).notifyDefaultMessage;
    }
  }

  @override
  void dispose() {
    _phone.dispose();
    _message.dispose();
    super.dispose();
  }

  void _showSaved(Map<String, String> phones) {
    final saved = phones[_parcel?.id];
    if (!_typed) {
      _phone.text = saved == null ? '' : formatBrazilianPhone(saved);
    }
  }

  void _choose(ParcelView parcel) {
    setState(() {
      _parcel = parcel;
      _typed = false;
      _phoneError = null;
      _showSaved(ref.read(customerPhonesProvider).value ?? const {});
    });
  }

  Future<void> _open() async {
    final l10n = AppLocalizations.of(context);
    final id = _parcel?.id;
    final phone = parseBrazilianPhone(_phone.text);
    if (phone == null || id == null) {
      setState(() => _phoneError = l10n.notifyPhoneInvalid);
      return;
    }
    setState(() {
      _busy = true;
      _phoneError = null;
      _error = null;
    });
    try {
      await ref.read(customerPhonesProvider.notifier).save(id, phone);
    } on Object {
      // Não guardou: a conversa abre assim mesmo, e o número é digitado de novo se for preciso.
    }
    if (!mounted) {
      return;
    }
    final opened = await ref.read(externalLauncherProvider)(whatsAppMessage(phone, _message.text.trim()));
    if (!mounted) {
      return;
    }
    if (opened) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _busy = false;
        _error = l10n.notifyNoWhatsApp;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(TdSpace.screen, 0, TdSpace.screen, TdSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(header: true, child: Text(l10n.notifyTitle, style: text.titleLarge)),
          const SizedBox(height: TdSpace.xs),
          Text(l10n.notifyBody, style: text.bodyMedium?.copyWith(color: TdTheme.of(context).colors.textSecondary)),
          const SizedBox(height: TdSpace.lg),
          if (widget.parcels.length > 1) ...[
            TdGroupedSection(
              header: l10n.notifyChooseParcel,
              children: [
                for (final (i, parcel) in widget.parcels.indexed)
                  TdChoiceTile(
                    title: _name(l10n, i, parcel),
                    subtitle: _filled(parcel.complement),
                    selected: parcel.id == _parcel?.id,
                    onTap: _busy ? null : () => _choose(parcel),
                  ),
              ],
            ),
            const SizedBox(height: TdSpace.lg),
          ],
          if (_parcel != null) ...[
            TdTextField(
              label: l10n.notifyPhone,
              hint: l10n.notifyPhoneHint,
              helperText: l10n.notifyPhonePrivacy,
              errorText: _phoneError,
              controller: _phone,
              keyboardType: TextInputType.phone,
              enabled: !_busy,
              onChanged: (_) => _typed = true,
            ),
            const SizedBox(height: TdSpace.md),
            TdTextField(
              label: l10n.notifyMessage,
              controller: _message,
              enabled: !_busy,
              minLines: 3,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_error != null) ...[const SizedBox(height: TdSpace.md), TdInlineMessage.error(_error!)],
            const SizedBox(height: TdSpace.lg),
            TdPrimaryButton(
              label: l10n.notifyOpen,
              icon: Icons.chat_outlined,
              loading: _busy,
              onPressed: _busy ? null : _open,
            ),
          ],
        ],
      ),
    );
  }

  static String _name(AppLocalizations l10n, int index, ParcelView parcel) =>
      _filled(parcel.externalId) ?? l10n.notifyParcel(index + 1);

  static String? _filled(String? value) => value == null || value.isEmpty ? null : value;
}
