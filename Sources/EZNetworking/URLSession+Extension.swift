//
//  URLSession+Extension.swift
//  EZNetworking
//
//  Created by Gerard Gomez on 8/14/24.
//

import Foundation

/// Extends `URLSession` to conform to the `HTTPDownloader` protocol, enabling it to be used for downloading data asynchronously.
///
/// This extension allows `URLSession` to serve as an implementation of the `HTTPDownloader` protocol, providing the necessary functionality to download data from a specified URL via an asynchronous method.
///
extension URLSession: HTTPResponseDownloader {
    /// Downloads data asynchronously from the specified URL.
    ///
    /// This method leverages `URLSession`'s `data(for:)` method to perform the network request and handle the response.
    /// It validates the response to ensure it is an HTTP response and checks that the status code indicates success (within the range 200...299).
    ///
    /// - Parameter request: The `URLRequest` object representing the URL from which to download data.
    /// - Returns: The downloaded data if the request is successful.
    /// - Throws: An `APIError.networkError` if the response is not an HTTP response, or `APIError.httpStatusCodeFailed` if the HTTP status code indicates a failure.
    public func httpResponse(from request: URLRequest) async throws -> HTTPResponsePayload {
        let responseData: Data
        let response: URLResponse

        do {
            (responseData, response) = try await self.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            if error.code == .cancelled {
                throw CancellationError()
            }
            throw APIError.networkError(error)
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.unknownError
        }

        // Ensure the response is an HTTP response
        guard response is HTTPURLResponse else { throw APIError.networkError(URLError(.badServerResponse)) }
        // Check that the HTTP status code is within the success range (200...299)
        guard (200...299).contains(httpResponse.statusCode) else {
            throw APIError.httpStatusCodeFailed(statusCode: httpResponse.statusCode, description: HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode))
        }
        return HTTPResponsePayload(data: responseData, response: response)
    }
}
