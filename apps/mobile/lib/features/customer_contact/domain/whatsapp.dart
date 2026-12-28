/// Número brasileiro com DDD, só dígitos e sem o 55. Null se não puder ser um telefone do Brasil.
///
/// Aceita celular (9 dígitos) e fixo, que o WhatsApp Business também usa.
String? parseBrazilianPhone(String input) {
  var digits = input.replaceAll(RegExp(r'\D'), '');
  if (digits.length >= 12 && digits.startsWith('55')) {
    digits = digits.substring(2);
  }
  if (digits.length >= 11 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  return RegExp(r'^[1-9][1-9](9\d{8}|[2-5]\d{7})$').hasMatch(digits) ? digits : null;
}

/// `(11) 91234-5678`.
String formatBrazilianPhone(String digits) =>
    '(${digits.substring(0, 2)}) ${digits.substring(2, digits.length - 4)}-${digits.substring(digits.length - 4)}';

/// Conversa no aplicativo do WhatsApp com a mensagem pronta; quem envia é a pessoa. O endereço `whatsapp:` abre só o
/// aplicativo: com `https://wa.me`, sem ele instalado, o número iria parar no navegador.
Uri whatsAppMessage(String phone, String message) =>
    // Montado à mão: `queryParameters` troca espaço por `+`, e o WhatsApp mostraria os sinais.
    Uri.parse('whatsapp://send?phone=55$phone&text=${Uri.encodeComponent(message)}');
