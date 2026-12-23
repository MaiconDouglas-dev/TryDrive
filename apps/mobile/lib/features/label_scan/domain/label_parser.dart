import '../../address_entry/domain/address_input.dart';

/// Papel do endereço na etiqueta.
enum LabelRole { recipient, sender, unknown }

/// O que a leitura não conseguiu garantir. A tela mostra cada dúvida no campo correspondente; nada é inventado.
enum LabelDoubt {
  /// Nenhum número nem "S/N" junto do logradouro.
  numberMissing,

  /// Havia um CEP com dígitos faltando: o campo fica vazio para a pessoa completar.
  postalCodeIncomplete,

  /// Nenhum CEP na etiqueta.
  postalCodeMissing,

  /// Cidade ou UF não encontradas.
  localityMissing,

  /// Trechos sem rótulo que podem ser bairro, complemento ou o nome de alguém ([LabelAddress.uncertain]): ficam fora
  /// do endereço até a pessoa decidir.
  districtUncertain,
}

/// Um endereço encontrado na etiqueta.
class LabelAddress {
  const LabelAddress({required this.input, required this.role, required this.doubts, this.uncertain = const []});

  final AddressInput input;
  final LabelRole role;
  final Set<LabelDoubt> doubts;

  /// Trechos não identificados com segurança. Só para a tela perguntar o que são; não fazem parte de [input].
  final List<String> uncertain;
}

/// Resultado da leitura de uma etiqueta. Só campos de entrega: nome, CPF, telefone e outros textos ficam de fora.
class LabelReading {
  const LabelReading(this.addresses, {this.columns = false, this.recipientMissing = false});

  final List<LabelAddress> addresses;

  /// Remetente e destinatário lado a lado: as linhas das colunas se misturam e a marcação não vale.
  final bool columns;

  /// A etiqueta marca o destinatário, mas o endereço dele não foi lido: os outros endereços não servem de sugestão.
  final bool recipientMissing;

  /// Nada parecido com um endereço (imagem ilegível, fora de foco ou sem etiqueta).
  bool get unreadable => addresses.isEmpty;

  /// O destinatário, quando não há dúvida sobre qual é. Null = a pessoa precisa escolher.
  LabelAddress? get recipient {
    if (columns || recipientMissing) {
      return null;
    }
    final marked = addresses.where((a) => a.role == LabelRole.recipient).toList();
    if (marked.length == 1) {
      return marked.single;
    }
    // Um único endereço sem marcação também serve; com remetente ou outro endereço, nunca se escolhe em silêncio.
    if (marked.isEmpty && addresses.length == 1 && addresses.single.role == LabelRole.unknown) {
      return addresses.single;
    }
    return null;
  }

  bool get needsChoice => !unreadable && recipient == null;
}

/// Monta os endereços a partir das linhas reconhecidas na etiqueta (ordem de leitura, de cima para baixo).
///
/// Heurística local e determinística: separa blocos por marcadores ("Destinatário", "Remetente"…) e por logradouro
/// novo depois de um bloco completo; em cada bloco, extrai logradouro, número ou S/N, complemento, bairro, cidade,
/// UF e CEP. Na dúvida, o campo fica vazio e a tela avisa. O texto bruto não é guardado.
LabelReading parseLabel(List<String> rawLines) {
  final blocks = <_Block>[];
  _Block? current;
  var columns = false;
  for (final raw in rawLines) {
    for (final part in raw.split(_labelStart)) {
      var line = part.replaceAll(RegExp(r'\s+'), ' ').trim();
      for (var marker = _marker(line); marker != null; marker = _marker(line)) {
        // Dois marcadores diferentes sem nada entre eles: cabeçalhos de colunas lado a lado.
        if (current != null && current.role != LabelRole.unknown && current.role != marker.$1 && !current.touched) {
          columns = true;
        }
        current = _Block(marker.$1);
        blocks.add(current);
        line = marker.$2;
      }
      if (line.isEmpty) {
        continue;
      }
      current?.touched = true;
      // Documentos, contatos, nomes e observações saem antes de qualquer interpretação.
      line = _scrub(line);
      if (line.isEmpty) {
        continue;
      }
      final street = _isStreet(line);
      if (current == null || (street && current.streetLine != null)) {
        current = _Block(LabelRole.unknown);
        blocks.add(current);
      }
      current.lines.add(line);
      if (street) {
        current.streetLine = current.lines.length - 1;
      } else if (current.streetLine == null && !_ignored(line) && (_findCep(line) != null || _cityUf(line) != null)) {
        // CEP ou cidade antes do logradouro: ordem de leitura não confiável (foto girada, colunas).
        current.scrambled = true;
      }
    }
  }
  final marked = blocks.where((b) => b.role == LabelRole.recipient);
  return LabelReading(
    [
      for (final block in blocks)
        if (block.streetLine != null) block.toAddress(columns: columns),
    ],
    columns: columns,
    recipientMissing: !columns && marked.isNotEmpty && marked.every((b) => b.streetLine == null),
  );
}

