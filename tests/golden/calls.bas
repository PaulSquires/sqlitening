' Runs calls.txt with the original SQLitening 1.70 and writes calls.out, one line for each call:
'     result [error number error text]
' Build with PowerBASIC for Windows beside SQLitening.inc and the 1.70 DLLs, then run in an empty folder.
' With a port as argument it does so through the server there, whose data folder must be this folder too.
#COMPILE EXE
#DIM ALL
#INCLUDE "SQLitening.inc"
GLOBAL gB, gSaveDb, gSaveSet, gHome AS STRING

FUNCTION Un(BYVAL s AS STRING) AS STRING
  LOCAL i AS LONG, r AS STRING
  i = 1
  WHILE i <= LEN(s)
    IF MID$(s, i, 1) = "\" THEN
      r = r & CHR$(VAL("&H" & MID$(s, i + 1, 2))) : i = i + 3
    ELSE
      r = r & MID$(s, i, 1) : i = i + 1
    END IF
  WEND
  FUNCTION = r
END FUNCTION

FUNCTION Es(BYVAL s AS STRING) AS STRING
  LOCAL i, c AS LONG, r AS STRING
  REPLACE gHome WITH "~" IN s
  FOR i = 1 TO LEN(s)
    c = ASC(s, i)
    IF c < 32 OR c > 126 OR c = 92 THEN r = r & "\" & HEX$(c, 2) ELSE r = r & CHR$(c)
  NEXT
  FUNCTION = r
END FUNCTION

FUNCTION Ar(a() AS STRING) AS STRING
  LOCAL i, j AS LONG, r AS STRING
  IF UBOUND(a(1)) < LBOUND(a(1)) THEN FUNCTION = "empty" : EXIT FUNCTION
  IF ARRAYATTR(a(), 3) = 2 THEN
    r = "(" & FORMAT$(LBOUND(a(1))) & " to " & FORMAT$(UBOUND(a(1))) & ", " & FORMAT$(LBOUND(a(2))) & " to " & FORMAT$(UBOUND(a(2))) & ")"
    FOR j = LBOUND(a(2)) TO UBOUND(a(2))
      FOR i = LBOUND(a(1)) TO UBOUND(a(1)) : r = r & "<" & a(i, j) & ">" : NEXT
    NEXT
  ELSE
    r = "(" & FORMAT$(LBOUND(a(1))) & " to " & FORMAT$(UBOUND(a(1))) & ")"
    FOR i = LBOUND(a(1)) TO UBOUND(a(1)) : r = r & "<" & a(i) & ">" : NEXT
  END IF
  FUNCTION = r
END FUNCTION

