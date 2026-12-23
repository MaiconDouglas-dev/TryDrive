/// Regras locais da entrada de endereços (ciclo 3.2.1), espelhando os limites do servidor (`POST /imports`).
///
/// Nada aqui sai do aparelho: a prévia é feita antes de o usuário pedir a verificação.
abstract final class ImportLimits {
  static const maxChars = 50000;
  static const maxLines = 500;

  /// Acima disso o servidor guarda a linha truncada (`LINE_TOO_LONG`); o app avisa antes de enviar.
  static const maxLineChars = 300;
}

/// Um endereço digitado campo a campo. Vira uma linha no formato rotulado que o parser do servidor já reconhece
/// (`Pedido: … | Logradouro: … | Número: … | Complemento: … | Bairro: … | Cidade: … | UF: … | CEP: …`).
class AddressInput {
  const AddressInput({
    required this.street,
    this.number = '',
    this.noNumber = false,
    this.complement = '',
    this.district = '',
    this.city = '',
    this.state = '',
    this.postalCode = '',
    this.parcelId = '',
  });

  final String street;
  final String number;

  /// Endereço sem número (`S/N`).
  final bool noNumber;
  final String complement;
  final String district;
  final String city;
  final String state;
  final String postalCode;
  final String parcelId;

  AddressInput copyWith({String? complement, String? district}) => AddressInput(
    street: street,
    number: number,
    noNumber: noNumber,
    complement: complement ?? this.complement,
    district: district ?? this.district,
    city: city,
    state: state,
    postalCode: postalCode,
    parcelId: parcelId,
  );

  static final _parcel = RegExp(r'^[A-Za-z0-9][A-Za-z0-9-]{3,29}$');
  static final _number = RegExp(r'^\d{1,6}[A-Za-z]?$');
  static const _ufs = {
    'AC', 'AL', 'AP', 'AM', 'BA', 'CE', 'DF', 'ES', 'GO', 'MA', 'MT', 'MS', 'MG', 'PA', 'PB', 'PR', 'PE', 'PI', //
    'RJ', 'RN', 'RS', 'RO', 'RR', 'SC', 'SP', 'SE', 'TO',
  };

  /// CEP só com dígitos (aceita `01310-100` e `01.310-100` digitados).
  String get postalDigits => postalCode.replaceAll(RegExp(r'[.\-\s]'), '');

  /// Problemas que impedem adicionar o endereço. Vazio = pode adicionar.
  Set<AddressInputError> validate() {
    final errors = <AddressInputError>{};
    if (_clean(street).isEmpty) {
      errors.add(AddressInputError.streetRequired);
    }
    if (!noNumber && _clean(number).isNotEmpty && !_number.hasMatch(_clean(number))) {
      errors.add(AddressInputError.numberInvalid);
    }
    if (!noNumber && _clean(number).isEmpty) {
      errors.add(AddressInputError.numberRequired);
    }
    final uf = _clean(state).toUpperCase();
    if (uf.isNotEmpty && !_ufs.contains(uf)) {
      errors.add(AddressInputError.stateInvalid);
    }
    if (postalCode.trim().isNotEmpty && !RegExp(r'^\d{8}$').hasMatch(postalDigits)) {
      errors.add(AddressInputError.postalCodeInvalid);
    }
    final hasLocality = _clean(city).isNotEmpty && uf.isNotEmpty;
    if (!hasLocality && postalCode.trim().isEmpty) {
      errors.add(AddressInputError.localityRequired);
    }
    if (_clean(parcelId).isNotEmpty && !_parcel.hasMatch(_clean(parcelId))) {
      errors.add(AddressInputError.parcelInvalid);
    }
    if (errors.isEmpty && toLine().length > ImportLimits.maxLineChars) {
      errors.add(AddressInputError.tooLong);
    }
    return errors;
  }

  /// Linha rotulada. `|` e `;` separam segmentos no parser: dentro de um campo viram vírgula.
  String toLine() {
    final parts = <String>[
      if (_clean(parcelId).isNotEmpty) 'Pedido: ${_clean(parcelId)}',
      'Logradouro: ${_clean(street)}',
      if (noNumber || _clean(number).isNotEmpty) 'Número: ${noNumber ? 'S/N' : _clean(number)}',
      if (_clean(complement).isNotEmpty) 'Complemento: ${_clean(complement)}',
      if (_clean(district).isNotEmpty) 'Bairro: ${_clean(district)}',
      if (_clean(city).isNotEmpty) 'Cidade: ${_clean(city)}',
      if (_clean(state).isNotEmpty) 'UF: ${_clean(state).toUpperCase()}',
      if (postalCode.trim().isNotEmpty) 'CEP: $postalDigits',
    ];
    return parts.join(' | ');
  }

  static String _clean(String value) => value
      .replaceAll(RegExp(r'[|;]'), ',')
      .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

enum AddressInputError {
  streetRequired,
  numberRequired,
  numberInvalid,
  stateInvalid,
  postalCodeInvalid,
  localityRequired,
  parcelInvalid,
  tooLong,
}

/// Uma linha útil do rascunho, com o que a prévia local encontrou.
class DraftLine {
  const DraftLine({required this.text, required this.tooLong, required this.duplicateOf});

  final String text;

  /// Mais de [ImportLimits.maxLineChars] caracteres: precisa ser encurtada antes de enviar.
  final bool tooLong;

  /// Posição (base 0) da primeira linha igual, quando repetida. Repetição nunca é descartada: só sinalizada.
  final int? duplicateOf;
}

/// Prévia local do texto colado: uma linha por endereço, linhas vazias ignoradas.
class DraftPreview {
  DraftPreview._(this.lines, this.totalChars);

  factory DraftPreview.of(String text) {
    final seen = <String, int>{};
    final lines = <DraftLine>[];
    for (final raw in text.split(RegExp(r'\r\n|\r|\n'))) {
      final line = raw.trim();
      if (line.isEmpty) {
        continue;
      }
      final key = line.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      final first = seen[key];
      lines.add(DraftLine(text: line, tooLong: line.length > ImportLimits.maxLineChars, duplicateOf: first));
      seen.putIfAbsent(key, () => lines.length - 1);
    }
    final sent = lines.fold<int>(0, (sum, l) => sum + l.text.length) + (lines.isEmpty ? 0 : lines.length - 1);
    return DraftPreview._(List.unmodifiable(lines), sent);
  }

  final List<DraftLine> lines;

  /// Tamanho do texto que será enviado (linhas úteis separadas por quebra de linha).
  final int totalChars;

  int get count => lines.length;
  bool get isEmpty => lines.isEmpty;
  bool get tooManyChars => totalChars > ImportLimits.maxChars;
  bool get tooManyLines => lines.length > ImportLimits.maxLines;
  int get tooLongCount => lines.where((l) => l.tooLong).length;
  int get duplicateCount => lines.where((l) => l.duplicateOf != null).length;

  /// Pode pedir a verificação: tem linhas, cabe nos limites e nenhuma linha passa do tamanho.
  bool get canSubmit => !isEmpty && !tooManyChars && !tooManyLines && tooLongCount == 0;

  /// Texto enviado ao servidor: só as linhas úteis, na ordem.
  String get text => lines.map((l) => l.text).join('\n');
}
