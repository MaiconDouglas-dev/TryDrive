import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/design/design.dart';
import '../../../l10n/app_localizations.dart';
import '../application/address_entry_controller.dart';
import '../domain/address_input.dart';
import 'entry_messages.dart';

/// Um endereço campo a campo (RF-04.1). Vira uma linha da conferência; nada sai do aparelho aqui.
///
/// Sem autocompletar de CEP: não há fonte aprovada (lacuna registrada do RF-04.1). Nenhum dado vai a terceiros.
class AddressFormScreen extends ConsumerStatefulWidget {
  const AddressFormScreen({this.initial, super.key});

  /// Campos já preenchidos (leitura de etiqueta, ciclo 3.2.2), para a pessoa conferir e completar.
  final AddressInput? initial;

  @override
  ConsumerState<AddressFormScreen> createState() => _AddressFormScreenState();
}

class _AddressFormScreenState extends ConsumerState<AddressFormScreen> {
  final _street = TextEditingController();
  final _number = TextEditingController();
  final _complement = TextEditingController();
  final _district = TextEditingController();
  final _city = TextEditingController();
  final _state = TextEditingController();
  final _postalCode = TextEditingController();
  final _parcel = TextEditingController();
  // "Próximo" no número pula o interruptor S/N e vai direto ao complemento (o teclado não fecha).
  final _complementFocus = FocusNode();
  bool _noNumber = false;
  Set<AddressInputError> _errors = const {};

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _street.text = initial.street;
      _number.text = initial.number;
      _noNumber = initial.noNumber;
      _complement.text = initial.complement;
      _district.text = initial.district;
      _city.text = initial.city;
      _state.text = initial.state;
      _postalCode.text = initial.postalCode;
      _parcel.text = initial.parcelId;
    }
  }

  @override
  void dispose() {
    _complementFocus.dispose();
    for (final c in [_street, _number, _complement, _district, _city, _state, _postalCode, _parcel]) {
      c.dispose();
    }
    super.dispose();
  }

  AddressInput get _input => AddressInput(
    street: _street.text,
    number: _number.text,
    noNumber: _noNumber,
    complement: _complement.text,
    district: _district.text,
    city: _city.text,
    state: _state.text,
    postalCode: _postalCode.text,
    parcelId: _parcel.text,
  );

  void _add() {
    final input = _input;
    final errors = input.validate();
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      return;
    }
    ref.read(addressEntryProvider.notifier).appendLine(input.toLine());
    context.pushReplacement(AppRoutes.entryReview);
  }

  String? _error(List<AddressInputError> kinds) {
    final l10n = AppLocalizations.of(context);
    for (final kind in kinds) {
      if (_errors.contains(kind)) {
        return inputErrorMessage(l10n, kind);
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final busy = ref.watch(addressEntryProvider.select((s) => s.busy));
    final tooLong = _error([AddressInputError.tooLong]);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.entryFormTitle)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(TdSpace.screen),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            TdTextField(
              label: l10n.entryStreet,
              hint: l10n.entryStreetHint,
              controller: _street,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.streetAddressLine1],
              errorText: _error([AddressInputError.streetRequired]),
            ),
            const SizedBox(height: TdSpace.md),
            TdTextField(
              label: l10n.entryNumber,
              controller: _number,
              enabled: !_noNumber,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => _complementFocus.requestFocus(),
              errorText: _error([AddressInputError.numberRequired, AddressInputError.numberInvalid]),
            ),
            TdSwitchTile(title: l10n.entryNoNumber, value: _noNumber, onChanged: (v) => setState(() => _noNumber = v)),
            const SizedBox(height: TdSpace.xs),
            TdTextField(
              label: l10n.entryComplement,
              hint: l10n.entryComplementHint,
              controller: _complement,
              focusNode: _complementFocus,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: TdSpace.md),
            TdTextField(
              label: l10n.entryDistrict,
              controller: _district,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: TdSpace.md),
            TdTextField(
              label: l10n.entryCity,
              controller: _city,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.addressCity],
              errorText: _error([AddressInputError.localityRequired]),
            ),
            const SizedBox(height: TdSpace.md),
            TdTextField(
              label: l10n.entryState,
              controller: _state,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.addressState],
              errorText: _error([AddressInputError.stateInvalid]),
            ),
            const SizedBox(height: TdSpace.md),
            TdTextField(
              label: l10n.entryPostalCode,
              controller: _postalCode,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.postalCode],
              helperText: l10n.entryPostalCodeHelp,
              errorText: _error([AddressInputError.postalCodeInvalid]),
            ),
            const SizedBox(height: TdSpace.md),
            TdTextField(
              label: l10n.entryParcelId,
              hint: l10n.entryParcelIdHint,
              controller: _parcel,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _add(),
              errorText: _error([AddressInputError.parcelInvalid]),
            ),
            if (tooLong != null) ...[const SizedBox(height: TdSpace.md), TdInlineMessage.error(tooLong)],
            const SizedBox(height: TdSpace.xl),
            TdPrimaryButton(label: l10n.entryAddToList, icon: Icons.playlist_add, onPressed: busy ? null : _add),
          ],
        ),
      ),
    );
  }
}