class _Block {
  _Block(this.role);

  final LabelRole role;
  final lines = <String>[];
  int? streetLine;

  /// Já teve alguma linha, mesmo que descartada (documento, telefone).
  bool touched = false;

  /// Indício de ordem embaralhada: a marcação (destinatário/remetente) deixa de valer e a pessoa escolhe.
  bool scrambled = false;

  /// Com [columns], só a própria linha do logradouro é usada: as seguintes podem ser da outra coluna.
  LabelAddress toAddress({required bool columns}) {
    final doubts = <LabelDoubt>{};
    var (:text, :district, :city, :uf, :cep) = _splitInline(lines[streetLine!]);
    var (street, number, noNumber, rest) = _splitStreet(text);
    var complement = '';
    var cepIncomplete = false;
    // Trechos que não são complemento reconhecido.
    final uncertain = <String>[];
    // Sobras de um complemento rotulado: sempre viram pergunta, nunca bairro automático.
    final labelledRest = <String>[];
    void addComplement(String part, {List<String>? leftover}) {
      final (known, other) = _splitComplement(part);
      complement = _join(complement, known);
      if (other.isNotEmpty) {
        (leftover ?? uncertain).add(other);
      }
    }

    rest.forEach(addComplement);
    // Linhas sem rótulo entre o logradouro e a cidade: bairro só quando há uma única candidata, e reconhecível.
    final districtCandidates = <String>[];
    for (final raw in columns ? const <String>[] : lines.skip(streetLine! + 1)) {
      if (_ignored(raw)) {
        continue;
      }
      var line = raw;
      final found = _findCep(line);
      if (found != null) {
        // O primeiro CEP vale; só um formato mais confiável (rótulo "CEP", hífen) o substitui.
        if (cep == null || found.strength > cep.strength) {
          cep = found;
        }
        line = line.replaceFirst(found.text, '');
      } else if (_cepLabel.hasMatch(line)) {
        cepIncomplete = true;
        line = line.replaceFirst(RegExp(r'CEP\s*[.:]*\s*[\d.\-\s]*', caseSensitive: false), '');
      }
      line = _trimSeparators(line);
      if (line.isEmpty) {
        continue;
      }
      final labelled = _labelled(line);
      if (labelled != null) {
        final (key, value) = labelled;
        switch (key) {
          case 'bairro':
            district = value;
          case 'cidade':
            final cityUf = _cityUf(value) ?? _cityUfLoose(value);
            city = cityUf?.$1 ?? value;
            uf = cityUf?.$2 ?? uf;
          case 'uf':
            uf = _toUf(value);
          case 'complemento':
            // O rótulo não garante o conteúdo: "apto 8 Fulano" traz o nome junto (CTO 013-A).
            for (final part in value.split(',')) {
              addComplement(part, leftover: labelledRest);
            }
          case 'numero':
            final n = _numberPart.firstMatch(value);
            if (_sn.hasMatch(value)) {
              noNumber = true;
            } else if (number.isEmpty && n != null) {
              number = n.group(1)!;
              addComplement(n.group(2)!);
            }
        }
        continue;
      }
      final cityUf = _cityUf(line) ?? _cityUfLoose(line);
      if (cityUf != null) {
        city = city.isEmpty ? cityUf.$1 : city;
        uf = uf.isEmpty ? cityUf.$2 : uf;
        // "Bairro - Cidade/UF" na mesma linha.
        if (cityUf.$3.isNotEmpty && district.isEmpty) {
          districtCandidates.add(cityUf.$3);
        }
        continue;
      }
      if (_complementStart.hasMatch(line)) {
        line.split(',').forEach(addComplement);
        continue;
      }
      if (city.isEmpty && _hasWord.hasMatch(line) && !RegExp(r'\d{3,}').hasMatch(line)) {
        districtCandidates.add(line);
      }
    }
    if (district.isEmpty) {
      uncertain.addAll(districtCandidates);
      if (uncertain.length == 1 && _districtStart.hasMatch(uncertain.single)) {
        district = uncertain.removeLast();
      }
    }
    uncertain.addAll(labelledRest);
    if (uncertain.isNotEmpty) {
      doubts.add(LabelDoubt.districtUncertain);
    }
    if (!noNumber && number.isEmpty) {
      doubts.add(LabelDoubt.numberMissing);
    }
    if (cep == null) {
      doubts.add(cepIncomplete ? LabelDoubt.postalCodeIncomplete : LabelDoubt.postalCodeMissing);
    }
    if (city.isEmpty || uf.isEmpty) {
      doubts.add(LabelDoubt.localityMissing);
    }
    return LabelAddress(
      input: AddressInput(
        street: street,
        number: number,
        noNumber: noNumber,
        complement: complement,
        district: district,
        city: city,
        state: uf,
        postalCode: cep?.digits ?? '',
      ),
      role: scrambled || columns ? LabelRole.unknown : role,
      doubts: doubts,
      uncertain: uncertain.toSet().toList(),
    );
  }
}

