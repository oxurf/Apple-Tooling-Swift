import Foundation

/// What the provider adapters share.
enum ProviderHTTP {
    static let smallerRequestsHint = " Use --max-input-tokens with a lower number to send smaller requests."

    /// An API key from the environment.
    static func key(_ variable: String) throws -> String {
        guard let key = ProcessInfo.processInfo.environment[variable], !key.isEmpty else {
            throw AnalysisKitError.message("\(variable) is not set.")
        }
        return key
    }

    static func request(_ url: String) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        // Without streaming, nothing arrives until the answer is complete, which takes minutes for a
        // very large input.
        request.timeoutInterval = 900
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    /// Waits for the complete response.
    static func send(_ request: URLRequest, in session: URLSession, to provider: String) throws -> (status: Int, data: Data) {
        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<(Data, URLResponse), Error>!
        session.dataTask(with: request) { data, response, error in
            if let error { result = .failure(error) }
            else if let data, let response { result = .success((data, response)) }
            else { result = .failure(AnalysisKitError.message("empty response.")) }
            semaphore.signal()
        }.resume()
        semaphore.wait()

        let data: Data
        let response: URLResponse
        do { (data, response) = try result.get() }
        catch { throw AnalysisKitError.message("\(provider) request failed: \(error.localizedDescription)") }
        guard let http = response as? HTTPURLResponse else {
            throw AnalysisKitError.message("\(provider) returned an invalid HTTP response.")
        }
        return (http.statusCode, data)
    }
}