FUNCTION Call1(BYVAL ln AS STRING) AS STRING
  DIM p(0 TO 6) AS LOCAL STRING
  DIM a() AS LOCAL STRING
  LOCAL i, x, y AS LONG, r, d, u AS STRING
  FOR i = 0 TO 6 : p(i) = Un(PARSE$(ln, "|", i + 1)) : NEXT
  SELECT CASE p(0)
  CASE "mods" : slSetProcessMods p(1)
  CASE "isopen" : r = FORMAT$(slIsOpen)
  CASE "open" : r = FORMAT$(slOpen(p(1), p(2)))
  CASE "close" : slClose
  CASE "exe" : r = FORMAT$(slExe(p(1), p(2)))
  CASE "error" : r = slGetError
  CASE "changes" : r = FORMAT$(slGetChangeCount(p(1)))
  CASE "insertid" : r = FORMAT$(slGetInsertID)
  CASE "sel" : r = FORMAT$(slSel(p(1), VAL(p(2)), p(3)))
  CASE "row" : r = FORMAT$(slGetRow(VAL(p(1)), p(2)))
  CASE "f" : r = "" : IF slIsColumnNumberValid(VAL(p(1)), VAL(p(2))) THEN r = slF(VAL(p(1)), VAL(p(2)))
  CASE "fn" : r = "" : IF slIsColumnNameValid(p(1), VAL(p(2))) THEN r = slFN(p(1), VAL(p(2)))
  CASE "fx" : r = slFX(VAL(p(1)), p(2), VAL(p(3)))
  CASE "fnx" : r = slFNX(p(1), p(2), VAL(p(3)))
  CASE "null" : r = FORMAT$(slIsFieldNull(VAL(p(1)), VAL(p(2))))
  CASE "ccount" : r = FORMAT$(slGetColumnCount(VAL(p(1))))
  CASE "cname" : r = slGetColumnName(VAL(p(1)), VAL(p(2)))
  CASE "cnum" : r = FORMAT$(slGetColumnNumber(p(1), VAL(p(2))))
  CASE "cnvalid" : r = FORMAT$(slIsColumnNameValid(p(1), VAL(p(2))))
  CASE "cvalid" : r = FORMAT$(slIsColumnNumberValid(VAL(p(1)), VAL(p(2))))
  CASE "setvalid" : r = FORMAT$(slIsSetNumberValid(VAL(p(1))))
  CASE "closeset" : slCloseSet VAL(p(1))
  CASE "unused" : r = FORMAT$(slGetUnusedSetNumber)
  CASE "bind" : d = slBuildBindDat(p(1), p(2)) : gB = gB & d : r = d
  CASE "raw" : gB = p(1)
  CASE "exebind" : r = FORMAT$(slExeBind(p(1), gB, p(2))) : gB = ""
  CASE "selbind" : u = gB : gB = "" : STATIC sKeep AS STRING : sKeep = u : r = FORMAT$(slSelBind(p(1), sKeep, VAL(p(2)), p(3)))
  CASE "ary" : r = FORMAT$(slSelAry(p(1), a(), p(2))) : r = r & " " & Ar(a())
  CASE "str" : r = slSelStr(p(1), p(2))
  CASE "convert" : r = slConvertDat(p(1), p(2))
  CASE "buildio" : r = slBuildInsertOrUpdate(p(1), p(2), p(3), p(4))
  CASE "tables" : r = slGetTableNames(p(1))
  CASE "tcols" : r = slGetTableColumnNames(p(1))
  CASE "tvalid" : r = FORMAT$(slIsTableNameValid(p(1)))
  CASE "dvalid" : r = FORMAT$(slIsDatabaseNameValid(p(1)))
  CASE "types" : r = slGetFieldDataTypes(p(1))
  CASE "status" : r = slGetStatus(VAL(p(1)))
  CASE "dbfiles" : r = slGetDatabaseAndFileNames
  CASE "pushdb" : slPushDatabase
  CASE "popdb" : slPopDatabase
  CASE "pushdbv" : slPushDatabase gSaveDb
  CASE "popdbv" : slPopDatabase gSaveDb
  CASE "pushset" : slPushSet VAL(p(1))
  CASE "popset" : slPopSet VAL(p(1))
  CASE "pushsetv" : slPushSet VAL(p(1)), gSaveSet
  CASE "popsetv" : slPopSet VAL(p(1)), gSaveSet
  CASE "attach" : r = FORMAT$(slAttach(p(1), p(2), p(3)))
  CASE "copy" : r = FORMAT$(slCopyDatabase(p(1), p(2), p(3)))
  CASE "getfile" : d = "before" : i = slGetFile(p(1), d, p(2)) : r = FORMAT$(i) & " " & d
  CASE "putfile" : r = FORMAT$(slPutFile(p(1), p(2), p(3)))
  CASE "locks" : r = FORMAT$(slSetRelNamedLocks(p(1), p(2), p(3), VAL(p(4)), p(5)))
  CASE "runproc" : r = FORMAT$(slRunProc(p(1), x, y, d, u, p(2)))
  CASE "disconnect" : slDisconnect
  CASE ELSE : r = "?? unknown call"
  END SELECT
  FUNCTION = r
END FUNCTION

FUNCTION PBMAIN() AS LONG
  LOCAL s, r AS STRING
  gHome = CURDIR$ & "\"
  OPEN "calls.txt" FOR INPUT AS #1
  IF LEN(COMMAND$) THEN slConnect "127.0.0.1", VAL(COMMAND$)
  OPEN "calls.out" FOR OUTPUT AS #2
  WHILE ISFALSE EOF(1)
    LINE INPUT #1, s
    IF LEN(s) = 0 OR LEFT$(s, 1) = "#" THEN ITERATE LOOP
    r = Es(Call1(s))
    PRINT #2, r & " [" & FORMAT$(slGetErrorNumber) & " " & Es(slGetError) & "]"
    FLUSH #2
  WEND
  CLOSE
END FUNCTION
