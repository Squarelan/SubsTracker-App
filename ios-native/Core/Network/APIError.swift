import Foundation

public struct APIError: Error, LocalizedError, Equatable, Sendable {
    public let message: String
    public let statusCode: Int?
    public let isNetworkError: Bool
    public let isTLSError: Bool
    public let responseData: Data?

    public init(
        message: String,
        statusCode: Int? = nil,
        isNetworkError: Bool = false,
        isTLSError: Bool = false,
        responseData: Data? = nil
    ) {
        self.message = message
        self.statusCode = statusCode
        self.isNetworkError = isNetworkError
        self.isTLSError = isTLSError
        self.responseData = responseData
    }

    public var isUnauthorized: Bool { statusCode == 401 }
    public var isNotFound: Bool { statusCode == 404 }
    public var errorDescription: String? { message }
}