const _ufNames = {
  'acre': 'AC', 'alagoas': 'AL', 'amapa': 'AP', 'amazonas': 'AM', 'bahia': 'BA', 'ceara': 'CE', //
  'distrito federal': 'DF', 'espirito santo': 'ES', 'goias': 'GO', 'maranhao': 'MA', 'mato grosso': 'MT',
  'mato grosso do sul': 'MS', 'minas gerais': 'MG', 'para': 'PA', 'paraiba': 'PB', 'parana': 'PR',
  'pernambuco': 'PE', 'piaui': 'PI', 'rio de janeiro': 'RJ', 'rio grande do norte': 'RN',
  'rio grande do sul': 'RS', 'rondonia': 'RO', 'roraima': 'RR', 'santa catarina': 'SC', 'sao paulo': 'SP',
  'sergipe': 'SE', 'tocantins': 'TO',
};
final _ufs = _ufNames.values.toSet();

/// Rótulos que começam um campo novo na mesma linha ("Bairro: X Cidade: Y UF: SP").
final _labelStart = RegExp(
  r'(?<![/\wÀ-ú])(?=(?:endere[çc]o|bairro|cidade|munic[íi]pio|uf|estado|complemento|compl\.?|n[úu]mero|cep)\s*(?:/\s*uf\s*)?:)',
  caseSensitive: false,
);
final _recipientMarker = RegExp(
  r'^(?:destinat[áa]rio(?:\s*\(a\))?|dest\.|dest(?=\s*:)|entregar\s+(?:a|para)|para(?!\s+de\s))(?=[\s:\-]|$)\s*[:\-]?\s*',
  caseSensitive: false,
);
final _senderMarker = RegExp(
  r'^(remetente|rem\.|devolu[çc][ãa]o|origem|de)\s*[:\-]\s*|^(remetente|devolu[çc][ãa]o)(?=\s|$)\s*',
  caseSensitive: false,
);
final _streetStart = RegExp(
  r'^(?:endere[çc]o\s*:\s*)?(?:r\.\s*\S|(?:rua|avenida|av\.?|alameda|al\.|travessa|tv\.|trav\.|estrada|estr\.|rodovia|'
  r'rod\.|pra[çc]a|p[çc]a\.?|largo|viela|via|servid[ãa]o)\s)',
  caseSensitive: false,
);

/// Abreviação sem ponto ("R FLORES, 123"): só com número ou S/N, para não confundir com nome de pessoa.
final _streetAbbreviated = RegExp(
  r'^(?:endere[çc]o\s*:\s*)?(?:r|al|tv|trav|est|estr|rod|pc)\s+\S.*(?:\d|\bs\s*/\s*n\b)',
  caseSensitive: false,
);

