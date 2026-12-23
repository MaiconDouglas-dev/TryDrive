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

/// A linha [line] do rascunho parece ser a mesma entrega que [input]? Mesmo logradouro, número e complemento, sem CEP
/// ou cidade diferentes. Serve só para avisar: na dúvida com texto livre, avisa.
bool sameDelivery(AddressInput input, String line) {
  final a = _labelled(input.toLine())!;
  List<String> of(Map<String, List<String>> fields, String key) => fields[key] ?? const [];
  final b = _labelled(line);
  if (b == null) {
    final start = [...of(a, 'logradouro'), ...of(a, 'numero')];
    final text = _tokens(line);
    return text.length >= start.length && _equal(text.sublist(0, start.length), start);
  }
  bool compatible(String key) => of(a, key).isEmpty || of(b, key).isEmpty || _equal(of(a, key), of(b, key));
  return const ['logradouro', 'numero', 'complemento'].every((k) => _equal(of(a, k), of(b, k))) &&
      compatible('cep') &&
      compatible('cidade');
}

/// Quantos lugares diferentes há nas linhas (logradouro e número): encomendas no mesmo lugar são uma parada só.
int distinctPlaces(Iterable<String> lines) => {
  for (final line in lines)
    if (_labelled(line) case final fields?)
      [...?fields['logradouro'], ...?fields['numero']].join(' ')
    else
      _tokens(line.split(',').take(2).join(' ')).join(' '),
}.length;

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

/// Linha do rascunho com o conteúdo do servidor. O texto original só vale enquanto a linha não foi corrigida.
String lineText(LineResponse line) {
  final raw = line.raw ?? '';
  if (line.resolution != LineResponseResolution.fixed && line.rawTruncated != true && raw.trim().isNotEmpty) {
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
