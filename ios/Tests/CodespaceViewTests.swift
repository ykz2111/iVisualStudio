import Foundation

@main
enum CodespaceViewTests {
    static func main() {
        testLifecycleStates()
        testPortURLBuilder()
        testPinnedPortsStore()
        testDevcontainerParsing()
        testTasksParsing()
        testFormatting()
        testRoutePayload()
        print("Passed all CodespaceViewTests assertions")
    }

    private static func testLifecycleStates() {
        let available = CodespaceLifecycleState(rawState: "Available")
        precondition(available == .available)
        precondition(available.isRunning)
        precondition(!available.isTransitioning)
        precondition(!available.isStopped)
        precondition(available.displayLabel == "Running")
        precondition(available.symbolName == "checkmark.circle.fill")

        let starting = CodespaceLifecycleState(rawState: "Starting")
        precondition(starting.isBooting)
        precondition(starting.isTransitioning)
        precondition(!starting.isRunning)
        precondition(starting.displayLabel == "Starting")

        let shuttingDown = CodespaceLifecycleState(rawState: "ShuttingDown")
        precondition(shuttingDown == .shuttingDown)
        precondition(!shuttingDown.isBooting)
        precondition(shuttingDown.isTransitioning)
        precondition(shuttingDown.displayLabel == "Stopping")

        let shutdown = CodespaceLifecycleState(rawState: "Shutdown")
        precondition(shutdown.isStopped)
        precondition(!shutdown.isRunning)
        precondition(shutdown.displayLabel == "Stopped")
        precondition(shutdown.symbolName == "pause.circle.fill")

        let failed = CodespaceLifecycleState(rawState: "Failed")
        precondition(failed.isFailed)
        precondition(failed.displayLabel == "Failed")

        let unknown = CodespaceLifecycleState(rawState: "CustomState")
        precondition(unknown == .unknown("CustomState"))
        precondition(unknown.displayLabel == "CustomState")
    }

    private static func testPortURLBuilder() {
        let url = CodespacePortURLBuilder.forwardedURL(
            codespaceName: "Ideal-Space-Carnival-123",
            webURL: nil,
            port: 3000
        )
        precondition(url?.absoluteString == "https://ideal-space-carnival-123-3000.app.github.dev")

        let fallback = CodespacePortURLBuilder.forwardedURL(
            codespaceName: "",
            webURL: URL(string: "https://turbo-engine-99.github.dev"),
            port: 5173
        )
        precondition(fallback?.absoluteString == "https://turbo-engine-99-5173.app.github.dev")

        precondition(CodespacePortURLBuilder.forwardedURL(codespaceName: "safe-name", webURL: nil, port: 0) == nil)
        precondition(CodespacePortURLBuilder.forwardedURL(codespaceName: "safe-name", webURL: nil, port: 65_536) == nil)
        precondition(CodespacePortURLBuilder.forwardedURL(codespaceName: "../evil", webURL: nil, port: 3000) == nil)
        precondition(CodespacePortURLBuilder.forwardedURL(codespaceName: "-leading", webURL: nil, port: 3000) == nil)

        precondition(CodespacePortURLBuilder.parsePort(" 8080 ") == 8080)
        precondition(CodespacePortURLBuilder.parsePort("0") == nil)
        precondition(CodespacePortURLBuilder.parsePort("70000") == nil)
        precondition(CodespacePortURLBuilder.parsePort("abc") == nil)
    }

    private static func testPinnedPortsStore() {
        let suiteName = "com.groovelabs.ide.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let name = "codespace-alpha"
        precondition(CodespacePinnedPortsStore.ports(forCodespaceName: name, defaults: defaults).isEmpty)

        var updated = CodespacePinnedPortsStore.addPort(8080, forCodespaceName: name, defaults: defaults)
        precondition(updated == [8080])
        updated = CodespacePinnedPortsStore.addPort(3000, forCodespaceName: name, defaults: defaults)
        precondition(updated == [3000, 8080])
        updated = CodespacePinnedPortsStore.addPort(3000, forCodespaceName: name, defaults: defaults)
        precondition(updated == [3000, 8080])
        updated = CodespacePinnedPortsStore.addPort(99999, forCodespaceName: name, defaults: defaults)
        precondition(updated == [3000, 8080])
        updated = CodespacePinnedPortsStore.removePort(3000, forCodespaceName: name, defaults: defaults)
        precondition(updated == [8080])
    }

