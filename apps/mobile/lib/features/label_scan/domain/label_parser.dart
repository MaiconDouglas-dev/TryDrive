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

  /// Mais de uma linha sem rótulo poderia ser o bairro (uma delas pode ser um nome): o campo fica vazio.
  districtUncertain,
}

/// Um endereço encontrado na etiqueta.
class LabelAddress {
  const LabelAddress({required this.input, required this.role, required this.doubts});

  final AddressInput input;
  final LabelRole role;
  final Set<LabelDoubt> doubts;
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
        if (current != null &&
            current.role != LabelRole.unknown &&
            current.role != marker.$1 &&
            current.lines.isEmpty) {
          columns = true;
        }
        current = _Block(marker.$1);
        blocks.add(current);
        line = marker.$2;
      }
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

  /// Indício de ordem embaralhada: a marcação (destinatário/remetente) deixa de valer e a pessoa escolhe.
  bool scrambled = false;

  /// Com [columns], só a própria linha do logradouro é usada: as seguintes podem ser da outra coluna.
  LabelAddress toAddress({required bool columns}) {
    final doubts = <LabelDoubt>{};
    var (:text, :district, :city, :uf, :cep) = _splitInline(lines[streetLine!]);
    var (street, number, noNumber, complement) = _splitStreet(text);
    var cepIncomplete = false;
    // Linhas sem rótulo entre o logradouro e a cidade: bairro só quando há uma única candidata.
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
            complement = _join(complement, value);
          case 'numero':
            final n = _numberPart.firstMatch(value);
            if (_sn.hasMatch(value)) {
              noNumber = true;
            } else if (number.isEmpty && n != null) {
              number = n.group(1)!;
              complement = _join(complement, _trimSeparators(n.group(2)!));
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
          district = cityUf.$3;
        }
        continue;
      }
      if (_complementStart.hasMatch(line)) {
        complement = _join(complement, line);
        continue;
      }
      if (city.isEmpty && _hasWord.hasMatch(line) && !RegExp(r'\d{3,}').hasMatch(line)) {
        districtCandidates.add(line);
      }
    }
    if (district.isEmpty && districtCandidates.length == 1) {
      district = districtCandidates.single;
    } else if (district.isEmpty && districtCandidates.length > 1) {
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
  r'(?<![/\wÀ-ú])(?=(?:endere[çc]o|bairro|cidade|munic[íi]pio|uf|estado|complemento|n[úu]mero|cep)\s*(?:/\s*uf\s*)?:)',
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
final _cpf = RegExp(r'\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b');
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
    _cpf.hasMatch(line) ||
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
      final district = parts.length >= 2 && isPlace(parts.last) && !_personOrNote.hasMatch(parts.last)
          ? parts.removeLast()
          : '';
      return (text: parts.join(', '), district: district, city: city, uf: uf, cep: cep);
    }
  }
  return (text: text, district: '', city: '', uf: '', cep: cep);
}

/// "Rua X, 123, apto 4" / "Rua X 123" / "Rua 10, 250" / "Rua X, S/N" → (logradouro, número, S/N, complemento).
(String, String, bool, String) _splitStreet(String text) {
  final parts = text.split(',').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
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
  return (street.trim(), number, noNumber, rest.fold('', _join));
}

/// "Bairro: X", "Cidade: Y", "UF: SP", "Complemento: …", "Número: 12".
(String, String)? _labelled(String line) {
  final m = RegExp(
    r'^(bairro|cidade(?:\s*/\s*uf)?|munic[íi]pio(?:\s*/\s*uf)?|uf|estado|complemento|compl\.?|n[úu]mero|n[º°o.])\s*:\s*(.+)$',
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
  if (key.startsWith('compl')) return ('complemento', value);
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
