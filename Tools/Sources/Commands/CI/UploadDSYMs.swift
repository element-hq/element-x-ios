import ArgumentParser
import Foundation

struct UploadDSYMs: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "upload-dsyms",
                                                    abstract: "Uploads dSYMs to Sentry using the Sentry CLI.",
                                                    discussion: "Requires the SENTRY_AUTH_TOKEN environment variable to be set.")
    
    @Option(help: "The path to the dSYMs directory or file to upload.")
    var dsymPath: String
    
    @Option(help: "The Sentry organization slug.")
    var orgSlug = "element"
    
    @Option(help: "The Sentry project slug.")
    var projectSlug = "element-x-ios"
    
    @Option(help: "The Sentry server URL.")
    var url = "https://sentry.tools.element.io/"
    
    @Option(help: "The maximum number of upload attempts.")
    var maxRetries = 5
    
    @Option(help: "The base delay in seconds between upload attempts. Attempt n waits n × this value.")
    var retryDelay = 30
    
    func run() async throws {
        guard let authToken = ProcessInfo.processInfo.environment["SENTRY_AUTH_TOKEN"],
              !authToken.isEmpty else {
            throw ValidationError("SENTRY_AUTH_TOKEN environment variable is not set.")
        }
        
        let command = """
        SENTRY_URL="\(url)" SENTRY_AUTH_TOKEN="\(authToken)" sentry debug-files upload \
            --org "\(orgSlug)" \
            --project "\(projectSlug)" \
            --log-level debug \
            --no-wait \
            "\(dsymPath)"
        """
        
        var lastError: Swift.Error?
        
        for attempt in 1...maxRetries {
            do {
                logger.info("\n📡 Uploading dSYMs to Sentry (attempt \(attempt)/\(maxRetries))…\n")
                try await CI.run(.path("/bin/zsh"), ["-cu", command])
                logger.info("\n✅ Successfully uploaded dSYMs to Sentry.\n")
                return
            } catch {
                lastError = error
                logger.error("\n❌ Sentry upload attempt \(attempt) failed: \(error.localizedDescription)\n")
                
                if attempt < maxRetries {
                    let delay = retryDelay * attempt
                    logger.info("\n⏳ Waiting \(delay)s before retrying…\n")
                    try await Task.sleep(for: .seconds(delay))
                }
            }
        }
        
        if let lastError {
            CI.annotateError(title: "Failed to upload dSYMs to Sentry", "All \(maxRetries) attempts failed: \(lastError.localizedDescription)")
            throw lastError
        }
    }
}
