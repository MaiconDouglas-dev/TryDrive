import '../../../core/api/generated/delivery_api.dart';
import 'address_input.dart';

/// Comparação entre a correção pretendida e o que o servidor guarda (CTO REVIEW 012-R1, item 2). O servidor não
/// devolve o texto corrigido, só os campos lidos: a prova é o conteúdo. Na dúvida, a resposta é "não" e a pessoa
/// decide.

/// O texto pretendido e os campos do servidor são o mesmo endereço?
bool sameAddress(String text, Fields? fields) {
  if (fields == null) {
    return false;
  }
  final server = {
    'pedido': _tokens(fields.parcelId),
    'logradouro': _tokens(fields.street),
    'numero': _tokens(fields.number),
    'complemento': _tokens(fields.complement),
    'bairro': _tokens(fields.district),
    'cidade': _tokens(fields.city),
    'uf': _tokens(fields.state),
    'cep': _tokens(fields.postalCode),
  };
  final labelled = _labelled(text);
  if (labelled != null) {
    return server.entries.every((e) => _equal(e.value, labelled[e.key] ?? const []));
  }
  // Texto livre: mesmos termos, na mesma ordem, e a primeira vírgula no fim do logradouro ("Rua X 2, 145" não é
  // "Rua X, 2 145").
  final comma = text.indexOf(',');
  return _equal(_tokens(text), [for (final part in server.values) ...part]) &&
      (comma < 0 || _tokens(text.substring(0, comma)).length == server['logradouro']!.length);
}

/// A linha [line] do rascunho parece ser a mesma entrega que [input]? Mesmo logradouro (com ou sem abreviação), número
/// e complemento, sem CEP ou cidade diferentes. Serve só para avisar: na dúvida com texto livre, avisa.
bool sameDelivery(AddressInput input, String line) {
  final a = _Place.of(input.toLine());
  final b = _Place.of(line);
  if (b.number == null) {
    // Texto sem vírgula: só avisa se começa com o logradouro e o número.
    final start = [...a.street, ?a.number];
    final text = _tokens(line);
    return text.length >= start.length && _equal(text.sublist(0, start.length), start);
  }
  final complement = b.complement;
  return a.number == b.number &&
      _alike(a.street, b.street) &&
      !a.surelyNot(b) &&
      (complement == null ||
          (a.complement!.isEmpty ? complement.isEmpty : complement.isNotEmpty && _alike(a.complement!, complement)));
}

/// Quantas paradas as linhas pedem, no mínimo e no máximo. É uma estimativa: quem agrupa é o servidor, com a
/// localização. O mínimo só conta lugares certamente diferentes; o máximo separa toda grafia diferente.
({int min, int max}) stopRange(Iterable<String> lines) {
  final places = [for (final line in lines) _Place.of(line)];
  final different = <_Place>[];
  // As linhas com número primeiro: uma linha duvidosa não esconde um excesso certo.
  for (final place in [...places.where((p) => p.number != null), ...places.where((p) => p.number == null)]) {
    if (different.every(place.surelyNot)) {
      different.add(place);
    }
  }
  return (min: different.length, max: places.map((p) => p.key).toSet().length);
}

/// O que se sabe do lugar escrito numa linha. Campo null = não dá para ter certeza.
class _Place {
  const _Place({required this.street, this.number, this.complement, this.postalCode, this.city, this.state});

  factory _Place.of(String line) {
    final f = _labelled(line);
    if (f != null) {
      String? joined(String key, [String separator = ' ']) {
        final value = (f[key] ?? const []).join(separator);
        return value.isEmpty ? null : value;
      }

      return _Place(
        street: f['logradouro'] ?? const [],
        number: joined('numero', ''),
        complement: f['complemento'] ?? const [],
        postalCode: joined('cep', ''),
        city: joined('cidade'),
        state: joined('uf'),
      );
    }
    // Texto livre: "Rua X, 45 - Centro, Cidade - SP, 01310-100". A cidade não é lida, porque pode ser o bairro.
    final folded = _fold(line);
    final postal = _postalCode.firstMatch(folded);
    final text = postal == null ? folded : folded.replaceRange(postal.start, postal.end, ' ');
    final comma = text.indexOf(',');
    final number = comma < 0 ? null : _freeNumber.firstMatch(text.substring(comma + 1));
    return _Place(
      street: _tokens(comma < 0 ? text : text.substring(0, comma)),
      number: number == null ? null : _tokens(number.group(0)).join(),
      postalCode: postal == null ? null : _tokens(postal.group(0)).join(),
      state: _freeState.firstMatch(text)?.group(1),
    );
  }

  static final _postalCode = RegExp(r'\b\d{2}\.?\d{3}-?\d{3}\b');
  static final _freeNumber = RegExp(r'^\s*(?:\d{1,6}(?:\s?[a-z])?(?![a-z0-9])|s\s?/?\s?n(?![a-z0-9]))');
  static final _freeState = RegExp(
    r'[-/,]\s*(ac|al|ap|am|ba|ce|df|es|go|ma|mt|ms|mg|pa|pb|pr|pe|pi|rj|rn|rs|ro|rr|sc|sp|se|to)[\s,.\-]*$',
  );

