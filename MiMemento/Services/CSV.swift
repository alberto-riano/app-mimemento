import Foundation

enum CSV {
    /// Filas de un CSV separado por comas. Admite comas, comillas dobladas y saltos de línea dentro de un campo entre comillas.
    static func rows(_ text: String) -> [[String]] {
        let quote = UInt8(ascii: "\""), comma = UInt8(ascii: ","), newline = UInt8(ascii: "\n"), carriage = UInt8(ascii: "\r")
        // Por bytes y no por caracteres: para Swift «\r\n» es un solo carácter.
        let bytes = Array(text.utf8)
        var rows: [[String]] = []
        var row: [String] = []
        var field: [UInt8] = []
        var isQuoted = false
        var index = 0

        func endField() {
            row.append(String(decoding: field, as: UTF8.self))
            field.removeAll(keepingCapacity: true)
        }
        func endRow() {
            endField()
            if row != [""] { rows.append(row) }
            row = []
        }

        while index < bytes.count {
            let byte = bytes[index]
            if isQuoted {
                if byte != quote {
                    field.append(byte)
                } else if index + 1 < bytes.count, bytes[index + 1] == quote {
                    field.append(quote)
                    index += 1
                } else {
                    isQuoted = false
                }
            } else if byte == quote, field.isEmpty {
                // Solo abre comillas al principio del campo: el ISBN puede venir como ="978…" sin más comillas.
                isQuoted = true
            } else if byte == comma {
                endField()
            } else if byte == newline {
                endRow()
            } else if byte != carriage {
                field.append(byte)
            }
            index += 1
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }
}
