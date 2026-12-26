import Foundation
import SQLite3

public struct SQLiteError: Error, CustomStringConvertible {
    public let code: Int32
    public let message: String
    public var description: String { "SQLite \(code): \(message)" }
}

/// One row, read by column name. A missing column reads as nil, which is how optional TripLibre columns are handled.
struct Row {
    fileprivate let values: [String: Any]
    func text(_ name: String) -> String? { values[name] as? String }
    func double(_ name: String) -> Double? { (values[name] as? Double) ?? (values[name] as? Int64).map(Double.init) }
    func int(_ name: String) -> Int? { (values[name] as? Int64).map { Int($0) } }
}

/// A small wrapper over the system SQLite. Not thread safe: each connection is used from one place.
final class SQLiteConnection {
    private var handle: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// Opens a file read-only and immutable: no locks, no journal, no chance of writing to the user's export.
    static func readOnly(_ url: URL) throws -> SQLiteConnection {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw SQLiteError(code: SQLITE_CANTOPEN, message: "bad file URL")
        }
        parts.queryItems = [URLQueryItem(name: "mode", value: "ro"), URLQueryItem(name: "immutable", value: "1")]
        return try SQLiteConnection(parts.string ?? url.absoluteString, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI)
    }

    static func readWrite(_ url: URL) throws -> SQLiteConnection {
        try SQLiteConnection(url.path, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
    }

    private init(_ name: String, _ flags: Int32) throws {
        let code = sqlite3_open_v2(name, &handle, flags, nil)
        guard code == SQLITE_OK else {
            let error = SQLiteError(code: code, message: handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed")
            sqlite3_close_v2(handle)
            handle = nil
            throw error
        }
        sqlite3_busy_timeout(handle, 2000)
    }

    deinit { sqlite3_close_v2(handle) }

    private func failure(_ code: Int32) -> SQLiteError {
        SQLiteError(code: code, message: handle.map { String(cString: sqlite3_errmsg($0)) } ?? "closed")
    }

    /// Runs one or more statements without parameters.
    func execute(_ sql: String) throws {
        let code = sqlite3_exec(handle, sql, nil, nil, nil)
        guard code == SQLITE_OK else { throw failure(code) }
    }

    @discardableResult
    func query(_ sql: String, _ arguments: [Any?] = []) throws -> [Row] {
        var statement: OpaquePointer?
        var code = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard code == SQLITE_OK else { throw failure(code) }
        defer { sqlite3_finalize(statement) }
        for (offset, argument) in arguments.enumerated() {
            let index = Int32(offset + 1)
            switch argument {
            case let value as String: code = sqlite3_bind_text(statement, index, value, -1, Self.transient)
            case let value as Double: code = sqlite3_bind_double(statement, index, value)
            case let value as Int: code = sqlite3_bind_int64(statement, index, Int64(value))
            default: code = sqlite3_bind_null(statement, index)
            }
            guard code == SQLITE_OK else { throw failure(code) }
        }
        var rows: [Row] = []
        while true {
            code = sqlite3_step(statement)
            if code == SQLITE_DONE { return rows }
            guard code == SQLITE_ROW else { throw failure(code) }
            var values: [String: Any] = [:]
            for column in 0..<sqlite3_column_count(statement) {
                let name = String(cString: sqlite3_column_name(statement, column))
                switch sqlite3_column_type(statement, column) {
                case SQLITE_INTEGER: values[name] = sqlite3_column_int64(statement, column)
                case SQLITE_FLOAT: values[name] = sqlite3_column_double(statement, column)
                case SQLITE_TEXT: values[name] = sqlite3_column_text(statement, column).map { String(cString: $0) }
                default: break
                }
            }
            rows.append(Row(values: values))
        }
    }

    func transaction(_ work: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try work()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    var userVersion: Int { ((try? query("PRAGMA user_version"))?.first?.int("user_version")) ?? 0 }

    func columns(of table: String) throws -> Set<String> {
        Set(try query("SELECT name FROM pragma_table_info(?)", [table]).compactMap { $0.text("name") })
    }
}
