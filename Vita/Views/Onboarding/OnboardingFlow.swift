import SwiftUI

enum OnboardingStep: Int, CaseIterable {
    case welcome, sex, birth, height, weight, goal, pace, activity, workoutGoal, sleep, priority, demo, health, building, plan
}

struct OnboardingFlow: View {
    @Environment(AppState.self) private var state
    // `-onboardingStep demo` (screenshots): start on that step.
    @State private var step: OnboardingStep = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-onboardingStep"), i + 1 < args.count else { return .welcome }
        return OnboardingStep.allCases.first { "\($0)" == args[i + 1] } ?? .welcome
    }()
    @State private var forward = true

    private var steps: [OnboardingStep] {
        OnboardingStep.allCases.filter { !($0 == .pace && state.profile.goal == .maintain) }
    }
    private var progress: Double {
        guard let i = steps.firstIndex(of: step) else { return 0 }
        return Double(i) / Double(steps.count - 3)
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            Group {
                switch step {
                case .welcome: WelcomeStep { go(+1) }
                case .building: BuildingPlanStep { go(+1) }
                case .plan: PlanReadyStep { state.completeOnboarding() }
                default: questionStep
                }
            }
            .id(step)
            .transition(.asymmetric(
                insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
        }
    }

    @ViewBuilder
    private var questionStep: some View {
        @Bindable var state = state
        switch step {
        case .sex: SexStep(profile: $state.profile, progress: progress, back: back, next: next)
        case .birth: BirthStep(profile: $state.profile, progress: progress, back: back, next: next)
        case .height: HeightStep(profile: $state.profile, progress: progress, back: back, next: next)
        case .weight: WeightStep(profile: $state.profile, progress: progress, back: back, next: next)
        case .goal: GoalStep(profile: $state.profile, progress: progress, back: back, next: next)
        case .pace: PaceStep(profile: $state.profile, progress: progress, back: back, next: next)
        case .activity: ActivityStep(profile: $state.profile, progress: progress, back: back, next: next)
        case .workoutGoal: WorkoutGoalStep(profile: $state.profile, progress: progress, back: back, next: next)
        case .sleep: SleepScheduleStep(profile: $state.profile, progress: progress, back: back, next: next)
        case .priority: PriorityStep(profile: $state.profile, progress: progress, back: back, next: next)
        case .demo: LogDemoStep(progress: progress, back: back, next: next)
        case .health: HealthStep(progress: progress, back: back, next: next)
        default: EmptyView()
        }
    }

    private func next() { go(+1) }
    private func back() { go(-1) }

    private func go(_ delta: Int) {
        guard let i = steps.firstIndex(of: step) else { return }
        let j = min(max(i + delta, 0), steps.count - 1)
        forward = delta > 0
        withAnimation(.smooth(duration: 0.35)) { step = steps[j] }
    }
}

/// Shared layout: back button + progress bar, big title, content, Continue pinned at the bottom. Without `progress`
/// (the same screen in a sheet) it shows a close button and no bar.
struct OnboardingScaffold<Content: View>: View {
    var title: String
    var subtitle: String? = nil
    var progress: Double?
    var buttonTitle: String = "Continue"
    var canContinue: Bool = true
    /// Off when the content has its own main action (the stop button while recording).
    var showsButton: Bool = true
    var back: () -> Void
    var next: () -> Void
    var secondary: (String, () -> Void)? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 20) {
                CircleIconButton(systemName: progress == nil ? "xmark" : "arrow.left", action: back)
                if let progress {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Palette.track)
                            Capsule().fill(Palette.ink).frame(width: max(8, geo.size.width * progress))
                        }
                    }
                    .frame(height: 4)
                    .animation(.smooth, value: progress)
                } else {
                    Spacer()
                }
            }
            .padding(.top, 8)

            Text(title)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 28)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 17))
                    .foregroundStyle(Palette.secondary)
                    .padding(.top, 8)
            }

            Spacer(minLength: 16)
            content
            Spacer(minLength: 16)

            VStack(spacing: 12) {
                if showsButton {
                    Button(buttonTitle, action: next)
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(!canContinue)
                }
                if let secondary {
                    Button(secondary.0, action: secondary.1)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Palette.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 22)
        .background(Palette.background)
    }
}
