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
  const LabelReading(this.addresses);

  final List<LabelAddress> addresses;

  /// Nada parecido com um endereço (imagem ilegível, fora de foco ou sem etiqueta).
  bool get unreadable => addresses.isEmpty;

  /// O destinatário, quando não há dúvida sobre qual é. Null = a pessoa precisa escolher.
  LabelAddress? get recipient {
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
/// UF e CEP. O texto bruto não é guardado.
LabelReading parseLabel(List<String> rawLines) {
  final blocks = <_Block>[];
  _Block? current;
  for (final raw in rawLines) {
    var line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (line.isEmpty) {
      continue;
    }
    final marker = _marker(line);
    if (marker != null) {
      current = _Block(marker.$1);
      blocks.add(current);
      line = marker.$2;
      if (line.isEmpty) {
        continue;
      }
    }
    final street = _isStreet(line);
    if (current == null || (street && current.streetLine != null)) {
      current = _Block(LabelRole.unknown);
      blocks.add(current);
    }
    current.lines.add(line);
    if (street && current.streetLine == null) {
      current.streetLine = current.lines.length - 1;
    }
    if (_cep.hasMatch(line) || _cityUf(line) != null) {
      if (current.streetLine == null) {
        // CEP ou cidade antes do logradouro: ordem de leitura não confiável (foto girada, colunas).
        current.scrambled = true;
      }
    }
  }
  return LabelReading([
    for (final block in blocks)
      if (block.streetLine != null) block.toAddress(),
  ]);
}

class _Block {
  _Block(this.role);

  final LabelRole role;
  final lines = <String>[];
  int? streetLine;

  /// Indício de ordem embaralhada: a marcação (destinatário/remetente) deixa de valer e a pessoa escolhe.
  bool scrambled = false;

  LabelAddress toAddress() {
    final doubts = <LabelDoubt>{};
    final streetText = _stripLabel(lines[streetLine!]);
    var (street, number, noNumber, complement) = _splitStreet(streetText);
    var district = '';
    var city = '';
    var uf = '';
    var cep = '';
    var cepIncomplete = false;
    for (var i = streetLine! + 1; i < lines.length; i++) {
      var line = lines[i];
      if (_ignored(line)) {
        continue;
      }
      final full = _cep.firstMatch(line);
      if (full != null) {
        cep = '${full.group(1)}${full.group(2)}';
        line = line.replaceFirst(full.group(0)!, '').trim();
      } else if (_cepLabel.hasMatch(line)) {
        cepIncomplete = true;
        line = line.replaceFirst(RegExp(r'CEP\s*:?\s*[\d.\-\s]*', caseSensitive: false), '').trim();
      }
      line = line.replaceAll(RegExp(r'^[\s,\-–]+|[\s,\-–]+$'), '');
      if (line.isEmpty) {
        continue;
      }
      final labelled = _labelled(line);
      if (labelled != null) {
        switch (labelled.$1) {
          case 'bairro':
            district = labelled.$2;
          case 'cidade':
            city = labelled.$2;
          case 'uf':
            uf = labelled.$2.toUpperCase();
          case 'complemento':
            complement = _join(complement, labelled.$2);
          case 'numero':
            final n = labelled.$2;
            if (_sn.hasMatch(n)) {
              noNumber = true;
            } else if (number.isEmpty) {
              number = n;
            }
        }
        continue;
      }
      final cityUf = _cityUf(line);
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
      // Entre o logradouro e a cidade, sem outro papel: bairro (só o primeiro; o resto é ignorado).
      if (district.isEmpty && city.isEmpty && !RegExp(r'\d{3,}').hasMatch(line)) {
        district = line;
      }
    }
    if (!noNumber && number.isEmpty) {
      doubts.add(LabelDoubt.numberMissing);
    }
    if (cep.isEmpty) {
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
        postalCode: cep,
      ),
      role: scrambled ? LabelRole.unknown : role,
      doubts: doubts,
    );
  }
}

final _ufs = {
  'AC', 'AL', 'AP', 'AM', 'BA', 'CE', 'DF', 'ES', 'GO', 'MA', 'MT', 'MS', 'MG', 'PA', 'PB', 'PR', 'PE', 'PI', //
  'RJ', 'RN', 'RS', 'RO', 'RR', 'SC', 'SP', 'SE', 'TO',
};