    private static func testDevcontainerParsing() {
        let jsonc = """
        {
          // Devcontainer for iVisualStudio
          "name": "Pocket Node + Swift",
          "image": "mcr.microsoft.com/devcontainers/base:ubuntu",
          /* Forward web and API ports */
          "forwardPorts": [8080, "3000", 8080, 99999],
          "postCreateCommand": ["npm", "install"],
          "postStartCommand": "npm run dev // keep comment inside string",
          "customizations": {
            "vscode": {
              "extensions": [
                "dbaeumer.vscode-eslint",
                "esbenp.prettier-vscode",
              ],
            },
          },
        }
        """

        let summary = CodespaceDevcontainerSummary.parseJSONC(jsonc)
        precondition(summary != nil)
        precondition(summary?.name == "Pocket Node + Swift")
        precondition(summary?.image == "mcr.microsoft.com/devcontainers/base:ubuntu")
        precondition(summary?.forwardPorts == [3000, 8080])
        precondition(summary?.postCreateCommand == "npm install")
        precondition(summary?.postStartCommand == "npm run dev // keep comment inside string")
        precondition(summary?.extensionCount == 2)
    }

    private static func testTasksParsing() {
        let jsonc = """
        {
          // VS Code workspace tasks
          "version": "2.0.0",
          "tasks": [
            {
              "label": "Run Tests",
              "command": "swift",
              "args": ["test", "--filter", "Codespace View"],
            },
            {
              "label": "Start Server",
              "command": "npm run dev",
            },
          ],
        }
        """
        let tasks = CodespaceRepoTasks.parseTasksJSONC(jsonc)
        precondition(tasks.count == 2)
        precondition(tasks[0].label == "Run Tests")
        precondition(tasks[0].command == "swift test --filter \"Codespace View\"")
        precondition(tasks[1].label == "Start Server")
        precondition(tasks[1].command == "npm run dev")
    }

    private static func testFormatting() {
        let pair = CodespaceFormatting.ownerAndRepo(from: "ykz2111/iVisualStudio")
        precondition(pair?.owner == "ykz2111" && pair?.repo == "iVisualStudio")
        precondition(CodespaceFormatting.ownerAndRepo(from: "invalid") == nil)

        let spec = CodespaceFormatting.machineSpecLine(
            displayName: nil,
            cpus: 4,
            memoryInBytes: 8 * 1_073_741_824,
            storageInBytes: 32 * 1_073_741_824,
            os: "linux"
        )
        precondition(spec == "4-core · 8 GB RAM · 32 GB disk · Linux")

        let git = CodespaceFormatting.gitSummaryLine(
            ref: "main",
            ahead: 2,
            behind: 1,
            hasUncommitted: true,
            hasUnpushed: true
        )
        precondition(git == "main · 2 ahead · 1 behind · uncommitted")
    }

    private static func testRoutePayload() {
        let payload = CodespaceRoutePayload(
            id: 42,
            name: "glowing-potato-77",
            title: "iVisualStudio",
            state: "Available",
            webURLString: "https://glowing-potato-77.github.dev",
            repoFullName: "ykz2111/iVisualStudio",
            branch: "main",
            machineLabel: "4-core · 8 GB RAM",
            gitStatusLabel: "main · 1 ahead"
        )
        let routeA = NavigationRoute.codespace(payload)
        let routeB = NavigationRoute.codespace(payload)
        precondition(routeA == routeB)
        let data = try! JSONEncoder().encode(payload)
        let decoded = try! JSONDecoder().decode(CodespaceRoutePayload.self, from: data)
        precondition(decoded == payload)
    }
}