/// Só o tipo da via, ou algo cujo número seguinte não é o da casa ("Rua" 10, "Rodovia BR" 101, "km" 12, "Lote" 3).
final _numberBelongsToName = RegExp(
  r'^(?:rua|r|avenida|av|alameda|al|travessa|tv|trav|estrada|estr?|rodovia|rod|pra[çc]a|p[çc]a?|largo|viela|via|'
  r'servid[ãa]o)\.?$|^(?:rodovia|rod\.?|estrada|estr?\.?)\s+[a-z]{2}$|'
  r'\b(?:km|quadra|qd|lote|lt|bloco|bl|apto|apt|ap|casa|loja|sala)\.?$',
  caseSensitive: false,
);
final _cep = RegExp(
  r'(CEP\s*[.:]*\s*)?(?<!\d)(?<!\d[./\-])(\d{2}\.?\d{3})([\-.\s]?)(\d{3})(?![\d/]|[.\-]\d)',
  caseSensitive: false,
);
final _cepLabel = RegExp(r'CEP\s*[.:]*\s*\d', caseSensitive: false);
final _sn = RegExp(r'^s\s*/?\s*n[º°o]?\.?$', caseSensitive: false);
final _complementStart = RegExp(
  r'^(apto|apt\.?|ap\.|apartamento|bloco|bl\.?|casa(?=\s*$|\s+(?:\d|fundos|frente|\w$))|fundos|sala|conj\.?|conjunto|'
  r'lote|quadra|qd\.?|andar|torre|sobreloja|loja)(?![\wÀ-ú])',
  caseSensitive: false,
);
final _numberPart = RegExp(r'^(?:n[º°o.]?\s*)?(\d{1,6}[A-Za-z]?)\b\s*(.*)$', caseSensitive: false);

/// Número da casa logo depois da vírgula: o que vinha antes é nome da via ("Rua Projetada 5, 120").
final _numberAlone = RegExp(
  r'^(?:n[º°o.]?\s*)?\d{1,6}[A-Za-z]?(?:\s*[\-–].*|\s+(?:apto|apt|ap|bloco|bl|casa|sala|loja|fundos)\b.*)?$',
  caseSensitive: false,
);
final _hasWord = RegExp(r'[A-Za-zÀ-ú]{3}');
final _phone = RegExp(r'(\(?\b\d{2}\)?\s?)?\b9?\d{4}[\-\s]?\d{4}\b');
final _ignoredLabel = RegExp(
  r'^(nome|cpf|cnpj|tel|telefone|fone|celular|cel|e-?mail|nf|nota|peso|volume|pedido|rastreio|c[óo]digo|contrato|'
  r'ag[êe]ncia)\b',
  caseSensitive: false,
);

/// Nome de quem recebe e observações: podem identificar uma pessoa e não são campo de endereço.
final _personOrNote = RegExp(
  r'^(?:a\s*/\s*c|a\.c\.|aos?\s+cuidados|recebedor|contato|respons[áa]vel|refer[êe]ncia|ref\.|ponto\s+de\s+ref|obs)'
  r'(?![\wÀ-ú])',
  caseSensitive: false,
);

/// "Rua X 45 apto 8": o complemento depois do número, sem vírgula.
final _gluedComplement = RegExp(
  r'(?<=\d[A-Za-z]?)\s+(?=(?:apto|apt|ap|apartamento|bloco|bl|casa|sala|loja|conj|fundos)\b)',
  caseSensitive: false,
);

/// Complemento de formato conhecido no começo do trecho ("apto 8 bloco B", "2 andar", "Casa 2 Fundos").
final _complementUnits = RegExp(
  r'^(?:(?:(?:apartamento|apto|apt|ap|bloco|bl|casa|sala|conjunto|conj|cj|lote|lt|quadra|qd|andar|torre|loja|box|'
  r'unidade|galp[ãa]o|pavimento|pav)\.?\s*(?:n[º°o.]\s*)?(?:\d+[A-Za-z]?(?:[/\-]\w{1,4})?|[A-Za-z])|'
  r'\d+\s*[ºª°]?\s*(?:andar|pavimento|pav)|\d{1,5}[A-Za-z]?|[A-Za-z]|casa|loja|sobreloja|fundos|frente|t[ée]rreo|'
  r'portaria|sobrado|subsolo|recep[çc][ãa]o|norte|sul|leste|oeste|superior|inferior)(?![\wÀ-ú])[\s,/\-–.]*)+',
  caseSensitive: false,
);

