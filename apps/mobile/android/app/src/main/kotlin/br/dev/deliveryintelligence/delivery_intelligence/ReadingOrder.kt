package br.dev.deliveryintelligence.delivery_intelligence

import kotlin.math.cos
import kotlin.math.sin

/** Uma linha lida: centro na imagem (y cresce para baixo) e texto. */
data class PlacedLine(val x: Double, val y: Double, val text: String)

/** Ordem de leitura das linhas de uma etiqueta. Sem Android nem ML Kit, para ser testada na JVM. */
object ReadingOrder {
    /**
     * Gira os centros por [angle] (direção do texto, em radianos) e ordena por fileiras: de cima para baixo e, em cada
     * fileira, da esquerda para a direita. A fileira é medida a partir da sua primeira linha. Agrupar antes evita um
     * comparador com tolerância, que não é transitivo e pode lançar exceção em etiquetas com muitas linhas.
     */
    fun sort(lines: List<PlacedLine>, angle: Double, tolerance: Double): List<String> {
        val c = cos(-angle)
        val s = sin(-angle)
        val rows = mutableListOf<MutableList<PlacedLine>>()
        lines
            .map { PlacedLine(it.x * c - it.y * s, it.x * s + it.y * c, it.text) }
            .sortedWith(compareBy({ it.y }, { it.x }))
            .forEach { line ->
                val row = rows.lastOrNull()
                if (row != null && line.y - row.first().y <= tolerance) row.add(line) else rows.add(mutableListOf(line))
            }
        return rows.flatMap { row -> row.sortedBy { it.x } }.map { it.text }
    }
}
