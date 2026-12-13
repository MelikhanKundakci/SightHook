import Foundation

public struct ActionDispatcher: ActionDispatching {
    private let notificationAction: NotificationAction
    private let soundAction: SoundAction
    private let shellAction: ShellAction
    private let webhookAction: WebhookAction

    public init(
        notification: any NotificationDelivering = UserNotificationDelivery(),
        sound: any SoundPlaying = SystemSoundPlayer(),
        shell: any ShellExecuting = ProcessShellExecutor(),
        webhook: any WebhookDelivering = URLSessionWebhookDelivery()
    ) {
        self.notificationAction = NotificationAction(deliverer: notification)
        self.soundAction = SoundAction(player: sound)
        self.shellAction = ShellAction(executor: shell)
        self.webhookAction = WebhookAction(deliverer: webhook)
    }

    public func dispatch(
        actions: [ActionConfig],
        context: ActionContext
    ) async -> [ActionOutcome] {
        let enabledActions = actions.enumerated().filter { $0.element.isEnabled }
        guard !enabledActions.isEmpty else {
            return []
        }

        var outcomesByIndex: [Int: ActionOutcome] = [:]

        await withTaskGroup(of: (Int, ActionOutcome).self) { group in
            for (index, action) in enabledActions {
                group.addTask {
                    let outcome = await perform(action, context: context)
                    return (index, outcome)
                }
            }

            for await (index, outcome) in group {
                outcomesByIndex[index] = outcome
            }
        }

        return enabledActions.compactMap { outcomesByIndex[$0.offset] }
    }

    private func perform(
        _ action: ActionConfig,
        context: ActionContext
    ) async -> ActionOutcome {
        switch action.configuration {
        case .notification(let configuration):
            return await notificationAction.perform(
                actionID: action.id,
                configuration: configuration,
                context: context
            )
        case .sound(let configuration):
            return await soundAction.perform(
                actionID: action.id,
                configuration: configuration,
                context: context
            )
        case .shell(let configuration):
            return await shellAction.perform(
                actionID: action.id,
                configuration: configuration,
                context: context
            )
        case .webhook(let configuration):
            return await webhookAction.perform(
                actionID: action.id,
                configuration: configuration,
                context: context
            )
        }
    }
}
