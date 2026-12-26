/// Um ponto no mapa com a precisão que o servidor guarda (6 casas, cerca de 11 cm). O arredondamento é feito aqui, antes
/// do envio: assim o ponto pedido e o gravado são o mesmo número, e comparar é seguro.
class DeliveryPoint {
  const DeliveryPoint._(this.lat, this.lng);

  /// Null quando não é uma coordenada: a tela não aceita a escolha.
  static DeliveryPoint? tryFrom(num? lat, num? lng) {
    if (lat == null || lng == null || !lat.isFinite || !lng.isFinite || lat.abs() > 90 || lng.abs() > 180) {
      return null;
    }
    return DeliveryPoint._(_round(lat), _round(lng));
  }

  final double lat;
  final double lng;

  static double _round(num value) => double.parse(value.toStringAsFixed(6));

  @override
  bool operator ==(Object other) => other is DeliveryPoint && other.lat == lat && other.lng == lng;

  @override
  int get hashCode => Object.hash(lat, lng);

  /// Sem a coordenada: ela é o endereço de alguém e não pode aparecer em log.
  @override
  String toString() => 'DeliveryPoint[***]';
}