final _recipientMarker = RegExp(
  r'^(destinat[áa]rio|dest\.|entregar\s+(?:a|para)|para)(?=[\s:\-]|$)\s*[:\-]?\s*',
  caseSensitive: false,
);
final _senderMarker = RegExp(
  r'^(remetente|rem\.|devolu[çc][ãa]o|origem|de)\s*[:\-]\s*|^(remetente|devolu[çc][ãa]o)(?=\s|$)\s*',
  caseSensitive: false,
);
final _streetStart = RegExp(
  r'^(?:endere[çc]o\s*:\s*)?(rua|r\.|avenida|av\.?|alameda|al\.|travessa|tv\.|trav\.|estrada|estr\.|rodovia|rod\.|'
  r'pra[çc]a|p[çc]a\.?|largo|viela|via|servid[ãa]o|rua\.)\s',
  caseSensitive: false,
);
final _cep = RegExp(r'(?:CEP\s*:?\s*)?\b(\d{5})[\-.\s]?(\d{3})\b', caseSensitive: false);
final _cepLabel = RegExp(r'CEP\s*:?\s*\d', caseSensitive: false);
final _sn = RegExp(r'^s\s*/?\s*n[º°o]?\.?$', caseSensitive: false);
final _complementStart = RegExp(
  r'^(apto|apt\.?|ap\.|apartamento|bloco|bl\.?|casa|fundos|sala|conj\.?|conjunto|lote|quadra|qd\.?|andar|torre|'
  r'sobreloja|loja)\b',
  caseSensitive: false,
);
final _cpf = RegExp(r'\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b');
final _phone = RegExp(r'(\(?\b\d{2}\)?\s?)?\b9?\d{4}[\-\s]?\d{4}\b');
final _ignoredLabel = RegExp(
  r'^(nome|cpf|cnpj|tel|telefone|fone|celular|cel|e-?mail|nf|nota|peso|volume|pedido|rastreio|c[óo]digo)\b',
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

bool _isStreet(String line) => _streetStart.hasMatch(line);

/// Linhas que não são de endereço: documentos, contato, nota fiscal, código de rastreio.
bool _ignored(String line) =>
    _ignoredLabel.hasMatch(line) ||
    _cpf.hasMatch(line) ||
    (_phone.hasMatch(line) && !_cep.hasMatch(line) && !RegExp(r'[A-Za-zÀ-ú]{3,}').hasMatch(line));

String _stripLabel(String line) => line.replaceFirst(RegExp(r'^endere[çc]o\s*:\s*', caseSensitive: false), '');

/// "Rua X, 123, apto 4" / "Rua X 123" / "Rua X, S/N" → (logradouro, número, S/N, complemento).
(String, String, bool, String) _splitStreet(String text) {
  final parts = text.split(',').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
  var street = parts.isEmpty ? text : parts.first;
  var number = '';
  var noNumber = false;
  final rest = <String>[];
  // Número colado ao logradouro, sem vírgula ("Rua das Flores 123").
  final glued = RegExp(r'^(.*\D)\s+(?:n[º°o.]?\s*)?(\d{1,6}[A-Za-z]?)$', caseSensitive: false).firstMatch(street);
  if (glued != null && _streetStart.hasMatch('${glued.group(1)!} ')) {
    street = glued.group(1)!.trim();
    number = glued.group(2)!;
  }
  for (final part in parts.skip(1)) {
    final n = RegExp(r'^(?:n[º°o.]?\s*)?(\d{1,6}[A-Za-z]?)\b\s*(.*)$', caseSensitive: false).firstMatch(part);
    if (number.isEmpty && !noNumber && n != null) {
      number = n.group(1)!;
      final tail = n.group(2)!.replaceFirst(RegExp(r'^[\s\-–]+'), '').trim();
      if (tail.isNotEmpty) {
        rest.add(tail);
      }
    } else if (number.isEmpty && !noNumber && _sn.hasMatch(part)) {
      noNumber = true;
    } else {
      rest.add(part);
    }
  }
  return (street.trim(), number, noNumber, rest.join(', '));
}

/// "Bairro: X", "Cidade: Y", "UF: SP", "Complemento: …", "Número: 12".
(String, String)? _labelled(String line) {
  final m = RegExp(
    r'^(bairro|cidade|munic[íi]pio|uf|estado|complemento|compl\.?|n[úu]mero|n[º°o.])\s*:\s*(.+)$',
    caseSensitive: false,
  ).firstMatch(line);
  if (m == null) {
    return null;
  }
  final key = m.group(1)!.toLowerCase();
  final value = m.group(2)!.trim();
  if (key.startsWith('bairro')) return ('bairro', value);
  if (key.startsWith('cidade') || key.startsWith('munic')) return ('cidade', value);
  if (key == 'uf' || key == 'estado') return ('uf', value);
  if (key.startsWith('compl')) return ('complemento', value);
  return ('numero', value);
}

/// "Cidade - UF", "Cidade/UF", "Bairro - Cidade/UF" → (cidade, UF, bairro).
(String, String, String)? _cityUf(String line) {
  final m = RegExp(r'^(.*?)\s*[\-–/]\s*([A-Za-z]{2})\.?$').firstMatch(line.trim());
  if (m == null || !_ufs.contains(m.group(2)!.toUpperCase())) {
    return null;
  }
  final head = m.group(1)!.trim();
  final split = RegExp(r'^(.*?)\s+[\-–]\s+(.+)$').firstMatch(head);
  if (split != null) {
    return (split.group(2)!.trim(), m.group(2)!.toUpperCase(), split.group(1)!.trim());
  }
  return (head, m.group(2)!.toUpperCase(), '');
}

String _join(String a, String b) => a.isEmpty ? b : '$a, $b';