/// Nome de prédio: complemento legítimo mesmo sem número.
final _building = RegExp(r'^(?:edif[íi]cio|ed\.?|pr[ée]dio|condom[íi]nio|cond\.?)\s+\S', caseSensitive: false);

/// Palavras que iniciam nomes de bairro. Sem elas não dá para diferenciar um bairro do nome de uma pessoa.
final _districtStart = RegExp(
  r'^(?:jardim|jd\.?|vila|vl\.?|parque|pq\.?|centro|distrito|setor|conjunto|residencial|n[úu]cleo|ch[áa]cara|s[íi]tio|'
  r'loteamento|zona|alto|morro|cidade|nova|novo|santa|santo|s[ãa]o|recanto|portal|bosque|campo|barra|praia|ilha|'
  r'bairro|cohab|quinta|granja|vale|lagoa|povoado)(?![\wÀ-ú])',
  caseSensitive: false,
);

/// Dados que identificam uma pessoa, em qualquer ponto da linha: documento, e-mail e telefone, com ou sem rótulo.
final _personalData = [
  RegExp(r'(?:\be-?mail\s*:?\s*)?[\w.+\-]+\s?@\s?[\w.\-]+', caseSensitive: false),
  RegExp(
    r'\b(?:cpf\s*/\s*cnpj|cpf|cnpj|rg)\b\s*(?:n[º°o.]\s*)?[:.]?\s*'
    r'(?:\d{2}[.\s]?\d{3}[.\s]?\d{3}\s?/\s?\d{4}[\-\s]?\d{2}|\d{3}[.\s]?\d{3}[.\s]?\d{3}[\-\s]?\d{2}|[\d*.\-/xX]*)',
    caseSensitive: false,
  ),
  RegExp(r'(?<!\d)\d{2}\.?\d{3}\.?\d{3}/\d{4}-?\d{2}(?!\d)'),
  RegExp(r'(?<!\d)\d{3}\.\d{3}\.\d{3}[\-\s]?\d{2}(?!\d)'),
  RegExp(
    r'\b(?:telefone|tel|fone|celular|cel|whatsapp|whats|zap)\b\.?\s*:?\s*(?:\+?55\s*)?(?:\(?\d{2}\)?\s*)?'
    r'9?\s?\d{4}[\-\s.]?\d{4}(?!\d)',
    caseSensitive: false,
  ),
  RegExp(r'(?:\+?55\s*)?\(\s*\d{2}\s*\)\s*9?\s?\d{4}[\-\s.]?\d{4}(?!\d)'),
  RegExp(r'(?:(?<=(?:^|[,;|:])\s*)\d{2}\s+)?(?<![\d.\-])(?:9\d{4}[\-\s]|\d{4}-)\d{4}(?!\d)'),
  RegExp(r'(?<!\d)\d{9,}(?!\d)'),
];

/// Pessoa ou contato: sai até o próximo separador, complemento ou campo.
final _personFragment = RegExp(
  r'(?:\ba\s*/\s*c\b\s*:?|\ba\.\s?c\.|\baos?\s+cuidados\b|'
  r'\b(?:nome|cliente|comprador|recebedor|contato|respons[áa]vel|telefone|tel|fone|celular|cel|whatsapp|e-?mail)\s*:)'
  r'.*?(?=[,;|]|\s[\-–]\s|\s(?:apto|apt|ap|apartamento|bloco|casa|fundos)\b|\bcep\b|$)',
  caseSensitive: false,
);

/// Observação livre: sai até o fim da linha (vírgulas fazem parte dela).
final _noteFragment = RegExp(
  r'\b(?:obs(?:erva[çc][ãa]o|erva[çc][õo]es)?|refer[êe]ncia|ref|ponto\s+de\s+refer[êe]ncia)\s*\.?\s*:.*$',
  caseSensitive: false,
);

/// Tira da linha os trechos com dado pessoal ou observação e preserva o resto.
String _scrub(String line) {
  var text = line;
  for (final pattern in [_noteFragment, ..._personalData, _personFragment]) {
    text = text.replaceAll(pattern, ' ');
  }
  return text == line
      ? line
      : _trimSeparators(text.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'(?:\s*,\s*)+'), ', '));
}

