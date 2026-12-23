import Testing

@testable import Runner

/// Lógica pura (CTO REVIEW 012-R1, item 3). O OCR real é medido à parte, em integration_test.
struct ReadingOrderTests {
  /// Centros (30,0), (20,4), (10,8) como numa imagem (y para baixo); no Vision o y cresce para cima.
  let lines = [
    PlacedLine(x: 30, y: 0, text: "a"), PlacedLine(x: 20, y: -4, text: "b"), PlacedLine(x: 10, y: -8, text: "c"),
  ]

  @Test func sameOrderForAnyInput() {
    for p in permutations(lines) {
      #expect(ReadingOrder.sort(p, angle: 0, tolerance: 5) == ["b", "a", "c"])
    }
  }

  /// O eixo y do Vision: a linha com y MAIOR vem primeiro.
  @Test func higherYComesFirst() {
    let raw = [PlacedLine(x: 30, y: 0, text: "a"), PlacedLine(x: 20, y: 4, text: "b"), PlacedLine(x: 10, y: 8, text: "c")]
    for p in permutations(raw) {
      #expect(ReadingOrder.sort(p, angle: 0, tolerance: 5) == ["c", "b", "a"])
    }
  }

  @Test func rotatedLabelReadsAlongTheText() {
    let left = lines.map { PlacedLine(x: -$0.y, y: $0.x, text: $0.text) }  // 90° anti-horário
    let upsideDown = lines.map { PlacedLine(x: -$0.x, y: -$0.y, text: $0.text) }
    for p in permutations(left) {
      #expect(ReadingOrder.sort(p, angle: .pi / 2, tolerance: 5) == ["b", "a", "c"])
    }
    for p in permutations(upsideDown) {
      #expect(ReadingOrder.sort(p, angle: .pi, tolerance: 5) == ["b", "a", "c"])
    }
  }

  private func permutations(_ items: [PlacedLine]) -> [[PlacedLine]] {
    if items.isEmpty { return [[]] }
    return items.indices.flatMap { i -> [[PlacedLine]] in
      var rest = items
      let item = rest.remove(at: i)
      return permutations(rest).map { [item] + $0 }
    }
  }
}
