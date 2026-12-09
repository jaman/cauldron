import Foundation
#if canImport(GameKit)
import GameKit
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum GameCenterBridge {
    private static var pendingId: String?
    private static var allowPrompt = false
    #if canImport(UIKit)
    private static var cachedController: UIViewController?
    #elseif canImport(AppKit)
    private static var cachedController: NSViewController?
    #endif

    static func authenticate(_ id: String, prompt: Bool) {
        #if canImport(GameKit)
        DispatchQueue.main.async {
            let player = GKLocalPlayer.local
            if player.isAuthenticated {
                answerRequest(id, "ok", payload(for: player))
                return
            }

            pendingId = id
            allowPrompt = prompt

            if let controller = cachedController {
                if prompt {
                    cachedController = nil
                    present(controller, id: id)
                } else {
                    finish("cancelled", nil)
                }
                return
            }

            player.authenticateHandler = { controller, error in
                DispatchQueue.main.async {
                    if let controller {
                        if allowPrompt {
                            cachedController = nil
                            present(controller, id: pendingId ?? id)
                        } else {
                            cachedController = controller
                            finish("cancelled", nil)
                        }
                        return
                    }

                    cachedController = nil
                    if player.isAuthenticated {
                        finish("ok", payload(for: player))
                    } else if let gkError = error as? GKError, gkError.code == .cancelled {
                        finish("cancelled", nil)
                    } else {
                        finish("error", error?.localizedDescription ?? "unavailable")
                    }
                }
            }
        }
        #else
        answerRequest(id, "error", "unavailable")
        #endif
    }

    #if canImport(GameKit)
    private static func payload(for player: GKLocalPlayer) -> [String: Any] {
        [
            "display_name": player.displayName,
            "alias": player.alias,
            "game_player_id": player.gamePlayerID,
            "team_player_id": player.teamPlayerID
        ]
    }
    #endif

    private static func finish(_ status: String, _ value: Any?) {
        guard let id = pendingId else { return }
        pendingId = nil
        answerRequest(id, status, value)
    }

    #if canImport(UIKit)
    private static func present(_ controller: UIViewController, id: String) {
        guard let top = Device.shared.topController() else {
            pendingId = nil
            answerRequest(id, "error", "no_screen")
            return
        }
        top.present(controller, animated: true)
    }
    #elseif canImport(AppKit)
    private static func present(_ controller: NSViewController, id: String) {
        guard let host = NSApp.keyWindow?.contentViewController ?? NSApp.mainWindow?.contentViewController else {
            pendingId = nil
            answerRequest(id, "error", "no_screen")
            return
        }
        host.presentAsSheet(controller)
    }
    #endif
}