  final List<String> street;
  final String? number;
  final List<String>? complement;
  final String? postalCode;
  final String? city;
  final String? state;

  String get key => [...street, number, postalCode ?? '$city/$state'].join(' ');

  /// Certamente outro lugar: um dado conhecido dos dois lados não bate.
  bool surelyNot(_Place other) {
    bool differ(String? a, String? b) => a != null && b != null && a != b;
    if (differ(number, other.number) || differ(postalCode, other.postalCode)) {
      return true;
    }
    if (number != null && other.number != null && !_alike(street, other.street)) {
      return true;
    }
    if (postalCode != null && other.postalCode != null) {
      return false; // mesmo CEP: a cidade pode estar escrita de outro jeito
    }
    final cities = (city, other.city);
    return differ(state, other.state) ||
        (cities.$1 != null && cities.$2 != null && !_alike(cities.$1!.split(' '), cities.$2!.split(' ')));
  }
}

/// Os nomes podem ser o mesmo? Aceita abreviação ("R."/"Rua", "Dr."/"Doutor") e palavra a menos ("das"). Número
/// precisa ser igual: "Rua 2" não é "Rua 21".
bool _alike(List<String> a, List<String> b) {
  final (short, long) = a.length <= b.length ? (a, b) : (b, a);
  var i = 0;
  for (final word in long) {
    if (i < short.length && _sameWord(short[i], word)) {
      i++;
    }
  }
  return i == short.length;
}

final _digit = RegExp(r'\d');

bool _sameWord(String a, String b) {
  if (a == b) {
    return true;
  }
  final (short, long) = a.length <= b.length ? (a, b) : (b, a);
  if (short.isEmpty || short[0] != long[0] || _digit.hasMatch(a) || _digit.hasMatch(b)) {
    return false;
  }
  var i = 0;
  for (final char in long.split('')) {
    if (i < short.length && short[i] == char) {
      i++;
    }
  }
  return i == short.length;
}

bool sameFields(Fields? a, Fields? b) =>
    a?.street == b?.street &&
    a?.number == b?.number &&
    a?.complement == b?.complement &&
    a?.district == b?.district &&
    a?.city == b?.city &&
    a?.state == b?.state &&
    a?.postalCode == b?.postalCode &&
    a?.parcelId == b?.parcelId;

/// A mesma linha do lote mudou entre duas respostas do servidor?
bool lineChanged(LineResponse? before, LineResponse? after) =>
    before?.resolution != after?.resolution || !sameFields(before?.fields, after?.fields);

/// Palavras de um texto para a busca: minúsculas, sem acento nem pontuação.
List<String> searchWords(String? text) => _tokens(text);

/// Linha do rascunho com o conteúdo do servidor. O texto original só vale enquanto ninguém mexeu na linha: uma linha
/// corrigida e depois aceita (`ACCEPTED`) guarda a correção nos campos.
String lineText(LineResponse line) {
  final raw = line.raw ?? '';
  final untouched = line.resolution == null || line.resolution == LineResponseResolution.pending;
  if (untouched && line.rawTruncated != true && raw.trim().isNotEmpty) {
    return raw.trim();
  }
  final f = line.fields;
  return AddressInput(
    street: f?.street ?? '',
    number: f?.number ?? '',
    complement: f?.complement ?? '',
    district: f?.district ?? '',
    city: f?.city ?? '',
    state: f?.state ?? '',
    postalCode: f?.postalCode ?? '',
    parcelId: f?.parcelId ?? '',
  ).toLine();
}

/// O endereço do servidor em poucas palavras, para a mensagem de conflito.
String shortAddress(Fields? f) => [
  f?.street,
  f?.number,
  f?.complement,
  f?.district,
  f?.city,
  f?.state,
  f?.postalCode,
].where((s) => s != null && s.trim().isNotEmpty).join(', ');

final _label = RegExp(r'^\s*(pedido|logradouro|numero|complemento|bairro|cidade|uf|cep)\s*:(.*)$');

/// Campos do formato rotulado do app ("Logradouro: … | Número: …"); null se o texto não está todo nesse formato.
Map<String, List<String>>? _labelled(String text) {
  final fields = <String, List<String>>{};
  for (final part in _fold(text).split('|')) {
    final match = _label.firstMatch(part);
    if (match == null || fields.containsKey(match.group(1))) {
      return null;
    }
    fields[match.group(1)!] = _tokens(match.group(2));
  }
  return fields;
}

List<String> _tokens(String? text) =>
    _fold(text ?? '')
        .replaceAllMapped(RegExp(r'\b(\d{2})\.?(\d{3})-(\d{3})\b'), (m) => '${m[1]}${m[2]}${m[3]}')
        .split(RegExp('[^a-z0-9]+'))
        .where((t) => t.isNotEmpty)
        .toList();

String _fold(String text) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const to = 'aaaaaeeeeiiiiooooouuuucn';
  final out = StringBuffer();
  for (final char in text.toLowerCase().split('')) {
    final i = from.indexOf(char);
    out.write(i < 0 ? char : to[i]);
  }
  return out.toString();
}

bool _equal(List<String> a, List<String> b) => a.length == b.length && a.join(' ') == b.join(' ');
