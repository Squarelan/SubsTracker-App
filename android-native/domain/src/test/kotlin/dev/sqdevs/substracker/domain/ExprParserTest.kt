package dev.sqdevs.substracker.domain

import dev.sqdevs.substracker.domain.logic.ExprParser
import dev.sqdevs.substracker.domain.logic.ExprResult
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ExprParserTest {
    @Test fun arithmeticAndPrecedence() {
        assertEquals(20.0, (ExprParser.evaluate("12+8") as ExprResult.Success).value, 0.0001)
        assertEquals(20.0, (ExprParser.evaluate("(12+8)×2÷2") as ExprResult.Success).value, 0.0001)
        assertEquals(1.5, (ExprParser.evaluate("10/4-1") as ExprResult.Success).value, 0.0001)
        assertEquals(-3.25, (ExprParser.evaluate("-(1.5+1.75)") as ExprResult.Success).value, 0.0001)
    }

    @Test fun fullWidthAndRounding() {
        assertEquals("20.00", (ExprParser.evaluate("１２＋８") as ExprResult.Success).formatted)
        assertEquals(3.34, (ExprParser.evaluate("1.005+2.335") as ExprResult.Success).value, 0.0001)
        assertEquals("0.67", (ExprParser.evaluate("2/3") as ExprResult.Success).formatted)
    }

    @Test fun failuresAreRejected() {
        assertTrue((ExprParser.evaluate("1/0") as ExprResult.Failure).error.contains("除数"))
        assertTrue((ExprParser.evaluate("1+") as ExprResult.Failure).error.isNotBlank())
        assertTrue((ExprParser.evaluate("(1+2") as ExprResult.Failure).error.contains("括号"))
        assertTrue((ExprParser.evaluate("") as ExprResult.Failure).error.isNotBlank())
        assertTrue((ExprParser.evaluate("1+abc") as ExprResult.Failure).error.isNotBlank())
    }
}
