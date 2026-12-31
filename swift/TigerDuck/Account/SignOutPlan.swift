import Foundation

protocol AccountScoped {
    static func forgetAccount(in storage: AccountStorage)
}

struct AccountStorage {
    var folders: CacheFolders = .app
    #if os(iOS)
    var mailPreferences: any MailPreferences = MailSettingsStore.shared
    var mailCredentials = MailCredentialStore()
    #endif
}

struct SignOutPlan {
    typealias StartSignOutCalls = () -> Task<Void, Never>?

    let session: AccountSession
    let stores: [any AccountScoped.Type]
    var stopWork: () -> Void = {}
    var endSession: (_ ended: SignIn) -> StartSignOutCalls = { _ in { nil } }
    var clearMemoryState: () -> Void = {}

    @discardableResult
    func run(in storage: AccountStorage = AccountStorage()) -> Task<Void, Never>? {
        let ended = session.signIns.currentSignIn
        session.endSignIn()
        stopWork()
        let startCalls = endSession(ended)
        for store in stores {
            store.forgetAccount(in: storage)
        }
        clearMemoryState()
        return startCalls()
    }
}

extension SignOutPlan {
    static let schoolStores: [any AccountScoped.Type] = {
        var stores: [any AccountScoped.Type] = [
            SchoolAccountKeys.self, CourseFiles.self, WithdrawnCourseFiles.self, CourseColorFiles.self, AssignmentFiles.self,
            CalendarEventFiles.self, BulletinFiles.self, ScoreReportFiles.self, MoodleFiles.self, PortalLinkFiles.self,
            PortalLinks.UnreadablePages.self,
            ImportedClassTableStore.self, BulletinsViewModel.self, AcademicCalendarStore.self, DemoAccount.self,
            ClubSubscriptions.self, CourseChangeStore.self, PenPalPreferences.self,
            PenPalRefresh.self, InboxFiles.self, InboxStore.self, ClassroomUsageFiles.self,
        ]
        #if os(iOS)
        stores += [BrowserData.self, PenPalsPageOrder.self, PenPalRequestStore.self, PenPalLinkModel.self]
        #endif
        return stores
    }()

    static let libraryStores: [any AccountScoped.Type] = [LibraryService.self]

    #if os(iOS)
    static let mailStores: [any AccountScoped.Type] = [MailCredentialStore.self, MailSettingsStore.self]
    #endif

    static func school(
        auth: AuthService,
        stopWork: @escaping () -> Void = {},
        endBackendSession: @escaping () -> @MainActor () async -> Void = { {} },
        clearMemoryState: @escaping () -> Void = {}
    ) -> SignOutPlan {
        SignOutPlan(
            session: auth.session,
            stores: schoolStores,
            stopWork: stopWork,
            endSession: { ended in
                auth.logout()
                if ended.isDemo { auth.deps.demo.leave(for: auth.session.signIns.currentSignIn, afterCurrentDemo: true) }
                let calls = endBackendSession()
                return { auth.startSignOutCalls(calls) }
            },
            clearMemoryState: {
                LibraryService.schoolAccountDidSignOut()
                clearMemoryState()
            }
        )
    }

    static func school(_ app: AppEnvironment) -> SignOutPlan {
        let tokens = app.authTokenManager
        return school(
            auth: app.authService,
            stopWork: {
                app.feed.stopPolling()
                app.feed.lastKnownRevision = 0
                app.activation.cancelRefresh()
                AssignmentFetch.cancelAssignmentRound()
                MoodleFileDownloads.shared.cancelAll()
                app.holidays.cancelUploads()
                #if os(iOS)
                app.liveActivity.cancelRefreshes()
                #endif
            },
            endBackendSession: {
                let departingBaseURL = tokens.beginSignOut()
                let ending = Task { await tokens.endSession(on: departingBaseURL) }
                return {
                    await app.cloudSyncCoordinator.settleForSignOut()
                    await tokens.unregisterDeparting(as: await ending.value) { await app.pushCoordinator.disable() }
                    #if os(iOS)
                    await app.liveActivity.coordinator.endAll()
                    #endif
                }
            },
            clearMemoryState: {
                ServerStatusTracker.shared.reset()
                TigerDuckTheme.reload()
                CourseStore.shared.filesChangedElsewhere()
                AssignmentStore.shared.filesChangedElsewhere()
                ImportedClassTableStore.shared.removeAll()
                app.didSkipMacLogin = false
                app.firstPullGate.signedOut()
                app.conflicts.reenableConflict = nil
                app.pushCoordinator.forgetUploads()
                #if os(iOS)
                app.notificationSettings.cancelPushes()
                #endif
                app.cloudSyncPreference.setEnabled(false, for: app.authService.session.currentSignIn)
            }
        )
    }
}