/// Separa o complemento reconhecido do que sobra no trecho ("apto 8 Fulano" → "apto 8" e "Fulano").
(String, String) _splitComplement(String part) {
  final text = _trimSeparators(part);
  if (_building.hasMatch(text)) {
    return (text, '');
  }
  final units = _complementUnits.stringMatch(text) ?? '';
  final other = _trimSeparators(text.substring(units.length));
  return (_trimSeparators(units), _hasWord.hasMatch(other) && !_personOrNote.hasMatch(other) ? other : '');
}

(LabelRole, String)? _marker(String line) {
  final r = _recipientMarker.firstMatch(line);
  if (r != null) {
    return (LabelRole.recipient, line.substring(r.end).trim());
  }
  final s = _senderMarker.firstMatch(line);
  if (s != null) {
    return (LabelRole.sender, line.substring(s.end).trim());
  }
  return null;
}

bool _isStreet(String line) => _streetStart.hasMatch(line) || _streetAbbreviated.hasMatch(line);

/// Linhas que não são de endereço: documentos, contato, nota fiscal, código de rastreio, nomes e observações.
bool _ignored(String line) =>
    _ignoredLabel.hasMatch(line) ||
    _personOrNote.hasMatch(line) ||
    (_phone.hasMatch(line) && _findCep(line) == null && !_hasWord.hasMatch(line));

typedef _Cep = ({String text, String digits, int strength});

/// CEP da linha. Força 3 = com o rótulo "CEP"; 2 = com hífen; 1 = 8 dígitos sozinhos ou ao lado da cidade/UF.
/// Oito dígitos no meio de outro texto (contrato, código) não são CEP.
_Cep? _findCep(String line) {
  _Cep? best;
  for (final m in _cep.allMatches(line)) {
    final rest = _trimSeparators(line.replaceFirst(m.group(0)!, ''));
    final strength = m.group(1) != null
        ? 3
        : m.group(3) == '-'
        ? 2
        : rest.isEmpty || _cityUf(rest) != null || _cityUfLoose(rest) != null
        ? 1
        : 0;
    if (strength > (best?.strength ?? 0)) {
      best = (text: m.group(0)!, digits: '${m.group(2)!.replaceAll('.', '')}${m.group(4)}', strength: strength);
    }
  }
  return best;
}

String _trimSeparators(String text) => text.replaceAll(RegExp(r'^[\s,;|\-–]+|[\s,;|\-–]+$'), '');

/// Endereço inteiro na linha do logradouro: "Rua X, 123 - Bairro - Cidade/UF - CEP".
({String text, String district, String city, String uf, _Cep? cep}) _splitInline(String line) {
  var text = line.replaceFirst(RegExp(r'^endere[çc]o\s*:\s*', caseSensitive: false), '');
  final cep = _findCep(text);
  if (cep != null) {
    text = text.replaceFirst(cep.text, '');
  }
  text = _trimSeparators(text);
  final end = RegExp(r'^(.*?)(?:\s*[\-–/,]\s*([A-Za-z]{2})|\s+([A-Z]{2}))$').firstMatch(text);
  final uf = (end?.group(2) ?? end?.group(3) ?? '').toUpperCase();
  if (end != null && _ufs.contains(uf)) {
    final parts = end.group(1)!.split(RegExp(r'\s*,\s*|\s+[\-–]\s*|\s*[\-–]\s+')).where((p) => p.isNotEmpty).toList();
    bool isPlace(String p) => _hasWord.hasMatch(p) && !RegExp(r'\d').hasMatch(p) && !_complementStart.hasMatch(p);
    if (parts.length >= 2 && isPlace(parts.last)) {
      final city = parts.removeLast();
      // Sem palavra de bairro reconhecida, o trecho fica na linha e vira dúvida (pode ser um nome).
      final district = parts.length >= 2 && _districtStart.hasMatch(parts.last) ? parts.removeLast() : '';
      return (text: parts.join(', '), district: district, city: city, uf: uf, cep: cep);
    }
  }
  return (text: text, district: '', city: '', uf: '', cep: cep);
}

