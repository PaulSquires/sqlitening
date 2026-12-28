' Records what the original SQLitening 1.70 makes of a set of values, one line each:
'     operation, key (hex), ModChars, input (hex), result (hex), error number
' Build with PowerBASIC for Windows beside SQLitening.inc and the 1.70 DLLs, then run.
' The output is codec.txt, which codec_golden_test.tiko reads.
#COMPILE EXE
#DIM ALL
#INCLUDE "SQLitening.inc"
GLOBAL gKey AS STRING

FUNCTION Hx(BYVAL s AS STRING) AS STRING
  LOCAL i AS LONG, r AS STRING
  FOR i = 1 TO LEN(s) : r = r & HEX$(ASC(s, i), 2) : NEXT
  FUNCTION = r
END FUNCTION

SUB Conv(BYVAL m AS STRING, BYVAL s AS STRING)
  LOCAL r AS STRING
  r = slConvertDat(s, m)
  PRINT #1, "convert " & Hx(gKey) & "- " & m & " " & Hx(s) & "- " & Hx(r) & "- " & FORMAT$(slGetErrorNumber)
END SUB

SUB Bind(BYVAL m AS STRING, BYVAL s AS STRING)
  LOCAL r AS STRING
  r = slBuildBindDat(s, m)
  PRINT #1, "bind " & Hx(gKey) & "- " & IIF$(LEN(m), m, ".") & " " & Hx(s) & "- " & Hx(r) & "- " & FORMAT$(slGetErrorNumber)
END SUB

SUB Key(BYVAL k AS STRING)
  gKey = k
  slSetProcessMods "K" & k
END SUB

FUNCTION PBMAIN() AS LONG
  LOCAL i AS LONG, k AS LONG, s AS STRING, a AS STRING, r AS STRING
  OPEN "codec.txt" FOR OUTPUT AS #1
  slSetProcessMods "E0"
  a = "The quick brown fox jumps over the lazy dog, " & CHR$(0, 1, 200, 255) & " again and again and again."
  FOR k = 1 TO 3
    Key LEFT$("0123456789ABCDEFfedcba9876543210", 8 + 8 * k)
    FOR i = 0 TO 3
      s = LEFT$(a, CHOOSE(i + 1, 1, 15, 16, 77))
      Conv "N", s
      Conv "CN", s
      Conv "D", slConvertDat(s, "N")
      Conv "DU", slConvertDat(s, "CN")
    NEXT
  NEXT
  Conv "N", ""
  Conv "D", ""
  Conv "D", "123"
  Conv "D", STRING$(16, "x")
  Conv "D", STRING$(17, "x")
  s = slConvertDat("hello world", "N")
  Key "another key 1234"
  Conv "D", s
  Conv "C", ""
  Conv "U", ""
  Conv "C", "a"
  Conv "C", STRING$(3000, "ab")
  Conv "C", a
  Conv "U", slConvertDat(a, "C")
  Conv "U", MKDWD$(5) & "nozlib"
  Conv "U", MKDWD$(700000000) & "x"
  Conv "X", a
  Conv "CX", "a"
  Conv "Z", "a"
  Bind "", "abc"
  Bind "B", CHR$(0, 1, 2)
  Bind "T", "abc"
  Bind "T", ""
  Bind "i", "-12"
  Bind "I", "9007199254740993"
  Bind "D", "1.5"
  Bind "Z", ""
  Bind "Z", "ignored"
  Bind "CT", "aaaaaaaaaaaaaaaaaaaaaaaa"
  Bind "NT", "abc"
  Bind "CN", "abc"
  Key ""
  Conv "N", "abc"
  Bind "N", "abc"
  slSetProcessMods "Kshort"
  Conv "N", "abc"
  CLOSE #1
END FUNCTION
