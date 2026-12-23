package br.dev.deliveryintelligence.delivery_intelligence

import org.junit.Assert.assertEquals
import org.junit.Test

/** Lógica pura (CTO REVIEW 012-R1, item 3). O OCR real é medido à parte, em integration_test. */
class ReadingOrderTest {
    // Um comparador com tolerância diria a < b < c < a: 0 e 4 na mesma fileira, 4 e 8 também, 0 e 8 não.
    private val lines = listOf(PlacedLine(30.0, 0.0, "a"), PlacedLine(20.0, 4.0, "b"), PlacedLine(10.0, 8.0, "c"))

    @Test
    fun `mesma ordem para qualquer ordem de entrada`() {
        for (p in permutations(lines)) assertEquals(listOf("b", "a", "c"), ReadingOrder.sort(p, 0.0, 5.0))
    }

    @Test
    fun `etiqueta girada le na direcao do texto`() {
        // 90°: x da etiqueta vira y da imagem, y da etiqueta vira -x.
        val turned = lines.map { PlacedLine(-it.y, it.x, it.text) }
        for (p in permutations(turned)) assertEquals(listOf("b", "a", "c"), ReadingOrder.sort(p, Math.PI / 2, 5.0))
        val upsideDown = lines.map { PlacedLine(-it.x, -it.y, it.text) }
        for (p in permutations(upsideDown)) assertEquals(listOf("b", "a", "c"), ReadingOrder.sort(p, Math.PI, 5.0))
    }

    private fun <T> permutations(items: List<T>): List<List<T>> =
        if (items.isEmpty()) listOf(emptyList())
        else items.indices.flatMap { i -> permutations(items - items[i]).map { listOf(items[i]) + it } }
}