/// "Rua X, 123, apto 4" / "Rua X 123" / "Rua 10, 250" / "Rua X, S/N" → (logradouro, número, S/N, demais trechos).
(String, String, bool, List<String>) _splitStreet(String text) {
  final parts = text
      .replaceAll(_gluedComplement, ', ')
      .split(',')
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  var street = parts.isEmpty ? text : parts.first;
  var number = '';
  var noNumber = false;
  final rest = <String>[];
  // Número colado ao logradouro, sem vírgula ("Rua das Flores 123"), se não fizer parte do nome da via.
  final glued = RegExp(r'^(.*?\S)\s+(?:n[º°o]?\.?\s*)?(\d{1,6}[A-Za-z]?)$', caseSensitive: false).firstMatch(street);
  final numberFollows = parts.length > 1 && (_numberAlone.hasMatch(parts[1]) || _sn.hasMatch(parts[1]));
  if (glued != null && !numberFollows && !_numberBelongsToName.hasMatch(glued.group(1)!)) {
    street = glued.group(1)!.trim();
    number = glued.group(2)!;
  }
  for (final part in parts.skip(1)) {
    final n = _numberPart.firstMatch(part);
    if (number.isEmpty && !noNumber && n != null) {
      number = n.group(1)!;
      rest.add(_trimSeparators(n.group(2)!));
    } else if (number.isEmpty && !noNumber && _sn.hasMatch(part)) {
      noNumber = true;
    } else {
      rest.add(part);
    }
  }
  return (street.trim(), number, noNumber, rest);
}

/// "Bairro: X", "Cidade: Y", "UF: SP", "Complemento: …", "Número: 12".
(String, String)? _labelled(String line) {
  // "Compl. apto 8" e "Complemento apto 8": o rótulo do complemento também aparece sem dois-pontos.
  final complement = RegExp(r'^(?:complemento|compl)\b[\s.:\-]*(.*)$', caseSensitive: false).firstMatch(line);
  if (complement != null) {
    return ('complemento', _trimSeparators(complement.group(1)!));
  }
  final m = RegExp(
    r'^(bairro|cidade(?:\s*/\s*uf)?|munic[íi]pio(?:\s*/\s*uf)?|uf|estado|n[úu]mero|n[º°o.])\s*:\s*(.+)$',
    caseSensitive: false,
  ).firstMatch(line);
  if (m == null) {
    return null;
  }
  final key = m.group(1)!.toLowerCase();
  final value = _trimSeparators(m.group(2)!);
  if (key.startsWith('bairro')) return ('bairro', value);
  if (key.startsWith('cidade') || key.startsWith('munic')) return ('cidade', value);
  if (key == 'uf' || key == 'estado') return ('uf', value);
  return ('numero', value);
}

/// "SP" ou "São Paulo" → "SP"; desconhecido → vazio (vira dúvida, não um valor inválido).
String _toUf(String value) {
  final upper = value.toUpperCase();
  if (_ufs.contains(upper)) {
    return upper;
  }
  const from = 'áàâãéêíóôõúç';
  const to = 'aaaaeeiooouc';
  final plain = value.toLowerCase().split('').map((c) => from.contains(c) ? to[from.indexOf(c)] : c).join();
  return _ufNames[plain] ?? '';
}

/// "Cidade - UF", "Cidade/UF", "Bairro - Cidade/UF" → (cidade, UF, bairro).
(String, String, String)? _cityUf(String line) =>
    _localityOf(RegExp(r'^(.*?)\s*[\-–/]\s*([A-Za-z]{2})\.?$').firstMatch(line));

/// "Cidade UF" ou "Cidade, UF", sem traço: só com a sigla em maiúsculas e sem números na linha.
(String, String, String)? _cityUfLoose(String line) =>
    _localityOf(RegExp(r'^(\D{3,}?)[\s,]+([A-Z]{2})\.?$').firstMatch(line));

(String, String, String)? _localityOf(RegExpMatch? m) {
  if (m == null || !_ufs.contains(m.group(2)!.toUpperCase())) {
    return null;
  }
  final uf = m.group(2)!.toUpperCase();
  final head = m.group(1)!.trim();
  final split = RegExp(r'^(.*?)\s+[\-–]\s+(.+)$').firstMatch(head);
  return split != null ? (split.group(2)!.trim(), uf, split.group(1)!.trim()) : (head, uf, '');
}

/// Junta complementos, sem vazios e sem nome de pessoa ou observação.
String _join(String a, String b) => b.isEmpty || _personOrNote.hasMatch(b) ? a : (a.isEmpty ? b : '$a, $b');
