import MurmeliKit
import Testing

/// What the first window of a launch is (#125, D-51).
@Suite struct FirstLaunchTests {
    @Test func firstLaunchShowsTheAssistant() {
        // AC1: a new installation gets the assistant, not Settings, whatever is allowed already.
        #expect(FirstLaunch.decide(isFirstLaunch: true, allGranted: false, showSettings: true) == .assistant)
        #expect(FirstLaunch.decide(isFirstLaunch: true, allGranted: true, showSettings: true) == .assistant)
    }

    @Test func laterLaunchWithAPermissionMissingShowsSettings() {
        // AC13: the assistant never comes back by itself; a missing permission opens Settings → General as before.
        #expect(FirstLaunch.decide(isFirstLaunch: false, allGranted: false, showSettings: true) == .settings)
    }

    @Test func laterLaunchWithEverythingAllowedShowsNothing() {
        #expect(FirstLaunch.decide(isFirstLaunch: false, allGranted: true, showSettings: true) == .nothing)
    }

    @Test func testSessionsNeverShowAWindow() {
        // AC15: release checks start without Settings and without the assistant.
        #expect(FirstLaunch.decide(isFirstLaunch: true, allGranted: false, showSettings: false) == .nothing)
        #expect(FirstLaunch.decide(isFirstLaunch: false, allGranted: false, showSettings: false) == .nothing)
    }
}

/// The steps of the setup assistant (#125, D-51).
@Suite struct SetupStepsTests {
    @Test func fullFlowGoesThroughEveryStepInOrder() {
        // AC1: one step per screen, permissions first, then the model, then the tutorial.
        #expect(SetupSteps.full.steps == [.microphone, .accessibility, .model, .folder, .howToDictate, .done])
    }

    @Test func tutorialModeShowsOnlyTheTutorial() {
        // AC14: opened again from Settings → About, without the permission and model steps.
        #expect(SetupSteps.tutorial.steps == [.howToDictate, .done])
    }

    @Test func everyStepCanBeSkipped() {
        // AC9: Continue never waits on a permission or the model.
        var flow = SetupSteps.full
        var seen: [SetupSteps.Step] = [flow.current]
        while let next = flow.advance() { seen.append(next) }
        #expect(seen == SetupSteps.full.steps)
        #expect(flow.isLast)
    }

    @Test func goingBackStopsAtTheFirstStep() {
        var flow = SetupSteps.full
        #expect(flow.goBack() == nil)
        _ = flow.advance()
        #expect(flow.goBack() == .microphone)
    }
}
